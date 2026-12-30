import ChatCore
import ChatStorage
import Foundation
import GRDB

/// 只有账号环境能生成已接收的本地编辑。退出后仍按入队顺序写回原账号，不能借此发起新的网络请求。
public struct QueuedChatSettings: Sendable {
    public let id = UUID()
    public let conversation: String
    public let deletionRevision: Int64?
    public let preferences: ChatPreferenceChanges?
    public let unread: Int?

    fileprivate init(conversation: String, deletionRevision: Int64?, preferences: ChatPreferenceChanges?, unread: Int?) {
        self.conversation = conversation
        self.deletionRevision = deletionRevision
        self.preferences = preferences
        self.unread = unread
    }
}

/// 每个账号共享同一次开库、迁移和连接任务。页面只订阅账号服务，不拥有发送任务。
@MainActor
public final class ChatSession {
    /// 同一账号的多个窗口共享一个会话。目录锁持续到全部已接收的写入完成。
    private let lease: Task<FileHandle, Error>

    @MainActor final class Expiration {
        var handler: (() async -> Void)?
    }

    let expiration = Expiration()
    public let account: String
    public let reusableForLogin: Bool
    let storageScope: String?
    private let ownsLocalProvider: Bool
    private let prepared: Task<ChatService, Error>
    let service: Task<ChatService, Error>
    let wallpapers: URL
    /// 同一账号的所有窗口共同保护刚写入、尚未提交的自选壁纸。
    let wallpaperImports = ChatWallpaperImports()
    /// 同一会话的设置和删除按所有窗口接收操作的顺序提交。每个会话只保留最后一个任务。
    private var settingsTails: [String: Task<Void, Never>] = [:]
    /// 宿主拿到的任务包含完成通知。下次排队和关库只等待它对应的实际写入。
    private var settingsWrites: [Task<Void, Never>: Task<Void, Never>] = [:]
    var isReady = false
    private(set) var closing: Task<Void, Never>?
    /// 已断开的窗口不再参加账号退出回调。只保留它们最后一批本地写入的等待任务。
    private var disconnectedWrites: Task<Void, Never>?

    /// 先核验账号范围并打开主库。只有宿主传入初始化步骤时才写入预置内容。
    init(account: String, root: URL, backend: ChatAccountBackend, reusableForLogin: Bool = true,
         bootstrap: @escaping @Sendable (ChatMessageRepository) async throws -> Void = { _ in }) {
        self.account = account
        self.reusableForLogin = reusableForLogin
        ownsLocalProvider = backend.ownsMedia
        let scope = backend.binding?.storageScope
        storageScope = scope
        // 先隔离后台再按账号开库，媒体、索引和壁纸必须使用同一根目录。
        let accountRoot = scope.map {
            ChatDatabase.directory(for: $0, root: root.appendingPathComponent("Providers"))
        } ?? root
        wallpapers = ChatDatabase.directory(for: account, root: accountRoot).appendingPathComponent("Wallpapers")
        let expiration = self.expiration
        let lease = Task.detached(priority: .userInitiated) {
            guard accountRoot.isFileURL, !account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ChatClientError.invalidInput
            }
            try ChatAccountBackend.validate(account: account, binding: backend.binding)
            guard let directory = try ChatDatabase.checkedDirectory(for: account, root: accountRoot) else {
                throw ChatClientError.invalidInput
            }
            try Task.checkCancellation()
            return try ChatClient.acquire(directory)
        }
        self.lease = lease
        let preparation = Task.detached(priority: .userInitiated) { [weak expiration] in
            _ = try await lease.value
            let database = try ChatDatabase(account: account, root: accountRoot)
            let repository = ChatMessageRepository(database: database)
            do {
                try await bootstrap(repository)
                let provider = try await backend.makeProvider(in: repository)
                return ChatService(database: database, provider: provider) { [weak expiration] in
                    Task { @MainActor in await expiration?.handler?() }
                }
            } catch {
                // 准备失败时还没有服务接手连接池。下次打开同一账号前先释放本次资源。
                try? database.pool.close()
                throw error
            }
        }
        prepared = preparation
        let imports = wallpaperImports
        service = Task.detached(priority: .userInitiated) {
            let service = try await preparation.value
            try Task.checkCancellation()
            if case let .injected(provider, credential) = backend, let auth = provider as? any IMAuthentication {
                guard let credential else { throw IMFailure.rejected }
                try await auth.login(account: account, credential: credential)
                if Task.isCancelled {
                    await auth.logout()
                    throw CancellationError()
                }
            }
            try await service.start(reclaimMedia: backend.ownsMedia)
            // 壁纸由本地设置管理，注入服务也要核对当前账号的中断导入。消息媒体仍按传输层能力回收。
            await service.repository.recoverWallpaperImports(imports)
            return service
        }
    }

    /// 同步登记编辑和新图引用。只给退出前接收的命令放行，即使发起窗口已销毁也要完成文件清理。
    public func enqueueSettings(for conversation: String, after windowTail: Task<Void, Never>?,
                         deletionRevision: Int64?, preferences: ChatPreferenceChanges?, unread: Int?, createdPhoto: Bool,
                         completion: @escaping @MainActor (QueuedChatSettings, Bool) async -> Void)
        -> (change: QueuedChatSettings, task: Task<Void, Never>) {
        let change = QueuedChatSettings(conversation: conversation, deletionRevision: deletionRevision,
                                        preferences: preferences, unread: unread)
        let imports = wallpaperImports
        let photo = imports.reserve(preferences?.wallpaper, created: createdPhoto)
        let accepted = closing == nil && conversation != account && !conversation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let task = scheduleSettings(for: conversation, after: windowTail) { [service] in
            do {
                guard accepted else { throw CancellationError() }
                try await service.value.commitQueuedSettings(change)
                if let photo { imports.committed(photo) }
                return false
            } catch {
                if let photo { await imports.failed(photo, repository: try? await service.value.repository) }
                return true
            }
        } completion: { failed in
            await completion(change, failed)
        }
        return (change, task)
    }

    /// 宿主也可传入自己的窗口前序任务。未由本会话生成的任务必须原样等待。
    private func writeBarrier(_ task: Task<Void, Never>) -> Task<Void, Never> {
        settingsWrites[task] ?? task
    }

    /// 按窗口和会话的顺序分别串行写入与通知。通知可等待退出，但绝不能成为关库的前置条件。
    private func scheduleSettings(for conversation: String, after windowTail: Task<Void, Never>?,
                                  write: @escaping @MainActor () async -> Bool,
                                  completion: @escaping @MainActor (Bool) async -> Void) -> Task<Void, Never> {
        let previous = settingsTails[conversation]
        let dependencies = [windowTail, previous].compactMap { $0 }.map(writeBarrier)
        var failed = false
        let persistence = Task {
            for dependency in dependencies { await dependency.value }
            failed = await write()
        }
        let notification = Task {
            await persistence.value
            await windowTail?.value
            await previous?.value
            await completion(failed)
        }
        settingsTails[conversation] = notification
        settingsWrites[notification] = persistence
        Task { [weak self] in
            await notification.value
            self?.settingsWrites[notification] = nil
            if self?.settingsTails[conversation] == notification { self?.settingsTails[conversation] = nil }
        }
        return notification
    }

    /// 包内顺序检查也要等此前的宿主通知完成。
    func enqueueSettings(for conversation: String, after windowTail: Task<Void, Never>?,
                         _ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        scheduleSettings(for: conversation, after: windowTail, write: { false }) { _ in await operation() }
    }

    /// 删除与设置共用窗口和会话的前序任务。退出前接收的删除允许在停服后完成，旧窗口不可追加删除。
    public func enqueueDeletion(in conversation: String, after windowTail: Task<Void, Never>?,
                         deletionRevision: Int64?, onFailure: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        let accepted = closing == nil && conversation != account && !conversation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return scheduleSettings(for: conversation, after: windowTail) { [service] in
            do {
                guard accepted else { throw CancellationError() }
                try await service.value.repository.delete(in: conversation, removeConversation: true,
                                                           expectedDeletionRevision: deletionRevision)
                return false
            } catch {
                return true
            }
        } completion: { failed in
            if failed { onFailure() }
        }
    }

    /// 原操作已在各自队列执行，串接的只是等待任务，不阻塞其他窗口的收发。
    public func trackDisconnectedWrites(_ writes: [Task<Void, Never>]) {
        guard !writes.isEmpty else { return }
        let writes = writes.map(writeBarrier)
        let previous = disconnectedWrites
        disconnectedWrites = Task {
            await previous?.value
            for write in writes { await write.value }
        }
    }

    /// 开库与连接分开等待。网络确认可能迟到，切换账号不必等它返回。
    /// 先停止网络活动，再等待退出前排队的本地设置和草稿任务结束，最后关闭原账号连接池。
    public func close(after saves: [Task<Void, Never>] = []) async {
        if let closing { await closing.value; return }
        service.cancel()
        let pending = settingsTails.values.map(writeBarrier)
        let saves = saves.map(writeBarrier)
        let task = Task {
            let handle = try? await lease.value
            defer { try? handle?.close() }
            let instance = try? await prepared.value
            await instance?.stop()
            for save in saves { await save.value }
            for edit in pending { await edit.value }
            await disconnectedWrites?.value
            disconnectedWrites = nil
            settingsTails.removeAll()
            guard let instance else { return }
            // 注入端由宿主拥有。只有本会话创建的本地后台才随账号一起关库。
            if ownsLocalProvider, let local = instance.provider as? any IMAccountMediaProvider {
                await local.finishAccount()
            }
            await instance.index.close()
            await Task.detached {
                try? instance.repository.database.pool.close()
            }.value
        }
        closing = task
        await task.value
    }
}

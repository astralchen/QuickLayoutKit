import ChatCore
import ChatStorage
import Darwin
import Foundation

/// 对外只提供可处理的故障类别，不转交底层 SQL、路径或凭证。
public enum ChatClientError: Error, Sendable {
    /// 标识、范围或消息内容无效，需要修正输入。
    case invalidInput
    /// 当前目录已有活动客户端。等待其退出后再重开。
    case accountInUse
    /// 当前登录已关闭。丢弃旧页面的回调。
    case closed
    /// 本地数据不可用。保留原目录，不自动清库。
    case storage
    /// 后台暂时不可用。轻量文本入口保持原有归类。
    case backendUnavailable
    /// 当前版本或请求身份不匹配，重新读取后由用户决定如何处理。
    case identityConflict
    /// 等待账号服务恢复连接，避免重复入队。
    case offline
    /// 可能已经提交，须先按原身份核实结果。
    case unknownResult
}

/// 一个客户端服务一次登录，多个窗口应共享该实例。退出时显式等待 close 完成。
public actor ChatClient {
    private let environment: ChatSession
    private let service: ChatService
    private var writes: [UUID: Task<[String], Error>] = [:]
    private var closing: Task<Void, Never>?

    private init(_ environment: ChatSession, service: ChatService) {
        self.environment = environment
        self.service = service
    }

    /// 同一实际账号目录只允许一个客户端。保留锁文件，进程退出时系统释放文件锁。
    static func acquire(_ directory: URL) throws -> FileHandle {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch { throw ChatClientError.storage }
        let file = directory.appendingPathComponent(".client.lock")
        let fd = file.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        }
        guard fd >= 0 else { throw ChatClientError.storage }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            Darwin.close(fd)
            throw busy ? ChatClientError.accountInUse : ChatClientError.storage
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    /// root 由应用提供，须为专属且可写的本地目录。空库无需预置联系人。
    /// 新账号须使用 NFC 形式的稳定标识。旧账号仅按原始拼写打开，冲突时保留所有目录。
    @concurrent public static func open(account: String, root: URL, backend: ChatBackend) async throws -> ChatClient {
        guard root.isFileURL, !account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ChatClientError.invalidInput
        }
        try Task.checkCancellation()
        let environment = await ChatSession(account: account, root: root, backend: backend)
        do {
            let service = try await environment.service.value
            try Task.checkCancellation()
            return ChatClient(environment, service: service)
        } catch {
            await environment.close(after: [])
            throw Self.failure(error)
        }
    }

    package static func failure(_ error: any Error) -> any Error {
        if let error = error as? ChatClientError { return error }
        if error is CancellationError { return CancellationError() }
        if error is IMFailure || error is IMSyncFailure { return ChatClientError.backendUnavailable }
        return ChatClientError.storage
    }

    /// 单聊以对端账号作为会话标识。使用与仓储相同的等价判定，避免把自发请求误报成后台故障。
    private func validateRecipient(_ conversation: String) throws {
        guard closing == nil else { throw ChatClientError.closed }
        guard conversation != environment.account,
              !conversation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ChatClientError.invalidInput
        }
    }

    /// 快照有界且按时间线正序交付，每次迭代独立注册。订阅应由窗口自行取消。
    public func messages(in conversation: String, limit: Int = 50) async throws -> ChatMessages {
        try validateRecipient(conversation)
        guard (1...10_000).contains(limit) else { throw ChatClientError.invalidInput }
        try Task.checkCancellation()
        do {
            let source = try await service.observeTimeline(conversation, limit: limit, before: nil,
                expectedDeletionRevision: nil, bindsInitialRevision: false)
            return ChatMessages(conversation: conversation, source: source)
        } catch {
            if closing != nil { throw ChatClientError.closed }
            throw Self.failure(error)
        }
    }

    /// 成功表示消息和发送任务已共同落盘。按返回的持久标识匹配观察快照，不要再次插入消息。
    public func send(text: String, to conversation: String) async throws -> String {
        try validateRecipient(conversation)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ChatClientError.invalidInput
        }
        try Task.checkCancellation()
        let key = UUID()
        let write = Task { [service] in try await service.send([.text(text)], to: conversation) }
        writes[key] = write
        defer { writes[key] = nil }
        do {
            guard let id = try await write.value.first else { throw ChatClientError.storage }
            return id
        } catch { throw Self.failure(error) }
    }

    /// 先封闭入口，再等已接受的写入，最后停服、关库并交还目录。
    public func close() async {
        if let closing { return await closing.value }
        let pending = Array(writes.values)
        let task = Task { [environment] in
            for write in pending { _ = await write.result }
            await environment.close(after: [])
        }
        closing = task
        await task.value
    }

    deinit {
        guard closing == nil else { return }
        Task { [environment] in
            await environment.close(after: [])
        }
    }
}

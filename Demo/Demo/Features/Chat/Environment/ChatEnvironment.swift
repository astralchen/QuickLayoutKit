import Foundation
import GRDB

/// 每个账号共享同一次开库、迁移和连接任务。页面只订阅账号服务，不拥有发送任务。
@MainActor
final class ChatEnvironment {
    @MainActor final class Expiration {
        var handler: (() async -> Void)?
    }

    let expiration = Expiration()
    let account: String
    let isLocalDemo: Bool
    let storageScope: String?
    private let prepared: Task<ChatService, Error>
    let service: Task<ChatService, Error>
    let wallpapers: URL
    /// 同一账号的所有窗口共同保护刚写入、尚未提交的自选壁纸。
    let wallpaperImports = ChatWallpaperImports()
    /// 同一会话的设置和删除按所有窗口接收操作的顺序提交。每个本地联系人只保留最后一个任务。
    private var settingsTails: [ChatContact: Task<Void, Never>] = [:]
    /// 已断开的窗口不再参加账号退出回调。只保留它们最后一批本地写入的等待任务。
    private var disconnectedWrites: Task<Void, Never>?

    /// 正常入口和测试账号都使用新目录，避免打开开发阶段的数据库、媒体或偏好。
    static func localDemo(support: URL, failFirst: Bool = false) -> ChatEnvironment {
        ChatEnvironment(account: "local-demo", root: support.appendingPathComponent("Chat/Local"),
                        failFirst: failFirst, seed: true, isLocalDemo: true)
    }

    private static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private static let sessions = support.appendingPathComponent("Chat/Sessions")
    static let session = ChatAccountSession(root: sessions, initial: launchEnvironment())
    static var current: ChatEnvironment? { session.current }

    /// 默认使用稳定的本机账号。回归、压测和显式测试账号不能读写日常聊天目录。
    private static func launchEnvironment() -> ChatEnvironment {
        #if targetEnvironment(simulator)
        if let benchmark = ChatLaunchBenchmark.environment { return benchmark }
        #endif
        let process = ProcessInfo.processInfo
        #if DEBUG
        let args = process.arguments
        let failFirst = args.contains("-imessage-fail-first-send")
        if let regression = process.environment["QLK_CHAT_REGRESSION_ACCOUNT"] {
            let id = UUID(uuidString: regression) ?? UUID()
            return ChatEnvironment(account: "regression-" + id.uuidString, root: sessions,
                                   failFirst: failFirst, seed: true)
        }
        if let index = args.firstIndex(of: "-chat-database-session") {
            let value = args.dropFirst(index + 1).first
            let id = value.flatMap { $0.isEmpty || $0.hasPrefix("-") ? nil : $0 } ?? UUID().uuidString
            return ChatEnvironment(account: id, root: sessions, failFirst: failFirst,
                                   seed: args.contains("-chat-database-samples"))
        }
        #else
        let failFirst = false
        #endif
        // 宿主单元测试也会创建聊天标签，不让它预填或改写日常使用的数据库。
        if process.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil {
            return ChatEnvironment(account: UUID().uuidString, root: FileManager.default.temporaryDirectory, seed: true)
        }
        return localDemo(support: support, failFirst: failFirst)
    }

    init(account: String, root: URL, failFirst: Bool = false, seed: Bool = false, isLocalDemo: Bool = false,
         transport: (any IMProvider)? = nil, credential: Data? = nil) {
        self.account = account
        self.isLocalDemo = isLocalDemo
        let scope = (transport as? any IMAccountBinding)?.storageScope
        storageScope = scope
        // 先隔离后台再按账号开库，媒体、索引和壁纸必须使用同一根目录。
        let accountRoot = scope.map {
            ChatDatabase.directory(for: $0, root: root.appendingPathComponent("Providers"))
        } ?? root
        wallpapers = ChatDatabase.directory(for: account, root: accountRoot).appendingPathComponent("Wallpapers")
        let contacts = ChatContact.allCases.map(\.rawValue)
        let visible = [ChatContact.alex.rawValue, ChatContact.lin.rawValue, ChatContact.chen.rawValue]
        let expiration = self.expiration
        let preparation = Task.detached(priority: .userInitiated) { [weak expiration] in
            let database = try ChatDatabase(account: account, root: accountRoot)
            try await database.pool.write { db in
                guard try Int.fetchOne(db, sql: "SELECT 1 FROM migration_meta WHERE key='contacts.v1'") == nil else { return }
                for id in contacts {
                    try db.execute(sql: "INSERT OR IGNORE INTO contact(contact_id,user_id,wxid,type) VALUES(?,?,?,1)",
                                   arguments: [id, account, id])
                    if let index = visible.firstIndex(of: id) {
                        try ChatMessageRepository.ensureConversation(db, account: account, id: id, time: Int64(3-index))
                    }
                }
                try db.execute(sql: "INSERT INTO migration_meta(key,value) VALUES ('contacts.v1','1')")
            }
            let repository = ChatMessageRepository(database: database)
            if seed, transport == nil, #available(iOS 16, *) { try await repository.importSamples() }
            // SDK 或自建服务由宿主注入。示例编号只交给本地模拟服务。
            let provider: any IMProvider
            if let transport {
                provider = transport
            } else {
                let audioReply: MockIMProvider.AudioReply?
                if #available(iOS 26, *) {
                    let media = ChatMediaStorage(database: database)
                    audioReply = { try await MockVoiceReply.generate(in: media) }
                } else {
                    audioReply = nil
                }
                provider = try MockIMProvider(logURL: database.directory.appendingPathComponent("mock.db"),
                                              fault: failFirst ? .reject : nil,
                                              sequenceFloor: try await repository.sampleSequenceFloor(),
                                              audioReply: audioReply)
            }
            return ChatService(database: database, provider: provider) { [weak expiration] in
                Task { @MainActor in await expiration?.handler?() }
            }
        }
        prepared = preparation
        let imports = wallpaperImports
        service = Task.detached(priority: .userInitiated) {
            let service = try await preparation.value
            try Task.checkCancellation()
            if let auth = transport as? any IMAuthentication {
                guard let credential else { throw IMFailure.rejected }
                try await auth.login(account: account, credential: credential)
                if Task.isCancelled {
                    await auth.logout()
                    throw CancellationError()
                }
            }
            try await service.start(reclaimMedia: transport == nil)
            // 壁纸由本地设置管理，注入服务也要核对当前账号的中断导入。消息媒体仍按传输层能力回收。
            await service.repository.recoverWallpaperImports(imports)
            return service
        }
    }

    /// 在主线程同步登记前序任务，避免切换到数据库队列时删除越过另一窗口已接收的设置。
    /// 同时保留窗口内的提交顺序，退出时等待该窗口最后一个任务即可覆盖之前的所有编辑。
    func enqueueSettings(for contact: ChatContact, after windowTail: Task<Void, Never>?,
                         _ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let contactTail = settingsTails[contact]
        let task = Task {
            await windowTail?.value
            await contactTail?.value
            await operation()
        }
        settingsTails[contact] = task
        return task
    }

    /// 原操作已在各自队列执行，串接的只是等待任务，不阻塞其他窗口的收发。
    func trackDisconnectedWrites(_ writes: [Task<Void, Never>]) {
        guard !writes.isEmpty else { return }
        let previous = disconnectedWrites
        disconnectedWrites = Task {
            await previous?.value
            for write in writes { await write.value }
        }
    }

    /// 开库与连接分开等待。网络确认可能迟到，切换账号不必等它返回。
    /// 先停止网络活动，再等待退出前排队的本地设置和草稿任务结束，最后关闭原账号连接池。
    func close(after saves: [Task<Void, Never>]) async {
        service.cancel()
        guard let instance = try? await prepared.value else { return }
        await instance.stop()
        for save in saves { await save.value }
        await disconnectedWrites?.value
        disconnectedWrites = nil
        await instance.index.close()
        await Task.detached {
            try? instance.repository.database.pool.close()
        }.value
    }
}

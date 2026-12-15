import Foundation
import GRDB

/// 每个账号共享同一次开库、迁移和连接任务。页面只订阅账号服务，不拥有发送任务。
@MainActor
final class ChatEnvironment {
    private static var accounts: [String: ChatEnvironment] = [:]
    let service: Task<ChatService, Error>
    let wallpapers: URL

    /// 旧版 Demo 的草稿和偏好只有一个本地所有者，不能分发给任意调试账号或第三方账号。
    @available(iOS 16, *)
    static func localDemo(support: URL, defaults: UserDefaults) -> ChatEnvironment {
        let legacy = ChatLegacyImport.localDemo(support: support, defaults: defaults)
        return ChatEnvironment(account: "local-demo", root: support.appendingPathComponent("Chat/Accounts"),
                               seed: true, legacy: legacy)
    }

    @available(iOS 16, *)
    private static let sharedLocalDemo = localDemo(support: .applicationSupportDirectory, defaults: .standard)

    /// 调试账号与本机旧版数据完全隔离。仅显式进入本机账号时执行一次性导入。
    static var current: ChatEnvironment? {
        #if targetEnvironment(simulator)
        if let benchmark = ChatLaunchBenchmark.environment { return benchmark }
        #endif
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        let regression = ProcessInfo.processInfo.environment["QLK_CHAT_REGRESSION_ACCOUNT"]
        let id: String
        if let regression, UUID(uuidString: regression) != nil {
            id = "regression-" + regression
        } else if let index = args.firstIndex(of: "-chat-database-session"), args.indices.contains(index + 1) {
            id = args[index + 1]
        } else if #available(iOS 16, *), args.contains("-chat-database-local"), !args.contains("-chat-draft-session") {
            return sharedLocalDemo
        } else { return nil }
        guard !id.isEmpty else { return nil }
        if let existing = accounts[id] { return existing }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chat/Development")
        let instance = ChatEnvironment(account: id, root: root, failFirst: args.contains("-imessage-fail-first-send"),
                                       seed: regression != nil || args.contains("-chat-database-samples"))
        accounts[id] = instance
        return instance
        #else
        return nil
        #endif
    }

    init(account: String, root: URL, failFirst: Bool = false, seed: Bool = false, legacy: ChatLegacyImport? = nil,
         transport: (any IMProvider)? = nil) {
        wallpapers = ChatDatabase.directory(for: account, root: root).appendingPathComponent("Wallpapers")
        let contacts = ChatContact.allCases.map(\.rawValue)
        let visible = [ChatContact.alex.rawValue, ChatContact.lin.rawValue, ChatContact.chen.rawValue]
        service = Task.detached(priority: .userInitiated) {
            let database = try ChatDatabase(account: account, root: root)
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
            try await legacy?.migrate(into: database)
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
            let service = ChatService(database: database, provider: provider)
            try await service.start(reclaimMedia: transport == nil)
            return service
        }
    }
}

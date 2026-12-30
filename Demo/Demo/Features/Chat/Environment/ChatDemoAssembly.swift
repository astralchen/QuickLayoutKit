import ChatCore
import ChatMock
import ChatRuntime
import Foundation

/// 宿主选择启动账号、示例内容及语音能力。账号运行时不读取进程参数，也不认识演示联系人。
extension ChatSession {
    /// 正常入口和测试账号都使用新目录，避免打开开发阶段的数据库、媒体或偏好。
    static func localDemo(support: URL, failFirst: Bool = false) -> ChatSession {
        ChatSession(account: "local-demo", root: support.appendingPathComponent("Chat/Local"),
                        failFirst: failFirst, seed: true, isLocalDemo: true)
    }

    private static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private static let sessions = support.appendingPathComponent("Chat/Sessions")
    static let session = ChatAccountSession(root: sessions, initial: launchEnvironment())
    static var current: ChatSession? { session.current }

    /// 默认使用稳定的本机账号。回归、压测和显式测试账号不能读写日常聊天目录。
    private static func launchEnvironment() -> ChatSession {
        #if targetEnvironment(simulator)
        if let benchmark = ChatLaunchBenchmark.environment { return benchmark }
        #endif
        let process = ProcessInfo.processInfo
        #if DEBUG
        let args = process.arguments
        let failFirst = args.contains("-imessage-fail-first-send")
        if let regression = process.environment["QLK_CHAT_REGRESSION_ACCOUNT"] {
            let id = UUID(uuidString: regression) ?? UUID()
            return ChatSession(account: "regression-" + id.uuidString, root: sessions,
                                   failFirst: failFirst, seed: true)
        }
        if let index = args.firstIndex(of: "-chat-database-session") {
            let value = args.dropFirst(index + 1).first
            let id = value.flatMap { $0.isEmpty || $0.hasPrefix("-") ? nil : $0 } ?? UUID().uuidString
            return ChatSession(account: id, root: sessions, failFirst: failFirst,
                                   seed: args.contains("-chat-database-samples"))
        }
        #else
        let failFirst = false
        #endif
        // 宿主单元测试也会创建聊天标签，不让它预填或改写日常使用的数据库。
        if process.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil {
            return ChatSession(account: UUID().uuidString, root: FileManager.default.temporaryDirectory, seed: true)
        }
        return localDemo(support: support, failFirst: failFirst)
    }

    convenience init(account: String, root: URL, failFirst: Bool = false, seed: Bool = false, isLocalDemo: Bool = false,
                     transport: ChatBackend? = nil) {
        let voice: (@MainActor @Sendable () async throws -> ChatVoiceClip)?
        if #available(iOS 26, *) { voice = { try await MockVoiceReply.generate() } }
        else { voice = nil }
        #if DEBUG && targetEnvironment(simulator)
        let backend = transport ?? SimulatorFixtures.backend(account: account, failFirst: failFirst, voice: voice)
            ?? LocalChatMock.backend(voice: voice)
        #else
        let backend = transport ?? LocalChatMock.backend(voice: voice)
        #endif
        let contacts = ChatContact.allCases.map(\.rawValue)
        let visible = [ChatContact.alex.rawValue, ChatContact.lin.rawValue, ChatContact.chen.rawValue]
        self.init(account: account, root: root, backend: backend, reusableForLogin: !isLocalDemo,
                  contacts: contacts, visible: visible) { id in
            guard seed, transport == nil, #available(iOS 16, *) else { return nil }
            let sample = try await Self.prepareSample(id)
            #if DEBUG && targetEnvironment(simulator)
            return SimulatorFixtures.configure(sample, account: account)
            #else
            return sample
            #endif
        }
    }
}

extension ChatAccountSession {
    convenience init(root: URL, initial: ChatSession? = nil) {
        self.init(initial: initial) { account, transport in
            ChatSession(account: account, root: root, transport: transport)
        }
    }
}

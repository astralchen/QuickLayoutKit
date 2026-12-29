import Foundation

/// 宿主选择启动账号、示例内容及语音能力。账号运行时不读取进程参数，也不认识演示联系人。
extension ChatEnvironment {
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

    convenience init(account: String, root: URL, failFirst: Bool = false, seed: Bool = false, isLocalDemo: Bool = false,
                     transport: (any IMProvider)? = nil, credential: Data? = nil) {
        let backend: ChatAccountBackend
        if let transport {
            backend = .injected(transport, credential: credential)
        } else {
            backend = .localMock(failFirst: failFirst)
        }
        let contacts = ChatContact.allCases.map(\.rawValue)
        let visible = [ChatContact.alex.rawValue, ChatContact.lin.rawValue, ChatContact.chen.rawValue]
        let includeSamples = seed && transport == nil
        self.init(account: account, root: root, backend: backend, reusableForLogin: !isLocalDemo) { repository in
            try await repository.bootstrapContacts(contacts, visible: visible)
            if includeSamples, #available(iOS 16, *) { try await repository.importSamples() }
        }
    }
}

extension ChatAccountSession {
    convenience init(root: URL, initial: ChatEnvironment? = nil) {
        self.init(initial: initial) { account, transport, credential in
            ChatEnvironment(account: account, root: root, transport: transport, credential: credential)
        }
    }
}

extension ChatAccountBackend {
    /// 模拟日志和主库分开打开。语音合成策略只由宿主配置，不把数据库连接传给模拟端。
    static func localMock(autoReply: Bool = true, failFirst: Bool = false) -> Self {
        .local { directory, floor, media in
            let audioReply: MockIMProvider.AudioReply?
            if #available(iOS 26, *) {
                audioReply = { try await MockVoiceReply.generate(in: media) }
            } else {
                audioReply = nil
            }
            return try MockIMProvider(logURL: directory.appendingPathComponent("mock.db"), autoReply: autoReply,
                                      fault: failFirst ? .reject : nil, sequenceFloor: floor, audioReply: audioReply)
        }
    }
}

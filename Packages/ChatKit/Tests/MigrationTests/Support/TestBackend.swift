import Foundation
@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock

// 由 MigrationTests 与 DemoTests 共用。仅测试通过旧协议注入模拟账号，应用不接触凭证或仓储。
extension ChatAccountBackend {
    static func localMock(autoReply: Bool = true) -> Self {
        .local { directory, floor, _ in
            try MockIMProvider(logURL: directory.appendingPathComponent("mock.db"),
                               autoReply: autoReply, sequenceFloor: floor)
        }
    }
}

extension ChatSession {
    convenience init(fixture account: String, root: URL, transport: (any IMProvider)? = nil,
                     credential: Data? = nil) {
        let backend: ChatAccountBackend = transport.map { .injected($0, credential: credential) } ?? .localMock()
        self.init(account: account, root: root, backend: backend) { repository in
            try await repository.bootstrapContacts(["demo.chat", "chat.lin", "chat.chen", "chat.maya", "chat.noor"],
                                                   visible: ["demo.chat", "chat.lin", "chat.chen"])
        }
    }
}

extension FixtureAccountSession {
    convenience init(root: URL) {
        self.init { account, transport, credential in
            ChatSession(fixture: account, root: root, transport: transport, credential: credential)
        }
    }
}

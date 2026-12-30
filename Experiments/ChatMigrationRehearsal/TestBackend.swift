import Foundation
@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock

// 仅由隔离测试目标编译。模拟账号用旧的注入协议驱动候选服务，不给应用开放凭证或仓储。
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

#if CHAT_REHEARSAL && DEBUG && targetEnvironment(simulator)
import ChatCore
import ChatMock
import ChatRuntime
import Foundation

/// 只供隔离工程的宿主使用。正式账号及默认工程不能通过环境变量启用故障。
enum SimulatorFixtures {
    static func backend(account: String, failFirst: Bool,
                        voice: (@MainActor @Sendable () async throws -> ChatVoiceClip)?) -> ChatBackend? {
        let process = ProcessInfo.processInfo
        if let index = process.arguments.firstIndex(of: "-chat-database-session"),
           process.arguments.dropFirst(index + 1).first == account {
            if process.environment["QLK_CHAT_HOLD_SEND"] == "1" {
                return LocalChatMock.testing(firstSend: .suspendBeforeCommit, voice: voice)
            }
            if process.environment["QLK_CHAT_MISSED_REPLY"] == "1" {
                return LocalChatMock.testing(firstSend: .skipReplyPush, voice: voice)
            }
        }
        guard failFirst, isRegression(account) else { return nil }
        return LocalChatMock.testing(firstSend: .reject, voice: voice)
    }

    static func configure(_ seed: ChatSeed?, account: String) -> ChatSeed? {
        guard var seed, isRegression(account),
              ProcessInfo.processInfo.arguments.contains("preview-unavailable") else { return seed }
        seed.simulateMissingFile = true
        return seed
    }

    private static func isRegression(_ account: String) -> Bool {
        guard let key = ProcessInfo.processInfo.environment["QLK_CHAT_REGRESSION_ACCOUNT"],
              let id = UUID(uuidString: key) else { return false }
        return account == "regression-" + id.uuidString
    }
}
#endif

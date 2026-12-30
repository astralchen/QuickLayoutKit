#if DEBUG && targetEnvironment(simulator)
import ChatCore
@_spi(ChatSimulator) import ChatMock
@_spi(ChatSimulator) import ChatRuntime
import Foundation

/// 仅 Debug 模拟器的回归入口使用。普通登录不读取故障配置，应用其余文件只依赖公开接口。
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
        guard failFirst else { return nil }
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

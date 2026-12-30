import ChatCore
import Foundation

/// 模拟端持有独立日志，工厂创建时不访问数据库。
public enum LocalChatMock {
    public static func backend(autoReply: Bool = true,
                               voice: (@MainActor @Sendable () async throws -> ChatVoiceClip)? = nil) -> ChatBackend {
        makeBackend(autoReply: autoReply, voice: voice, fault: nil)
    }

    #if DEBUG && targetEnvironment(simulator)
    /// 只供模拟器测试夹具显式启用。宿主解释启动参数，包内不读取任何进程环境。
    @_spi(ChatSimulator) public enum FirstSendFault: Sendable { case reject, suspendBeforeCommit, skipReplyPush }

    @_spi(ChatSimulator) public static func testing(firstSend: FirstSendFault,
                               voice: (@MainActor @Sendable () async throws -> ChatVoiceClip)? = nil) -> ChatBackend {
        let fault: MockIMProvider.Fault = switch firstSend {
        case .reject: .reject
        case .suspendBeforeCommit: .suspendBeforeCommit
        case .skipReplyPush: .skipReplyPush
        }
        return makeBackend(autoReply: true, voice: voice, fault: fault)
    }
    #endif

    private static func makeBackend(autoReply: Bool, voice: (@MainActor @Sendable () async throws -> ChatVoiceClip)?,
                                    fault: MockIMProvider.Fault?) -> ChatBackend {
        ChatBackend(voice: voice) { directory, floor, audio in
            try MockIMProvider(logURL: directory.appendingPathComponent("mock.db"),
                               autoReply: autoReply, fault: fault, sequenceFloor: floor, audioReply: audio)
        }
    }
}

extension LocalChatMock {
    /// 演示历史的回复需要独立的附件身份，继续共享原始只读资源。
    public static func reply(to attachment: Attachment) -> Attachment {
        attachment.simulatedReply()
    }
}

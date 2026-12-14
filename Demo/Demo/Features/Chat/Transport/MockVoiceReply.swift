import AppLocalization
import Foundation

/// 每次合成独占临时目录和系统合成器。页面关闭、切换联系人或其他窗口播放均不影响本次回复。
@available(iOS 26, *)
enum MockVoiceReply {
    @MainActor static func generate(in media: ChatMediaStorage,
                                    synthesizer: (any ReplyAudioSynthesizing)? = nil) async throws -> IMBody {
        let temporary = PageAttachmentStore()
        defer { temporary.removeAll() }
        let engine = synthesizer ?? AudioController(attachmentStore: temporary)
        let locale = SpeechConfiguration.speechLocale(for: Localization.localizationController.currentLocale.locale)
        let audio = try await engine.synthesizeReplyAudio(text: Localization.text("imessage.reply.1"), locale: locale)
        try Task.checkCancellation()
        return try await persist(audio, in: media)
    }

    /// 音频文件离开临时目录前先转为账号内不可变资源。回退路径继续复用原录音。
    private static func persist(_ audio: AudioAttachment, in media: ChatMediaStorage) async throws -> IMBody {
        var batch = ChatMediaStorage.Batch(storage: media)
        do {
            let stored = try audio.mappingDraftFiles { try batch.stage($0) }
            let body = try ChatMediaStorage.encode(.audio(stored))
            _ = try ChatMediaStorage.decode(body)
            try Task.checkCancellation()
            return body
        } catch {
            batch.discard()
            throw error
        }
    }
}

import ChatCore
import Foundation

/// 每次合成独占临时目录和系统合成器。页面关闭、切换联系人或其他窗口播放均不影响本次回复。
@available(iOS 26, *)
enum MockVoiceReply {
    @MainActor static func generate(synthesizer: (any ReplyAudioSynthesizing)? = nil) async throws -> ChatVoiceClip {
        let temporary = PageAttachmentStore()
        do {
            let engine = synthesizer ?? AudioController(attachmentStore: temporary)
            let locale = SpeechConfiguration.speechLocale(for: ChatPresentation.locale)
            let audio = try await engine.synthesizeReplyAudio(text: ChatPresentation.strings.text("imessage.reply.1"), locale: locale)
            try Task.checkCancellation()
            return ChatVoiceClip(audio: audio) { temporary.removeAll() }
        } catch {
            temporary.removeAll()
            throw error
        }
    }
}

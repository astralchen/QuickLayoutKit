import Foundation

/// 宿主在临时目录生成语音。模拟端完成复制或失败后在主线程归还资源。
public struct ChatVoiceClip: Sendable {
    package let audio: AudioAttachment
    package let release: @MainActor @Sendable () -> Void

    public init(audio: AudioAttachment, release: @escaping @MainActor @Sendable () -> Void) {
        self.audio = audio
        self.release = release
    }
}

/// 不透明后台配置。只有包内的模拟工厂能创建访问本机账号目录的后台。
public struct ChatBackend: Sendable {
    package typealias AudioReply = @Sendable () async throws -> IMBody
    package typealias Factory = @Sendable (URL, [String: Int64], AudioReply?) throws -> any IMAccountMediaProvider
    package let create: Factory
    package let voice: (@MainActor @Sendable () async throws -> ChatVoiceClip)?

    package init(create: @escaping @Sendable (URL, [String: Int64]) throws -> any IMAccountMediaProvider) {
        self.create = { directory, floor, _ in try create(directory, floor) }
        voice = nil
    }

    package init(voice: (@MainActor @Sendable () async throws -> ChatVoiceClip)?, create: @escaping Factory) {
        self.voice = voice
        self.create = create
    }
}

import AppLocalization
import CoreGraphics
import Foundation
import OSLog

/// 聊天历史的临时样例来源；资源准备不经过发送、回复或系统授权流程。
@available(iOS 16.0, *)
@MainActor
enum SampleChatHistory {
    private static let logger = Logger(subsystem: "Demo.Chat", category: "SampleChatHistory")

    /// 判断正常入口是否应加载完整样例；专用调试场景只加载各自指定的数据。
    static func isEnabled(arguments: [String]) -> Bool {
        !arguments.contains { argument in
            argument == "-imessage-menu-fixture" || argument == "-imessage-save-fixture" || argument == "preview-video"
                || argument == "-media-benchmark" || argument == "-imessage-basic-history"
        }
    }

    /// 按进入页面时的语言准备普通文本、富文本与附件的收发样例；单项失败跳过，取消则回收本批全部文件。
    static func load(
        store: any AttachmentStoring,
        localizer: Localizer = .live,
        resourceDirectory: URL? = Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle")
    ) async throws -> [MessageHistoryEntry] {
        // 在首次挂起前解析文案，避免导入期间切换语言产生混合文案。
        let richText = MessageText(runs: [
            .init(localizer.text("imessage.seed.rich.bold"), style: .bold),
            .init(" · "),
            .init(localizer.text("imessage.seed.rich.italic"), style: .italic),
            .init("\n"),
            .init(localizer.text("imessage.seed.rich.underline"), style: .underline),
            .init(" · "),
            .init(localizer.text("imessage.seed.rich.strikethrough"), style: .strikethrough),
            .init("\n"),
            .init(localizer.text("imessage.seed.rich.mixed"), style: [.bold, .italic, .underline]),
        ])
        let linkTitle = localizer.text("imessage.seed.link.title")
        var samples = ["plain", "phone", "address", "url", "email", "date", "flight",
                       "shipment", "money", "physicalValue", "mixed"].flatMap { name in
            pair(.userText(localizer.text("imessage.seed.text.\(name)")))
        }
        samples += pair(.richText(richText))
        var created: [URL] = []
        var completed = false
        defer {
            if !completed { created.forEach { store.removeFile(at: $0) } }
        }

        // 固定样例的封面和波形随包提供，进入会话时无需启动媒体解码器。
        let previews = resourceDirectory?.appendingPathComponent("History", isDirectory: true)
        let metadata = await previewMetadata(in: previews)
        for name in ["preview-image-03.jpg", "preview-image-01.gif", "live-photo.jpg",
                     "preview-video-01.mp4", "default-message.caf", "preview-document-01.pdf"] {
            try Task.checkCancellation()
            let start = created.count
            do {
                guard let resourceDirectory else { throw CocoaError(.fileNoSuchFile) }
                let original = try store.importFile(at: resourceDirectory.appendingPathComponent(name),
                                                    prefix: "sample-message", pathExtension: nil)
                created.append(original)
                let attachment: Attachment
                switch name {
                case "default-message.caf":
                    guard let audio = metadata?.audio else { throw CocoaError(.fileReadCorruptFile) }
                    // 转写忠实对应随包中文录音；它不是随界面语言变化的翻译。
                    attachment = .audio(.init(fileURL: original, duration: audio.duration,
                        waveform: audio.waveform, transcript: "你好，这是一条语音消息。点击播放，听听效果。"))
                case "preview-document-01.pdf":
                    let bytes = try original.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    attachment = .file(.init(id: UUID(), fileURL: original, displayName: "Claude.pdf",
                        typeIdentifier: "com.adobe.pdf", byteCount: Int64(bytes)))
                default:
                    guard let preview = metadata?.media[name], let previews else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let thumbnail: URL
                    if let cover = preview.cover {
                        thumbnail = try store.importFile(at: previews.appendingPathComponent(cover),
                                                         prefix: "sample-cover", pathExtension: nil)
                        created.append(thumbnail)
                    } else {
                        thumbnail = original
                    }
                    var pairedVideo: URL?
                    if name == "live-photo.jpg" {
                        pairedVideo = try store.importFile(at: resourceDirectory.appendingPathComponent("live-photo.mov"),
                                                          prefix: "sample-live", pathExtension: nil)
                        created.append(pairedVideo!)
                    }
                    attachment = .mediaGroup(.init(items: [.init(assetIdentifier: nil,
                        originalFileURL: original, thumbnailFileURL: thumbnail,
                        pixelSize: CGSize(width: preview.width, height: preview.height),
                        kind: preview.duration.map { .video(duration: $0) } ?? .image,
                        isAnimatedImage: preview.animated ?? false, livePhotoVideoURL: pairedVideo)]))
                }
                try Task.checkCancellation()
                samples += pair(.attachment(attachment))
            } catch {
                let partial = Array(created[start...])
                partial.forEach { store.removeFile(at: $0) }
                created.removeSubrange(start...)
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                if ChatDiagnostics.isEnabled {
                    logger.error("[SampleChatHistory] \(name, privacy: .public): \(String(describing: error), privacy: .public)")
                }
            }
        }
        samples += pair(.attachment(.link(.init(url: URL(string: "https://www.apple.com")!, title: linkTitle))))
        try Task.checkCancellation()
        for sample in samples {
            if case .attachment(let attachment) = sample.content { store.registerCommitted(attachment) }
        }
        completed = true
        return samples
    }

    /// 两个方向共享只读文件，但使用独立附件和媒体项目身份。
    private static func pair(_ content: MessageContent) -> [MessageHistoryEntry] {
        let outgoing: MessageContent
        if case .attachment(let attachment) = content { outgoing = .attachment(attachment.simulatedReply()) }
        else { outgoing = content }
        return [.init(direction: .incoming, content: content), .init(direction: .outgoing, content: outgoing)]
    }

    private nonisolated struct PreviewMetadata: Decodable, Sendable {
        struct Media: Decodable, Sendable {
            let width, height: Int
            let duration: Double?
            let animated: Bool?
            let cover: String?
        }
        struct Audio: Decodable, Sendable {
            let duration: Double
            let waveform: [Float]
        }
        let media: [String: Media]
        let audio: Audio
    }

    @concurrent private static func previewMetadata(in directory: URL?) async -> PreviewMetadata? {
        guard let url = directory?.appendingPathComponent("metadata.json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PreviewMetadata.self, from: data)
    }
}

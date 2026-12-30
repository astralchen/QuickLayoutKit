import ChatCore
import Foundation

@available(iOS 16.0, *)
extension ChatViewModel {
    /// 提交前统一进行文档校验和空白片段过滤，不能因数据库拒绝空正文而丢掉同批附件。
    func validatedContents(_ contents: [MessageContent]) -> [MessageContent]? {
        var ids: Set<UUID> = []
        var payloads: [MessageContent] = []
        for content in contents {
            switch content {
            case .attachment(let attachment):
                guard validates(attachment), ids.insert(attachment.id).inserted else { return nil }
                payloads.append(content)
            case .userText(let text):
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { payloads.append(content) }
            case .richText(let text):
                if !text.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { payloads.append(content) }
            case .localized: return nil
            }
        }
        return payloads.isEmpty ? nil : payloads
    }

    /// 验证附件是否满足进入消息时间线的最低条件。
    ///
    /// - Parameter attachment: 即将发送的页面附件。
    /// - Returns: 附件文件和类型专属元数据均有效时为 `true`。
    func validates(_ attachment: Attachment) -> Bool {
        switch attachment {
        case .file(let file):
            file.fileURL.isFileURL && !file.displayName.isEmpty
                && FileManager.default.isReadableFile(atPath: file.fileURL.path)
                && (try? file.fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        case .link(let link):
            LinkAttachment.accepts(link.url)
        case .audio(let audio):
            RecordingPolicy.accepts(
                duration: audio.duration,
                fileExists: FileManager.default.fileExists(
                    atPath: audio.fileURL.path
                )
            )
        case .mediaGroup(let group):
            !group.items.isEmpty
                && group.items.count <= MediaGroupAttachment
                    .selectionLimit
                && group.items.allSatisfy { item in
                    guard item.pixelSize.width > 0,
                          item.pixelSize.height > 0,
                          FileManager.default.fileExists(
                            atPath: item.originalFileURL.path
                          ),
                          FileManager.default.fileExists(
                            atPath: item.thumbnailFileURL.path
                          ) else {
                        return false
                    }
                    switch item.kind {
                    case .image:
                        return true
                    case .video(let duration):
                        return duration.isFinite && duration > 0
                    }
                }
        }
    }
}

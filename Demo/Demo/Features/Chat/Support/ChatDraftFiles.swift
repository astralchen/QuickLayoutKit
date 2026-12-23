import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 草稿读取结果，区分没有草稿、完整恢复和仅恢复有效附件的情况。
nonisolated struct ChatDraftLoadResult: Sendable {
    /// 文件引用已转换为目标页面副本的快照；没有草稿记录时为 `nil`。
    var snapshot: ChatDraftSnapshot?
    /// 是否跳过了原件缺失、Live Photo 配对不完整或无法重建预览的附件。
    var hasMissingAttachments = false
}

/// 提交调用同步入队，磁盘工作异步执行；读、写、删除共享严格的提交顺序。
@MainActor
protocol ChatDraftStoring: AnyObject {
    /// 读取指定会话的草稿，并将可恢复资源复制到调用方拥有的目录。
    ///
    /// - Parameters:
    ///   - conversationID: 与保存时一致的稳定会话标识。
    ///   - directory: 页面附件目录，恢复后的文件由页面负责清理。
    /// - Returns: 读取任务；没有草稿时返回空结果，快照损坏、版本不支持或文件操作失败时以错误结束。
    func load(conversationID: String, into directory: URL) -> Task<ChatDraftLoadResult, Error>
    /// 保存完整快照及其独立资源副本，空快照等同于删除。
    ///
    /// - Parameter snapshot: 包含语义正文和已就绪附件的快照；调用方须在任务结束前保持源文件有效。
    /// - Returns: 保存任务；资源准备成功后才替换快照，失败时保留上一份完整版本并返回错误。
    func save(_ snapshot: ChatDraftSnapshot) -> Task<Void, Error>
    /// 删除指定会话的快照及其资源，不影响其他会话。
    ///
    /// - Parameter conversationID: 要清除的会话标识。
    /// - Returns: 删除任务；草稿不存在时成功完成，文件系统拒绝删除时返回错误。
    func remove(conversationID: String) -> Task<Void, Error>
}

/// 将数据库引用的账号资源复制给页面，避免编辑或页面退出影响已提交的数据。
nonisolated enum ChatDraftFiles {
    /// 已解析且校验过来源路径的草稿统一走此恢复流程，复用缺失附件过滤和封面重建。
    static func restore(_ source: ChatDraftSnapshot, into destination: URL) throws -> ChatDraftLoadResult {
        var snapshot = source
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        var missing = false
        var copied: [URL] = []
        var imported: [URL: URL] = [:]
        /// 判断资源是否为现存普通文件，目录或不可读取的资源属性均视为无效。
        func exists(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        /// 将源资源复制到页面目录；重复引用复用本次恢复已创建的副本。
        ///
        /// - Parameter source: 经快照路径校验的本地资源 URL。
        /// - Returns: 页面拥有的资源 URL。
        /// - Throws: 复制资源时的文件系统错误。
        func copy(_ source: URL) throws -> URL {
            if let value = imported[source] { return value }
            let target = destination.appendingPathComponent("draft-\(UUID().uuidString)").appendingPathExtension(source.pathExtension)
            try fm.copyItem(at: source, to: target)
            copied.append(target)
            imported[source] = target
            return target
        }
        /// 按原顺序恢复有效媒体条目，并尝试补齐可重新生成的缩略图。
        ///
        /// - Parameter group: 文件路径已解析到磁盘草稿目录的媒体组。
        /// - Returns: 保留原组身份的有效条目子集；全部不可恢复时返回 `nil`。
        /// - Throws: 有效条目的文件复制错误；资源缺失或缩略图生成失败只跳过该条目。
        func restoreMedia(_ group: MediaGroupAttachment) throws -> MediaGroupAttachment? {
            var items: [MediaItem] = []
            for item in group.items {
                guard exists(item.originalFileURL), item.livePhotoVideoURL.map(exists) ?? true else {
                    missing = true; continue
                }
                if !exists(item.thumbnailFileURL) {
                    // 缩略图可重建，但 Live Photo 配对视频必须完整。
                    let target = destination.appendingPathComponent("draft-thumbnail-\(UUID().uuidString).jpg")
                    do {
                        try Self.makeThumbnail(item, at: target)
                        copied.append(target)
                        imported[item.thumbnailFileURL] = target
                    } catch { missing = true; continue }
                }
                items.append(try item.mappingDraftFiles(copy))
            }
            return items.isEmpty ? nil : .init(id: group.id, items: items)
        }
        /// 按附件类型恢复必需资源，允许文件或链接缺少可后续补齐的预览图。
        ///
        /// - Parameter attachment: 文件路径已校验的内联附件或独立语音附件。
        /// - Returns: 引用页面副本的附件；必需资源不可恢复时返回 `nil` 并记录部分恢复状态。
        /// - Throws: 有效资源复制时的文件系统错误。
        func restoreAttachment(_ attachment: Attachment) throws -> Attachment? {
            switch attachment {
            case .audio(let audio):
                guard exists(audio.fileURL) else { missing = true; return nil }
                return .audio(try audio.mappingDraftFiles(copy))
            case .mediaGroup(let group): return try restoreMedia(group).map(Attachment.mediaGroup)
            case .file(var file):
                guard exists(file.fileURL) else { missing = true; return nil }
                if let url = file.thumbnailURL, !exists(url) { file.thumbnailURL = nil }
                return try Attachment.file(file).mappingDraftFiles(copy)
            case .link(var link):
                if let url = link.imageURL, !exists(url) { link.imageURL = nil }
                if let url = link.iconURL, !exists(url) { link.iconURL = nil }
                return try Attachment.link(link).mappingDraftFiles(copy)
            }
        }
        do {
            snapshot.documents = try snapshot.documents.compactMap(restoreAttachment)
            let ids = Set(snapshot.documents.map(\.id))
            guard ids.count == snapshot.documents.count else { throw CocoaError(.fileReadCorruptFile) }
            // 正文只保留可恢复且首次出现的附件引用，防止缺失或重复身份安装到编辑器。
            var used: Set<UUID> = []
            snapshot.segments = snapshot.segments.filter {
                if case .attachment(let id) = $0 { return ids.contains(id) && used.insert(id).inserted }
                return true
            }
            snapshot.documents = snapshot.documents.filter { used.contains($0.id) }
            snapshot.media = try snapshot.media.flatMap(restoreMedia)
            snapshot.audio = try snapshot.audio.flatMap { try restoreAttachment(.audio($0))?.audio }
            return .init(snapshot: snapshot, hasMissingAttachments: missing)
        } catch {
            copied.forEach { try? fm.removeItem(at: $0) }
            throw error
        }
    }

    /// 从图片原件或视频首帧生成最长边不超过 480 像素的 JPEG 缩略图。
    ///
    /// 在后台文件任务中执行；应用媒体方向信息，不改变快照中的原始像素尺寸。
    /// - Parameters:
    ///   - item: 原件有效、需要补齐缩略图的媒体条目。
    ///   - url: 新页面目录中用于写入 JPEG 的目标文件 URL。
    /// - Throws: 原件无法解码、视频取帧失败或缩略图无法写入时的错误。
    private static func makeThumbnail(_ item: MediaItem, at url: URL) throws {
        let image: CGImage
        if item.kind.isVideo {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: item.originalFileURL))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            image = try generator.copyCGImage(at: .zero, actualTime: nil)
        } else {
            guard let source = CGImageSourceCreateWithURL(item.originalFileURL as CFURL, nil),
                  let value = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 480
                  ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
            image = value
        }
        guard let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
    }
}

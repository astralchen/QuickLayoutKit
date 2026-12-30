import ChatCore
import CryptoKit
import Foundation
import GRDB
import UniformTypeIdentifiers

extension ChatMediaStorage {
    /// 仅有关联表的记录没有附件 UUID。用消息身份派生稳定标识，避免重开或两条消息共享同一文件时串用播放状态。
    package static func legacyID(_ messageID: String) -> UUID {
        let bytes = SHA256.hash(data: Data(messageID.utf8))
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// 关联表记录相对于 Media 的路径，可能带子目录。逐段拒绝符号链接，不放宽新版资源名校验。
    private func legacyFile(_ path: String?) -> URL? {
        guard let path, !path.isEmpty, !path.contains("\0"), !path.contains("\\"),
              (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return nil }
        var url = root
        for component in path.split(separator: "/", omittingEmptySubsequences: false) {
            guard !component.isEmpty, component != ".", component != ".." else { return nil }
            url.appendPathComponent(String(component))
            guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return nil }
        }
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        return url
    }

    /// 仅对没有内嵌附件载荷的消息读取当前库的关联表。缺件不修改原记录，文件恢复后可重新读取。
    package func legacyAttachment(_ db: Database, messageID: String, type: Int) throws -> Attachment? {
        let table: String
        switch type {
        case 2: table = "message_image"
        case 3: table = "message_voice"
        case 4: table = "message_video"
        case 5: table = "message_file"
        default: return nil
        }
        guard let row = try Row.fetchOne(db, sql: """
            SELECT r.local_path,r.thumb_path,r.width,r.height,r.duration_ms,r.size_bytes,a.*
            FROM \(table) a JOIN media_resource r ON r.media_id=a.media_id WHERE a.message_id=?
            """, arguments: [messageID]),
              let url = legacyFile(row["local_path"]) else { return nil }
        let id = Self.legacyID(messageID)
        let thumbnail = legacyFile(row["thumb_path"])
        let duration = (row["duration_ms"] as Double? ?? 0) / 1_000
        if type == 2 || (type == 4 && duration > 0) {
            let width = row["width"] as Double? ?? 1
            let height = row["height"] as Double? ?? 1
            let item = MediaItem(id: id, assetIdentifier: nil, originalFileURL: url,
                                 thumbnailFileURL: thumbnail ?? url,
                                 pixelSize: CGSize(width: max(1, width), height: max(1, height)),
                                 kind: type == 2 ? .image : .video(duration: duration),
                                 isAnimatedImage: type == 2 && url.pathExtension.lowercased() == "gif")
            return .mediaGroup(.init(id: id, items: [item]))
        } else if type == 3 && duration > 0 {
            let waveform = (row["waveform"] as Data?).flatMap { try? JSONDecoder().decode([Float].self, from: $0) }
            return .audio(.init(id: id, fileURL: url, duration: duration, waveform: waveform ?? [],
                                transcript: row["transcript"]))
        } else {
            // 时长缺失的音视频仍可作为文件预览，不虚构播放时长。
            let name: String? = type == 5 ? row["file_name"] : nil
            let displayName = name.flatMap { $0.isEmpty ? nil : $0 } ?? url.lastPathComponent
            let ext = (displayName as NSString).pathExtension
            let size = (row["size_bytes"] as Int64?) ?? Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            return .file(.init(id: id, fileURL: url, displayName: displayName,
                               typeIdentifier: UTType(filenameExtension: ext)?.identifier ?? UTType.data.identifier,
                               byteCount: size, thumbnailURL: thumbnail))
        }
    }
}

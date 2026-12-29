import Foundation
import GRDB

/// 媒体载荷中的 URL 仅表示不可变资源标识。预览、播放时才解析到当前账号路径。
extension ChatMediaStorage {
    static let payloadType = "demo.attachment"

    static func encode(_ attachment: Attachment) throws -> IMBody {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return .custom(type: payloadType, version: 1, payload: try encoder.encode(attachment))
    }

    static func decode(_ body: IMBody) throws -> Attachment {
        guard case .custom(payloadType, 1, let data) = body else { throw IMFailure.unsupported }
        let value = try JSONDecoder().decode(Attachment.self, from: data)
        for token in value.localFileURLs { try validate(token) }
        switch value {
        case .mediaGroup(let group):
            guard (1...MediaGroupAttachment.selectionLimit).contains(group.items.count),
                  group.items.allSatisfy({ $0.pixelSize.width > 0 && $0.pixelSize.height > 0 && ($0.kind.duration ?? 1) > 0 })
            else { throw IMFailure.invalidContent }
        case .link(let link): guard LinkAttachment.accepts(link.url) else { throw IMFailure.invalidContent }
        case .file(let file): guard !file.displayName.isEmpty else { throw IMFailure.invalidContent }
        case .audio(let audio): guard audio.duration > 0 else { throw IMFailure.invalidContent }
        }
        return value
    }

    /// 仅用于读取已入库的附件。损坏或无法识别时交给读取方处理，收发与写入仍须严格校验。
    static func storedAttachment(_ json: String) -> Attachment? {
        try? decode(.custom(type: payloadType, version: 1, payload: Data(json.utf8)))
    }

    /// 文件与数据库没有共用的事务。仅回滚本次新建的文件，不能删除其他消息正在使用的副本。
    func prepare(_ contents: [MessageContent], send: @Sendable ([IMBody]) async throws -> Void) async throws {
        var batch = Batch(storage: self)
        do {
            let bodies = try contents.map { content -> IMBody in
                switch content {
                case .userText(let value): return .text(value)
                case .richText(let value): return .rich(value)
                case .localized(let key): return .localized(key)
                case .attachment(let attachment):
                    let stored = try attachment.mappingDraftFiles { try batch.stage($0) }
                    return try Self.encode(stored)
                }
            }
            try await send(bodies)
        } catch {
            batch.discard()
            throw error
        }
    }

    /// 清理只在账号启动、订阅和预览尚未创建时进行。运行期间保留共享文件以保护异步租约。
    func sweepBeforeOpening(_ database: ChatDatabase) async throws {
        guard FileManager.default.fileExists(atPath: root.path),
              try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { return }
        // 空目录无需扫描附件 JSON 和关联表。账号启动阶段还没有其他窗口写入新文件。
        let candidates = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        guard !candidates.isEmpty else { return }
        let live = try await database.pool.read { db -> Set<String>? in
            var keep = Set<String>()
            let payloads = try Row.fetchCursor(db, sql: """
                SELECT schema_version,payload_json FROM message_payload JOIN message USING(message_id)
                WHERE is_deleted=0
                """)
            while let row = try payloads.next() {
                // 其他版本也可能仅在载荷中引用封面。无法识别时推迟回收，避免把仍在使用的文件当成孤立副本。
                guard row["schema_version"] as Int == 2, let json: String = row["payload_json"],
                      let attachment = Self.storedAttachment(json) else { return nil }
                keep.formUnion(attachment.localFileURLs.map(\.lastPathComponent))
            }
            // 恢复草稿以快照为准。关联行缺失时仍须保留原件，无法核实引用时推迟本轮回收。
            let drafts = try Row.fetchCursor(db, sql: "SELECT conversation_id,content_json FROM draft")
            while let row = try drafts.next() {
                guard let json: String = row["content_json"],
                      let snapshot = try? ChatDraftRepository.decode(json, for: row["conversation_id"]) else { return nil }
                for token in snapshot.localFileURLs {
                    guard (try? Self.validate(token)) != nil else { return nil }
                    keep.insert(token.lastPathComponent)
                }
            }
            // 图片、语音、视频、文档可仅通过关联表引用资源。资源 ID 不一定是文件名，缩略图也可能共享。
            let resources = try Row.fetchCursor(db, sql: """
                WITH refs AS (
                    SELECT message_id,media_id FROM message_image
                    UNION ALL SELECT message_id,media_id FROM message_voice
                    UNION ALL SELECT message_id,media_id FROM message_video
                    UNION ALL SELECT message_id,media_id FROM message_file
                    UNION ALL SELECT message_id,media_id FROM message_media_item
                    UNION ALL SELECT message_id,paired_video_media_id FROM message_media_item
                ), live AS (
                    SELECT refs.media_id FROM refs JOIN message USING(message_id) WHERE message.is_deleted=0
                    UNION ALL SELECT media_id FROM draft_attachment
                )
                SELECT r.local_path,r.thumb_path FROM live JOIN media_resource r USING(media_id)
                """)
            while let row = try resources.next() {
                if let path: String = row["local_path"] { keep.insert(path) }
                if let thumb: String = row["thumb_path"] { keep.insert(thumb) }
            }
            return keep
        }
        guard let live else { return }
        for url in candidates {
            let token = url.pathExtension == "part" ? url.deletingPathExtension() : url
            // 只回收本模块生成的普通文件，不能递归删除恰好以 UUID 命名的旧资源子目录。
            guard UUID(uuidString: token.deletingPathExtension().lastPathComponent) != nil,
                  !live.contains(url.lastPathComponent),
                  try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            try FileManager.default.removeItem(at: url)
        }
    }

    static func register(_ value: Attachment, messageID: String, payload: Data, db: Database) throws {
        // 内容版本 2 保留当前 Demo 的可编码附件语义，结构化资源关系供文件回收和分类查询使用。
        try db.execute(sql: "INSERT INTO message_payload(message_id,schema_version,payload_json) VALUES(?,2,?)",
                       arguments: [messageID, String(decoding: payload, as: UTF8.self)])
        func resource(_ token: URL, kind: Int, thumbnail: URL? = nil) throws -> String {
            let name = token.lastPathComponent
            try db.execute(sql: """
                INSERT INTO media_resource(media_id,kind,local_path,thumb_path,format) VALUES(?,?,?,?,?)
                ON CONFLICT(media_id) DO NOTHING
                """, arguments: [name, kind, name, thumbnail?.lastPathComponent, token.pathExtension])
            return name
        }
        switch value {
        case .audio(let audio):
            let media = try resource(audio.fileURL, kind: 2)
            try db.execute(sql: "INSERT INTO message_voice(message_id,media_id,transcript,waveform) VALUES(?,?,?,?)",
                           arguments: [messageID, media, audio.transcript, try JSONEncoder().encode(audio.waveform)])
        case .file(let file):
            let media = try resource(file.fileURL, kind: 4, thumbnail: file.thumbnailURL)
            try db.execute(sql: "INSERT INTO message_file(message_id,media_id,file_name,file_ext) VALUES(?,?,?,?)",
                           arguments: [messageID, media, file.displayName, file.fileURL.pathExtension])
        case .link(let link):
            for url in [link.imageURL, link.iconURL].compactMap({ $0 }) { _ = try resource(url, kind: 1) }
        case .mediaGroup(let group):
            for (position, item) in group.items.enumerated() {
                let kind = item.kind.isVideo ? 3 : 1
                let main = try resource(item.originalFileURL, kind: kind, thumbnail: item.thumbnailFileURL)
                let paired = try item.livePhotoVideoURL.map { try resource($0, kind: 3) }
                try db.execute(sql: """
                    INSERT INTO message_media_item(message_id,item_id,media_id,position,media_type,
                        paired_video_media_id,is_animated,asset_identifier) VALUES(?,?,?,?,?,?,?,?)
                    """, arguments: [messageID, item.id.uuidString, main, position, kind, paired,
                                     item.isAnimatedImage, item.assetIdentifier])
            }
        }
    }
}

extension Attachment {
    var databaseType: Int {
        switch self {
        case .audio: 3
        case .file: 5
        case .link: 12
        case .mediaGroup: 14
        }
    }
}

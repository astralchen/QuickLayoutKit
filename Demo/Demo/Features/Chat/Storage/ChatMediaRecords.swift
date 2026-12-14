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
        let live = try await database.pool.read { db in
            var keep = Set<String>()
            let payloads = try String.fetchCursor(db, sql: """
                SELECT payload_json FROM message_payload JOIN message USING(message_id)
                WHERE is_deleted=0 AND schema_version=2
                """)
            while let json = try payloads.next() {
                let attachment = try Self.decode(.custom(type: Self.payloadType, version: 1, payload: Data(json.utf8)))
                keep.formUnion(attachment.localFileURLs.map(\.lastPathComponent))
            }
            keep.formUnion(try String.fetchAll(db, sql: "SELECT media_id FROM draft_attachment"))
            return keep
        }
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        for url in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            let token = url.pathExtension == "part" ? url.deletingPathExtension() : url
            guard UUID(uuidString: token.deletingPathExtension().lastPathComponent) != nil,
                  !live.contains(url.lastPathComponent) else { continue }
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

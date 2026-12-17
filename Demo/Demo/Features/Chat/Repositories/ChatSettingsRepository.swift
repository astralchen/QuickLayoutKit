import Foundation
import GRDB

extension ChatMessageRepository {
    /// 会话列保存置顶与静音，个人备注和背景各自只使用一份记录。
    static func writePreferences(_ preferences: ChatPreferences, conversation: String, account: String, db: Database) throws {
        try ensureConversation(db, account: account, id: conversation, time: now)
        try db.execute(sql: "UPDATE conversation SET is_pinned=?,is_muted=? WHERE conversation_id=?",
                       arguments: [preferences.pinned, preferences.muted, conversation])
        try db.execute(sql: """
            INSERT INTO conversation_setting(conversation_id,user_id,alias) VALUES(?,?,?)
            ON CONFLICT(conversation_id) DO UPDATE SET alias=excluded.alias
            """, arguments: [conversation, account, preferences.alias])
        let wallpaper = String(decoding: try JSONEncoder().encode(preferences.wallpaper), as: UTF8.self)
        var filename: String?
        if case .photo(let id) = preferences.wallpaper { filename = id.uuidString + ".jpg" }
        try db.execute(sql: """
            INSERT INTO chat_background(id,user_id,scope_type,conversation_id,background_type,local_path,color_value)
            VALUES(?,?,2,?,?,?,?) ON CONFLICT(id) DO UPDATE SET background_type=excluded.background_type,
            local_path=excluded.local_path,color_value=excluded.color_value
            """, arguments: ["chat." + conversation, account, conversation, filename == nil ? 1 : 2, filename, wallpaper])
        if preferences.historyCleared {
            try db.execute(sql: "UPDATE conversation_local_state SET cleared_at=coalesce(cleared_at,?) WHERE conversation_id=?",
                           arguments: [now, conversation])
        }
    }

    func update(_ id: String, preferences: ChatPreferences?, manualUnread: Bool?) async throws {
        try await writeReclaimingWallpaper(for: preferences == nil ? nil : id) { db in
            if let preferences {
                try Self.writePreferences(preferences, conversation: id, account: database.account, db: db)
            }
            if let manualUnread {
                try db.execute(sql: "UPDATE conversation_local_state SET manual_unread=? WHERE conversation_id=?",
                               arguments: [manualUnread, id])
                if !manualUnread {
                    try db.execute(sql: "UPDATE message SET read_status=1 WHERE conversation_id=? AND direction=2 AND read_status=0",
                                   arguments: [id])
                    try db.execute(sql: "UPDATE conversation SET unread_count=0 WHERE conversation_id=?", arguments: [id])
                }
            }
        }
    }

    /// 更换壁纸或移除会话时只检查原图。传入 nil 的操作不读写壁纸文件。
    func writeReclaimingWallpaper(for conversation: String?, _ changes: @Sendable (Database) throws -> Void) async throws {
        try await database.pool.write { db in
            let previous = try conversation.flatMap { id in
                try String.fetchOne(db, sql: "SELECT local_path FROM chat_background WHERE id=?", arguments: ["chat." + id])
            }
            try changes(db)
            guard let name = previous, let photo = UUID(uuidString: String(name.dropLast(4))),
                  name == photo.uuidString + ".jpg",
                  try Int.fetchOne(db, sql: "SELECT 1 FROM chat_background WHERE local_path=? LIMIT 1",
                                   arguments: [name]) == nil else { return }

            // 在写队列上等事务提交后再删，回滚时保留原图。只处理账号壁纸目录下的普通文件。
            let folder = database.directory.appendingPathComponent("Wallpapers")
            db.afterNextTransaction { _ in
                let files = FileManager.default
                let image = folder.appendingPathComponent(name)
                guard (try? files.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType) == .typeDirectory,
                      (try? files.attributesOfItem(atPath: image.path)[.type] as? FileAttributeType) == .typeRegular else { return }
                try? files.removeItem(at: image)
            }
        }
    }
}

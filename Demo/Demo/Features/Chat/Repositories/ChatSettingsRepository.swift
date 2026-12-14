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
        try await database.pool.write { db in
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
}

/// 旧存储没有登录账号信息，只允许指定的迁移来源导入一次。调试账号默认不读取正式数据。
struct ChatLegacyImport: Sendable {
    struct Entry: Sendable {
        let id: String
        let preferences: ChatPreferences
    }
    let drafts: URL
    let wallpapers: URL
    let entries: [Entry]

    func migrate(into db: ChatDatabase) async throws {
        let media = ChatMediaStorage(database: db)
        for entry in entries {
            let key = "legacy.v1." + entry.id
            let done = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT 1 FROM migration_meta WHERE key=?", arguments: [key]) }
            if done != nil { continue }
            let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: scratch) }
            let worker = ChatDraftFiles(root: drafts, conversationID: entry.id)
            let result = try worker.load(into: scratch)
            guard !result.hasMissingAttachments else { throw IMFailure.invalidContent }
            var batch = ChatMediaStorage.Batch(storage: media)
            do {
                let snapshot = try result.snapshot?.mappingFiles { try batch.stage($0) }
                if case .photo(let id) = entry.preferences.wallpaper {
                    let directory = db.directory.appendingPathComponent("Wallpapers")
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let name = id.uuidString + ".jpg"
                    try Data(contentsOf: wallpapers.appendingPathComponent(name)).write(to: directory.appendingPathComponent(name), options: .atomic)
                }
                try await db.pool.write { connection in
                    if snapshot != nil || entry.preferences != ChatPreferences() {
                        try ChatMessageRepository.writePreferences(entry.preferences, conversation: entry.id, account: db.account, db: connection)
                    }
                    if let snapshot {
                        try connection.execute(sql: """
                            UPDATE conversation_local_state SET draft_revision=1 WHERE conversation_id=? AND draft_revision=0
                            """, arguments: [entry.id])
                        guard connection.changesCount == 1 else { throw IMFailure.identityConflict }
                        try ChatDraftRepository.insert(snapshot, revision: 1, db: connection)
                    }
                    try connection.execute(sql: "INSERT INTO migration_meta(key,value) VALUES(?, '1')", arguments: [key])
                }
            } catch {
                batch.discard()
                throw error
            }
        }
    }
}

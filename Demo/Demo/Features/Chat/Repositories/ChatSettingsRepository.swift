import Foundation
import GRDB
import ImageIO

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
        private let read: @Sendable () throws -> ChatPreferences

        init(id: String, preferences: ChatPreferences) {
            self.id = id
            read = { preferences }
        }

        init(id: String, encoded: Data?) {
            self.id = id
            // 只有尚未迁移且数据库中没有新偏好时才解析旧记录。
            read = {
                guard let encoded else { return .init() }
                return try JSONDecoder().decode(ChatPreferences.self, from: encoded)
            }
        }

        func preferences() throws -> ChatPreferences { try read() }
    }

    /// 使用旧版正式键和文件目录，绝不拼接 UI 测试命名空间。
    @available(iOS 16, *)
    @MainActor static func localDemo(support: URL, defaults: UserDefaults) -> Self {
        let entries = ChatContact.allCases.map { contact in
            let key = ChatPreferencesStore.key(for: contact.rawValue)
            let data = defaults.object(forKey: key).map { $0 as? Data ?? Data() }
            return Entry(id: contact.rawValue, encoded: data)
        }
        return Self(drafts: support.appendingPathComponent("ChatDrafts"),
                    wallpapers: support.appendingPathComponent("ChatWallpapers"), entries: entries)
    }

    let drafts: URL
    let wallpapers: URL
    let entries: [Entry]

    func migrate(into db: ChatDatabase) async throws {
        let media = ChatMediaStorage(database: db)
        for entry in entries {
            let key = "legacy.v1." + entry.id
            // 服务尚未对外发布。已有的会话设置、更新过的草稿和手动删除边界分别优先。
            let pending = try await db.pool.read { connection -> (preferences: Bool, draft: Bool)? in
                if try Int.fetchOne(connection, sql: "SELECT 1 FROM migration_meta WHERE key=?", arguments: [key]) != nil {
                    return nil
                }
                let row = try Row.fetchOne(connection, sql: """
                    SELECT EXISTS(SELECT 1 FROM conversation_setting WHERE conversation_id=:id)
                        OR EXISTS(SELECT 1 FROM chat_background WHERE conversation_id=:id)
                        OR EXISTS(SELECT 1 FROM conversation WHERE conversation_id=:id AND (is_pinned=1 OR is_muted=1)) AS configured,
                        EXISTS(SELECT 1 FROM draft WHERE conversation_id=:id) AS drafted,
                        coalesce((SELECT draft_revision FROM conversation_local_state WHERE conversation_id=:id),0) AS revision,
                        coalesce((SELECT generation FROM conversation_local_state WHERE conversation_id=:id),0) AS generation
                    """, arguments: ["id": entry.id])
                guard let row else { throw IMFailure.invalidContent }
                let fresh = row["generation"] as Int64 == 0
                return (fresh && !(row["configured"] as Bool), fresh && !(row["drafted"] as Bool) && row["revision"] as Int64 == 0)
            }
            guard let pending else { continue }
            let preferences = try pending.preferences ? entry.preferences() : ChatPreferences()
            let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: scratch) }
            let worker = ChatDraftFiles(root: drafts, conversationID: entry.id)
            let result = try pending.draft ? worker.load(into: scratch) : ChatDraftLoadResult()
            guard !result.hasMissingAttachments else { throw IMFailure.invalidContent }
            var batch = ChatMediaStorage.Batch(storage: media)
            var copiedPhoto: URL?
            do {
                let snapshot = try result.snapshot?.mappingFiles { try batch.stage($0) }
                if case .photo(let id) = preferences.wallpaper {
                    let directory = db.directory.appendingPathComponent("Wallpapers")
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let name = id.uuidString + ".jpg"
                    let destination = directory.appendingPathComponent(name)
                    let data = try Data(contentsOf: wallpapers.appendingPathComponent(name))
                    // 旧文件存在也可能已经截断。验证解码成功后再替换成库内相对路径。
                    guard let image = CGImageSourceCreateWithData(data as CFData, nil),
                          CGImageSourceCreateImageAtIndex(image, 0, nil) != nil,
                          CGImageSourceGetStatus(image) == .statusComplete else { throw IMFailure.invalidContent }
                    if FileManager.default.fileExists(atPath: destination.path) {
                        guard try Data(contentsOf: destination) == data else { throw IMFailure.identityConflict }
                    } else {
                        try data.write(to: destination, options: .atomic)
                        copiedPhoto = destination
                    }
                }
                try await db.pool.write { connection in
                    if preferences != ChatPreferences() {
                        try ChatMessageRepository.writePreferences(preferences, conversation: entry.id, account: db.account, db: connection)
                    }
                    if let snapshot {
                        try ChatMessageRepository.ensureConversation(connection, account: db.account, id: entry.id,
                                                                     time: ChatMessageRepository.now)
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
                if let copiedPhoto { try? FileManager.default.removeItem(at: copiedPhoto) }
                throw error
            }
        }
    }
}

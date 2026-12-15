import CryptoKit
import Foundation
import GRDB

/// 每个登录账号独享连接池，在后台完成开库和迁移后才交给业务层。
struct ChatDatabase: Sendable {
    enum Failure: Error { case wrongAccount, unsupportedSchema, invalidDatabase }
    let account: String
    let directory: URL
    let pool: DatabasePool

    static func directory(for account: String, root: URL) -> URL {
        let key = SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(key, isDirectory: true)
    }

    init(account: String, root: URL, configure: @Sendable (inout Configuration) throws -> Void = { _ in }) throws {
        guard !account.isEmpty else { throw Failure.wrongAccount }
        self.account = account
        directory = Self.directory(for: account, root: root)
        let databases = directory.appendingPathComponent("Database")
        try FileManager.default.createDirectory(at: databases, withIntermediateDirectories: true)
        var config = Configuration()
        try configure(&config)
        config.foreignKeysEnabled = true
        let pool = try DatabasePool(path: databases.appendingPathComponent("main.db").path, configuration: config)
        try Self.migrate(pool, account: account)
        try Self.installTimelineOrder(pool)
        self.pool = pool
    }

    /// v4 的 sort_seq 约束要求无序号时写零。额外的虚拟列只用于查询，不改变原有写入协议或行号。
    /// 有序号时沿用序号，其他消息优先按服务端时间排列，未确认时使用本地时间。
    static func installTimelineOrder(_ writer: any DatabaseWriter) throws {
        try writer.write { db in
            guard try Int.fetchOne(db, sql: """
                SELECT 1 FROM pragma_table_xinfo('message') WHERE name='timeline_order'
                """) == nil else { return }
            try db.execute(sql: """
                ALTER TABLE message ADD COLUMN timeline_order INTEGER
                    GENERATED ALWAYS AS (coalesce(seq,server_time,local_time)) VIRTUAL;
                DROP INDEX IF EXISTS idx_message_visible_page;
                CREATE INDEX idx_message_visible_page ON message(
                    conversation_id,sort_bucket DESC,timeline_order DESC,local_id DESC
                ) WHERE is_deleted=0;
                """)
            // 旧无序号会话的末条摘要也要和升级后的时间线一致。
            let affected = try String.fetchAll(db, sql: """
                SELECT DISTINCT conversation_id FROM message
                WHERE is_deleted=0 AND seq IS NULL AND server_time IS NOT NULL
                """)
            for id in affected { try ChatMessageRepository.refresh(db, conversation: id) }
        }
    }

    static func migrate(_ writer: any DatabaseWriter, account: String) throws {
        // 独立验证工程生成的 v3 库没有 grdb_migrations 表，先按文件版本和所属账号识别。
        let version = try writer.read { db in
            let version = try Int.fetchOne(db, sql: "PRAGMA user_version")
            switch version {
            case 0:
                guard try Int.fetchOne(db, sql: "SELECT count(*) FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'") == 0
                else { throw Failure.invalidDatabase }
            case 3, 4:
                guard try String.fetchOne(db, sql: "SELECT user_id FROM user") == account else { throw Failure.wrongAccount }
            default: throw Failure.unsupportedSchema
            }
            return version
        }
        if version == 4 {
            try writer.read { db in
                guard try db.tableExists("conversation_local_state"), try db.tableExists("message_media_item") else {
                    throw Failure.invalidDatabase
                }
            }
            return
        }
        var migrator = DatabaseMigrator()
        migrator.registerMigration("chat.v3") { db in
            if version == 0 {
                try db.execute(sql: ChatSchema.mainV3)
                try db.execute(sql: "INSERT INTO user(user_id) VALUES (?)", arguments: [account])
                try db.execute(sql: "PRAGMA user_version = 3")
            }
        }
        // 重建消息表时暂缓外键检查，避免级联删除内容表。提交前由 GRDB 统一校验关联。
        migrator.registerMigration("chat.v4", foreignKeyChecks: .deferred) { db in
            let watermark = try Int64.fetchOne(db, sql: "SELECT seq FROM sqlite_sequence WHERE name = 'message'") ?? 0
            try db.execute(sql: ChatSchema.messageV4)
            try db.execute(sql: """
                INSERT INTO message_new SELECT * FROM message;
                DROP TABLE message;
                ALTER TABLE message_new RENAME TO message;
                """)
            try db.execute(sql: ChatSchema.messageIndexes)
            try db.execute(sql: "UPDATE sqlite_sequence SET seq = max(seq, ?) WHERE name = 'message'", arguments: [watermark])
            try db.execute(sql: ChatSchema.extensionsV4)
            guard try String.fetchOne(db, sql: "PRAGMA quick_check") == "ok" else { throw Failure.invalidDatabase }
            try db.execute(sql: "PRAGMA user_version = 4")
        }
        try migrator.migrate(writer)
    }
}

extension ChatSchema {
    static let extensionsV4 = """
    ALTER TABLE message_text ADD COLUMN localization_key TEXT;
    ALTER TABLE message_voice ADD COLUMN waveform BLOB;
    ALTER TABLE message_voice ADD COLUMN transcript_status INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE conversation_setting ADD COLUMN alias TEXT NOT NULL DEFAULT '';
    ALTER TABLE draft ADD COLUMN content_json TEXT;
    ALTER TABLE draft ADD COLUMN schema_version INTEGER NOT NULL DEFAULT 1;
    ALTER TABLE draft ADD COLUMN revision INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE pending_job ADD COLUMN attempt_id TEXT;
    CREATE UNIQUE INDEX idx_job_active_send ON pending_job(ref_id) WHERE job_type = 1 AND status IN (0,1);
    CREATE TABLE conversation_local_state (
        conversation_id TEXT PRIMARY KEY NOT NULL REFERENCES conversation ON DELETE CASCADE,
        manual_unread INTEGER NOT NULL DEFAULT 0 CHECK (manual_unread IN (0,1)),
        cleared_through_seq INTEGER,
        cleared_at INTEGER,
        generation INTEGER NOT NULL DEFAULT 0,
        draft_revision INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE message_media_item (
        message_id TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE,
        item_id TEXT NOT NULL,
        media_id TEXT NOT NULL REFERENCES media_resource,
        position INTEGER NOT NULL CHECK(position >= 0),
        media_type INTEGER NOT NULL,
        paired_video_media_id TEXT REFERENCES media_resource,
        is_animated INTEGER NOT NULL DEFAULT 0,
        asset_identifier TEXT,
        PRIMARY KEY(message_id, item_id),
        UNIQUE(message_id, position)
    );
    CREATE INDEX idx_item_resource ON message_media_item(media_id);
    CREATE TABLE draft_attachment (
        conversation_id TEXT NOT NULL REFERENCES draft ON DELETE CASCADE,
        attachment_id TEXT NOT NULL,
        media_id TEXT NOT NULL REFERENCES media_resource,
        role TEXT NOT NULL,
        position INTEGER NOT NULL,
        PRIMARY KEY(conversation_id, attachment_id, position, role)
    );
    CREATE INDEX idx_draft_resource ON draft_attachment(media_id);
    """
}

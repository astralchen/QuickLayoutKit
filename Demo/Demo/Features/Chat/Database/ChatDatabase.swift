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
        self.pool = pool
    }

    /// 新目录从完整的 v5 结构起步。建表、账号和版本号同事务提交，失败时不删除或重建已有文件。
    static func migrate(_ writer: any DatabaseWriter, account: String) throws {
        try writer.write { db in
            switch try Int.fetchOne(db, sql: "PRAGMA user_version") {
            case 0:
                guard try Int.fetchOne(db, sql: "SELECT 1 FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' LIMIT 1") == nil
                else { throw Failure.invalidDatabase }
                try db.execute(sql: ChatSchema.main)
                try db.execute(sql: "INSERT INTO user(user_id) VALUES (?)", arguments: [account])
                try db.checkForeignKeys()
                try db.execute(sql: "PRAGMA user_version = 5")
            case 5:
                guard try db.tableExists("user"), try db.tableExists("conversation_local_state"),
                      try db.tableExists("message_media_item"), try db.tableExists("draft_attachment"),
                      try Int.fetchOne(db, sql: "SELECT 1 FROM pragma_table_xinfo('message') WHERE name='timeline_order'") == 1
                else { throw Failure.invalidDatabase }
                guard try String.fetchOne(db, sql: "SELECT user_id FROM user") == account else { throw Failure.wrongAccount }
            default:
                throw Failure.unsupportedSchema
            }
        }
    }
}

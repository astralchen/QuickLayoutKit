import ChatCore
import Foundation
import GRDB

/// 每个登录账号独享连接池，在后台完成开库和迁移后才交给业务层。
package struct ChatDatabase: Sendable {
    package enum Failure: Error { case wrongAccount, unsupportedSchema, invalidDatabase }
    package let account: String
    package let directory: URL
    package let pool: DatabasePool

    package static func directory(for account: String, root: URL) -> URL {
        ChatAccountDirectory.url(for: account, root: root)
    }

    /// 新账号只接受 NFC。已有非规范键必须由宿主按原字节明确指定，禁止悄悄改绑到另一个目录。
    /// 返回 nil 表示输入不合规。无法辨别旧库归属或发现多个等价绑定时，按存储冲突停止。
    package static func checkedDirectory(for account: String, root: URL) throws -> URL? {
        let fm = FileManager.default
        let target = directory(for: account, root: root)
        let canonical = account.precomposedStringWithCanonicalMapping
        let isCanonical = account.utf8.elementsEqual(canonical.utf8)
        guard fm.fileExists(atPath: root.path) else { return isCanonical ? target : nil }

        let entries = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        let name = target.lastPathComponent
        guard isCanonical || entries.contains(where: { $0.lastPathComponent == name }) else { return nil }

        // 旧目录名只保留摘要。仅比对 NFC 和 NFD 路径会漏掉混合拼写，故只读检查账号表。
        // 不创建其他库，不运行迁移，也不读取历史消息、媒体或模拟日志。
        let aliases = [canonical, account.decomposedStringWithCanonicalMapping].map {
            directory(for: $0, root: root).lastPathComponent
        }
        for entry in entries {
            let key = entry.lastPathComponent
            guard key.utf8.count == 64, key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                continue
            }
            try Task.checkCancellation()
            let info = try entry.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else { throw Failure.invalidDatabase }
            if key != name && aliases.contains(key) { throw Failure.wrongAccount }
            // 已核实的 NFC 目录名就是其唯一键的摘要。打开其他账号时无需反复访问这个库。
            let verified = fm.fileExists(atPath: canonicalMarker(in: entry).path)
            if key != name && verified { continue }
            let folder = entry.appendingPathComponent("Database")
            let file = folder.appendingPathComponent("main.db")
            if fm.fileExists(atPath: folder.path) {
                guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                    throw Failure.invalidDatabase
                }
            }
            guard fm.fileExists(atPath: file.path) else {
                if key == name && (!isCanonical || verified) { throw Failure.wrongAccount }
                continue
            }
            let metadata = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            // 原目录可能早于规范标记。已有主库至少要有完整的 SQLite 文件头，禁止按新空库重新引导。
            guard metadata.isRegularFile == true, metadata.isSymbolicLink != true,
                  (metadata.fileSize ?? 0) >= 100 else {
                throw Failure.invalidDatabase
            }
            if key == name && isCanonical { continue } // 持锁后由主库事务核实原始字节。
            let owner = try legacyOwner(in: file)
            guard directory(for: owner, root: root).lastPathComponent == key else { throw Failure.wrongAccount }
            if key != name && owner == account { throw Failure.wrongAccount }
        }
        return target
    }

    private static func legacyOwner(in file: URL) throws -> String {
        var config = Configuration()
        config.readonly = true
        let queue = try DatabaseQueue(path: file.path, configuration: config)
        defer { try? queue.close() }
        return try queue.read { db in
            guard let owner = try String.fetchOne(db, sql: "SELECT user_id FROM user") else {
                throw Failure.wrongAccount
            }
            return owner
        }
    }

    /// 标记说明该规范目录已成功建库，缺失时回到旧库校验。打开自身时仍须验证库内身份。
    private static func canonicalMarker(in folder: URL) -> URL {
        folder.appendingPathComponent(".nfc-" + folder.lastPathComponent)
    }

    package init(account: String, root: URL, configure: @Sendable (inout Configuration) throws -> Void = { _ in }) throws {
        guard !account.isEmpty else { throw Failure.wrongAccount }
        self.account = account
        directory = Self.directory(for: account, root: root)
        let databases = directory.appendingPathComponent("Database")
        let file = databases.appendingPathComponent("main.db")
        let files = FileManager.default
        // 正式会话此时已持锁。旧版可能没有规范标记，已有媒体也不能随空库引导被清理。
        let established = files.fileExists(atPath: Self.canonicalMarker(in: directory).path)
            || files.fileExists(atPath: directory.appendingPathComponent("Media").path)
        if established {
            guard files.fileExists(atPath: file.path) else { throw Failure.invalidDatabase }
        } else {
            try files.createDirectory(at: databases, withIntermediateDirectories: true)
        }
        var config = Configuration()
        try configure(&config)
        config.foreignKeysEnabled = true
        if established {
            // 在 GRDB 启用 WAL 前检查写连接，保留异常空库的原始字节。其他版本仍由迁移事务判断。
            config.prepareDatabase { db in
                if !db.configuration.readonly, try Int.fetchOne(db, sql: "PRAGMA user_version") == 0 {
                    throw Failure.invalidDatabase
                }
            }
        }
        let pool = try DatabasePool(path: file.path, configuration: config)
        try Self.migrate(pool, account: account)
        if account.utf8.elementsEqual(account.precomposedStringWithCanonicalMapping.utf8) {
            try? Data().write(to: Self.canonicalMarker(in: directory), options: .withoutOverwriting)
        }
        self.pool = pool
    }

    /// 新目录从完整的 v5 结构起步。建表、账号和版本号同事务提交，失败时不删除或重建已有文件。
    package static func migrate(_ writer: any DatabaseWriter, account: String) throws {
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
                // Swift 字符串等价不代表目录键相同，库内绑定必须与宿主原字节完全一致。
                guard try Data.fetchOne(db, sql: "SELECT CAST(user_id AS BLOB) FROM user") == Data(account.utf8)
                else { throw Failure.wrongAccount }
            default:
                throw Failure.unsupportedSchema
            }
        }
    }
}

import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatDatabaseTests {
    /// 在已有 v4 数据上补齐排序索引。旧消息行号、未读和 v4 写入约束必须保留。
    @Test func installOrderOnExistingDatabase() throws {
        let queue = try legacy()
        try ChatDatabase.migrate(queue, account: "me")
        try queue.write { db in
            try db.execute(sql: """
                UPDATE message SET server_time=20 WHERE message_id='one';
                INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,local_time,server_time)
                VALUES ('late','c','c',1,2,2,30,10);
                INSERT INTO message_text(message_id,text) VALUES ('late','迟到');
                UPDATE conversation SET last_message_id='late',unread_count=1;
                """)
        }
        try ChatDatabase.installTimelineOrder(queue)
        try ChatDatabase.installTimelineOrder(queue)
        try queue.read { db throws in
            #expect(try Int.fetchAll(db, sql: "SELECT local_id FROM message ORDER BY timeline_order") == [3, 1])
            #expect(try String.fetchOne(db, sql: "SELECT last_message_id FROM conversation") == "one")
            #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation") == 1)
            #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
            try db.checkForeignKeys()
        }
    }

    /// 路径特殊字符也必须归入自己的账号目录，不得读取其他账号的数据。
    @Test func opensReopensAndIsolatesAccounts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try ChatDatabase(account: "../a", root: root)
        try first.pool.write { try $0.execute(sql: "UPDATE user SET nickname='one'") }
        let second = try ChatDatabase(account: "a", root: root)
        let reopened = try ChatDatabase(account: "../a", root: root)
        #expect(first.directory != second.directory)
        #expect(first.directory.deletingLastPathComponent().path == root.path)
        try reopened.pool.read { db throws in
            #expect(try String.fetchOne(db, sql: "SELECT nickname FROM user") == "one")
            #expect(try String.fetchOne(db, sql: "PRAGMA journal_mode") == "wal")
            #expect(try Int.fetchOne(db, sql: "PRAGMA foreign_keys") == 1)
            #expect(try Int.fetchOne(db, sql: "PRAGMA user_version") == 4)
            #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
            try db.checkForeignKeys()
        }
        try second.pool.read { db throws in
            #expect(try String.fetchOne(db, sql: "SELECT nickname FROM user") == nil)
        }
        #expect(throws: ChatDatabase.Failure.wrongAccount) {
            try ChatDatabase.migrate(first.pool, account: "a")
        }
    }

    private func legacy() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try queue.write { db in
            try db.execute(sql: ChatSchema.mainV3)
            try db.execute(sql: """
                PRAGMA user_version=3;
                INSERT INTO user(user_id) VALUES ('me');
                INSERT INTO conversation(conversation_id,user_id,biz_type,target_id,sort_ts,last_message_id)
                VALUES ('c','me',1,'c',0,'one');
                INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,local_time)
                VALUES ('one','c','me',1,1,2,1), ('two','c','me',1,1,2,2);
                INSERT INTO message_text(message_id,text) VALUES ('one','原文');
                DELETE FROM message WHERE message_id='two';
                """)
        }
        return queue
    }

    /// 已删除最大行号的旧库升级后，下一条消息不能复用旧搜索索引的行号。
    @Test func upgradesOldFileKeepingReferencesAndWatermark() throws {
        let queue = try legacy()
        try ChatDatabase.migrate(queue, account: "me")
        try queue.write { db in
            try db.checkForeignKeys()
            #expect(try String.fetchOne(db, sql: "SELECT text FROM message_text") == "原文")
            try db.execute(sql: """
                INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,local_time)
                VALUES ('three','c','me',14,1,2,3)
                """)
            #expect(db.lastInsertedRowID == 3)
        }
    }

    /// 人为制造最后一步的建表冲突，确认整个 v4 迁移回滚。
    @Test func invalidMigrationRollsBackAndUnknownVersionIsRejected() throws {
        let queue = try legacy()
        try queue.write { try $0.execute(sql: "CREATE TABLE draft_attachment(x)") }
        #expect(throws: DatabaseError.self) { try ChatDatabase.migrate(queue, account: "me") }
        try queue.write { db in
            #expect(try Int.fetchOne(db, sql: "PRAGMA user_version") == 3)
            #expect(try !db.tableExists("message_media_item"))
            #expect(try String.fetchOne(db, sql: "SELECT text FROM message_text") == "原文")
            try db.execute(sql: "PRAGMA user_version=99")
        }
        #expect(throws: ChatDatabase.Failure.unsupportedSchema) {
            try ChatDatabase.migrate(queue, account: "me")
        }
    }
}

@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


struct ChatDatabaseTests {
    /// 时间线索引建库时就应就绪。无序号消息按服务端时间排列，重开不改变行号或未读。
    @Test func timelineOrderOnFirstOpen() throws {
        let queue = try fixture()
        try queue.write { db in
            try db.execute(sql: """
                UPDATE message SET server_time=20 WHERE message_id='one';
                INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,local_time,server_time)
                VALUES ('late','c','c',1,2,2,30,10);
                INSERT INTO message_text(message_id,text) VALUES ('late','迟到');
                UPDATE conversation SET unread_count=1;
                """)
            try ChatMessageRepository.refresh(db, conversation: "c")
        }
        try ChatDatabase.migrate(queue, account: "me")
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
            #expect(try Int.fetchOne(db, sql: "PRAGMA user_version") == 5)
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

    private func fixture() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try ChatDatabase.migrate(queue, account: "me")
        try queue.write { db in
            try db.execute(sql: """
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

    /// 已删除最大行号的数据库重新打开后，下一条消息不能复用旧搜索索引的行号。
    @Test func reopenKeepsReferencesAndWatermark() throws {
        let queue = try fixture()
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

    /// 拒绝意外放进新目录的旧库、未知版本和未标版本的非空库，保留原数据。
    @Test(arguments: [0, 3, 4, 5, 99])
    func rejectsUnexpectedFiles(version: Int) throws {
        let queue = try DatabaseQueue()
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE sentinel(id INTEGER); INSERT INTO sentinel VALUES(7); PRAGMA user_version=\(version)")
        }
        let error: ChatDatabase.Failure = [0, 5].contains(version) ? .invalidDatabase : .unsupportedSchema
        #expect(throws: error) { try ChatDatabase.migrate(queue, account: "me") }
        try queue.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT id FROM sentinel") == 7)
            #expect(try Int.fetchOne(db, sql: "PRAGMA user_version") == version)
            #expect(try !db.tableExists("message"))
        }
    }
}

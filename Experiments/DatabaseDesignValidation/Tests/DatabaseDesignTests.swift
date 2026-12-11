import Foundation
import GRDB
import XCTest

final class DatabaseDesignTests: XCTestCase {
    private var store: FixtureStore!

    override func setUpWithError() throws {
        store = try FixtureStore(bundle: Bundle(for: DatabaseDesignTests.self))
    }

    override func tearDownWithError() throws {
        try store?.cleanUp()
        store = nil
    }

    func testInitializesAndReopensMainSearchAndFiles() throws {
        try createAndCloseStores(prefix: "fresh")

        let main = try store.open("fresh-main")
        try main.read { db in
            try store.assertIntegrity(db, version: 3)
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA foreign_keys"), 1)
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT user_id FROM user"), "u")
            XCTAssertEqual(try Int.fetchOne(db, sql: """
                SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
                """), 39)
            let sqlite = try XCTUnwrap(String.fetchOne(db, sql: "SELECT sqlite_version()"))
            #if SQLITE_HAS_CODEC
            let cipher = try db.cipherVersion
            XCTAssertTrue(cipher.hasPrefix("4.11.0"))
            print("Database validation: SQLite \(sqlite), SQLCipher \(cipher)")
            #else
            XCTAssertNil(try String.fetchOne(db, sql: "PRAGMA cipher_version"))
            print("Database validation: SQLite \(sqlite), system build")
            #endif
        }

        for name in ["fresh-search", "fresh-files"] {
            let queue = try store.open(name)
            try queue.read { try store.assertIntegrity($0) }
        }
        #if SQLITE_HAS_CODEC
        for name in ["fresh-main", "fresh-search", "fresh-files"] {
            try store.assertEncrypted(store.url(name))
        }
        #endif
    }

    func testJSONValidationPreservesOriginalTextAndUnknownFields() throws {
        let valid = #"{"latitude":23.2,"longitude":113.4,"unknown":{"v":1}}"#
        XCTAssertThrowsError(try IMPayloadJSON.validatedV1(#"{"latitude":true,"longitude":113.4}"#, messageType: 7))
        XCTAssertThrowsError(try IMPayloadJSON.validatedV1("[]", messageType: 7))
        XCTAssertThrowsError(try IMPayloadJSON.parse("{"))

        let main = try store.createMain("json")
        try main.write { db in
            try store.addConversation("c", in: db)
            let validated = try IMPayloadJSON.validatedV1(valid, messageType: 7)
            try db.execute(sql: store.sql.insert, arguments: store.messageArguments("json", conversation: "c", kind: 7))
            try db.execute(sql: """
                INSERT INTO message_payload(message_id,schema_version,payload_json) VALUES ('json',1,?)
                """, arguments: [validated])
            let saved = try XCTUnwrap(String.fetchOne(db, sql: "SELECT payload_json FROM message_payload"))
            XCTAssertEqual(saved, valid)
            let content = try XCTUnwrap(IMPayloadJSON.parse(saved) as? [String: Any])
            XCTAssertNotNil(content["unknown"])
        }
    }

    #if SQLITE_HAS_CODEC
    func testKeychainKeysRejectMissingWrongAndOtherDatabaseKeys() throws {
        try createAndCloseStores(prefix: "keys")

        for (name, otherRole) in [("keys-main", CipherKeyRole.search), ("keys-search", .files), ("keys-files", .main)] {
            let file = store.url(name)
            let original = try Data(contentsOf: file)
            try store.assertEncrypted(file)
            try store.assertRejected(file, key: nil)
            try store.assertRejected(file, key: store.keys.read(.wrong))
            try store.assertRejected(file, key: store.keys.read(otherRole))
            try store.open(name, readonly: true).read { db in
                XCTAssertGreaterThan(try XCTUnwrap(Int.fetchOne(db, sql: "SELECT count(*) FROM sqlite_master")), 0)
            }
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }

    func testMigratesSQLCipher3LegacyWithOriginalProfile() throws {
        let source = try store.legacyV1("cipher3", extensions: true, editedAt: true, sqlcipher3: true)
        try store.assertEncrypted(store.url("cipher3"))
        try store.assertRejected(store.url("cipher3"), key: store.keys.read(.source))
        try store.openSource("cipher3", sqlcipher3: true, readonly: true).read { db in
            try store.assertIntegrity(db, version: 1)
        }
        let target = try store.migrate("cipher3", from: source)
        try assertV1(target, marker: "今天下雨了", extensions: true)
    }

    func testWrongSnapshotKeyRollsBackAndPreservesSnapshot() throws {
        let source = try store.legacyV1("wrong-key", extensions: true, editedAt: true)
        let snapshot = try store.snapshot("wrong-key-snapshot", from: source)
        let original = try Data(contentsOf: snapshot)
        let target = try store.open("wrong-key-target")
        XCTAssertThrowsError(try store.migrate(snapshot: snapshot, to: target, wrongKey: true)) { error in
            XCTAssertEqual((error as? DatabaseError)?.resultCode, .SQLITE_NOTADB)
        }
        try assertEmptyTarget(target)
        XCTAssertEqual(try Data(contentsOf: snapshot), original)
    }
    #endif

    func testMigratesVersion1IncludingCommittedWAL() throws {
        let source = try store.legacyV1("wal", extensions: false, editedAt: false)
        try source.write { db in
            try db.execute(sql: "UPDATE message_text SET text = 'WAL 已提交' WHERE content_id = 'txt'")
        }
        let wal = store.url("wal").path + "-wal"
        let size = try FileManager.default.attributesOfItem(atPath: wal)[.size] as? NSNumber
        XCTAssertGreaterThan(try XCTUnwrap(size).intValue, 0, "The committed write must still be in WAL")

        let target = try store.migrate("wal", from: source)
        try assertV1(target, marker: "WAL 已提交", extensions: false)
    }

    func testMigratesVersion1WithOptionalTablesAndEditedAt() throws {
        let source = try store.legacyV1("optional", extensions: true, editedAt: true)
        let target = try store.migrate("optional", from: source)
        try assertV1(target, marker: "今天下雨了", extensions: true)

        try target.read { db in
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT recipient_id FROM message_receipt"), "peer")
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT actor_id FROM message_reaction"), "peer")
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT count(*) FROM favorite_tag_relation"), 1)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT scope_type FROM chat_background"), 2)
        }
    }

    func testMigratesVersion1EditHistoryWhenEditedAtIsMissing() throws {
        let source = try store.legacyV1("history", extensions: true, editedAt: false)
        let target = try store.migrate("history", from: source)
        try assertV1(target, marker: "今天下雨了", extensions: true)
    }

    func testMigratesVersion2AndPreservesAutoincrementWatermark() throws {
        let source = try store.openSource("legacy-v2")
        let raw = #"{ "code": "hello", "unknown": [1,2] }"#
        try source.write { db in
            try db.execute(sql: store.fixture("v2"))
            try db.execute(sql: "INSERT INTO user(user_id) VALUES ('u')")
            try store.addConversation("c", in: db)
            try db.execute(sql: """
                INSERT INTO message(local_id,message_id,conversation_id,sender_id,seq,msg_type,direction,send_status,local_time)
                VALUES (101,'known','c','peer',20,8,2,2,900),(102,'pending','c','u',NULL,8,1,0,901);
                INSERT INTO conversation_sync_state(conversation_id,last_contiguous_seq) VALUES ('c',12);
                INSERT INTO pending_job(job_id,job_type,ref_id,status)
                VALUES ('resend',1,'pending',1),('derived',6,'known',0);
                INSERT INTO message(local_id,message_id,conversation_id,sender_id,msg_type,direction,send_status,local_time)
                VALUES (400,'already-deleted','c','u',8,1,0,902);
                DELETE FROM message WHERE local_id = 400;
                PRAGMA user_version = 2;
                """)
            try db.execute(sql: """
                INSERT INTO message_payload(message_id,schema_version,payload_json)
                VALUES ('known',1,?),('pending',1,?)
                """, arguments: [raw, raw])
        }

        let target = try store.migrate("v2", from: source)
        try target.read { db in
            try store.assertIntegrity(db, version: 3)
            let rows = try Row.fetchAll(db, sql: "SELECT local_id,sort_bucket,sort_seq FROM message ORDER BY local_id")
            XCTAssertEqual(rows.map { [$0["local_id"] as Int, $0["sort_bucket"] as Int, $0["sort_seq"] as Int] },
                           [[101, 0, 20], [102, 1, 0]])
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT payload_json FROM message_payload"), [raw, raw])
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT last_contiguous_seq FROM conversation_sync_state"), 12)
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT job_id FROM pending_job WHERE status = 0"), ["resend"])
        }
        try target.write { db in
            try db.execute(sql: store.sql.insert, arguments: store.messageArguments("new", conversation: "c", kind: 8))
            let row = try XCTUnwrap(IMMessageSQL.find("new", in: db))
            XCTAssertEqual(row["local_id"] as Int, 401, "Migration must preserve the deleted row's high-water mark")
        }
    }

    func testInvalidV1RowsRollBackMigrationWithoutChangingSnapshot() throws {
        for (name, mutation, expected) in [
            ("duplicate-message", "UPDATE message SET server_msg_id='srv1' WHERE message_id='old-image'", "UNIQUE"),
            ("missing-payload", "UPDATE message SET content_id='missing' WHERE message_id='old-text'", "可见消息缺少"),
            ("duplicate-settings", "INSERT INTO notification_setting(user_id,scope_type,mute_enabled) VALUES ('u',1,1)", "UNIQUE"),
        ] {
            let source = try store.legacyV1(name, extensions: true, editedAt: true)
            try source.write { try $0.execute(sql: mutation) }
            let snapshot = try store.snapshot(name + "-snapshot", from: source)
            let original = try Data(contentsOf: snapshot)
            let target = try store.open(name + "-target")
            XCTAssertThrowsError(try store.migrate(snapshot: snapshot, to: target), name) { error in
                let description = String(describing: error) + " " + error.localizedDescription
                XCTAssertTrue(description.localizedCaseInsensitiveContains(expected), description)
            }
            try assertEmptyTarget(target)
            XCTAssertEqual(try Data(contentsOf: snapshot), original, name)
        }
    }

    func testAcknowledgementReplayAndIdentityConflicts() throws {
        let main = try store.createMain("dedup")
        try main.write { db in
            try store.addConversation("d", in: db)
            try db.execute(sql: store.sql.insert, arguments: store.messageArguments(
                "pending", conversation: "d", sender: "u", client: "uuid", direction: 1))
            try db.execute(sql: "UPDATE message SET read_status=1,edit_version=2 WHERE message_id='pending'")
            let original = try XCTUnwrap(IMMessageSQL.find("pending", in: db))
            let lookup: [String: any DatabaseValueConvertible] = [
                "client_msg_id": "uuid", "server_msg_id": "srv", "conversation_id": "d", "seq": 7,
            ]
            let identity = try IMMessageSQL.identity(in: db, sql: store.sql.lookup, arguments: StatementArguments(lookup))
            XCTAssertEqual(identity?["message_id"] as String?, "pending")
            var confirmation = lookup
            confirmation["message_id"] = "pending"
            confirmation["server_time"] = 101
            for _ in 0..<2 {
                let saved = try XCTUnwrap(IMMessageSQL.updateAndRead(
                    "pending", in: db, sql: store.sql.confirm, arguments: StatementArguments(confirmation),
                    requireMatch: true))
                XCTAssertEqual(saved["local_id"] as Int, original["local_id"] as Int)
                XCTAssertEqual(saved["read_status"] as Int, 1)
                XCTAssertEqual(saved["edit_version"] as Int, 2)
                XCTAssertEqual(saved["sort_bucket"] as Int, 0)
                XCTAssertEqual(saved["sort_seq"] as Int, 7)
            }

            for duplicate in [
                store.messageArguments("duplicate-client", conversation: "d", client: "uuid"),
                store.messageArguments("duplicate-server", conversation: "d", server: "srv", seq: 8),
                store.messageArguments("duplicate-seq", conversation: "d", server: "another", seq: 7),
            ] {
                XCTAssertThrowsError(try db.execute(sql: store.sql.insert, arguments: duplicate)) { error in
                    XCTAssertEqual((error as? DatabaseError)?.extendedResultCode, .SQLITE_CONSTRAINT_UNIQUE)
                }
            }
            XCTAssertThrowsError(try db.execute(sql: "UPDATE message SET seq=8 WHERE message_id='pending'")) { error in
                XCTAssertEqual((error as? DatabaseError)?.extendedResultCode, .SQLITE_CONSTRAINT_CHECK)
            }
            try db.execute(sql: store.sql.insert, arguments: store.messageArguments(
                "distinct", conversation: "d", client: "other", server: "new", seq: 8))
            XCTAssertThrowsError(try IMMessageSQL.identity(in: db, sql: store.sql.lookup, arguments: [
                "client_msg_id": "other", "server_msg_id": "srv", "conversation_id": "d", "seq": 7,
            ]))
            try IMMigration.refreshProjections(in: db, conversationID: "d")
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT last_message_id FROM conversation"), "distinct")
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT count(*) FROM message"), 2)
        }
    }

    func testKeysetPaginationKeepsTiesAndExcludesSoftDeletes() throws {
        let main = try store.createMain("pages")
        try main.write { db in
            try store.addConversation("p", in: db)
            try db.execute(sql: """
                WITH RECURSIVE numbers(n) AS (VALUES(1) UNION ALL SELECT n+1 FROM numbers WHERE n<10000)
                INSERT INTO message(message_id,conversation_id,sender_id,server_msg_id,seq,msg_type,direction,
                                    send_status,local_time,is_deleted,sort_bucket,sort_seq)
                SELECT 'bulk-'||n,'p','peer','srv-'||n,n,8,2,2,n,n%10=0,0,n FROM numbers
                """)
            for id in ["pending-a", "pending-b"] {
                try db.execute(sql: store.sql.insert, arguments: store.messageArguments(
                    id, conversation: "p", sender: "u", direction: 1))
            }
            let args: StatementArguments = ["message_id": "bulk-1"]
            let deleted = try IMMessageSQL.updateAndRead(
                "bulk-1", in: db, sql: store.sql.delete, arguments: args, requireMatch: false)
            XCTAssertEqual(deleted?["is_deleted"] as Int?, 1)
            XCTAssertNil(try IMMessageSQL.updateAndRead(
                "bulk-1", in: db, sql: store.sql.delete, arguments: args, requireMatch: false))
            try db.execute(sql: "UPDATE message SET revoke_status=1 WHERE message_id='bulk-2'")
        }

        try main.read { db in
            let expected = ["pending-b", "pending-a"] + (2...10000).reversed().filter { $0 % 10 != 0 }.map { "bulk-\($0)" }
            var actual: [String] = []
            var query = store.sql.page
            var args: StatementArguments = ["conversation_id": "p", "page_size": 127]
            for _ in 0...(expected.count / 127 + 1) {
                let rows = try Row.fetchAll(db, sql: query, arguments: args)
                guard let tail = rows.last else { break }
                actual.append(contentsOf: rows.map { $0["message_id"] as String })
                query = store.sql.nextPage
                args = [
                    "conversation_id": "p", "page_size": 127, "local_id": tail["local_id"] as Int,
                    "sort_bucket": tail["sort_bucket"] as Int, "sort_seq": tail["sort_seq"] as Int,
                ]
            }
            XCTAssertEqual(actual.count, 9_001)
            XCTAssertTrue(actual == expected, "Pagination changed order or returned duplicates or gaps")
            let plan = try Row.fetchAll(db, sql: "EXPLAIN QUERY PLAN " + store.sql.nextPage, arguments: args)
            let detail = plan.map { $0["detail"] as String }.joined(separator: ", ")
            XCTAssertTrue(detail.contains("idx_message_visible_page"), detail)
            XCTAssertFalse(detail.contains("TEMP B-TREE"), detail)
        }
    }

    func testFTS5SupportsChineseSearchReplayEditAndDelete() throws {
        let main = try store.createMain("fts-main")
        let search = try store.open("fts-search")
        let files = try store.open("fts-files")
        try store.sql.schema.createDerived(searchQueue: search, fileQueue: files)
        let localID: Int64 = try main.write { db in
            try store.addConversation("search", in: db)
            try db.execute(sql: store.sql.insert, arguments: store.messageArguments("found", conversation: "search", seq: 1))
            try db.execute(sql: "INSERT INTO message_text(message_id,text) VALUES ('found','今天下雨了')")
            let row = try XCTUnwrap(IMMessageSQL.find("found", in: db))
            return row["local_id"]
        }
        for _ in 0..<2 {
            try IMSearchSQL.replace(in: search, rowID: localID, messageID: "found", conversationID: "search",
                                    sender: "发送者", content: "今 天 下 雨 了")
        }
        XCTAssertEqual(try IMSearchSQL.matchingIDs(in: search, pattern: "\"下 雨\"", conversationID: "search"), ["found"])
        XCTAssertTrue(try IMSearchSQL.matchingIDs(in: search, pattern: "\"下 雨\"", conversationID: "other").isEmpty)
        try IMSearchSQL.replace(in: search, rowID: localID, messageID: "found", conversationID: "search",
                                sender: nil, content: "晴 天")
        XCTAssertTrue(try IMSearchSQL.matchingIDs(in: search, pattern: "\"下 雨\"", conversationID: "search").isEmpty)
        XCTAssertEqual(try IMSearchSQL.matchingIDs(in: search, pattern: "\"晴 天\"", conversationID: "search"), ["found"])
        try main.write { db in
            _ = try IMMessageSQL.updateAndRead("found", in: db, sql: store.sql.delete,
                                             arguments: ["message_id": "found"], requireMatch: true)
        }
        try IMSearchSQL.replace(in: search, rowID: localID, messageID: "found", conversationID: "search",
                                sender: nil, content: nil)
        XCTAssertTrue(try IMSearchSQL.matchingIDs(in: search, pattern: "\"晴 天\"", conversationID: "search").isEmpty)
    }

    private func createAndCloseStores(prefix: String) throws {
        let main = try store.createMain(prefix + "-main")
        let search = try store.open(prefix + "-search")
        let files = try store.open(prefix + "-files")
        try store.sql.schema.createDerived(searchQueue: search, fileQueue: files)
        try main.close()
        try search.close()
        try files.close()
    }

    private func assertV1(_ target: DatabaseQueue, marker: String, extensions: Bool) throws {
        try target.read { db in
            try store.assertIntegrity(db, version: 3)
            XCTAssertEqual(try Int.fetchAll(db, sql: "SELECT local_id FROM message ORDER BY local_id"), [99, 100, 101])
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT text FROM draft ORDER BY conversation_id"),
                           ["fallback", "real draft"])
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT local_path FROM media_resource"), "image/a.jpg")
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT ref_id FROM pending_job WHERE job_id='upload1'"), "v1:old-image")
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT is_muted FROM conversation WHERE conversation_id='c'"),
                           extensions ? 1 : 0)
            let latest = try XCTUnwrap(Row.fetchOne(db, sql: """
                SELECT last_message_id,last_message_digest,unread_count FROM conversation WHERE conversation_id='c'
                """))
            XCTAssertEqual(latest["last_message_id"] as String, "old-text")
            XCTAssertEqual(latest["last_message_digest"] as String, marker)
            XCTAssertEqual(latest["unread_count"] as Int, 1)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT edited_at FROM message WHERE message_id='old-text'"),
                           extensions ? 25 : nil)
            let payload = try XCTUnwrap(String.fetchOne(db, sql: "SELECT payload_json FROM message_payload"))
            let object = try XCTUnwrap(IMPayloadJSON.parse(payload) as? [String: Any])
            XCTAssertEqual(object["text"] as? String, marker)
            let pending = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT sort_bucket,sort_seq FROM message WHERE message_id='old-quote'"))
            XCTAssertEqual(pending["sort_bucket"] as Int, 1)
            XCTAssertEqual(pending["sort_seq"] as Int, 0)
        }
    }

    private func assertEmptyTarget(_ target: DatabaseQueue) throws {
        try target.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA user_version"), 0)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT count(*) FROM sqlite_master WHERE type='table'"), 0)
        }
    }
}

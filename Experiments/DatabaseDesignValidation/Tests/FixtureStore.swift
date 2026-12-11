import Foundation
import GRDB
import XCTest

struct DesignSQL: Decodable {
    let main, search, files: [String]
    let insert, lookup, confirm, delete, page, nextPage: String

    var schema: IMSchema { IMSchema(main: main, search: search, files: files) }
}

struct FixtureStore {
    let root: URL
    let sql: DesignSQL
    private let bundle: Bundle
    #if SQLITE_HAS_CODEC
    let keys: CipherTestKeys
    #endif

    init(bundle: Bundle) throws {
        self.bundle = bundle
        let fixture = try XCTUnwrap(bundle.url(forResource: "SQL", withExtension: "json"))
        sql = try JSONDecoder().decode(DesignSQL.self, from: Data(contentsOf: fixture))
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #if SQLITE_HAS_CODEC
        keys = CipherTestKeys()
        #endif
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #if SQLITE_HAS_CODEC
        do {
            try keys.generate()
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
        #endif
    }

    func cleanUp() throws {
        #if SQLITE_HAS_CODEC
        keys.erase()
        #endif
        try FileManager.default.removeItem(at: root)
    }

    func url(_ name: String) -> URL { root.appendingPathComponent(name + ".db") }

    func open(_ name: String, readonly: Bool = false) throws -> DatabaseQueue {
        #if SQLITE_HAS_CODEC
        let role: CipherKeyRole
        if name.hasSuffix("-search") {
            role = .search
        } else if name.hasSuffix("-files") {
            role = .files
        } else {
            role = .main
        }
        return try IMCipher.open(url(name), passphrase: keys.read(role), readonly: readonly)
        #else
        return try IMSchema.open(url(name), readonly: readonly)
        #endif
    }

    func openSource(_ name: String, sqlcipher3: Bool = false, readonly: Bool = false) throws -> DatabaseQueue {
        #if SQLITE_HAS_CODEC
        return try IMCipher.open(url(name), passphrase: keys.read(.source),
                                 profile: sqlcipher3 ? .sqlcipher3 : .sqlcipher4, readonly: readonly)
        #else
        return try IMSchema.open(url(name), readonly: readonly)
        #endif
    }

    func createMain(_ name: String) throws -> DatabaseQueue {
        let queue = try open(name)
        try sql.schema.createMain(in: queue, accountID: "u")
        return queue
    }

    func legacyV1(_ name: String, extensions: Bool, editedAt: Bool, sqlcipher3: Bool = false) throws -> DatabaseQueue {
        let source = try openSource(name, sqlcipher3: sqlcipher3)
        try source.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            // The legacy DDL intentionally predates several of the v3 integrity rules.
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            try db.inTransaction {
                try db.execute(sql: fixture("v1-core"))
                try db.execute(sql: fixture("v1-core-seed"))
                if extensions {
                    try db.execute(sql: fixture("v1-extensions"))
                    try db.execute(sql: fixture("v1-extension-seed"))
                }
                if editedAt {
                    try db.execute(sql: """
                        ALTER TABLE message ADD COLUMN edited_at INTEGER;
                        UPDATE message SET edited_at = 25 WHERE message_id = 'old-text';
                        """)
                }
                try db.execute(sql: extensions ? "PRAGMA user_version = 1" : "PRAGMA user_version = 0")
                try db.execute(sql: "PRAGMA application_id = 0x514C4B31")
                return .commit
            }
        }
        return source
    }

    func fixture(_ name: String) throws -> String {
        let file = try XCTUnwrap(bundle.url(forResource: name, withExtension: "sql", subdirectory: "Fixtures"))
        return try String(contentsOf: file, encoding: .utf8)
    }

    func snapshot(_ name: String, from source: DatabaseQueue) throws -> URL {
        let snapshot = url(name)
        #if SQLITE_HAS_CODEC
        try IMCipher.snapshot(from: source, to: snapshot, passphrase: keys.read(.snapshot))
        try assertEncrypted(snapshot)
        let imported = try IMCipher.open(snapshot, passphrase: keys.read(.snapshot), readonly: true)
        let applicationID = try imported.read { try Int.fetchOne($0, sql: "PRAGMA application_id") }
        let sourceApplicationID = try source.read { try Int.fetchOne($0, sql: "PRAGMA application_id") }
        XCTAssertEqual(applicationID, sourceApplicationID)
        try imported.read { try assertIntegrity($0) }
        try assertRejected(snapshot, key: keys.read(.source))
        #else
        try IMMigration.snapshot(from: source, to: snapshot)
        #endif
        return snapshot
    }

    func migrate(snapshot: URL, to target: DatabaseQueue, wrongKey: Bool = false) throws {
        let migration = IMMigration(schema: sql.schema)
        let media = URL(fileURLWithPath: "/old/media")
        #if SQLITE_HAS_CODEC
        try migration.run(snapshot: snapshot, target: target, legacyMedia: media,
                          snapshotPassphrase: keys.read(wrongKey ? .wrong : .snapshot))
        #else
        try migration.run(snapshot: snapshot, target: target, legacyMedia: media)
        #endif
    }

    func migrate(_ name: String, from source: DatabaseQueue) throws -> DatabaseQueue {
        let snapshot = try snapshot(name + "-snapshot", from: source)
        let original = try Data(contentsOf: snapshot)
        let targetName = name + "-target"
        let target = try open(targetName)
        try migrate(snapshot: snapshot, to: target)
        let afterMigration = try Data(contentsOf: snapshot)
        XCTAssertEqual(afterMigration, original)
        try target.close()
        #if SQLITE_HAS_CODEC
        try assertEncrypted(url(targetName))
        try assertRejected(url(targetName), key: keys.read(.source))
        #endif
        return try open(targetName)
    }

    func assertIntegrity(_ db: Database, version: Int? = nil, file: StaticString = #filePath,
                         line: UInt = #line) throws {
        let integrity = try String.fetchAll(db, sql: "PRAGMA integrity_check")
        let foreignKeys = try Row.fetchAll(db, sql: "PRAGMA foreign_key_check")
        XCTAssertEqual(integrity, ["ok"], file: file, line: line)
        XCTAssertTrue(foreignKeys.isEmpty, "Unexpected foreign-key violations", file: file, line: line)
        #if SQLITE_HAS_CODEC
        let cipherErrors = try String.fetchAll(db, sql: "PRAGMA cipher_integrity_check")
        XCTAssertTrue(cipherErrors.isEmpty, "Unexpected cipher page integrity errors", file: file, line: line)
        #endif
        if let version {
            let actual = try Int.fetchOne(db, sql: "PRAGMA user_version")
            XCTAssertEqual(actual, version, file: file, line: line)
        }
    }

    #if SQLITE_HAS_CODEC
    func assertEncrypted(_ url: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let header = try XCTUnwrap(handle.read(upToCount: 16), file: file, line: line)
        XCTAssertEqual(header.count, 16, file: file, line: line)
        XCTAssertNotEqual(header, Data("SQLite format 3\0".utf8), "Unexpected plaintext header",
                          file: file, line: line)
    }

    func assertRejected(_ url: URL, key: Data?, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertThrowsError(try readSchema(url, key: key), file: file, line: line) { error in
            XCTAssertEqual((error as? DatabaseError)?.resultCode, .SQLITE_NOTADB, file: file, line: line)
        }
    }

    private func readSchema(_ url: URL, key: Data?) throws {
        let queue: DatabaseQueue
        if let key {
            queue = try IMCipher.open(url, passphrase: key, readonly: true)
        } else {
            queue = try IMSchema.open(url, readonly: true)
        }
        try queue.read { db in _ = try Int.fetchOne(db, sql: "SELECT count(*) FROM sqlite_master") }
    }
    #endif

    func addConversation(_ id: String, in db: Database) throws {
        try db.execute(sql: """
            INSERT INTO conversation(conversation_id,user_id,biz_type,target_id,sort_ts,created_at)
            VALUES (?,'u',1,?,1,1)
            """, arguments: [id, id])
    }

    func messageArguments(
        _ id: String, conversation: String, sender: String = "peer", client: String? = nil,
        server: String? = nil, seq: Int? = nil, kind: Int = 1, direction: Int = 2
    ) -> StatementArguments {
        let values: [String: (any DatabaseValueConvertible)?] = [
            "message_id": id, "conversation_id": conversation, "sender_id": sender,
            "client_msg_id": client, "server_msg_id": server, "seq": seq, "msg_type": kind,
            "direction": direction, "send_status": direction == 2 ? 2 : 0,
            "server_time": nil, "local_time": 100,
        ]
        return StatementArguments(values)
    }
}

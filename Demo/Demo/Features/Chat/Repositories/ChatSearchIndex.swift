import Foundation
import GRDB

/// 每个账号只创建一个消费者。同步的数据库操作在此 actor 内串行执行，主线程只等待最终结果。
actor ChatSearchIndex {
    private let database: ChatDatabase
    private var search: DatabaseQueue?
    private var files: DatabaseQueue?

    init(database: ChatDatabase) { self.database = database }

    /// 仅在首次使用时启用索引。任务和原数据一起提交，不同版本的任务不能相互确认。
    private func open() throws -> DatabaseQueue {
        if let search { return search }
        let path = database.directory.appendingPathComponent("Database/search.db")
        let queue = try DatabaseQueue(path: path.path)
        let ready = try queue.read { try Int.fetchOne($0, sql: "PRAGMA user_version") == 1 }
        if !ready {
            try queue.write { db in
                try db.execute(sql: "DROP TABLE IF EXISTS fts_message")
                try db.execute(sql: ChatSchema.search)
            }
            try database.pool.write { db in
                for (name, event) in [("insert", "AFTER INSERT ON message"),
                                      ("visible", "AFTER UPDATE OF is_deleted,revoke_status ON message"),
                                      ("text", "AFTER UPDATE ON message_text"),
                                      ("voice", "AFTER UPDATE OF transcript ON message_voice")] {
                    try db.execute(sql: """
                        CREATE TRIGGER IF NOT EXISTS chat_search_\(name) \(event)
                        BEGIN
                            INSERT INTO pending_job(job_id,job_type,ref_id,payload_json)
                            SELECT lower(hex(randomblob(16))),6,message_id,cast(local_id AS TEXT)
                            FROM message WHERE message_id=NEW.message_id
                            ON CONFLICT(ref_id) WHERE job_type=6 DO UPDATE SET
                                job_id=excluded.job_id,payload_json=excluded.payload_json,status=0;
                        END
                        """)
                }
                try db.execute(sql: """
                    INSERT INTO pending_job(job_id,job_type,ref_id,payload_json)
                    SELECT lower(hex(randomblob(16))),6,message_id,cast(local_id AS TEXT) FROM message WHERE is_deleted=0
                    ON CONFLICT(ref_id) WHERE job_type=6 DO UPDATE SET
                        job_id=excluded.job_id,payload_json=excluded.payload_json,status=0
                    """)
            }
            try queue.write { try $0.execute(sql: "PRAGMA user_version=1") }
        }
        search = queue
        return queue
    }

    /// 中文逐字分词，其他文字保留原词边界，查询和写入都走同一归一化规则。
    private static func tokens(_ value: String) -> String {
        var result = ""
        for scalar in value.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF:
                result += " \(scalar) "
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private struct Job {
        let version: String
        let id: String
        let row: Int64
        let conversation: String?
        let content: String?
    }

    /// 索引事务先于主库任务确认。进程在两次提交之间退出，下一次仍可按行号幂等重放。
    private func consume(_ queue: DatabaseQueue) throws {
        while true {
            try Task.checkCancellation()
            let jobs = try database.pool.read { db in
                try Row.fetchAll(db, sql: """
                    SELECT j.job_id,j.ref_id,cast(j.payload_json AS INTEGER) AS local_id,
                           m.conversation_id,t.text,f.file_name,v.transcript,p.payload_json
                    FROM pending_job j
                    LEFT JOIN message m ON m.message_id=j.ref_id AND m.is_deleted=0 AND m.revoke_status=0
                    LEFT JOIN message_text t ON t.message_id=m.message_id
                    LEFT JOIN message_file f ON f.message_id=m.message_id
                    LEFT JOIN message_voice v ON v.message_id=m.message_id
                    LEFT JOIN message_payload p ON p.message_id=m.message_id AND m.msg_type=12 AND p.schema_version=2
                    WHERE j.job_type=6 LIMIT 200
                    """).map { row -> Job in
                        var text: String? = row["text"] ?? row["file_name"] ?? row["transcript"]
                        if let json: String = row["payload_json"],
                           case .link(let link) = try ChatMediaStorage.decode(.custom(type: ChatMediaStorage.payloadType,
                                                                                    version: 1, payload: Data(json.utf8))) {
                            text = [link.title, link.url.absoluteString].compactMap { $0 }.joined(separator: " ")
                        }
                        return Job(version: row["job_id"], id: row["ref_id"], row: row["local_id"],
                                   conversation: row["conversation_id"], content: text)
                    }
            }
            guard !jobs.isEmpty else { return }
            try queue.write { db in
                for job in jobs {
                    try db.execute(sql: "DELETE FROM fts_message WHERE rowid=?", arguments: [job.row])
                    if let text = job.content, let conversation = job.conversation {
                        try db.execute(sql: """
                            INSERT INTO fts_message(rowid,message_id,conversation_id,content) VALUES(?,?,?,?)
                            """, arguments: [job.row, job.id, conversation, Self.tokens(text)])
                    }
                }
            }
            try database.pool.write { db in
                for job in jobs {
                    try db.execute(sql: "DELETE FROM pending_job WHERE job_type=6 AND job_id=?", arguments: [job.version])
                }
            }
        }
    }

    /// 只接受普通文本短语，用户输入中的引号和操作符不会被当作查询语法。
    func matching(_ query: String, conversation: String, limit: Int = 50) throws -> [Int64] {
        guard (1...200).contains(limit), query.rangeOfCharacter(from: .alphanumerics) != nil else { return [] }
        let queue = try open()
        try consume(queue)
        let phrase = "\"" + Self.tokens(query).replacingOccurrences(of: "\"", with: "\"\"") + "\""
        let ids = try queue.read { db in
            try Int64.fetchAll(db, sql: """
                SELECT rowid FROM fts_message WHERE fts_message MATCH ? AND conversation_id=?
                ORDER BY rank,rowid DESC LIMIT ?
                """, arguments: [phrase, conversation, limit])
        }
        guard !ids.isEmpty else { return [] }
        return try database.pool.read { db in
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
            let live = try Int64.fetchSet(db, sql: """
                SELECT local_id FROM message WHERE local_id IN (\(placeholders))
                AND conversation_id=? AND is_deleted=0 AND revoke_status=0
                """, arguments: StatementArguments(ids) + [conversation])
            return ids.filter(live.contains)
        }
    }

    /// 文件索引只存相对路径。磁盘与主库均存在的资源才参与反查。
    func resources(at name: String) throws -> [String] {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { return [] }
        let file = ChatMediaStorage(database: database).root.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let path = database.directory.appendingPathComponent("Database/file_index.db")
        let queue = try files ?? DatabaseQueue(path: path.path)
        if files == nil {
            try queue.write { db in
                if try !db.tableExists("media_file_index") { try db.execute(sql: ChatSchema.files) }
            }
            files = queue
        }
        let matches = try database.pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT media_id,1 AS kind FROM media_resource WHERE local_path=?
                UNION ALL SELECT media_id,2 AS kind FROM media_resource WHERE thumb_path=?
                """, arguments: [name, name]).map { ($0["media_id"] as String, $0["kind"] as Int) }
        }
        return try queue.write { db in
            try db.execute(sql: "DELETE FROM media_file_index WHERE relative_path=?", arguments: [name])
            for (id, kind) in matches {
                try db.execute(sql: "INSERT OR REPLACE INTO media_file_index VALUES(?,?,?,?)",
                               arguments: [id, kind, name, ChatMessageRepository.now])
            }
            return try String.fetchAll(db, sql: "SELECT DISTINCT media_id FROM media_file_index WHERE relative_path=? ORDER BY media_id",
                                       arguments: [name])
        }
    }
}

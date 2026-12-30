import ChatCore
import Foundation
import GRDB

/// 每个账号只创建一个消费者。主库连接异步获取，单次索引操作跨挂起点保持串行。
package actor ChatSearchIndex {
    /// 进度使用主库本地行号的扫描边界，删除留下的空号不计作消息总量。
    package enum Progress: Equatable, Sendable {
        case building(through: Int64, upperBound: Int64)
        case updating
        case ready
    }
    package typealias Report = @Sendable (Progress) -> Void

    private let database: ChatDatabase
    private var search: (queue: DatabaseQueue, schema: Int, revision: Int)?
    private var files: DatabaseQueue?
    // 关闭请求立即通知在途批次，等消费者退出后再释放连接。
    private nonisolated let lifetime = Foundation.Progress(totalUnitCount: 1)
    private var occupied = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    // actor 在等待 GRDB 时可重入。按操作交接执行权，避免重复续建、乱序确认和关库越过在途事务。
    private func enter() async {
        if !occupied {
            occupied = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func leave() {
        if waiters.isEmpty { occupied = false }
        else { waiters.removeFirst().resume() }
    }

    private func checkActive() throws {
        try Task.checkCancellation()
        guard !lifetime.isCancelled else { throw CancellationError() }
    }

    package nonisolated func close() async {
        lifetime.cancel()
        await releaseConnections()
    }

    private func releaseConnections() async {
        await enter()
        defer { leave() }
        search = nil
        files = nil
    }

    package init(database: ChatDatabase) { self.database = database }

    /// 允许空闲时主动预建。默认仍按需创建，调用方可取消任务，已提交的批次留给下次继续。
    /// 仅在已确认历史数据漂移时传入 rebuild，强制丢弃旧进度并从主库重新生成已知版本的派生表。
    package nonisolated func prepareInBackground(rebuild: Bool = false, report: Report? = nil) -> Task<Void, Error> {
        Task(priority: .utility) { try await self.prepare(rebuild: rebuild, report: report) }
    }

    private func prepare(rebuild: Bool, report: Report?) async throws {
        await enter()
        defer { leave() }
        try checkActive()
        let queue = try await open(forceRebuild: rebuild, report: report)
        report?(.updating)
        try await consume(queue)
        try checkActive()
        report?(.ready)
    }

    private static let triggers = [
        ("insert", "AFTER INSERT ON message"),
        ("visible", "AFTER UPDATE OF is_deleted,revoke_status ON message"),
        ("text", "AFTER UPDATE ON message_text"),
        ("voice", "AFTER UPDATE OF transcript ON message_voice")
    ]

    private static func triggerSQL(_ name: String, _ event: String) -> String {
        """
        CREATE TRIGGER chat_search_\(name) \(event)
        BEGIN
            INSERT INTO pending_job(job_id,job_type,ref_id,payload_json)
            SELECT lower(hex(randomblob(16))),6,message_id,cast(local_id AS TEXT)
            FROM message WHERE message_id=NEW.message_id
            ON CONFLICT(ref_id) WHERE job_type=6 DO UPDATE SET
                job_id=excluded.job_id,payload_json=excluded.payload_json,status=0;
        END
        """
    }

    /// 只有同名且定义一致的触发器才能保证增量完整。SQLite 保存定义时会去掉 IF NOT EXISTS。
    private static func tracksChanges(_ db: Database) throws -> Bool {
        let definitions = try String.fetchSet(db, sql: "SELECT sql FROM sqlite_master WHERE type='trigger' AND name GLOB 'chat_search_*'")
        return triggers.allSatisfy { definitions.contains(triggerSQL($0.0, $0.1)) }
    }

    private func reusableVersion(_ queue: DatabaseQueue, rebuild: Bool) async throws -> Int {
        let version = try await queue.read { try Int.fetchOne($0, sql: "PRAGMA user_version") }
        guard let version, (0...2).contains(version) else { throw ChatDatabase.Failure.unsupportedSchema }
        let hasProgress = try await queue.read { try $0.tableExists("build_progress") }
        if version == 0 && !hasProgress { return 0 }
        let tracked = try await database.pool.read { try Self.tracksChanges($0) }
        let usable = try await queue.read { db in
            guard !rebuild, tracked, try db.tableExists("fts_message"),
                  try db.columns(in: "fts_message").map(\.name) == ["message_id", "conversation_id", "sender_name", "content"]
            else { return false }
            if version == 1 { return true }
            guard try db.tableExists("message_scope"),
                  try db.columns(in: "message_scope").map(\.name) == ["local_id", "conversation_id"] else { return false }
            if version == 2 { return true }
            // 续建只能从唯一且合法的检查点开始，避免越过上界后误将残缺索引标记为完成。
            guard try db.columns(in: "build_progress").map(\.name) == ["upper_id", "last_id"] else { return false }
            return try Int.fetchOne(db, sql: """
                SELECT count(*)=1 AND min(
                    (upper_id IS NULL AND last_id IS NULL) OR
                    (typeof(upper_id)='integer' AND upper_id>0 AND
                     (last_id IS NULL OR (typeof(last_id)='integer' AND last_id BETWEEN 1 AND upper_id)))
                ) FROM build_progress
                """) == 1
        }
        if usable {
            if version == 1 { return version }
            // 检查点合法只能证明进度可读。续建前核对已提交的前缀，不能把尚未扫描的行当作缺失。
            let through: Int64
            if version == 0 {
                through = try await queue.read { try Int64.fetchOne($0, sql: "SELECT last_id FROM build_progress") ?? 0 }
            } else {
                through = .max
            }
            if try await recentRowsMatch(queue, through: through) { return version }
        }
        // 先使旧进度失效，再补装触发器。两库之间即使再次退出，下次也不会信任旧快照。
        try await queue.write { db in
            try db.execute(sql: "DROP TABLE IF EXISTS build_progress")
            try db.execute(sql: "PRAGMA user_version=0")
        }
        return 0
    }

    private static func schemaVersion(_ db: Database) throws -> Int {
        guard let version = try Int.fetchOne(db, sql: "PRAGMA schema_version") else { throw ChatDatabase.Failure.invalidDatabase }
        return version
    }

    /// 正常复用只读两个版本号，主库结构变化才重新检查触发器。
    private func open(forceRebuild: Bool = false, report: Report?) async throws -> DatabaseQueue {
        let path = database.directory.appendingPathComponent("Database/search.db")
        let queue = try search?.queue ?? DatabaseQueue(path: path.path)
        // data_version 只能在同一个连接内比较。本消费者写入不会改变它，其他连接提交才会改变。
        guard let revision = try await queue.read({ try Int.fetchOne($0, sql: "PRAGMA data_version") }) else {
            throw ChatDatabase.Failure.invalidDatabase
        }
        var schema = try await database.pool.read { try Self.schemaVersion($0) }
        let changed = search.map { $0.revision != revision } ?? false
        if !forceRebuild, !changed, search?.schema == schema { return queue }
        search = nil
        let version = try await reusableVersion(queue, rebuild: forceRebuild || changed)
        let scope = "CREATE TABLE message_scope(local_id INTEGER PRIMARY KEY, conversation_id TEXT NOT NULL)"
        switch version {
        case 2: break
        case 1:
            // 旧索引保留分词和排序权重，只补齐行号到会话的映射。未处理的增量任务仍由原流程消费。
            try await queue.write { db in
                // 旧版重新建库时只替换全文表。降级后再升级须丢弃上次遗留的派生映射。
                try db.execute(sql: "DROP TABLE IF EXISTS message_scope")
                try db.execute(sql: scope)
                try db.execute(sql: "INSERT INTO message_scope SELECT rowid,conversation_id FROM fts_message")
                try db.execute(sql: "PRAGMA user_version=2")
            }
        case 0:
            schema = try await database.pool.write { db in
                if try !Self.tracksChanges(db) {
                    for (name, event) in Self.triggers {
                        try db.execute(sql: "DROP TRIGGER IF EXISTS chat_search_\(name)")
                        try db.execute(sql: Self.triggerSQL(name, event))
                    }
                }
                return try Self.schemaVersion(db)
            }
            // 先装触发器再确定上界。仅保留通过校验的检查点。
            let resuming = try await queue.read { try $0.tableExists("build_progress") }
            if !resuming {
                let upper = try await database.pool.read { try Int64.fetchOne($0, sql: "SELECT max(local_id) FROM message") }
                try await queue.write { db in
                    try db.execute(sql: "DROP TABLE IF EXISTS fts_message")
                    try db.execute(sql: ChatSchema.search)
                    try db.execute(sql: "DROP TABLE IF EXISTS message_scope")
                    try db.execute(sql: scope)
                    try db.execute(sql: "CREATE TABLE build_progress(upper_id INTEGER, last_id INTEGER)")
                    try db.execute(sql: "INSERT INTO build_progress VALUES(?, NULL)", arguments: [upper])
                }
            }
            try await rebuild(queue, report: report)
            try checkActive()
            try await queue.write { db in
                try db.execute(sql: "DROP TABLE build_progress")
                try db.execute(sql: "PRAGMA user_version=2")
            }
        default:
            throw ChatDatabase.Failure.unsupportedSchema
        }
        search = (queue, schema, revision)
        return queue
    }

    /// 中文逐字分词，其他文字保留原词边界，查询和写入都走同一归一化规则。
    private static func tokens(_ value: String) -> String {
        var result = ""
        for scalar in value.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF:
                result.append(" ")
                result.unicodeScalars.append(scalar)
                result.append(" ")
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private static let contentJoins = """
        LEFT JOIN message_text t ON t.message_id=m.message_id
        LEFT JOIN message_file f ON f.message_id=m.message_id
        LEFT JOIN message_voice v ON v.message_id=m.message_id
        LEFT JOIN message_payload p ON p.message_id=m.message_id AND m.msg_type=12 AND p.schema_version=2
        """

    private struct Job: Sendable {
        let version: String?
        let id: String
        let row: Int64
        let conversation: String?
        let content: String?

        init(_ source: Row) {
            version = source["job_id"]
            id = source["ref_id"]
            row = source["local_id"]
            conversation = source["conversation_id"]
            var text: String? = source["text"] ?? source["file_name"] ?? source["transcript"]
            // 单个链接无法还原时仍推进索引进度，其他消息保持可搜索。
            if let json: String = source["payload_json"],
               case .link(let link) = IMAttachmentCodec.storedAttachment(json) {
                text = [link.title, link.url.absoluteString].compactMap { $0 }.joined(separator: " ")
            }
            content = text
        }
    }

    /// 重开时只核对末尾 16 个主键及其派生行。保留删除占位，避免长段清空历史导致无界扫描。
    private func recentRowsMatch(_ queue: DatabaseQueue, through: Int64) async throws -> Bool {
        let sample = try await database.pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT j.job_id,m.message_id AS ref_id,m.local_id,
                       CASE WHEN m.is_deleted=0 AND m.revoke_status=0 THEN m.conversation_id END AS conversation_id,
                       t.text,f.file_name,v.transcript,p.payload_json
                FROM message m
                LEFT JOIN pending_job j ON j.job_type=6 AND j.ref_id=m.message_id
                \(Self.contentJoins)
                WHERE m.local_id<=?
                ORDER BY m.local_id DESC LIMIT 16
                """, arguments: [through]).map(Job.init)
        }
        return try await queue.read { db in
            let upper = sample.first?.row ?? 0
            if try Int64.fetchOne(db, sql: "SELECT rowid FROM fts_message WHERE rowid>? LIMIT 1", arguments: [upper]) != nil ||
                Int64.fetchOne(db, sql: "SELECT local_id FROM message_scope WHERE local_id>? LIMIT 1", arguments: [upper]) != nil {
                return false
            }
            // 正在等待增量覆盖的行允许暂时不同，交给 consume 处理。
            for job in sample where job.version == nil {
                let row = try Row.fetchOne(db, sql: "SELECT message_id,conversation_id,content FROM fts_message WHERE rowid=?", arguments: [job.row])
                let scope = try String.fetchOne(db, sql: "SELECT conversation_id FROM message_scope WHERE local_id=?", arguments: [job.row])
                if let conversation = job.conversation, let content = job.content {
                    guard let row, scope == conversation, row["message_id"] as String? == job.id,
                          row["conversation_id"] as String? == conversation,
                          row["content"] as String? == Self.tokens(content) else { return false }
                } else if row != nil || scope != nil { return false }
            }
            return true
        }
    }

    /// 只扫描启用索引时已有的行，避免持续收信导致重建永远无法结束。按主键翻页，不持有长读事务。
    private func rebuild(_ queue: DatabaseQueue, report: Report?) async throws {
        let (upper, last): (Int64?, Int64?) = try await queue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM build_progress") else {
                throw ChatDatabase.Failure.unsupportedSchema
            }
            return (row["upper_id"], row["last_id"])
        }
        guard let upper else { return }
        report?(.building(through: last ?? 0, upperBound: upper))
        if last == upper { return }
        var cursor = last.map { $0 + 1 } ?? Int64.min
        while true {
            try checkActive()
            let lower = cursor
            let jobs = try await database.pool.read { db in
                try Row.fetchAll(db, sql: """
                    SELECT NULL AS job_id,m.message_id AS ref_id,m.local_id,m.conversation_id,
                           t.text,f.file_name,v.transcript,p.payload_json
                    FROM message m
                    \(Self.contentJoins)
                    WHERE m.local_id>=? AND m.local_id<=? AND m.is_deleted=0 AND m.revoke_status=0
                    ORDER BY m.local_id LIMIT 2000
                    """, arguments: [lower, upper]).map(Job.init)
            }
            guard let last = jobs.last else { break }
            try await Self.apply(jobs, to: queue, checkpoint: last.row)
            report?(.building(through: last.row, upperBound: upper))
            guard last.row < upper else { break }
            cursor = last.row + 1
        }
    }

    /// 初次扫描按行号顺序直接插入。增量覆盖时先删旧记录，索引和会话映射必须同一事务提交。
    private static func apply(_ jobs: [Job], to queue: DatabaseQueue, checkpoint: Int64? = nil) async throws {
        try await queue.write { db in
            let insert = try db.cachedStatement(sql: """
                INSERT INTO fts_message(rowid,message_id,conversation_id,content) VALUES(?,?,?,?)
                """)
            let locate = try db.cachedStatement(sql: "INSERT INTO message_scope VALUES(?,?)")
            for job in jobs {
                if job.version != nil {
                    // 行号只认主库的消息身份。孤立任务只确认，不允许载荷指向另一条消息。
                    guard job.row != 0 else { continue }
                    try db.execute(sql: "DELETE FROM fts_message WHERE rowid=?", arguments: [job.row])
                    try db.execute(sql: "DELETE FROM message_scope WHERE local_id=?", arguments: [job.row])
                }
                if let text = job.content, let conversation = job.conversation {
                    try insert.execute(arguments: [job.row, job.id, conversation, tokens(text)])
                    try locate.execute(arguments: [job.row, conversation])
                }
            }
            // 进度、分词和会话映射共用事务，崩溃后既不会跳过未写完的行，也不会重复插入。
            if let checkpoint {
                try db.execute(sql: "UPDATE build_progress SET last_id=?", arguments: [checkpoint])
            }
        }
    }

    /// 索引事务先于主库任务确认。进程在两次提交之间退出，下一次仍可按行号幂等重放。
    private func consume(_ queue: DatabaseQueue) async throws {
        while true {
            try checkActive()
            let jobs = try await database.pool.read { db in
                try Row.fetchAll(db, sql: """
                    SELECT j.job_id,j.ref_id,coalesce(m.local_id,0) AS local_id,
                           CASE WHEN m.is_deleted=0 AND m.revoke_status=0 THEN m.conversation_id END AS conversation_id,
                           t.text,f.file_name,v.transcript,p.payload_json
                    FROM pending_job j
                    LEFT JOIN message m ON m.message_id=j.ref_id
                    \(Self.contentJoins)
                    WHERE j.job_type=6 LIMIT 200
                    """).map(Job.init)
            }
            guard !jobs.isEmpty else { return }
            try await Self.apply(jobs, to: queue)
            try await database.pool.write { db in
                for job in jobs {
                    try db.execute(sql: "DELETE FROM pending_job WHERE job_type=6 AND job_id=?", arguments: [job.version])
                }
            }
        }
    }

    /// 只接受普通文本短语，用户输入中的引号和操作符不会被当作查询语法。
    /// 取消调用方的 Task 即可停止后续批次。进度在索引执行器上回调，调用方不得阻塞此回调。
    package func matching(_ query: String, conversation: String, limit: Int = 50,
                  report: Report? = nil) async throws -> [Int64] {
        await enter()
        defer { leave() }
        try checkActive()
        guard (1...200).contains(limit), query.rangeOfCharacter(from: .alphanumerics) != nil else { return [] }
        let queue = try await open(report: report)
        report?(.updating)
        try await consume(queue)
        try checkActive()
        let phrase = "\"" + Self.tokens(query).replacingOccurrences(of: "\"", with: "\"\"") + "\""
        // 由全文命中行号查小表，过滤其他会话时无需逐条读取正文。保留原有相关度和同分排序。
        let ids = try await queue.read { db in
            try Int64.fetchAll(db, sql: """
                SELECT fts_message.rowid FROM fts_message
                CROSS JOIN message_scope s ON s.local_id=fts_message.rowid
                WHERE fts_message MATCH ? AND s.conversation_id=?
                ORDER BY rank,fts_message.rowid DESC LIMIT ?
                """, arguments: [phrase, conversation, limit])
        }
        try checkActive()
        let hits: [Int64] = try await database.pool.read { db in
            guard !ids.isEmpty else { return [] }
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
            let live = try Int64.fetchSet(db, sql: """
                SELECT local_id FROM message WHERE local_id IN (\(placeholders))
                AND conversation_id=? AND is_deleted=0 AND revoke_status=0
                """, arguments: StatementArguments(ids) + [conversation])
            return ids.filter(live.contains)
        }
        try checkActive()
        report?(.ready)
        return hits
    }

    /// 文件索引只存相对路径。磁盘与主库均存在的资源才参与反查。
    package func resources(at name: String) async throws -> [String] {
        await enter()
        defer { leave() }
        try checkActive()
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { return [] }
        let file = ChatMediaStorage(database: database).root.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let path = database.directory.appendingPathComponent("Database/file_index.db")
        let queue = try files ?? DatabaseQueue(path: path.path)
        if files == nil {
            try await queue.write { db in
                if try !db.tableExists("media_file_index") { try db.execute(sql: ChatSchema.files) }
            }
            files = queue
        }
        let matches = try await database.pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT media_id,1 AS kind FROM media_resource WHERE local_path=?
                UNION ALL SELECT media_id,2 AS kind FROM media_resource WHERE thumb_path=?
                """, arguments: [name, name]).map { ($0["media_id"] as String, $0["kind"] as Int) }
        }
        try checkActive()
        let ids = try await queue.write { db in
            try db.execute(sql: "DELETE FROM media_file_index WHERE relative_path=?", arguments: [name])
            for (id, kind) in matches {
                try db.execute(sql: "INSERT OR REPLACE INTO media_file_index VALUES(?,?,?,?)",
                               arguments: [id, kind, name, ChatMessageRepository.now])
            }
            return try String.fetchAll(db, sql: "SELECT DISTINCT media_id FROM media_file_index WHERE relative_path=? ORDER BY media_id",
                                       arguments: [name])
        }
        try checkActive()
        return ids
    }
}

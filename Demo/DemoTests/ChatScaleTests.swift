#if targetEnvironment(simulator)
import Foundation
import GRDB
import Testing
@testable import Demo

/// 仅在专用模拟器显式启用。全程使用新建目录，不读取、不清理 Demo 的账号数据。
struct ChatScaleTests {
    private var now: Double { ProcessInfo.processInfo.systemUptime * 1_000 }

    /// 首页会话 10 万条，其余 999 个会话合计 90 万条。按会话提交以限制单次写入规模。
    private func prepare(at root: URL, forLaunch: Bool = false) async throws {
        let database = try ChatDatabase(account: "benchmark", root: root)
        for index in 0..<1_000 {
            try Task.checkCancellation()
            let id = forLaunch && index < 3 ? ["demo.chat", "chat.lin", "chat.chen"][index] : "room-\(index)"
            let count = index == 0 ? 100_000 : (index <= 900 ? 901 : 900)
            try await database.pool.write { db in
                try ChatMessageRepository.ensureConversation(db, account: database.account, id: id, time: 1)
                try db.execute(sql: """
                    WITH RECURSIVE series(n) AS (VALUES(1) UNION ALL SELECT n+1 FROM series WHERE n<?)
                    INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,
                                        local_time,seq,sort_bucket,sort_seq)
                    SELECT ?||'-'||n,?,?,1,2,2,n,n,0,n FROM series
                    """, arguments: [count, id, id, id])
                try db.execute(sql: """
                    INSERT INTO message_text(message_id,text)
                    SELECT message_id,CASE WHEN seq%10=0 THEN '聊天记录' ELSE '普通内容' END
                    FROM message WHERE conversation_id=?
                    """, arguments: [id])
                try ChatMessageRepository.refresh(db, conversation: id)
            }
        }
        let totals = try await database.pool.read { db in
            try [Int.fetchOne(db, sql: "SELECT count(*) FROM conversation"),
                 Int.fetchOne(db, sql: "SELECT count(*) FROM message"),
                 Int.fetchOne(db, sql: "SELECT count(*) FROM message_text"),
                 Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE conversation_id=?",
                              arguments: [forLaunch ? "demo.chat" : "room-0"])]
        }
        try #require(totals == [1_000, 1_000_000, 1_000_000, 100_000])
    }

    /// UI 计时前由宿主测试一次性准备独立数据库，防止把写入一百万行的耗时算进冷启动。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_LAUNCH_FIXTURE"] != nil))
    func launchFixture() async throws {
        let value = try #require(ProcessInfo.processInfo.environment["QLK_CHAT_LAUNCH_FIXTURE"])
        let token = try #require(UUID(uuidString: value))
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chat/Performance").appendingPathComponent(token.uuidString)
        if ProcessInfo.processInfo.environment["QLK_CHAT_CLEANUP"] == "1" {
            if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
            #expect(!FileManager.default.fileExists(atPath: root.path))
            return
        }
        try #require(!FileManager.default.fileExists(atPath: root.path))
        try await prepare(at: root, forLaunch: true)
        try Data().write(to: root.appendingPathComponent("prepared"))
    }

    /// 在独立副本上还原 G1 之前的 v4 分页索引，分别测量首次升级和再次开库。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_UPGRADE"] == "1"))
    func upgradeMillionMessages() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try await prepare(at: root)
        let directory = ChatDatabase.directory(for: "benchmark", root: root)
        let old = try DatabaseQueue(path: directory.appendingPathComponent("Database/main.db").path)
        try await old.write { db in
            try db.execute(sql: """
                DROP INDEX idx_message_visible_page;
                ALTER TABLE message DROP COLUMN timeline_order;
                CREATE INDEX idx_message_visible_page ON message(
                    conversation_id,sort_bucket DESC,sort_seq DESC,local_id DESC
                ) WHERE is_deleted=0;
                """)
            try #require(Int.fetchOne(db, sql: "PRAGMA user_version") == 4)
        }
        try old.close()
        for attempt in 1...2 {
            let start = now
            let database = try ChatDatabase(account: "benchmark", root: root)
            let opened = now
            let page = try await ChatMessageRepository(database: database).page("room-0")
            let loaded = now
            try #require(page.messages.map(\.id) == Array(99_963...100_000))
            try await database.pool.read { db in
                try #require(Int.fetchOne(db, sql: "SELECT count(*) FROM message") == 1_000_000)
                try #require(Int.fetchOne(db, sql: "PRAGMA user_version") == 4)
                try #require(String.fetchAll(db, sql: "SELECT name FROM pragma_index_info('idx_message_visible_page') ORDER BY seqno")
                    == ["conversation_id", "sort_bucket", "timeline_order", "local_id"])
                try db.checkForeignKeys()
            }
            try database.pool.close()
            print("P1-H 百万行 v4 第\(attempt)次开库、取页毫秒", [opened - start, loaded - opened])
        }
    }

    /// 首次开库、首次构建索引与后续查询分别计时。重开连接不代表系统文件缓存已清空。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_SCALE"] == "1"))
    func millionMessages() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let start = now
        try await prepare(at: root)
        let ready = now
        let database = try ChatDatabase(account: "benchmark", root: root)
        let repository = ChatMessageRepository(database: database)
        let index = ChatSearchIndex(database: database)
        let opened = now
        let initial = try await repository.page("room-0")
        let first = now
        print("百万行基准毫秒（准备、重开、首次取页）", [ready - start, opened - ready, first - opened])
        let indexing = now
        let results = try await index.matching("聊天", conversation: "room-0")
        let indexed = now
        try #require(initial.messages.count == 38 && results.count == 50)
        print("百万行基准毫秒（首次建索引含检索）", indexed - indexing)

        var samples = [[Double]](repeating: [], count: 5)
        for _ in 0..<20 {
            let begin = now
            let page = try await repository.page("room-0")
            let loaded = now
            let older = try await repository.page("room-0", before: page.older, limit: 20)
            let paged = now
            try await repository.enqueue([.text("聊天记录")], to: "room-0")
            let written = now
            let hits = try await index.matching("聊天", conversation: "room-0")
            let searched = now
            var iterator = repository.inbox().makeAsyncIterator()
            let inbox = try await iterator.next()
            let end = now
            try #require(page.messages.count == 38 && older.messages.count == 20 && hits.count == 50)
            try #require(inbox?.count == 1_000 && inbox?.first?.conversation == "room-0")
            // 新写入的等分消息应排在首位，避免旧索引恰好凑满 50 条却漏掉本次增量。
            let newest = try #require(inbox?.first?.last?.id)
            try #require(hits.first == Int64(newest))
            let times = [loaded - begin, paged - loaded, written - paged, searched - written, end - searched]
            for (i, elapsed) in times.enumerated() { samples[i].append(elapsed) }
        }
        // 最近秩法取 20 个样本中从小到大的第 19 个。
        let p95 = samples.map { $0.sorted()[18] }
        print("百万行基准 20 次 P95 毫秒（首页、历史、写入、增量检索、会话列表）", p95)
        for (actual, goal) in zip(p95, [50.0, 30, 20, 200, 50]) { #expect(actual <= goal) }
    }
}
#endif

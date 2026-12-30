@testable import ChatCore
@testable import ChatStorage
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

        var direct: [Double] = []
        var scoped: [Double] = []
        let contacts = (0..<5).map { "room-\($0)" }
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
            // 订阅包含建观察、读取、排队和首帧交付。另测相同 SQL 与解码，单独保留最大值。
            let (snapshot, elapsed) = try await database.pool.read { db in
                let started = now
                let value = try repository.loadInbox(db)
                return (value, now - started)
            }
            try #require(snapshot == inbox)
            direct.append(elapsed)
            // 原千会话样本保持全量。另测当前展示范围，结果必须与完整快照逐项一致。
            let scopedStart = now
            var filtered = repository.inbox(conversations: contacts).makeAsyncIterator()
            let rows = try await filtered.next()
            scoped.append(now - scopedStart)
            let expected = snapshot.filter { contacts.contains($0.conversation) }
            try #require(rows == expected && expected.count == contacts.count)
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
        print("百万行基准会话列表毫秒（直接读取 P95、最大；订阅 P95、最大）",
              [direct.sorted()[18], direct.max()!, p95[4], samples[4].max()!])
        print("H6 千会话中订阅五个联系人 P95 毫秒", scoped.sorted()[18])
        await index.close()
        try database.pool.close()
        let reopened = try ChatDatabase(account: "benchmark", root: root)
        let warm = ChatSearchIndex(database: reopened)
        let hits = try await warm.matching("聊天", conversation: "room-0") { progress in
            if case .building = progress { Issue.record("已完成的百万行索引不应重新扫描") }
        }
        #expect(hits.count == 50)
        await warm.close()
        try reopened.pool.close()
        for (actual, goal) in zip(p95, [50.0, 30, 20, 200, 50]) { #expect(actual <= goal) }
    }
}
#endif

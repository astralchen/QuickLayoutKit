@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


struct ChatWindowTests {
    /// 两个窗口从各自分页位置订阅同一账号，任何窗口离开都不能中止另一个窗口的订阅。
    @Test func separateReadingWindowsShareCommittedMessages() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        // 观察任务可能仍持有读连接，删除临时目录前先关闭连接池。
        defer {
            do { try db.pool.close() }
            catch { Issue.record("关闭测试数据库失败，错误为 \(error)") }
        }
        try await repo.enqueue((1...72).map { .text(String($0)) }, to: "a")
        var compact = repo.timeline("a", limit: 38).makeAsyncIterator()
        let first = try await compact.next()
        #expect(first?.messages.count == 38)
        do {
            var expanded = repo.timeline("a", limit: 58).makeAsyncIterator()
            let initial = try await expanded.next()
            #expect(initial?.messages.count == 58)
            #expect(initial?.older != first?.older)
            try await repo.enqueue([.text("新内容")], to: "a")
            let left = try await compact.next()
            let right = try await expanded.next()
            #expect(left?.messages.last == right?.messages.last)
            #expect(left?.messages.last?.content == .userText("新内容"))
            #expect(right?.messages.count == 58)
        }
        try await repo.enqueue([.text("继续接收")], to: "a")
        let last = try await compact.next()
        #expect(last?.messages.last?.content == .userText("继续接收"))
    }

    /// 小规模数据层基准，记录热查询的样本分位数。不同编译模式和硬件单独比较。
    @Test func measureWarmDatabaseOperations() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        try await db.pool.write { db in
            try ChatMessageRepository.ensureConversation(db, account: "me", id: "a", time: 1)
            try db.execute(sql: """
                WITH RECURSIVE series(n) AS (VALUES(1) UNION ALL SELECT n+1 FROM series WHERE n<10000)
                INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,local_time,seq,sort_bucket,sort_seq)
                SELECT 'item-'||n,'a','a',1,2,2,n,n,0,n FROM series;
                INSERT INTO message_text(message_id,text)
                SELECT message_id,CASE WHEN local_id%10=0 THEN '聊天记录' ELSE '普通内容' END FROM message;
                """)
            try ChatMessageRepository.refresh(db, conversation: "a")
        }
        let index = ChatSearchIndex(database: db)
        let matches = try await index.matching("聊天", conversation: "a")
        #expect(matches.count == 50)
        var timings = [[Double]](repeating: [], count: 4)
        for _ in 0..<20 {
            let start = ProcessInfo.processInfo.systemUptime
            let page = try await repo.page("a")
            let first = ProcessInfo.processInfo.systemUptime
            let older = try await repo.page("a", before: page.older, limit: 20)
            let second = ProcessInfo.processInfo.systemUptime
            try await repo.enqueue([.text("追加")], to: "a")
            let third = ProcessInfo.processInfo.systemUptime
            let search = try await index.matching("聊天", conversation: "a")
            let end = ProcessInfo.processInfo.systemUptime
            #expect(page.messages.count == 38 && older.messages.count == 20 && search.count == 50)
            for (i, time) in [first - start, second - first, third - second, end - third].enumerated() {
                timings[i].append(time * 1000)
            }
        }
        print("聊天基准 10000 条，20 次 P95 毫秒（首页、历史、写入、增量检索）", timings.map { $0.sorted()[18] })
    }

    /// 输入文字时不应反复复制相同的大附件，清空草稿也要释放当前页的映射。
    @Test func repeatedDraftEditsReuseUnchangedFiles() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let store = ChatDraftRepository(database: db)
        let url = root.appendingPathComponent("large.pdf")
        try Data([1, 2, 3]).write(to: url)
        let file = FileAttachment(id: UUID(), fileURL: url, displayName: "文件", typeIdentifier: "public.data", byteCount: 3)
        var draft = ChatDraftSnapshot(conversationID: "a", documents: [.file(file)])
        let first = try await store.persist(draft, expected: 0, reusing: [:])
        draft.segments = [.text("说明")]
        let next = try await store.persist(draft, expected: first.revision, reusing: first.files)
        #expect(first.files == next.files)
        let empty = try await store.persist(.init(conversationID: "a"), expected: next.revision, reusing: next.files)
        #expect(empty.files.isEmpty)
    }
}

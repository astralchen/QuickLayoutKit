import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatTimelineTests {
    /// 第一页返回后插入新消息，旧游标不应重复或跳过同时间戳的消息。
    @Test func pagesRemainStableAfterNewMessagesAndReopen() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "a", root: root)
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue((1...80).map { .text(String($0)) }, to: "b")
        let first = try await repo.page("b")
        #expect(first.messages.count == 38)
        #expect(first.messages.first?.content == .userText("43"))
        let cursor = try #require(first.older)
        try await repo.enqueue([.text("最新")], to: "b")
        let page = try await repo.page("b", before: cursor, limit: 20)
        #expect(page.messages.map(\.content) == (23...42).map { .userText(String($0)) })
        let reopened = ChatMessageRepository(database: try ChatDatabase(account: "a", root: root))
        let reloaded = try await reopened.page("b", before: cursor, limit: 20)
        #expect(reloaded == page)
        #expect(reloaded.messages.allSatisfy { $0.deliveryState == .sending })
    }

    /// 限定范围的目录仍需保持全量顺序，能观察到新建联系人，并正确处理重复、空和含引号的标识。
    @Test func scopedInboxPreservesOrderAndTracksNewConversations() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = ChatMessageRepository(database: try ChatDatabase(account: "a", root: root))
        defer { try? repo.database.pool.close() }
        let ids = ["b", "c'", "b"]
        _ = try await repo.enqueue([.text("其他会话")], to: "d")
        var inbox = repo.inbox(conversations: ids).makeAsyncIterator()
        let initial = try await inbox.next()
        #expect(initial == [])
        for id in ["b", "c'"] {
            _ = try await repo.enqueue([.text(id)], to: id)
            let rows = try await inbox.next()
            let expected = try await repo.database.pool.read { db in
                #expect(try repo.loadInbox(db, conversations: []).isEmpty)
                return try repo.loadInbox(db).filter { ids.contains($0.conversation) }
            }
            #expect(rows == expected)
        }
    }

    /// 页面正在阅读上一条时到达更新的消息，旧可见性回调不能把新消息标为已读。
    @Test func observingInboxAndVisibleReadBoundary() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = ChatMessageRepository(database: try ChatDatabase(account: "a", root: root))
        // 观察任务可能仍持有读连接，删除临时目录前先关闭连接池。
        defer {
            do { try repo.database.pool.close() }
            catch { Issue.record("关闭测试数据库失败，错误为 \(error)") }
        }
        var inbox = repo.inbox().makeAsyncIterator()
        let initial = try await inbox.next()
        #expect(initial == [])
        func incoming(_ seq: Int64) -> IMEnvelope {
            .init(request: .init(conversation: "b", sender: "b", clientID: "c-\(seq)",
                                 body: .text("\(seq)"), time: seq),
                  serverID: "s-\(seq)", sequence: seq, time: seq)
        }
        try await repo.merge([incoming(1)])
        let first = try await inbox.next()?.first
        let id = try #require(first?.last?.id)
        try await repo.merge([incoming(2)])
        try await repo.markRead("b", through: id)
        let second = try await inbox.next()?.first
        #expect(second?.unread == 2)
        let latest = try #require(second?.last?.id)
        try await repo.markRead("b", through: latest)
        let read = try await inbox.next()?.first
        #expect(read?.unread == 0)
    }
}

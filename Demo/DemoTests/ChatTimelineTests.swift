import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatTimelineTests {
    /// 恰好填满观察窗口时尚无上一页。同一事务的来信不能把正在阅读的首行挤出窗口。
    @MainActor @Test(arguments: [38, 58, ChatTimeline.capacity], [1, 20, 21, 40])
    func incomingAtExactPageBoundaryKeepsAnchor(count: Int, burst: Int) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatEnvironment(account: "me", root: root, transport: try MockIMProvider(autoReply: false))
        defer { await environment.close(after: []) }
        let repo = try await environment.service.value.repository
        func incoming(_ number: Int) -> IMEnvelope {
            let request = IMSendRequest(conversation: "a", sender: "a", clientID: "c-\(number)",
                                        body: .text("消息\(number)"), time: Int64(number))
            return .init(request: request, serverID: "s-\(number)", sequence: Int64(number), time: request.time)
        }
        try await repo.merge((1...count).map(incoming))
        let model = ChatViewModel()
        let binding = ChatTimelineBinding(model: model, environment: environment, conversation: "a")
        defer { binding.stopObserving() }
        binding.observe()
        try #require(await waitForCondition { model.messages.count == 38 })
        while model.messages.count < count {
            let previous = model.messages.count
            binding.observe(loadingEarlier: true)
            try #require(await waitForCondition { model.messages.count > previous })
        }
        let anchor = try #require(model.messages.first?.id)
        binding.readingAnchor = { anchor }
        #if DEBUG
        // 首屏走一次真实的失败重试入口，其他容量直接验证自动恢复。
        binding.failNextPage = count == 38
        #endif
        let latest = count + burst
        // 两页数据逆序落库，让本地行号与服务端顺序不同。
        var batch = ((count + 1)...latest).map(incoming)
        if burst == 40 { batch.reverse() }
        try await repo.merge(batch)
        #if DEBUG
        if count == 38 {
            try #require(await waitForCondition { model.historyState == .failed })
            #expect(model.messages.first?.id == anchor)
            binding.observe()
        }
        #endif
        let tail = MessageContent.userText("消息\(latest)")
        try #require(await waitForCondition { binding.hasLaterMessages || model.messages.last?.content == tail })
        #expect(model.messages.first?.id == anchor)
        #expect(model.messages.count <= ChatTimeline.capacity)
        if count == ChatTimeline.capacity || burst > ChatTimeline.step {
            #expect(binding.hasLaterMessages)
            binding.readingAnchor = nil
            binding.loadLater(jumpToLatest: true)
            #expect(await waitForCondition { !binding.hasLaterMessages && model.messages.last?.content == tail })
        }
    }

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

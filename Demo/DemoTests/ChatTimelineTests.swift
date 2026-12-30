@testable import ChatCore
@testable import ChatMock
@testable import ChatRuntime
@testable import ChatStorage
import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatTimelineTests {
    /// 同一个快照来源可供两个窗口独立迭代。取消一个窗口不能中止另一个，也不能吞掉删除代次错误。
    @MainActor @Test func independentSnapshotsAndReadFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "me", root: root, backend: .localMock(autoReply: false))
        defer { await environment.close(after: []) }
        let service = try await environment.service.value
        let snapshots = try await service.observeInbox(conversations: ["a"])
        var peer = snapshots.makeAsyncIterator()
        #expect(try await peer.next() == [])
        let (ready, signal) = AsyncStream.makeStream(of: Void.self)
        let first = Task {
            defer { signal.finish() }
            for try await _ in snapshots { signal.yield(()) }
        }
        var start = ready.makeAsyncIterator()
        try #require(await start.next() != nil)
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        try await service.repository.merge([incoming(1)])
        let latest = try await peer.next()
        #expect(latest?.first?.last?.content == .userText("消息1"))
        let stale = try await service.observeTimeline("a", limit: 38, before: nil,
                                                      expectedDeletionRevision: 1, bindsInitialRevision: false)
        await #expect(throws: IMFailure.identityConflict) {
            var iterator = stale.makeAsyncIterator()
            _ = try await iterator.next()
        }
    }

    /// 停服后不再交付数据库快照，但先前接受的设置仍须落盘。
    @MainActor @Test func stopEndsExistingAndDeferredSnapshots() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "me", root: root, backend: .localMock(autoReply: false))
        defer { await environment.close(after: []) }
        let service = try await environment.service.value
        try await service.repository.merge([incoming(1)])
        let inbox = try await service.observeInbox(conversations: ["a"])
        var current = inbox.makeAsyncIterator()
        let row = try #require(try await current.next()?.first)
        let timeline = try await service.observeTimeline("a", limit: 38, before: nil,
                                                        expectedDeletionRevision: nil, bindsInitialRevision: false)
        var waiting = false
        var ended = false
        let reader = Task {
            var iterator = timeline.makeAsyncIterator()
            try #require(try await iterator.next() != nil)
            waiting = true
            defer { ended = true }
            #expect(try await iterator.next() == nil)
        }
        defer { reader.cancel() }
        try #require(await waitForCondition { waiting })
        let (gate, signal) = AsyncStream.makeStream(of: Void.self)
        let blocker = Task { for await _ in gate {} }
        let queued = environment.enqueueSettings(for: "a", after: blocker, deletionRevision: row.deletionRevision,
            preferences: nil, unread: 1, createdPhoto: false) { _, failed in #expect(!failed) }
        await service.stop()
        // 无需新消息唤醒时间线，排队的设置也不能成为观察结束的前提。
        let stopped = await waitForCondition { ended }
        signal.finish()
        await queued.task.value
        #expect(stopped)
        if stopped { try await reader.value }
        #expect(try await service.repository.inboxRow("a")?.manualUnread == true)
        await #expect(throws: CancellationError.self) { _ = try await service.observeInbox(conversations: ["a"]) }
        var late = inbox.makeAsyncIterator()
        #expect(try await late.next() == nil)
        #expect(try await current.next() == nil)
        var lateTimeline = timeline.makeAsyncIterator()
        #expect(try await lateTimeline.next() == nil)
    }

    private func incoming(_ number: Int) -> IMEnvelope {
        let request = IMSendRequest(conversation: "a", sender: "a", clientID: "c-\(number)",
                                    body: .text("消息\(number)"), time: Int64(number))
        return .init(request: request, serverID: "s-\(number)", sequence: Int64(number), time: request.time)
    }

    #if DEBUG
    /// 第一批恰好填满扩容空间，第二批在新订阅开始前提交。不能先发布丢失首行的快照。
    @MainActor @Test(arguments: [38, 58])
    func incomingDuringAnchorObservation(count: Int) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root, transport: try MockIMProvider(autoReply: false))
        defer { await environment.close(after: []) }
        let repo = try await environment.service.value.repository
        try await repo.merge((1...count).map(incoming))
        let model = ChatViewModel()
        let binding = ChatTimelineBinding(model: model, environment: environment, conversation: "a")
        defer { binding.stopObserving() }
        binding.observe()
        try #require(await waitForCondition { model.messages.count == 38 })
        if count > 38 {
            binding.observe(loadingEarlier: true)
            try #require(await waitForCondition { model.messages.count == count })
        }
        let anchor = try #require(model.messages.first?.id)
        binding.readingAnchor = { anchor }
        var received = false
        var lostAnchor = false
        model.bind { state, reason in
            if reason == .receivedMessage { received = true }
            if !state.timeline.contains(where: { $0.id == .message(anchor) }) { lostAnchor = true }
        }
        let end = count + ChatTimeline.step
        binding.beforeAnchorObservation = {
            try await repo.merge([incoming(end + 1)])
        }
        try await repo.merge(((count + 1)...end).map(incoming))
        let tail = MessageContent.userText("消息\(end + 1)")
        try #require(await waitForCondition { model.messages.last?.content == tail || binding.hasLaterMessages })
        #expect(binding.beforeAnchorObservation == nil)
        #expect(!lostAnchor)
        #expect(model.messages.first?.id == anchor)
        #expect(received)
        #expect(model.messages.count == end)
        #expect(model.messages.last?.content == .userText("消息\(end)"))
        try #require(binding.hasLaterMessages)
        binding.readingAnchor = nil
        binding.loadLater(jumpToLatest: true)
        #expect(await waitForCondition { !binding.hasLaterMessages && model.messages.last?.content == tail })
    }
    #endif

    /// 无序号的推送先在尾部。补序后按原身份定位，删除后不能再用旧锚点限制可见窗口。
    @Test func anchorFollowsSequenceAndFallsBackAfterDeletion() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ChatDatabase(account: "me", root: root)
        defer { try? database.pool.close() }
        let repo = ChatMessageRepository(database: database)
        let target = incoming(1)
        let push = IMEnvelope(request: target.request, serverID: target.serverID, sequence: nil, time: target.time)
        try await repo.merge((2...59).map(incoming) + [push])
        let anchor = try #require(try await repo.page("a").messages.last?.id)
        try await repo.merge([target])
        let restored = try await repo.page("a", keeping: anchor, limit: 58)
        #expect(restored.messages.first?.id == anchor)
        #expect(restored.messages.last?.content == .userText("消息58"))
        #expect(restored.upperBound?.sequence == 59)
        try await repo.delete(in: "a", localID: anchor)
        try await repo.merge([target, incoming(60)])
        let latest = try await repo.page("a", keeping: anchor, limit: 58)
        #expect(latest.upperBound == nil)
        #expect(latest.messages.first?.content == .userText("消息3"))
        #expect(latest.messages.last?.content == .userText("消息60"))
        #expect(!latest.messages.contains { $0.id == anchor })
    }

    /// 恰好填满观察窗口时尚无上一页。同一事务的来信不能把正在阅读的首行挤出窗口。
    @MainActor @Test(arguments: [38, 58, ChatTimeline.capacity], [1, 20, 21, 40])
    func incomingAtExactPageBoundaryKeepsAnchor(count: Int, burst: Int) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root, transport: try MockIMProvider(autoReply: false))
        defer { await environment.close(after: []) }
        let repo = try await environment.service.value.repository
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

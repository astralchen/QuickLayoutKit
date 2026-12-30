@testable import ChatCore
@testable import ChatRuntime
@testable import ChatStorage
import Foundation
import GRDB
import Testing
import UIKit
@testable import Demo

/// 记录实际取流次数，区分复用存活流与结束后重新订阅。
private final class EventSource: @unchecked Sendable {
    private let lock = NSLock()
    private var outputs: [AsyncStream<IMEvent>.Continuation] = []
    var count: Int { lock.withLock { outputs.count } }
    var current: AsyncStream<IMEvent>.Continuation { lock.withLock { outputs.last! } }

    func subscribe() -> AsyncStream<IMEvent> {
        let (stream, output) = AsyncStream.makeStream(of: IMEvent.self)
        lock.withLock { outputs.append(output) }
        return stream
    }
}

/// 每次补拉只消耗一条预定响应。未设置响应时返回当前游标的空尾页。
private actor SyncProvider: IMProvider, IMHistoryTransport {
    nonisolated let capabilities: IMCapabilities

    init(sequenced: Bool = false) {
        capabilities = sequenced ? [.continuousSequence] : []
    }

    private var historyPages: [String: [IMBatch]] = [:]
    private(set) var repairs: [String] = []

    func prepareHistory(_ conversation: String, _ pages: IMBatch...) {
        historyPages[conversation] = pages
    }

    func history(conversation: String, before cursor: String?, limit: Int) -> IMBatch {
        repairs.append(conversation)
        guard var pending = historyPages[conversation], !pending.isEmpty else {
            return .init(messages: [], cursor: nil)
        }
        let page = pending.removeFirst()
        historyPages[conversation] = pending
        return page
    }

    nonisolated let source = EventSource()
    nonisolated var events: AsyncStream<IMEvent> { source.subscribe() }
    nonisolated var output: AsyncStream<IMEvent>.Continuation { source.current }
    private var pages: [Result<IMBatch, any Error>] = []
    private(set) var cursors: [String?] = []

    private(set) var connects = 0
    private var shouldPause = false
    private var gate: CheckedContinuation<Void, Never>?
    var connectPaused: Bool { gate != nil }
    func pauseConnect() { shouldPause = true }
    func releaseConnect() { gate?.resume(); gate = nil }
    func connect() async {
        connects += 1
        if shouldPause {
            shouldPause = false
            await withCheckedContinuation { gate = $0 }
        }
    }

    func enqueue(_ responses: Result<IMBatch, any Error>...) { pages += responses }
    func disconnect() { output.finish() }
    func send(_ request: IMSendRequest) throws -> IMEnvelope { throw IMFailure.unsupported }
    func lookup(clientID: String) throws -> IMEnvelope? { throw IMFailure.unsupported }
    private var holdReplay = false
    private var replay: CheckedContinuation<Void, Never>?
    var replayPaused: Bool { replay != nil }
    func pauseReplay() { holdReplay = true }
    func releaseReplay() { replay?.resume(); replay = nil }

    func changes(after cursor: String?, limit: Int) async throws -> IMBatch {
        cursors.append(cursor)
        if holdReplay, cursor == nil {
            holdReplay = false
            await withCheckedContinuation { replay = $0 }
        }
        guard !pages.isEmpty else { return IMBatch(messages: [], cursor: cursor) }
        return try pages.removeFirst().get()
    }
}

struct ChatSynchronizationTests {
    /// 离屏会话继续收信，短暂的输入提示不应触发列表刷新。重进时只展示当前状态。
    @MainActor @Test func offscreenTypingSkipsRenderingAndReplaysCurrentState() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = SyncProvider()
        let environment = ChatSession(fixture: "typing", root: root, transport: provider)
        let service = try await environment.service.value
        let lin = ChatViewController(contact: .lin, environment: environment)
        let chen = ChatViewController(contact: .chen, environment: environment)
        let navigation = UINavigationController(rootViewController: lin)
        let window = try await makeAppearedChatWindow(rootViewController: navigation)
        defer { window.isHidden = true }
        let first = ChatContact.lin.rawValue
        let second = ChatContact.chen.rawValue
        provider.output.yield(.typing(conversation: first, active: true))
        try #require(await waitForCondition { lin.viewModel.state.isTyping })
        provider.output.yield(.typing(conversation: first, active: false))
        try #require(await waitForCondition { !lin.viewModel.state.isTyping })
        navigation.pushViewController(chen, animated: false)
        try #require(await waitForCondition { lin.view.window == nil && chen.view.window === window })
        var renders = 0
        let render = lin.viewModel.render
        lin.viewModel.render = { state, reason in
            if reason == .messageStatus { renders += 1 }
            render?(state, reason)
        }
        // 前台会话收到同一服务的后续事件，作为本轮状态已送达的标记。
        for active in [true, false, true] {
            provider.output.yield(.typing(conversation: first, active: active))
            provider.output.yield(.typing(conversation: second, active: active))
            try #require(await waitForCondition { chen.viewModel.state.isTyping == active })
        }
        let request = IMSendRequest(conversation: first, sender: first, clientID: "incoming", body: .text("收到"), time: 10)
        try await service.repository.merge([.init(request: request, serverID: "incoming", sequence: 1, time: 10)])
        try #require(await waitForCondition { lin.viewModel.messages.last?.content == .userText("收到") })
        #expect(renders == 0)
        navigation.popViewController(animated: false)
        try #require(await waitForCondition { lin.view.window === window && lin.viewModel.state.isTyping })
        #expect(renders == 1)
        lin.endConversation(savingDraft: false)
        chen.endConversation(savingDraft: false)
        await environment.close(after: [])
    }

    private func withService(sequenced: Bool = false, _ body: (ChatService, SyncProvider) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = SyncProvider(sequenced: sequenced)
        let service = ChatService(database: db, provider: provider)
        do {
            try await service.start()
            try await body(service, provider)
            await service.stop()
            try await db.verifyRecoveryIntegrity()
        } catch {
            await service.stop()
            throw error
        }
    }

    private func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<500 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw URLError(.timedOut)
    }

    @Test func streamFinishesAfterPendingEvents() async throws {
        try await withService { service, provider async throws in
            provider.output.yield(.typing(conversation: "a", active: true))
            try await waitUntil { await service.typing == ["a"] }
            provider.output.yield(.syncRequired)
            provider.output.finish()
            try await waitUntil { await service.connection == .offline }
            #expect(await service.typing.isEmpty)
            #expect(await provider.cursors.count == 2)
            try await service.start()
            #expect(await provider.cursors.count == 2)
            await service.stop()
            #expect(await service.connection == .stopped)
            #expect(await service.syncState == .stopped)
            await #expect(throws: CancellationError.self) { try await service.synchronize() }
        }
    }

    @Test func reconnectReplacesOnlyFinishedSubscription() async throws {
        try await withService { service, provider async throws in
            let old = provider.output
            old.finish()
            try await waitUntil { await service.connection == .offline }
            await provider.pauseConnect()
            let first = Task { try await service.reconnect() }
            try await waitUntil { await provider.connectPaused }
            let second = Task { try await service.reconnect() }
            provider.output.yield(.connection(true))
            try await waitUntil { await service.connection == .online }
            await provider.releaseConnect()
            try await first.value
            try await second.value
            #expect(provider.source.count == 2)
            #expect(await provider.connects == 2)
            #expect(await provider.cursors.count == 2)
            old.yield(.authorizationExpired)
            provider.output.yield(.typing(conversation: "new", active: true))
            try await waitUntil { await service.typing == ["new"] }
            provider.output.yield(.connection(false))
            provider.output.yield(.connection(true))
            provider.output.yield(.connection(true))
            provider.output.yield(.typing(conversation: "done", active: true))
            try await waitUntil { await service.typing == ["done"] }
            #expect(provider.source.count == 2)
            #expect(await provider.connects == 2)
            #expect(await provider.cursors.count == 3)
        }
    }

    @Test func stopDuringReconnectIsTerminal() async throws {
        try await withService { service, provider async throws in
            await provider.pauseConnect()
            let task = Task { try await service.reconnect() }
            try await waitUntil { await provider.connectPaused }
            await service.stop()
            await provider.releaseConnect()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(await service.connection == .stopped)
            #expect(await provider.cursors.count == 1)
            #expect(provider.source.count == 1)
        }
    }

    private func item(_ number: Int64, in conversation: String = "a", body: IMBody? = nil) -> IMEnvelope {
        let request = IMSendRequest(conversation: conversation, sender: conversation,
                                    clientID: "\(conversation)-\(number)", body: body ?? .text("消息\(number)"), time: number)
        return IMEnvelope(request: request, serverID: "s\(number)", sequence: number, time: number)
    }

    @Test func expiredCursorReplaysWithoutDuplicateUnread() async throws {
        try await withService { service, provider async throws in
            let first = item(1)
            await provider.enqueue(.success(.init(messages: [first], cursor: "old")))
            try await service.synchronize()
            await provider.enqueue(.failure(IMSyncFailure.cursorExpired),
                                   .success(.init(messages: [first, item(2)], cursor: "fresh")))
            try await service.synchronize()
            #expect(await provider.cursors == [nil, nil, "old", "old", nil, "fresh"])
            #expect(try await service.repository.messageCursor() == "fresh")
            let unread = try await service.repository.database.pool.read {
                try Int.fetchOne($0, sql: "SELECT unread_count FROM conversation WHERE conversation_id='a'")
            }
            #expect(unread == 2)
            await provider.enqueue(.failure(IMSyncFailure.cursorExpired))
            try await service.synchronize()
            #expect(try await service.repository.messageCursor() == nil)
            #expect(try await service.repository.page("a").messages.count == 2)
        }
    }

    @Test func invalidPagesKeepLastCommittedCursor() async throws {
        try await withService { service, provider async throws in
            await provider.enqueue(.success(.init(messages: [item(1)], cursor: "valid")),
                                   .failure(IMSyncFailure.cursorExpired), .failure(IMSyncFailure.cursorExpired))
            await #expect(throws: IMSyncFailure.cursorExpired) { try await service.synchronize() }
            #expect(await provider.cursors == [nil, nil, "valid", nil])
            let badPages: [IMBatch] = [
                .init(messages: [item(2)], cursor: nil),
                .init(messages: [item(2)], cursor: ""),
                .init(messages: [item(2)], cursor: "valid"),
                .init(messages: Array(repeating: item(2), count: 101), cursor: "large"),
                .init(messages: [], cursor: "skip")
            ]
            for page in badPages {
                await provider.enqueue(.success(page))
                await #expect(throws: IMFailure.invalidContent) { try await service.synchronize() }
                #expect(try await service.repository.messageCursor() == "valid")
            }
            await provider.enqueue(.failure(IMSyncFailure.cursorExpired),
                                   .success(.init(messages: [item(2), item(1, body: .text("冲突"))], cursor: "bad")))
            await #expect(throws: IMFailure.identityConflict) { try await service.synchronize() }
            #expect(try await service.repository.messageCursor() == "valid")
            #expect(try await service.repository.page("a").messages.count == 1)
        }
    }

    /// 清空覆盖旧缺口后，重连无需反复请求那段历史。清空边界之后的新缺口仍要补齐。
    @Test(arguments: [false, true]) func clearedGapStopsHistoryRequests(remove: Bool) async throws {
        try await withService(sequenced: true) { service, provider async throws in
            let repo = service.repository
            await provider.enqueue(.success(.init(messages: [item(1), item(3)], cursor: "old")))
            try await service.synchronize()
            #expect(await provider.repairs == ["a"])
            try await repo.delete(in: "a", removeConversation: remove)
            await service.disconnect()
            try await service.reconnect()
            #expect(await provider.repairs == ["a"])
            #expect(try await repo.incompleteSequences().isEmpty)
            #expect(try await repo.messageCursor() == "old")
            #expect(try await repo.page("a").messages.isEmpty)
            let hidden = try await repo.inboxRow("a") == nil
            #expect(hidden == remove)

            await provider.enqueue(.success(.init(messages: [item(5)], cursor: "new")))
            await provider.prepareHistory("a", .init(messages: [item(4), item(2)], cursor: nil))
            try await service.synchronize()
            #expect(await provider.repairs == ["a", "a"])
            #expect(try await repo.incompleteSequences().isEmpty)
            #expect(try await repo.messageCursor() == "new")
            let page = try await repo.page("a")
            #expect(page.messages.map(\.content) == [.userText("消息4"), .userText("消息5")])
            #expect(try await repo.inboxRow("a")?.unread == 2)
        }
    }

    @Test func historyFailureDoesNotStarveOtherConversations() async throws {
        try await withService(sequenced: true) { service, provider async throws in
            let repo = service.repository
            await provider.enqueue(.success(.init(messages: [item(3), item(2, in: "b"), item(1), item(3)], cursor: "global")))
            await provider.prepareHistory("a", .init(messages: [item(2), item(4, in: "b")], cursor: nil))
            await provider.prepareHistory("b", .init(messages: [item(2, in: "b"), item(1, in: "b")], cursor: nil))
            await #expect(throws: IMFailure.identityConflict) { try await service.synchronize() }
            #expect(await provider.repairs == ["a", "b"])
            #expect(try await repo.incompleteSequences() == ["a"])
            #expect(try await repo.messageCursor() == "global")
            #expect(try await repo.page("a").messages.count == 2)
            #expect(try await repo.page("b").messages.count == 2)

            await provider.prepareHistory("a", .init(messages: [item(3)], cursor: "older"),
                                          .init(messages: [item(2)], cursor: "older"))
            await #expect(throws: IMFailure.invalidContent) { try await service.synchronize() }
            #expect(try await repo.incompleteSequences() == ["a"])
            await provider.prepareHistory("a", .init(messages: [item(3), item(2), item(2), item(1)], cursor: nil))
            try await service.synchronize()
            #expect(try await repo.incompleteSequences().isEmpty)
            #expect(try await repo.messageCursor() == "global")
            let page = try await repo.page("a")
            #expect(page.messages.map(\.content) == [.userText("消息1"), .userText("消息2"), .userText("消息3")])
            try await repo.database.pool.read { db throws in
                #expect(try Int.fetchAll(db, sql: "SELECT unread_count FROM conversation ORDER BY conversation_id") == [3, 2])
                #expect(try Int.fetchAll(db, sql: "SELECT last_contiguous_seq FROM conversation_sync_state ORDER BY conversation_id") == [3, 2])
            }
        }
    }

    @Test func unsupportedPayloadBlocksOnlyUncommittedPage() async throws {
        try await withService { service, provider async throws in
            let repo = service.repository
            await provider.enqueue(.success(.init(messages: [item(1)], cursor: "one")))
            try await service.synchronize()
            for body in [IMBody.custom(type: "future", version: 1, payload: Data()),
                         .custom(type: "demo.attachment", version: 2, payload: Data())] {
                await provider.enqueue(.success(.init(messages: [item(2), item(3, body: body)], cursor: "three")))
                await #expect(throws: IMFailure.unsupported) { try await service.synchronize() }
                #expect(await service.syncState == .failed)
                #expect(try await repo.messageCursor() == "one")
                #expect(try await repo.page("a").messages.count == 1)
            }
            await provider.enqueue(.success(.init(messages: [item(2), item(3)], cursor: "three")))
            provider.output.yield(.syncRequired)
            provider.output.yield(.typing(conversation: "done", active: true))
            try await waitUntil { await service.typing == ["done"] }
            #expect(try await repo.page("a").messages.count == 3)
            #expect(try await repo.messageCursor() == "three")
            #expect(await service.syncState == .idle)
        }
    }

    /// 旧账号的网络层忽略取消，直到新账号登录后才返回失效游标的替代页。
    @MainActor @Test func accountSwitchDuringCursorReplay() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession(root: root)
        let old = SyncProvider()
        await old.enqueue(.success(.init(messages: [item(1)], cursor: "saved")))
        let first = try await session.login(account: "first", transport: old)
        let service = try await first.service.value
        await old.enqueue(.failure(IMSyncFailure.cursorExpired), .success(.init(messages: [item(2)], cursor: "late")))
        await old.pauseReplay()
        let pull = Task { try await service.synchronize() }
        for _ in 0..<500 where !(await old.replayPaused) { try await Task.sleep(for: .milliseconds(10)) }
        try #require(await old.replayPaused)
        #expect(await service.syncState == .syncing)
        let next = try await session.login(account: "next", transport: SyncProvider())
        let other = try await next.service.value
        await old.releaseReplay()
        do {
            try await pull.value
            Issue.record("旧账号迟到的替代页不能提交")
        } catch is CancellationError { }
        #expect(await service.syncState == .stopped)
        #expect(try await other.repository.messageCursor() == nil)
        #expect(try await other.repository.page("a").messages.isEmpty)
        let resumed = SyncProvider()
        await resumed.enqueue(.success(.init(messages: [item(2)], cursor: "new")))
        let again = try await session.login(account: "first", transport: resumed)
        let restored = try await again.service.value
        #expect(await resumed.cursors == ["saved", "new"])
        #expect(try await restored.repository.page("a").messages.count == 2)
        try await restored.repository.database.verifyRecoveryIntegrity()
        await session.logout()
    }

    @Test func failedPullDoesNotDisconnect() async throws {
        try await withService { service, provider async throws in
            await provider.enqueue(.failure(IMFailure.invalidContent))
            await #expect(throws: IMFailure.invalidContent) { try await service.synchronize() }
            #expect(await service.syncState == .failed)
            #expect(await service.connection == .online)
            try await service.synchronize()
            #expect(await service.syncState == .idle)
        }
    }
}

extension ChatSynchronizationTests {
    /// 上一次补拉暂停时再次断线，多个窗口同时请求重连。旧错误不能结束新恢复，退出不能重新登录。
    @Test(arguments: [false, true]) func supersededSyncDuringReconnect(logout: Bool) async throws {
        guard #available(iOS 26.0, *) else { return }
        try await withService { service, provider async throws in
            await provider.pauseReplay()
            await provider.enqueue(.failure(IMFailure.offline))
            let first = await service.beginRecovery()
            try await waitUntil { await provider.replayPaused }
            provider.output.yield(.connection(false))
            try await waitUntil { await service.connection == .offline }
            let second = await service.beginRecovery()
            let third = await service.beginRecovery()
            if logout { await service.stop() }
            await provider.releaseReplay()
            for task in [first, second, third] {
                if logout {
                    await #expect(throws: CancellationError.self) { try await task.value }
                } else {
                    try await task.value
                }
            }
            #expect(await provider.connects == (logout ? 2 : 3))
            #expect(await provider.cursors.count == (logout ? 2 : 3))
            #expect(await service.connection == (logout ? .stopped : .online))
            #expect(await service.recoveryGeneration == (logout ? 0 : 1))
        }
    }
}

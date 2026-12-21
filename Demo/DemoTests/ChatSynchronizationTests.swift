import Foundation
import GRDB
import Testing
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
    func changes(after cursor: String?, limit: Int) throws -> IMBatch {
        cursors.append(cursor)
        guard !pages.isEmpty else { return IMBatch(messages: [], cursor: cursor) }
        return try pages.removeFirst().get()
    }
}

struct ChatSynchronizationTests {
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

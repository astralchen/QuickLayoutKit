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
private actor SyncProvider: IMProvider {
    nonisolated let capabilities: IMCapabilities = []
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
    private func withService(_ body: (ChatService, SyncProvider) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = SyncProvider()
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
        try await withService { service, provider in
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
        try await withService { service, provider in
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
        try await withService { service, provider in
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

    @Test func failedPullDoesNotDisconnect() async throws {
        try await withService { service, provider in
            await provider.enqueue(.failure(IMFailure.invalidContent))
            await #expect(throws: IMFailure.invalidContent) { try await service.synchronize() }
            #expect(await service.syncState == .failed)
            #expect(await service.connection == .online)
            try await service.synchronize()
            #expect(await service.syncState == .idle)
        }
    }
}

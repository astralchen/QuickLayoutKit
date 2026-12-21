import Foundation
import GRDB
import Testing
@testable import Demo

/// 每次补拉只消耗一条预定响应。未设置响应时返回当前游标的空尾页。
private actor SyncProvider: IMProvider {
    nonisolated let capabilities: IMCapabilities = []
    nonisolated let events: AsyncStream<IMEvent>
    nonisolated let output: AsyncStream<IMEvent>.Continuation
    private var pages: [Result<IMBatch, any Error>] = []
    private(set) var cursors: [String?] = []

    init() {
        (events, output) = AsyncStream.makeStream(of: IMEvent.self)
    }

    func enqueue(_ responses: Result<IMBatch, any Error>...) { pages += responses }
    func connect() {}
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

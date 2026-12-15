import Foundation
import GRDB
import Testing
@testable import Demo

/// 故意保留事件出口和未完成请求，模拟 SDK 在断开之后才交付结果。
private actor AccountProvider: IMProvider, IMAuthentication {
    nonisolated let capabilities: IMCapabilities = [.idempotentSend]
    nonisolated let events: AsyncStream<IMEvent>
    nonisolated let output: AsyncStream<IMEvent>.Continuation
    private(set) var connections = 0
    private(set) var disconnects = 0
    private(set) var logins: [String] = []
    private(set) var logouts = 0
    private var pending: CheckedContinuation<Void, Never>?
    private(set) var requests: [IMSendRequest] = []

    init() { (events, output) = AsyncStream.makeStream(of: IMEvent.self) }

    func login(account: String, credential: Data) throws {
        guard !credential.isEmpty else { throw IMFailure.rejected }
        logins.append(account)
    }
    func refreshCredential() {}
    func logout() { logouts += 1 }
    func connect() { connections += 1 }
    func disconnect() { disconnects += 1 }
    func lookup(clientID: String) -> IMEnvelope? { nil }
    func changes(after cursor: String?, limit: Int) -> IMBatch { .init(messages: [], cursor: cursor) }

    func send(_ request: IMSendRequest) async -> IMEnvelope {
        requests.append(request)
        await withCheckedContinuation { pending = $0 }
        return IMEnvelope(request: request, serverID: "late", sequence: 1, time: request.time)
    }

    func release() {
        pending?.resume()
        pending = nil
    }
}

struct ChatAccountTests {
    /// 确认返回前结束登录。旧任务保留原尝试标识，交给下一次登录按适配器能力恢复。
    @Test func delayedConfirmationCannotFinishAfterStop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = AccountProvider()
        let db = try ChatDatabase(account: "a", root: root)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        try await service.repository.enqueue([.text("等待确认")], to: "alex")
        let drain = Task { try await service.drain() }
        for _ in 0..<500 where await provider.requests.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await provider.requests.count == 1)
        await service.stop()
        await provider.release()
        try await drain.value
        let queued = try await db.pool.read {
            try Int.fetchOne($0, sql: "SELECT count(*) FROM pending_job WHERE job_type=1 AND status=1")
        }
        #expect(queued == 1)
        var updates = await service.typingUpdates().makeAsyncIterator()
        #expect(await updates.next() == nil)
    }

    /// 已退出的引用即使仍被旧页面持有，也不能重新启动服务或修改发件队列。
    @Test func stoppedServiceRejectsWork() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = AccountProvider()
        let db = try ChatDatabase(account: "a", root: root)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        try await service.start()
        await service.stop()
        await service.stop()
        await #expect(throws: CancellationError.self) { try await service.reconnect() }
        await #expect(throws: CancellationError.self) { try await service.start() }
        await #expect(throws: CancellationError.self) { try await service.synchronize() }
        await #expect(throws: CancellationError.self) { try await service.retry("old") }
        await #expect(throws: CancellationError.self) { try await service.send([.text("迟到")], to: "alex") }
        await provider.release()
        #expect(await provider.connections == 1)
        #expect(await provider.disconnects == 1)
        let count = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM message") }
        #expect(count == 0)
    }
}

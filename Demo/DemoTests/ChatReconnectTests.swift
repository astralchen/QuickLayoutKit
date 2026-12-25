import Foundation
import GRDB
import Testing
@testable import Demo

/// 断线恢复必须消费仍在执行的旧请求留下的发件任务。
struct ChatReconnectTests {
    private func withDatabase(_ body: (ChatDatabase) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ChatDatabase(account: "me", root: root)
        defer { try? database.pool.close() }
        try await body(database)
        try await database.verifyRecoveryIntegrity()
    }

    private func waitUntil(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<500 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw URLError(.timedOut)
    }

    /// 首条发送等待期间已被删除或由推送确认。迟到的离线错误不应截断同批后续发送。
    @Test(arguments: [false, true]) func obsoleteOfflineResultKeepsNextSend(deleted: Bool) async throws {
        try await withDatabase { db in
            let gate = InterruptedSendProvider(stillOffline: false)
            let service = ChatService(database: db, provider: gate)
            try await service.start()
            let repo = service.repository
            try await repo.enqueue([.text("首条"), .text("后续")], to: "a", lastClientID: "next")
            let sending = Task { try await service.drain() }
            try await waitUntil { await gate.blocked }
            defer { await gate.resume() }
            let request = try #require(await gate.requests.first)
            let first = try #require(try await repo.page("a").messages.first)
            if deleted {
                try await repo.delete(in: "a", localID: first.id)
            } else {
                try await repo.receipt(conversation: "a", clientID: request.clientID, read: true)
                #expect(try await repo.page("a").messages.first?.deliveryState == .sending)
                try await repo.merge([.init(request: request, serverID: "first", sequence: nil, time: request.time)])
            }
            try await repo.receipt(conversation: "a", clientID: request.clientID, read: false)
            await gate.resume()
            try await sending.value
            #expect(await gate.clients == [request.clientID, "next"])
            let messages = try await repo.page("a").messages
            #expect(messages.count == (deleted ? 1 : 2))
            if !deleted { #expect(messages.first?.deliveryState == .read) }
            #expect(messages.last?.deliveryState == nil)
            let pending = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM pending_job WHERE job_type=1") }
            #expect(pending == 0)
            await service.stop()
        }
    }

    // 重连已经完成补拉，但上次网络请求此时才返回离线。
    @Test(arguments: [false, true]) func reconnectDuringSend(stillOffline: Bool) async throws {
        try await withDatabase { db async throws in
            let gate = InterruptedSendProvider(stillOffline: stillOffline)
            let service = ChatService(database: db, provider: gate)
            try await service.start()
            _ = try await service.send([.text("重连")], to: "a")
            try await waitUntil { await gate.blocked }
            await service.disconnect()
            let recovery = Task { try await service.reconnect() }
            try await waitUntil { await service.recoveryGeneration == 1 }
            await gate.resume()
            try await recovery.value
            let clients = await gate.clients
            #expect(clients.count == 2)
            #expect(Set(clients).count == 1)
            #expect(try await db.pool.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM pending_job WHERE job_type=1") } == (stillOffline ? 1 : 0))
            await service.stop()
        }
    }
}

private actor InterruptedSendProvider: IMProvider {
    nonisolated let capabilities: IMCapabilities = []
    nonisolated let events = AsyncStream<IMEvent> { _ in }
    private var saved: CheckedContinuation<Void, Never>?
    private let stillOffline: Bool
    private(set) var requests: [IMSendRequest] = []
    var clients: [String] { requests.map(\.clientID) }

    init(stillOffline: Bool) { self.stillOffline = stillOffline }
    var blocked: Bool { saved != nil }
    func resume() { saved?.resume(); saved = nil }
    func connect() {}
    func disconnect() {}
    func lookup(clientID: String) throws -> IMEnvelope? { throw IMFailure.unsupported }
    func changes(after cursor: String?, limit: Int) -> IMBatch {
        return .init(messages: [], cursor: cursor)
    }
    func send(_ request: IMSendRequest) async throws -> IMEnvelope {
        requests.append(request)
        if requests.count == 1 {
            await withCheckedContinuation { saved = $0 }
            throw IMFailure.offline
        }
        if stillOffline { throw IMFailure.offline }
        return IMEnvelope(request: request, serverID: "server", sequence: nil, time: request.time)
    }
}

private actor MockDelayGate {
    private var saved: CheckedContinuation<Void, Never>?
    private(set) var calls = 0
    var blocked: Bool { saved != nil }
    func resume() { saved?.resume(); saved = nil }
    func delay() async {
        calls += 1
        if calls == 1 { await withCheckedContinuation { saved = $0 } }
    }
}

extension ChatReconnectTests {
    // 使用仓库默认模拟实现，只控制首发延迟。对照组在旧请求退出后才发起重连。
    @Test(arguments: [true, false]) func mockReconnect(overlap: Bool) async throws {
        try await withDatabase { db async throws in
            let gate = MockDelayGate()
            let mock = try MockIMProvider(autoReply: false, delay: { _ in await gate.delay() })
            let service = ChatService(database: db, provider: mock)
            try await service.start()
            _ = try await service.repository.enqueue([.text("重连"), .text("下一条")], to: "a", lastClientID: "test-send")
            let sending = Task { try await service.drain() }
            try await waitUntil { await gate.blocked }
            await service.disconnect()
            if !overlap {
                await gate.resume()
                try await sending.value
            }
            let recovery = Task { try await service.reconnect() }
            if overlap {
                try await waitUntil { await service.recoveryGeneration == 1 }
                await gate.resume()
            }
            try await recovery.value
            try await sending.value
            #expect(await gate.calls == 3)
            let page = try await mock.changes(after: nil, limit: 10)
            #expect(page.messages.map { $0.request.body } == [.text("重连"), .text("下一条")])
            let confirmed = try await mock.lookup(clientID: "test-send")
            #expect(confirmed != nil)
            #expect(try await db.pool.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM pending_job WHERE job_type=1") } == 0)
            await service.stop()
        }
    }
}

@available(iOS 26.0, *)
extension ChatService {
    /// 在服务自身的执行器上立即进入重连，直到它挂起后才允许测试释放旧发送。
    func beginRecovery() -> Task<Void, Error> {
        Task.immediate { try await self.reconnect() }
    }
}

extension ChatReconnectTests {
    /// 暂停的是重连恢复中的首发。对照组等上轮恢复退出后再重连。
    @Test(arguments: [false, true]) func reconnectDuringRecovery(overlap: Bool) async throws {
        guard #available(iOS 26.0, *) else { return }
        try await withDatabase { db async throws in
            let gate = MockDelayGate()
            let mock = try MockIMProvider(autoReply: false, delay: { _ in await gate.delay() })
            let service = ChatService(database: db, provider: mock)
            try await service.start()
            await service.disconnect()
            _ = try await service.repository.enqueue([.text("恢复"), .text("后续")], to: "a", lastClientID: "next")
            let first = await service.beginRecovery()
            try await waitUntil { await gate.blocked }
            await service.disconnect()
            if !overlap {
                await gate.resume()
                try await first.value
            }
            let second = await service.beginRecovery()
            if overlap { await gate.resume() }
            try await first.value
            try await second.value
            #expect(await service.connection == .online)
            #expect(await gate.calls == 3)
            let pending = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM pending_job WHERE job_type=1") }
            #expect(pending == 0)
            let page = try await mock.changes(after: nil, limit: 10)
            #expect(page.messages.map { $0.request.body } == [.text("恢复"), .text("后续")])
            await service.stop()
        }
    }
}

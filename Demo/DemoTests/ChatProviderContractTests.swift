import Foundation
import GRDB
import Testing
@testable import Demo

/// 仅有发送和补拉能力的替代实现，用于检查业务层是否隐式依赖模拟服务的专有能力。
private actor LimitedProvider: IMProvider {
    nonisolated let capabilities: IMCapabilities = []
    nonisolated let events: AsyncStream<IMEvent>
    nonisolated let output: AsyncStream<IMEvent>.Continuation
    private(set) var requests: [IMSendRequest] = []
    private var available = false

    init() { (events, output) = AsyncStream.makeStream(of: IMEvent.self) }

    func connect() {}
    func disconnect() { output.finish() }
    func send(_ request: IMSendRequest) throws -> IMEnvelope {
        requests.append(request)
        throw IMFailure.unknownResult
    }

    func lookup(clientID: String) throws -> IMEnvelope? {
        Issue.record("未声明查询能力时不应发起单条查询")
        throw IMFailure.unsupported
    }

    func publishConfirmation() { available = true }

    func changes(after cursor: String?, limit: Int) -> IMBatch {
        guard available, cursor == nil, let request = requests.first else { return .init(messages: [], cursor: cursor) }
        return .init(messages: [.init(request: request, serverID: "remote", sequence: nil, time: request.time)], cursor: "first")
    }
}

struct ChatProviderContractTests {
    /// 未声明幂等和查询能力时，等待同步结果。即使点了重试也不向后台发送第二份。
    @MainActor @Test func reconcileUnknownResultWithoutSequence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = LimitedProvider()
        let environment = ChatEnvironment(account: "me", root: root, transport: provider)
        let service = try await environment.service.value
        let repo = service.repository
        let ids = try await repo.enqueue([.text("仅发一次")], to: "a")
        try await service.drain()
        do {
            try await service.retry(ids[0])
            Issue.record("应等待补拉")
        } catch IMFailure.unknownResult {}
        await provider.publishConfirmation()
        try await service.synchronize()
        try await service.retry(ids[0])
        let requests = await provider.requests
        #expect(requests.count == 1)
        let page = try await repo.page("a")
        #expect(page.messages.count == 1)
        #expect(page.messages.first?.deliveryState == nil)
        try await repo.database.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
            #expect(try String.fetchOne(db, sql: "SELECT server_msg_id FROM message") == "remote")
        }
        await service.stop()
    }

    /// 多窗口共享输入事件，断线立即清掉临时状态，不写入主库。
    @Test func typingIsSharedAndClearedOnDisconnect() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = LimitedProvider()
        let db = try ChatDatabase(account: "me", root: root)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        var first = await service.typingUpdates().makeAsyncIterator()
        let initial = await first.next()
        #expect(initial == [])
        provider.output.yield(.typing(conversation: "a", active: true))
        let active = await first.next()
        #expect(active == ["a"])
        var second = await service.typingUpdates().makeAsyncIterator()
        let secondActive = await second.next()
        #expect(secondActive == active)
        provider.output.yield(.connection(false))
        let cleared = await second.next()
        #expect(cleared == [])
        await service.stop()
    }
}

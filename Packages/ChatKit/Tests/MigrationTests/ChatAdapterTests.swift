@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


/// 每个用例使用隔离根目录，所有账号和凭证都是本地测试值。
struct ChatAdapterTests {
    private let ticket = Data([1, 2, 3])
    private func directory(_ account: String = "me") throws -> MockIMDirectory {
        try .init(account: account, user: "external-" + account, peers: ["alex": "contact-7", "lin": "contact-9"])
    }

    private func request(_ id: String = "first", text: String = "消息", account: String = "me") -> IMSendRequest {
        .init(conversation: "alex", sender: account, clientID: id, body: .text(text), time: 100)
    }

    @Test func serverValidatesWireFormatAndIdempotency() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let remote = try MockRemoteIMProvider(account: "me", root: root)
        await remote.connect()
        await #expect(throws: IMFailure.invalidContent) {
            try await MockServerAPI.receive(Data([0]), remote: remote)
        }
        let wrong = MockServerAPI.Submission(idempotencyKey: "other", message: request())
        let encoded = try JSONEncoder().encode(wrong)
        await #expect(throws: IMFailure.identityConflict) {
            try await MockServerAPI.receive(encoded, remote: remote)
        }
        let forged = MockServerAPI.Submission(idempotencyKey: "first", message: request(account: "other"))
        let data = try JSONEncoder().encode(forged)
        await #expect(throws: IMFailure.rejected) { try await MockServerAPI.receive(data, remote: remote) }
        #expect(try await remote.lookup(clientID: "first") == nil)
        await remote.disconnect()
    }

    @Test func serverRecoversLostAckAndPagesHistory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let adapter = try MockServerIM(root: root, directory: directory(), credential: ticket)
        #expect(adapter.availableCapabilities == [.authentication, .lookup, .idempotentSend, .history,
                                                   .continuousSequence, .receipts, .mediaTransfer])
        try await adapter.login(account: "me", credential: ticket)
        try await adapter.connect()
        await adapter.failNextSend(.responseTimeout)
        await #expect(throws: IMFailure.unknownResult) { try await adapter.send(request()) }
        let first = try #require(try await adapter.lookup(clientID: "first"))
        #expect(first.request == request())
        #expect(try await adapter.send(request()) == first)
        await #expect(throws: IMFailure.identityConflict) { try await adapter.send(request(text: "冲突")) }
        let second = try await adapter.send(request("second"))
        #expect(first.sequence == 1)
        #expect(second.sequence == 2)
        let page = try await adapter.history(conversation: "alex", before: nil, limit: 1)
        #expect(page.messages == [second])
        let cursor = try #require(page.cursor)
        let previous = try await adapter.history(conversation: "alex", before: cursor, limit: 2)
        #expect(previous.messages == [first])
        #expect(previous.cursor == nil)
        #expect(try await adapter.changes(after: nil, limit: 10).messages == [first, second])
        await adapter.logout()
    }

    /// 使用模拟端的入站回复作为已读锚点，只有所属会话能上报，重复上报不会重复产生回执。
    @Test func serverMapsIncomingMessageAndOwnRead() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let adapter = try MockServerIM(root: root, directory: directory(), credential: ticket, autoReply: true)
        try await adapter.login(account: "me", credential: ticket)
        try await adapter.connect()
        _ = try await adapter.send(request())
        var reply: IMEnvelope?
        for _ in 0..<500 {
            let page = try await adapter.changes(after: nil, limit: 5)
            if page.messages.count == 2 { reply = page.messages.last; break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let incoming = try #require(reply)
        #expect(incoming.request.sender == "alex")
        #expect(incoming.request.conversation == "alex")
        await #expect(throws: IMFailure.identityConflict) {
            try await adapter.markRead(conversation: "lin", through: incoming.serverID)
        }
        for _ in 0..<2 { try await adapter.markRead(conversation: "alex", through: incoming.serverID) }
        let receipts = try await adapter.receipts(after: nil, limit: 10)
        let own = receipts.receipts.filter { $0.kind == .ownRead }
        #expect(own.count == 1)
        #expect(own.first?.serverID == incoming.serverID)
        #expect(receipts.receipts.allSatisfy { $0.conversation == "alex" })
        #expect(try await adapter.receipts(after: receipts.cursor, limit: 10).receipts.isEmpty)
        await adapter.logout()
    }

    /// 同一个业务账号与客户端消息 ID 可以出现在两个后台，不能复用窗口、媒体目录或同步进度。
    @MainActor @Test func switchesBackendsWithoutSharingState() async throws {
        try await Task(priority: .userInitiated) { @MainActor in try await verifySwitch() }.value
    }

    @MainActor private func verifySwitch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession(root: root.appendingPathComponent("client"))
        let vendor = try MockVendorIM(root: root, directory: directory(), credential: ticket)
        let first = try await session.login(account: "me", transport: vendor, credential: ticket)
        let a = try await first.service.value
        _ = try await a.repository.enqueue([.text("第三方消息")], to: "alex", lastClientID: "same")
        try await a.drain()
        try await a.synchronize()
        #expect(try await a.repository.messageCursor() != nil)
        let server = try MockServerIM(root: root, directory: directory(), credential: ticket)
        let second = try await session.login(account: "me", transport: server, credential: ticket)
        let b = try await second.service.value
        #expect(first !== second)
        #expect(first.wallpapers != second.wallpapers)
        #expect(a.repository.database.directory != b.repository.database.directory)
        #expect(try await b.repository.messageCursor() == nil)
        #expect(try await b.repository.page("alex").messages.isEmpty)
        await #expect(throws: CancellationError.self) { try await a.reconnect() }
        await server.failNextSend(.responseTimeout)
        let ids = try await b.repository.enqueue([.text("自建消息")], to: "alex", lastClientID: "same")
        try await b.drain()
        let id = try #require(ids.first)
        #expect(try await b.repository.sendIssue(id) == nil)
        #expect(try await server.lookup(clientID: "same")?.request.body == .text("自建消息"))
        let other = try MockServerIM(root: root, directory: directory("other"), credential: ticket)
        let third = try await session.login(account: "other", transport: other, credential: ticket)
        let c = try await third.service.value
        #expect(try await other.lookup(clientID: "same") == nil)
        #expect(try await c.repository.page("alex").messages.isEmpty)
        let restored = try MockVendorIM(root: root, directory: directory(), credential: ticket)
        let last = try await session.login(account: "me", transport: restored, credential: ticket)
        let d = try await last.service.value
        #expect(last.wallpapers == first.wallpapers)
        let page = try await d.repository.page("alex")
        #expect(page.messages.map(\.content) == [.userText("第三方消息")])
        try await d.repository.database.verifyRecoveryIntegrity()
        await session.logout()
    }

    @MainActor @Test func rotatedCredentialAndRevocationAreSessionBound() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession(root: root)
        let adapter = try MockServerIM(root: root, directory: directory(), credential: ticket) { old in
            if old == ticket { return Data([4]) }
            if old == Data([4]) { return Data([5]) }
            throw IMFailure.rejected
        }
        let current = try await session.login(account: "me", transport: adapter, credential: ticket)
        try await session.refreshCredential()
        try await session.refreshCredential()
        #expect(session.current === current)
        let bad = try MockServerIM(root: root, directory: directory("other"), credential: ticket)
        do {
            try await session.login(account: "me", transport: bad, credential: ticket)
            Issue.record("不能把其他账号的适配器绑定到当前登录")
        } catch IMFailure.rejected {}
        #expect(session.current === current)
        await adapter.failNextSend(.unauthorized)
        await #expect(throws: IMFailure.rejected) { try await adapter.send(request()) }
        for _ in 0..<500 where session.current != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(session.current == nil)
        await session.logout()
        await #expect(throws: IMFailure.rejected) { try await adapter.connect() }
    }

    /// 对两个适配器执行相同的离线、重连、媒体接收与增量去重检查。
    @Test(arguments: [false, true]) func mediaSurvivesOfflineAndReplaysOnce(selfHosted: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func makeAdapter() throws -> any IMProvider & IMAuthentication {
            if selfHosted { return try MockServerIM(root: root, directory: directory(), credential: ticket) }
            return try MockVendorIM(root: root, directory: directory(), credential: ticket)
        }
        let db = try ChatDatabase(account: "me", root: root.appendingPathComponent("sender"))
        defer { try? db.pool.close() }
        let adapter = try makeAdapter()
        try await adapter.login(account: "me", credential: ticket)
        let service = ChatService(database: db, provider: adapter)
        try await service.start()
        await service.disconnect()
        let source = root.appendingPathComponent("sample.pdf")
        let original = Data([0, 1, 2, 3])
        try original.write(to: source)
        let file = FileAttachment(id: UUID(), fileURL: source, displayName: "附件.pdf",
                                  typeIdentifier: "com.adobe.pdf", byteCount: 4)
        try await ChatMediaStorage(database: db).prepare([.attachment(.file(file))]) { bodies in
            try await service.repository.enqueue(bodies, to: "alex", lastClientID: "file")
        }
        try await service.drain()
        let pending = try await db.pool.read { try String.fetchOne($0, sql: "SELECT ref_id FROM pending_job WHERE job_type=1") }
        let id = try #require(pending)
        #expect(try await service.repository.sendIssue(id) == .offline)
        try await service.reconnect()
        #expect(try await service.repository.sendIssue(id) == nil)
        #expect(try await adapter.changes(after: nil, limit: 10).messages.count == 1)
        await service.stop()
        let receiver = try makeAdapter()
        try await receiver.login(account: "me", credential: ticket)
        let other = try ChatDatabase(account: "me", root: root.appendingPathComponent("receiver"))
        defer { try? other.pool.close() }
        let client = ChatService(database: other, provider: receiver)
        try await client.start()
        try await client.synchronize()
        let page = try await client.repository.page("alex")
        #expect(page.messages.count == 1)
        guard case .attachment(.file(let received)) = page.messages.first?.content else { throw IMFailure.invalidContent }
        #expect(received.fileURL != source)
        #expect(try Data(contentsOf: received.fileURL) == original)
        await client.stop()
        try await db.verifyRecoveryIntegrity()
        try await other.verifyRecoveryIntegrity()
    }

    @Test func serverFailuresBeforeCommitLeaveNoMessage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let adapter = try MockServerIM(root: root, directory: directory(), credential: ticket)
        try await adapter.login(account: "me", credential: ticket)
        try await adapter.connect()
        let failures: [(MockServerAPI.Fault, IMFailure)] = [
            (.offline, .offline), (.forbidden, .rejected), (.conflict, .identityConflict), (.malformed, .invalidContent)
        ]
        for (fault, expected) in failures {
            await adapter.failNextSend(fault)
            await #expect(throws: expected) { try await adapter.send(request()) }
            #expect(try await adapter.lookup(clientID: "first") == nil)
        }
        await adapter.logout()
    }

    @Test func vendorMapsContactsAndRejectsUnknownIdentities() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let mapping = try directory()
        #expect(throws: IMFailure.invalidContent) {
            try MockIMDirectory(account: "me", user: "u", peers: ["alex": "dup", "lin": "dup"])
        }
        let wire = try mapping.outgoing(request())
        #expect(wire.sender == "external-me")
        #expect(wire.conversation == "contact-7")
        let foreign = IMSendRequest(conversation: wire.conversation, sender: "contact-9", clientID: "x",
                                    body: .text("未知发件人"), time: 1)
        #expect(throws: IMFailure.identityConflict) {
            try mapping.incoming(.init(request: foreign, serverID: "s", sequence: 1, time: 2), ordered: false)
        }
        let adapter = try MockVendorIM(root: root, directory: mapping, credential: ticket)
        #expect(adapter.availableCapabilities == [.authentication, .mediaTransfer])
        await #expect(throws: IMFailure.rejected) { try await adapter.connect() }
        await #expect(throws: IMFailure.rejected) { try await adapter.login(account: "other", credential: ticket) }
        await #expect(throws: IMFailure.rejected) { try await adapter.login(account: "me", credential: Data([0])) }
        try await adapter.login(account: "me", credential: ticket)
        try await adapter.connect()
        await #expect(throws: IMFailure.rejected) { try await adapter.send(request(account: "other")) }
        let unmapped = IMSendRequest(conversation: "unknown", sender: "me", clientID: "x", body: .text("未映射"), time: 1)
        await #expect(throws: IMFailure.rejected) { try await adapter.send(unmapped) }
        let item = try await adapter.send(request())
        #expect(item.request == request())
        #expect(item.sequence == nil)
        #expect(try await adapter.changes(after: nil, limit: 10).messages == [item])
        await #expect(throws: IMFailure.unsupported) { try await adapter.lookup(clientID: "first") }
        await adapter.logout()
        await #expect(throws: IMFailure.rejected) { try await adapter.connect() }
    }

    @Test func vendorConvertsFailuresAndRevokesAccess() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let adapter = try MockVendorIM(root: root, directory: directory(), credential: ticket)
        try await adapter.login(account: "me", credential: ticket)
        try await adapter.connect()
        let failures: [(MockVendorSDK.Fault, IMFailure)] = [
            (.disconnected, .offline), (.forbidden, .rejected), (.invalidMessage, .invalidContent),
            (.unsupportedType, .unsupported)
        ]
        for (fault, expected) in failures {
            await adapter.failNextSend(fault)
            await #expect(throws: expected) { try await adapter.send(request()) }
        }
        #expect(try await adapter.changes(after: nil, limit: 10).messages.isEmpty)
        await adapter.failNextSend(.tokenRevoked)
        await #expect(throws: IMFailure.rejected) { try await adapter.send(request()) }
        await #expect(throws: IMFailure.rejected) { try await adapter.changes(after: nil, limit: 10) }
        await adapter.logout()
    }

    /// 厂商未承诺幂等和查询时，丢失确认后只能通过增量页核对，不能擅自重发。
    @Test func vendorLostConfirmationIsResolvedByDelta() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let adapter = try MockVendorIM(root: root, directory: directory(), credential: ticket)
        try await adapter.login(account: "me", credential: ticket)
        let service = ChatService(database: db, provider: adapter)
        try await service.start()
        await adapter.failNextSend(.ackTimeout)
        let ids = try await service.repository.enqueue([.text("原消息")], to: "alex", lastClientID: "first")
        let id = try #require(ids.first)
        try await service.drain()
        #expect(try await service.repository.sendIssue(id) == .unknownResult)
        try await service.synchronize()
        #expect(try await service.repository.sendIssue(id) == nil)
        #expect(try await service.repository.page("alex").messages.count == 1)
        #expect(try await adapter.changes(after: nil, limit: 10).messages.count == 1)
        await service.stop()
        try await db.verifyRecoveryIntegrity()
    }
}

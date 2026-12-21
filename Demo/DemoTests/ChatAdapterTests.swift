import Foundation
import GRDB
import Testing
@testable import Demo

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

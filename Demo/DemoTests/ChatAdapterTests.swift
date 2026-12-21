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

import Foundation
import GRDB
import Testing
@testable import Demo

/// 本人的阅读位置、手动未读提醒和对方回执分别验证，避免把三种状态混用。
struct ChatReceiptTests {
    private func withDatabase(_ body: (ChatDatabase) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ChatDatabase(account: "me", root: root)
        defer { try? database.pool.close() }
        try await body(database)
        try await database.verifyRecoveryIntegrity()
    }

    private func item(_ n: Int64, outgoing: Bool = false, conversation: String = "a") -> IMEnvelope {
        let request = IMSendRequest(conversation: conversation, sender: outgoing ? "me" : conversation,
                                    clientID: "\(conversation)-\(n)", body: .text("消息\(n)"), time: n)
        return IMEnvelope(request: request, serverID: "s\(n)", sequence: n, time: n)
    }

    private func unread(_ db: ChatDatabase, _ conversation: String = "a") async throws -> Int? {
        try await db.pool.read {
            try Int.fetchOne($0, sql: "SELECT unread_count FROM conversation WHERE conversation_id=?", arguments: [conversation])
        }
    }

    private func waitUntil(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<500 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw URLError(.timedOut)
    }

    @Test func bothReadEntrancesReportOnlyIncomingServerIdentity() async throws {
        try await withDatabase { db async throws in
            let log = db.directory.appendingPathComponent("mock.db")
            let mock = try MockIMProvider(logURL: log, autoReply: false, delay: { _ in })
            let service = ChatService(database: db, provider: mock)
            try await service.start()
            let one = try await mock.send(item(1).request)
            let own = try await mock.send(item(2, outgoing: true).request)
            try await service.synchronize()
            let page = try await service.repository.page("a")
            try #require(page.messages.count == 2)
            try await service.markRead("a", through: page.messages[1].id)
            #expect(try await unread(db) == 1)
            try await service.markRead("a", through: page.messages[0].id)
            try await waitUntil { try await service.repository.pendingReads().isEmpty }
            let server = try DatabaseQueue(path: log.path)
            let first = try await server.read { try String.fetchOne($0, sql: "SELECT server_id FROM read_position") }
            #expect(first == one.serverID)
            let three = try await mock.send(item(3).request)
            try await service.synchronize()
            try await service.update("a", preferences: nil, manualUnread: false)
            try await waitUntil { try await service.repository.pendingReads().isEmpty }
            try await mock.markRead(conversation: "a", through: one.serverID)
            await #expect(throws: IMFailure.identityConflict) { try await mock.markRead(conversation: "b", through: three.serverID) }
            await #expect(throws: IMFailure.identityConflict) { try await mock.markRead(conversation: "a", through: own.serverID) }
            let last = try await server.read { try String.fetchOne($0, sql: "SELECT server_id FROM read_position") }
            #expect(last == three.serverID)
            #expect(try await unread(db) == 0)
            await service.stop()
        }
    }

    @Test func localReadAndPeerReceiptAreIndependent() async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            try await repo.merge([item(1), item(2, outgoing: true), item(3)])
            let page = try await repo.page("a")
            try #require(page.messages.count == 3)
            try await repo.markRead("a", through: page.messages[0].id)
            #expect(try await unread(db) == 2)
            try await repo.receipt(conversation: "a", clientID: "a-2", read: true)
            #expect(try await unread(db) == 2)
            try await repo.markRead("a", through: page.messages[2].id)
            #expect(try await unread(db) == 0)
            let result = try await repo.page("a")
            #expect(result.messages[1].deliveryState == .read)
        }
    }

    @Test func manualReminderDoesNotRestoreUnreadMessages() async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            try await repo.merge([item(1), item(2)])
            try await repo.update("a", preferences: nil, manualUnread: false)
            try await repo.update("a", preferences: nil, manualUnread: true)
            #expect(try await unread(db) == 0)
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT manual_unread FROM conversation_local_state") == 1)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE read_status=1") == 2)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt") == 0)
            }
        }
    }
}

import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatRecoveryTests {
    private func incoming(_ sequence: Int64, reply: String? = nil) -> IMEnvelope {
        let request = IMSendRequest(conversation: "a", sender: "a", clientID: "c\(sequence)", body: .text("来信"),
                                    time: sequence, automaticReplyTo: reply)
        return IMEnvelope(request: request, serverID: "s\(sequence)", sequence: sequence, time: sequence)
    }

    /// 区分单条删除、清空记录和移除整个会话，检查未读、摘要、设置和旧编辑版本。
    @Test func clearAndRemoveDefendAgainstReplay() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        let drafts = ChatDraftRepository(database: db)
        let draft = ChatDraftSnapshot(conversationID: "a", segments: [.text("草稿")])
        let revision = try await drafts.save(draft, expected: 0)
        try await repo.update("a", preferences: .init(alias: "朋友", pinned: true), manualUnread: true)
        try await repo.merge([incoming(1), incoming(3)])
        let page = try await repo.page("a")
        let last = try #require(page.messages.last)
        try await repo.delete(in: "a", localID: last.id)
        try await repo.merge([incoming(3)])
        var inbox = repo.inbox().makeAsyncIterator()
        let before = try await inbox.next()?.first
        #expect(before?.unread == 1)
        #expect(before?.last?.id == page.messages.first?.id)
        try await repo.delete(in: "a")
        try await repo.merge([incoming(2), incoming(3)], cursor: "3")
        var cleared = repo.inbox().makeAsyncIterator()
        let after = try await cleared.next()?.first
        #expect(after?.unread == 0)
        #expect(after?.manualUnread == false)
        #expect(after?.last == nil)
        #expect(after?.preferences.pinned == true)
        #expect(after?.draft?.segments == draft.segments)
        try await repo.delete(in: "a", removeConversation: true)
        await #expect(throws: IMFailure.identityConflict) { try await drafts.save(draft, expected: revision) }
        var hidden = repo.inbox().makeAsyncIterator()
        let empty = try await hidden.next()
        #expect(empty == [])
        try await repo.merge([incoming(4), incoming(4)])
        var restored = repo.inbox().makeAsyncIterator()
        let new = try await restored.next()?.first
        #expect(new?.preferences.alias == "")
        #expect(new?.draft == nil)
        #expect(new?.unread == 1)
    }

    /// 模拟用户在等待确认时删除消息，之后到达的确认、回执和自动回复都不能再产生内容。
    @Test func lateConfirmationReceiptAndReplyDoNotResurrect() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("删除")], to: "a")
        let client = try await db.pool.read { try String.fetchOne($0, sql: "SELECT client_msg_id FROM message") }
        let request = IMSendRequest(conversation: "a", sender: "me", clientID: try #require(client), body: .text("删除"), time: 1)
        let page = try await repo.page("a")
        try await repo.delete(in: "a", localID: try #require(page.messages.first).id)
        try await repo.merge([.init(request: request, serverID: "s1", sequence: 1, time: 1),
                              incoming(2, reply: request.clientID)], cursor: "2")
        try await repo.receipt(conversation: "a", clientID: request.clientID, read: true)
        try await db.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_text") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE is_deleted=0") == 0)
            #expect(try String.fetchOne(db, sql: "SELECT cursor FROM sync_checkpoint") == "2")
        }
    }

    /// 进程退出时一批消息正在发送。重开后先补拉，再用原身份重放仍未确认的任务。
    @Test func interruptedQueueResumesWithStableIdentities() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        try await ChatMessageRepository(database: db).enqueue([.text("一"), .text("二")], to: "a")
        let ids = try await db.pool.write { db in
            try db.execute(sql: "UPDATE pending_job SET status=1,attempt_id='old' WHERE job_type=1")
            try db.execute(sql: "UPDATE message SET send_status=1")
            return try String.fetchAll(db, sql: "SELECT client_msg_id FROM message ORDER BY local_id")
        }
        let reopened = try ChatDatabase(account: "me", root: root)
        let mock = try MockIMProvider(autoReply: false, delay: { _ in })
        let service = ChatService(database: reopened, provider: mock)
        try await service.start()
        try await service.synchronize()
        try await service.synchronize()
        let batch = try await mock.changes(after: nil, limit: 10)
        #expect(batch.messages.map(\.request.clientID) == ids)
        try await reopened.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE send_status=2") == 2)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
        }
        await service.stop()
    }
}

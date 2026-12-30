@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


/// 所有测试独占账号目录，模拟服务的日志与客户端数据库分别创建。
struct ChatServiceTests {
    /// 上传进度与远端资源映射必须一起提交，资源冲突或过期尝试都不能污染下一次重试。
    @Test func uploadProgressRollsBackWithResourceConflict() async throws {
        try await run { db in
            let repo = ChatMessageRepository(database: db)
            let name = UUID().uuidString + ".m4a"
            let audio = AudioAttachment(fileURL: try #require(URL(string: name)), duration: 1, waveform: [])
            try await repo.enqueue([IMAttachmentCodec.encode(.audio(audio))], to: "a")
            let first = try #require(try await repo.claimNextSend(requiresUpload: true))
            let progress = ChatUploadProgress(resources: [name: "remote"])
            try await db.pool.write { db in
                try db.execute(sql: "UPDATE media_resource SET local_path='other' WHERE media_id=?", arguments: [name])
            }
            await #expect(throws: IMFailure.identityConflict) {
                try await repo.saveUploadProgress(progress, for: first, resource: name)
            }
            #expect(try await repo.interruptedSends().first?.upload?.resources.isEmpty == true)
            try await repo.finishSend(first, as: .requeue)
            let next = try #require(try await repo.claimNextSend(requiresUpload: true))
            await #expect(throws: CancellationError.self) {
                try await repo.saveUploadProgress(progress, for: first, resource: name)
            }
            let pending = try #require(try await repo.interruptedSends().first)
            #expect(pending.token == next.token)
            #expect(pending.upload?.resources.isEmpty == true)
        }
    }

    /// 模拟待发链接在重启前损坏。不能把损坏载荷交给后台，也不能阻塞后续有效消息。
    @Test func damagedQueuedAttachmentFailsWithoutBlockingNextSend() async throws {
        try await run { db in
            let mock = try MockIMProvider(autoReply: false, delay: { _ in })
            let service = ChatService(database: db, provider: mock)
            let repo = service.repository
            let link = LinkAttachment(url: try #require(URL(string: "https://example.com")))
            let body = try IMAttachmentCodec.encode(.link(link))
            let ids = try await repo.enqueue([body], to: "a", lastClientID: "broken")
            let id = try #require(ids.first)
            try await db.pool.write { db in
                try db.execute(sql: "UPDATE message_payload SET payload_json='{}' WHERE message_id=?", arguments: [id])
                try #require(db.changesCount == 1)
            }
            try await repo.enqueue([.text("下一条")], to: "a", lastClientID: "next")
            try await service.start(reclaimMedia: true)
            #expect(try await mock.lookup(clientID: "broken") == nil)
            #expect(try await mock.lookup(clientID: "next")?.request.body == .text("下一条"))
            #expect(try await repo.sendIssue(id) == .invalidContent)
            await service.stop()
        }
    }

    /// 菜单打开后确认先到。旧点击应静默失效，仍须拒绝把同一行号交给其他会话。
    @Test func lateRetryAfterConfirmationDoesNothing() async throws {
        try await run { db in
            let mock = try MockIMProvider(autoReply: false, delay: { _ in })
            let service = ChatService(database: db, provider: mock)
            try await service.start()
            let repo = service.repository
            try await repo.enqueue([.text("迟到的确认")], to: "a")
            let attempt = try #require(try await repo.claimNextSend(requiresUpload: false))
            try await repo.finishSend(attempt, as: .unknown, issue: .unknownResult)
            let id = try #require(try await repo.page("a").messages.first?.id)
            let ack = try await mock.send(attempt.request)
            try await repo.merge([ack])
            try await service.retry(id, in: "a")
            await #expect(throws: IMFailure.invalidContent) { try await service.retry(id, in: "b") }
            let batch = try await mock.changes(after: nil, limit: 10)
            #expect(batch.messages == [ack])
            try await db.verifyRecoveryIntegrity()
            await service.stop()
        }
    }

    /// 补拉携带相同身份和不同正文时，整页回滚。真实确认和重复确认仍只能完成同一个任务。
    @Test func confirmationMustMatchStoredRequest() async throws {
        try await run { db in
            let repo = ChatMessageRepository(database: db)
            try await repo.enqueue([.text("原文")], to: "a", lastClientID: "client")
            let attempt = try #require(try await repo.claimNextSend(requiresUpload: false))
            let request = attempt.request
            let valid = IMEnvelope(request: request, serverID: "s", sequence: 1, time: 42)
            let other = IMEnvelope(request: .init(conversation: "b", sender: "b", clientID: "other",
                                                  body: .text("另一条"), time: 1), serverID: "b", sequence: 1, time: 1)
            let changed = IMSendRequest(conversation: "a", sender: "me", clientID: "client",
                                        body: .text("篡改"), time: request.time)
            let invalid = IMEnvelope(request: changed, serverID: "s", sequence: 1, time: 42)
            await #expect(throws: IMFailure.identityConflict) { try await repo.merge([other, invalid], cursor: "bad") }
            #expect(try await repo.messageCursor() == nil)
            #expect(try await repo.page("b").messages.isEmpty)
            #expect(try await repo.interruptedSends().first?.token == attempt.token)
            try await repo.merge([valid, valid], cursor: "ok")
            await #expect(throws: IMFailure.identityConflict) { try await repo.merge([invalid], cursor: "bad") }
            #expect(try await repo.messageCursor() == "ok")
            let page = try await repo.page("a")
            #expect(page.messages.map(\.content) == [.userText("原文")])
            #expect(page.messages.first?.deliveryState == nil)
            try await db.verifyRecoveryIntegrity()
        }
    }

    /// 删除发送后，迟到的确认与模拟回复仍占用服务端序号。不能复活会话，也不能永久阻塞水位。
    @Test func deletedRequestAndReplyRemainInvisibleAcrossReplay() async throws {
        try await run { db in
            let mock = try MockIMProvider(autoReply: false, delay: { _ in })
            let service = ChatService(database: db, provider: mock)
            try await service.start()
            let repo = service.repository
            try await repo.enqueue([.text("将删除")], to: "a", lastClientID: "removed")
            try await repo.delete(in: "a", removeConversation: true)
            _ = try await mock.send(.init(conversation: "a", sender: "me", clientID: "removed",
                                         body: .text("将删除"), time: 1))
            _ = try await mock.send(.init(conversation: "a", sender: "a", clientID: "reply",
                                         body: .text("迟到回复"), time: 2, automaticReplyTo: "removed"))
            try await service.synchronize()
            let history = try await mock.history(conversation: "a", before: nil, limit: 10)
            try await repo.merge(history.messages)
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT last_contiguous_seq FROM conversation_sync_state") == 2)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE is_deleted=0") == 0)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_text") == 0)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
                #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation WHERE is_hidden=1") == 0)
            }
            await service.stop()
        }
    }

    /// 增量检查点已越过缺口时，模拟服务仍需经独立历史接口找回消息。补页不得复活删除项。
    @Test func mockHistoryRepairsSkippedIncrement() async throws {
        try await run { db in
            let mock = try MockIMProvider(autoReply: false, delay: { _ in })
            await mock.connect()
            var sent = [IMEnvelope]()
            for n in 1...4 {
                let request = IMSendRequest(conversation: "a", sender: "a", clientID: "remote-\(n)",
                                            body: .text("来信\(n)"), time: Int64(n))
                sent.append(try await mock.send(request))
            }
            let service = ChatService(database: db, provider: mock)
            let repo = service.repository
            try await repo.merge([sent[0]], cursor: "2")
            try await service.start()
            let page = try await repo.page("a")
            #expect(page.messages.map(\.content) == sent.map { MessageContent.userText($0.request.body.summary) })
            let second = try #require(page.messages.dropFirst().first)
            try await repo.delete(in: "a", localID: second.id)
            let remote = try await mock.history(conversation: "a", before: nil, limit: 2)
            let older = try await mock.history(conversation: "a", before: remote.cursor, limit: 2)
            #expect((remote.messages + older.messages).map(\.sequence) == [4, 3, 2, 1])
            try await repo.merge(older.messages)
            try await service.synchronize()
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT last_contiguous_seq FROM conversation_sync_state") == 4)
                #expect(try String.fetchOne(db, sql: "SELECT cursor FROM sync_checkpoint") == "4")
                #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation") == 3)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE is_deleted=0") == 3)
            }
            await service.stop()
        }
    }

    private func run(_ body: (ChatDatabase) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ChatDatabase(account: "me", root: root)
        defer {
            do { try database.pool.close() }
            catch { Issue.record("关闭测试账号主库失败，错误为 \(error)") }
        }
        try await body(database)
    }

    /// 保留打开的数据库，确认拒绝操作来自服务生命周期，且旧页面无法清空消息或消费未读。
    @Test func stoppedServiceRejectsLateConversationActions() async throws {
        try await run { db in
            let provider = try MockIMProvider(autoReply: false, delay: { _ in })
            let service = ChatService(database: db, provider: provider)
            try await service.start()
            let request = IMSendRequest(conversation: "b", sender: "b", clientID: "late", body: .text("保留"), time: 1)
            try await service.repository.merge([.init(request: request, serverID: "s", sequence: 1, time: 1)])
            let page = try await service.repository.page("b")
            let id = try #require(page.messages.first?.id)
            await service.stop()
            await #expect(throws: CancellationError.self) { try await service.markRead("b", through: id) }
            await #expect(throws: CancellationError.self) { try await service.delete(in: "b", localID: nil) }
            await #expect(throws: CancellationError.self) { try await service.retry(id, in: "b") }
            await #expect(throws: CancellationError.self) {
                try await service.transcribe(id, conversation: "b", attachmentID: UUID(), text: "迟到")
            }
            let rows = try await db.pool.read { try service.repository.loadInbox($0) }
            #expect(rows.first?.last?.id == id)
            #expect(rows.first?.unread == 1)
        }
    }

    /// 领取与重启使用相同的正文和令牌。旧尝试即使晚于重领返回，也不能覆盖当前状态。
    @Test func outboxPreservesAttemptAndRejectsLateFailure() async throws {
        try await run { db in
            let repo = ChatMessageRepository(database: db)
            try await repo.enqueue([.text("待确认")], to: "b")
            let first = try #require(try await repo.claimNextSend(requiresUpload: false))
            let restored = try #require(try await repo.interruptedSends().first)
            #expect(first.request == restored.request)
            #expect(first.token == restored.token)
            try await repo.finishSend(restored, as: .requeue)
            let second = try #require(try await repo.claimNextSend(requiresUpload: false))
            #expect(second.token != first.token)
            try await repo.finishSend(first, as: .failed)
            let active = try await repo.interruptedSends()
            #expect(active.map(\.token) == [second.token])
            try await repo.finishSend(second, as: .unknown)
            await #expect(throws: IMFailure.unknownResult) {
                try await repo.requeue(second.id, idempotent: false)
            }
            try await repo.requeue(second.id, idempotent: true)
            let third = try #require(try await repo.claimNextSend(requiresUpload: false))
            try await repo.finishSend(third, as: .failed)
            try await repo.requeue(third.id, idempotent: false)
            let final = try #require(try await repo.claimNextSend(requiresUpload: false))
            #expect(final.request == first.request)
        }
    }

    @Test func batchRollsBackAndRetryPreservesIdentity() async throws {
        try await run { db in
            let provider = try MockIMProvider(autoReply: false, fault: .reject, delay: { _ in })
            let service = ChatService(database: db, provider: provider)
            let repo = service.repository
            await #expect(throws: IMFailure.invalidContent) {
                try await repo.enqueue([.text("取消整批"), .text("  ")], to: "alex")
            }
            let ids = try await repo.enqueue([.text("第一条"), .rich(.init(runs: [.init("第二条", style: .bold)]))], to: "alex")
            try await service.start()
            let original = try await db.pool.read { db throws -> String? in
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message") == 2)
                #expect(try Int.fetchOne(db, sql: "SELECT send_status FROM message WHERE message_id=?", arguments: [ids[0]]) == 3)
                #expect(try Int.fetchOne(db, sql: "SELECT send_status FROM message WHERE message_id=?", arguments: [ids[1]]) == 2)
                return try String.fetchOne(db, sql: "SELECT client_msg_id FROM message WHERE message_id=?", arguments: [ids[0]])
            }
            try await service.retry(ids[0])
            try await service.retry(ids[0])
            try await service.synchronize()
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE send_status=2") == 2)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
                #expect(try String.fetchOne(db, sql: "SELECT client_msg_id FROM message WHERE message_id=?", arguments: [ids[0]]) == original)
            }
            let remote = try await provider.changes(after: nil, limit: 10)
            #expect(remote.messages.count == 2)
            #expect(remote.messages.first?.request.body == .rich(.init(runs: [.init("第二条", style: .bold)])))
            await service.stop()
        }
    }

    @Test func offlineAndLostConfirmationRecoverWithoutDuplicates() async throws {
        try await run { db in
            let url = db.directory.appendingPathComponent("mock.db")
            let mock = try MockIMProvider(logURL: url, autoReply: false, fault: .loseConfirmation, delay: { _ in })
            let service = ChatService(database: db, provider: mock)
            try await service.start()
            await mock.disconnect()
            try await service.repository.enqueue([.text("保留")], to: "alex")
            try await service.drain()
            let queued = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM pending_job WHERE status=0") }
            #expect(queued == 1)
            try await service.reconnect()
            await service.stop()
            let reopened = try MockIMProvider(logURL: url, autoReply: false, delay: { _ in })
            let resumed = ChatService(database: db, provider: reopened)
            try await resumed.start()
            let batch = try await reopened.changes(after: nil, limit: 10)
            #expect(batch.messages.count == 1)
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE send_status=2") == 1)
                #expect(try String.fetchOne(db, sql: "SELECT cursor FROM sync_checkpoint") == "1")
            }
            await resumed.stop()
        }
    }

    @Test func replayAndConflictingIdentityDoNotCorruptProjection() async throws {
        try await run { db in
            let repo = ChatMessageRepository(database: db)
            func message(_ seq: Int64, client: String) -> IMEnvelope {
                let request = IMSendRequest(conversation: "alex", sender: "alex", clientID: client,
                                            body: .text(client), time: seq)
                return IMEnvelope(request: request, serverID: String(seq), sequence: seq, time: seq)
            }
            try await repo.merge([message(2, client: "B"), message(1, client: "A"), message(2, client: "B")], cursor: "ok")
            await #expect(throws: IMFailure.identityConflict) {
                try await repo.merge([message(3, client: "C"), message(2, client: "A")], cursor: "wrong")
            }
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation") == 2)
                #expect(try String.fetchOne(db, sql: "SELECT last_message_digest FROM conversation") == "B")
                #expect(try String.fetchOne(db, sql: "SELECT cursor FROM sync_checkpoint") == "ok")
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message") == 2)
            }
        }
    }

    @Test func repliesAndReceiptsSurviveWithoutAViewModel() async throws {
        try await run { db in
            let service = ChatService(database: db, provider: try MockIMProvider(delay: { _ in }))
            try await service.start()
            try await service.send([.text("你好")], to: "alex")
            for _ in 0..<200 {
                let count = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM message WHERE direction=2") }
                if count == 1 { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt") == 2)
                #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation") == 1)
                #expect(try Int.fetchOne(db, sql: "SELECT delivery_status FROM message WHERE direction=1") == 2)
                #expect(try String.fetchOne(db, sql: "SELECT localization_key FROM message_text WHERE localization_key IS NOT NULL") == "imessage.reply.1")
            }
            await service.stop()
        }
    }
}

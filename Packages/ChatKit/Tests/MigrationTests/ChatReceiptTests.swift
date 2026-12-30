@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


/// 已读接口可以离线失败，也可在退出后才返回。使用独立事件流，避免依赖自动回复的时序。
private actor ReadTransport: IMProvider, IMReceiptTransport {
    nonisolated let capabilities: IMCapabilities = []
    nonisolated let events: AsyncStream<IMEvent>
    private let output: AsyncStream<IMEvent>.Continuation
    private var failNext = false
    private var pause = false
    private var waiting: CheckedContinuation<Void, Never>?
    private(set) var reports: [String] = []
    var blocked: Bool { waiting != nil }

    init() { (events, output) = AsyncStream.makeStream(of: IMEvent.self) }
    func connect() {}
    func disconnect() {}
    func send(_ request: IMSendRequest) throws -> IMEnvelope { throw IMFailure.unsupported }
    func lookup(clientID: String) throws -> IMEnvelope? { throw IMFailure.unsupported }
    func changes(after cursor: String?, limit: Int) -> IMBatch { .init(messages: [], cursor: cursor) }

    func pauseNext() { pause = true }
    func rejectNext() { failNext = true }
    func resume() { waiting?.resume(); waiting = nil }
    func markRead(conversation: String, through serverID: String) async throws {
        reports.append(conversation + "/" + serverID)
        if failNext { failNext = false; throw IMFailure.offline }
        if pause {
            pause = false
            await withCheckedContinuation { waiting = $0 }
        }
    }
}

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

    @Test func peerReceiptsReplayFromIndependentLog() async throws {
        try await withDatabase { db async throws in
            let log = db.directory.appendingPathComponent("mock.db")
            let sender = try MockIMProvider(logURL: log, delay: { _ in })
            await sender.connect()
            _ = try await sender.send(item(1, outgoing: true).request)
            try await waitUntil { try await sender.changes(after: nil, limit: 10).messages.count == 2 }
            await sender.disconnect()
            // 使用全新事件流，确保首个进程的推送不参与恢复。
            let service = ChatService(database: db, provider: try MockIMProvider(logURL: log))
            try await service.start()
            let repo = service.repository
            try await service.synchronize()
            let page = try await repo.page("a")
            #expect(page.messages.first?.deliveryState == .read)
            #expect(try await unread(db) == 1)
            #expect(await service.lastReceiptError == nil)
            #expect(try await repo.receiptCursor() == "2")
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt") == 2)
            }
            await service.stop()
        }
    }

    @Test func duplicateLateAndInvalidReceipts() async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            let message = item(1, outgoing: true)
            try await repo.merge([message, item(2)], cursor: "messages")
            let read = IMReceipt(conversation: "a", clientID: "a-1", serverID: "s1", kind: .read)
            let bad = IMReceipt(conversation: "a", clientID: "a-1", serverID: "other", kind: .delivered)
            await #expect(throws: IMFailure.identityConflict) { try await repo.applyReceipts([read, bad], cursor: "bad") }
            #expect(try await repo.receiptCursor() == nil)
            #expect(try await repo.page("a").messages.first?.deliveryState == nil)
            try await repo.applyReceipts([read, read], cursor: "read")
            try await repo.receipt(conversation: "a", clientID: "a-1", read: false)
            try await repo.receipt(conversation: "a", clientID: "a-1", read: false)
            try await repo.receipt(conversation: "b", clientID: "a-1", read: true)
            try await repo.receipt(conversation: "a", clientID: "a-2", read: true)
            let page = try await repo.page("a")
            #expect(page.messages.first?.deliveryState == .read)
            #expect(try await repo.messageCursor() == "messages")
            #expect(try await unread(db) == 1)
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt") == 2)
            }
            let id = try #require(page.messages.first?.id)
            try await repo.delete(in: "a", localID: id)
            try await repo.applyReceipts([read], cursor: "late")
            #expect(try await repo.page("a").messages.count == 1)
            #expect(try await repo.receiptCursor() == "late")
        }
    }

    @Test func offlineReadCoalescesAndSurvivesRelaunch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try ChatDatabase(account: "me", root: root)
        let transport = ReadTransport()
        let service = ChatService(database: first, provider: transport)
        try await service.start()
        await service.disconnect()
        for number in Int64(1)...3 {
            try await service.repository.merge([item(number)])
            try await service.update("a", preferences: nil, manualUnread: false)
        }
        #expect(try await unread(first) == 0)
        #expect(try await service.repository.pendingReads().map(\.serverID) == ["s3"])
        #expect(await transport.reports.isEmpty)
        await service.stop()
        try first.pool.close()

        let second = try ChatDatabase(account: "me", root: root)
        defer { try? second.pool.close() }
        let replacement = ReadTransport()
        await replacement.rejectNext()
        let resumed = ChatService(database: second, provider: replacement)
        try await resumed.start()
        try await waitUntil { await resumed.lastReadReportError as? IMFailure == .offline }
        #expect(try await resumed.repository.pendingReads().count == 1)
        #expect(try await unread(second) == 0)
        await resumed.disconnect()
        try await resumed.reconnect()
        try await waitUntil { try await resumed.repository.pendingReads().isEmpty }
        #expect(await replacement.reports == ["a/s3", "a/s3"])
        try await resumed.synchronize()
        await resumed.stop()
        try await second.verifyRecoveryIntegrity()
    }

    @Test func lateAcknowledgementCannotEraseNewerRead() async throws {
        try await withDatabase { db async throws in
            let transport = ReadTransport()
            let service = ChatService(database: db, provider: transport)
            try await service.start()
            let repo = service.repository
            try await repo.merge([item(1)])
            await transport.pauseNext()
            try await service.update("a", preferences: nil, manualUnread: false)
            try await waitUntil { await transport.blocked }
            try await repo.merge([item(2)])
            try await service.update("a", preferences: nil, manualUnread: false)
            await transport.resume()
            try await waitUntil { try await repo.pendingReads().isEmpty }
            #expect(await transport.reports == ["a/s1", "a/s2"])
            await service.disconnect()
            try await repo.merge([item(3)])
            try await service.update("a", preferences: nil, manualUnread: false)
            try await repo.delete(in: "a", removeConversation: true)
            try await service.reconnect()
            let jobs = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM pending_job WHERE job_type=7") }
            #expect(jobs == 0)
            #expect(await transport.reports == ["a/s1", "a/s2"])
            await service.stop()
        }
    }

    @Test func stopKeepsUnconfirmedReadForNextLogin() async throws {
        try await withDatabase { db async throws in
            let transport = ReadTransport()
            let service = ChatService(database: db, provider: transport)
            try await service.start()
            try await service.repository.merge([item(1)])
            await transport.pauseNext()
            try await service.update("a", preferences: nil, manualUnread: false)
            try await waitUntil { await transport.blocked }
            await service.stop()
            await transport.resume()
            await service.waitForReadReports()
            #expect(try await service.repository.pendingReads().count == 1)
            let next = ReadTransport()
            let restored = ChatService(database: db, provider: next)
            try await restored.start()
            await restored.waitForReadReports()
            #expect(await next.reports == ["a/s1"])
            #expect(try await restored.repository.pendingReads().isEmpty)
            await restored.stop()
        }
    }

    @Test func independentClientsConvergeWithoutClearingNewerUnread() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = try ChatDatabase(account: "me", root: root.appendingPathComponent("A"))
        let b = try ChatDatabase(account: "me", root: root.appendingPathComponent("B"))
        defer { try? a.pool.close(); try? b.pool.close() }
        // 客户端只共用同账号的模拟后台。主库、事件流与消息同步进度全部独立。
        let log = root.appendingPathComponent("remote.db")
        let left = try MockIMProvider(logURL: log, autoReply: false, delay: { _ in })
        let right = try MockIMProvider(logURL: log, autoReply: false, delay: { _ in })
        let first = ChatService(database: a, provider: left)
        let second = ChatService(database: b, provider: right)
        try await first.start()
        try await second.start()
        _ = try await left.send(item(1).request)
        _ = try await left.send(item(1, conversation: "b").request)
        try await first.synchronize()
        try await second.synchronize()
        await second.disconnect()
        try await first.update("a", preferences: nil, manualUnread: false)
        await first.waitForReadReports()
        #expect(try await unread(a) == 0)
        #expect(try await unread(b) == 1)
        _ = try await left.send(item(2).request)
        try await second.reconnect()
        #expect(try await unread(b) == 1)
        #expect(try await unread(b, "b") == 1)
        let flags = try await b.pool.read {
            try Int.fetchAll($0, sql: "SELECT read_status FROM message WHERE conversation_id='a' ORDER BY seq")
        }
        #expect(flags == [1, 0])
        try await first.synchronize()
        #expect(try await unread(a) == 1)
        try await first.update("a", preferences: nil, manualUnread: true)
        let page = try await second.repository.page("a")
        let last = try #require(page.messages.last?.id)
        try await second.markRead("a", through: last)
        await second.waitForReadReports()
        // 在线端先等待模拟通知自行收敛，再显式同步验证重放幂等。
        try await waitUntil { try await unread(a) == 0 }
        try await first.synchronize()
        try await second.synchronize()
        #expect(try await unread(a) == 0)
        #expect(try await unread(b) == 0)
        #expect(try await unread(a, "b") == 1)
        let reminder = try await a.pool.read {
            try Int.fetchOne($0, sql: "SELECT manual_unread FROM conversation_local_state WHERE conversation_id='a'")
        }
        #expect(reminder == 1)
        #expect(await first.lastReceiptError == nil)
        #expect(await second.lastReceiptError == nil)
        let cursor = try await second.repository.receiptCursor()
        #expect(cursor != nil)
        #expect(try await first.repository.receiptCursor() == cursor)
        #expect(try await first.repository.pendingReads().isEmpty)
        #expect(try await second.repository.pendingReads().isEmpty)
        await first.stop()
        await second.stop()
        try await a.verifyRecoveryIntegrity()
        try await b.verifyRecoveryIntegrity()
    }

    /// 同一入站消息先以无序号推送到达，补拉才取得序号。两种顺序下只应留下真正较新的未读。
    @Test(arguments: [false, true]) func lateSequenceReconcilesReadPosition(readBeforeSequence: Bool) async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            let target = item(readBeforeSequence ? 3 : 2)
            let push = IMEnvelope(request: target.request, serverID: target.serverID, sequence: nil, time: target.time)
            if !readBeforeSequence {
                try await repo.merge([item(3)])
                try await repo.applyReceipts([.init(conversation: "a", clientID: "a-3", serverID: "s3", kind: .ownRead)],
                                             cursor: "read")
            }
            try await repo.merge([push, push])
            let id = try #require(try await repo.page("a").messages.last?.id)
            #expect(try await unread(db) == 1)
            if readBeforeSequence { try await repo.markRead("a", through: id, report: true) }
            try await repo.update("a", preferences: nil, manualUnread: true)
            // 页尾出现身份冲突时，页内已补的序号、阅读位置和未读数都必须回滚。
            let conflict = IMEnvelope(request: target.request, serverID: "wrong", sequence: target.sequence, time: target.time)
            await #expect(throws: IMFailure.identityConflict) {
                try await repo.merge([item(1), target, conflict], cursor: "bad")
            }
            #expect(try await repo.messageCursor() == nil)
            #expect(try await unread(db) == (readBeforeSequence ? 0 : 1))
            let restored = try await db.pool.read {
                try Int.fetchOne($0, sql: "SELECT json_extract(extra_json,'$.readThroughSeq') FROM conversation")
            }
            #expect(restored == (readBeforeSequence ? nil : 3))
            // 先插入较早历史，再给已有行补序号，验证页内顺序不会改变最终结果。
            try await repo.merge([item(4), item(1), target, target, push], cursor: "page")
            try await repo.merge([item(2), item(4)], cursor: "next")
            let page = try await repo.page("a")
            try #require(page.messages.count == 4)
            #expect(page.messages.map(\.content) == (1...4).map { .userText("消息\($0)") })
            #expect(page.messages[readBeforeSequence ? 2 : 1].id == id)
            #expect(try await unread(db) == 1)
            #expect(try await repo.inboxRow("a")?.manualUnread == true)
            #expect(try await repo.pendingReads().map(\.serverID) == (readBeforeSequence ? ["s3"] : []))
            #expect(try await repo.messageCursor() == "next")
            let flags = try await db.pool.read { try Int.fetchAll($0, sql: "SELECT read_status FROM message ORDER BY seq") }
            #expect(flags == [1, 1, 1, 0])
        }
    }

    /// 尾条尚无序号时，列表标为已读仍应记住本次实际读过的最大有效入站序号。
    @Test func localReadWithUnsequencedTailKeepsKnownPosition() async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            let tail = item(5)
            let push = IMEnvelope(request: tail.request, serverID: tail.serverID, sequence: nil, time: tail.time)
            try await repo.merge([item(3), item(4, outgoing: true), push])
            try await repo.update("a", preferences: nil, manualUnread: false, report: true)
            try await repo.merge([item(2), item(6)])
            #expect(try await unread(db) == 1)
            #expect(try await repo.pendingReads().map(\.serverID) == ["s5"])
            let through = try await db.pool.read {
                try Int.fetchOne($0, sql: "SELECT json_extract(extra_json,'$.readThroughSeq') FROM conversation")
            }
            #expect(through == 3)
        }
    }

    @Test func earlierReadReplayAndLateHistoryKeepHighestWatermark() async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            try await repo.merge([item(3), item(1), item(4)])
            let later = IMReceipt(conversation: "a", clientID: "a-3", serverID: "s3", kind: .ownRead)
            let early = IMReceipt(conversation: "a", clientID: "a-1", serverID: "s1", kind: .ownRead)
            try await repo.applyReceipts([later, early, later], cursor: "r")
            try await repo.merge([item(2), item(4)])
            #expect(try await unread(db) == 1)
            try await db.pool.read { db throws in
                #expect(try Int.fetchAll(db, sql: "SELECT read_status FROM message ORDER BY seq") == [1, 1, 1, 0])
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt") == 0)
            }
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

    // 清空之前缺失的消息晚到，不能让另一个会话的有效回执也无法提交。
    @Test func receiptsAfterClear() async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            try await repo.merge([item(1), item(3), item(4, outgoing: true, conversation: "b")])
            try await repo.delete(in: "a")
            try await repo.merge([item(2), item(2)])
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message_text JOIN message USING(message_id) WHERE conversation_id='a'") == 0)
            }
            let past = IMReceipt(conversation: "a", clientID: "a-2", serverID: "s2", kind: .ownRead)
            let valid = IMReceipt(conversation: "b", clientID: "b-4", serverID: "s4", kind: .read)
            // 真正的身份冲突仍应回滚整页，不能跳过错误身份推进游标。
            let conflict = IMReceipt(conversation: "a", clientID: "a-2", serverID: "wrong", kind: .ownRead)
            await #expect(throws: IMFailure.identityConflict) {
                try await repo.applyReceipts([valid, conflict], cursor: "bad")
            }
            #expect(try await repo.receiptCursor() == nil)
            try await repo.applyReceipts([valid, past], cursor: "r")
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message_receipt WHERE receipt_type=2") == 1)
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message WHERE client_msg_id='a-2' AND is_deleted=1") == 1)
            }
            #expect(try await repo.receiptCursor() == "r")
            #expect(try await repo.page("a").messages.isEmpty)
        }
    }

    // 模拟服务器保留完整历史，客户端清空时尚未收到第 2 条。验证重复同步能否取得会话乙的回执。
    @Test(arguments: [true, false]) func mockBackfill(gap: Bool) async throws {
        try await withDatabase { db async throws in
            let mock = try MockIMProvider(autoReply: false, delay: { _ in })
            await mock.connect()
            let one = try await mock.send(item(1).request)
            let two = try await mock.send(item(2).request)
            let three = try await mock.send(item(3).request)
            try await mock.markRead(conversation: "a", through: two.serverID)
            _ = try await mock.send(item(4, outgoing: true, conversation: "b").request)
            let repo = ChatMessageRepository(database: db)
            try await repo.merge(gap ? [one, three] : [one, two, three])
            try await repo.delete(in: "a")
            let service = ChatService(database: db, provider: mock)
            try await service.start()
            try await service.synchronize()
            #expect(try await repo.page("a").messages.isEmpty)
            #expect(try await repo.page("b").messages.count == 1)
            let receiptCursor = try await repo.receiptCursor()
            #expect(receiptCursor != nil)
            let issue = await service.lastReceiptError
            #expect(issue == nil)
            await service.stop()
        }
    }

    // 对方已读回执允许使用无序号的确认，删除后仍需核验服务端身份。
    @Test(arguments: [true, false]) func deletedBeforeAck(sequenced: Bool) async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            _ = try await repo.enqueue([.text("在途")], to: "a", lastClientID: "outgoing")
            let send = try await repo.claimNextSend(requiresUpload: false)
            let attempt = try #require(send)
            let page = try await repo.page("a")
            let last = try #require(page.messages.last)
            try await repo.delete(in: "a", localID: last.id)
            let ack = IMEnvelope(request: attempt.request, serverID: "ack",
                                 sequence: sequenced ? 1 : nil, time: attempt.request.time)
            try await repo.merge([ack, ack])
            let read = IMReceipt(conversation: "a", clientID: "outgoing", serverID: "ack", kind: .read)
            try await repo.applyReceipts([read], cursor: "r")
            #expect(try await repo.receiptCursor() == "r")
            #expect(try await repo.page("a").messages.isEmpty)
        }
    }

    /// 无连续序号的旧发件按时间过滤，仅保留身份，删除的会话不能重新出现。
    @Test func filteredOutgoingReceiptKeepsConversationHidden() async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            try await repo.merge([item(1)])
            try await repo.delete(in: "a", removeConversation: true)
            let request = item(2, outgoing: true).request
            let ack = IMEnvelope(request: request, serverID: "s2", sequence: nil, time: 2)
            try await repo.merge([ack, ack])
            let read = IMReceipt(conversation: "a", clientID: request.clientID, serverID: "s2", kind: .read)
            try await repo.applyReceipts([read], cursor: "r")
            #expect(try await repo.receiptCursor() == "r")
            #expect(try await unread(db) == 0)
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT is_hidden FROM conversation WHERE conversation_id='a'") == 1)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt") == 0)
            }
        }
    }

    /// 未实现远端已读上报的适配器仍应记住本机阅读位置，列表与详情遵守相同规则。
    @Test(arguments: [false, true]) func localReadBeforeBackfill(fromList: Bool) async throws {
        try await withDatabase { db async throws in
            let repo = ChatMessageRepository(database: db)
            try await repo.merge([item(1), item(3)])
            if fromList {
                try await repo.update("a", preferences: nil, manualUnread: false, report: false)
            } else {
                let page = try await repo.page("a")
                let last = try #require(page.messages.last)
                try await repo.markRead("a", through: last.id, report: false)
            }
            #expect(try await unread(db) == 0)
            try await repo.update("a", preferences: nil, manualUnread: true)
            try await repo.merge([item(2), item(2)])
            #expect(try await unread(db) == 0)
            try await repo.merge([item(4)])
            #expect(try await unread(db) == 1)
            #expect(try await repo.pendingReads().isEmpty)
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT manual_unread FROM conversation_local_state") == 1)
                #expect(try Int.fetchAll(db, sql: "SELECT read_status FROM message ORDER BY seq") == [1, 1, 1, 0])
            }
        }
    }
}

import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatRecoveryTests {
    /// 清空记录保留壁纸，只有删除最后一个引用它的会话才能回收原图。
    @Test func removingConversationReclaimsOnlyUnreferencedWallpaper() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        let folder = db.directory.appendingPathComponent("Wallpapers")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let photo = UUID()
        let image = folder.appendingPathComponent(photo.uuidString + ".jpg")
        let unrelated = folder.appendingPathComponent(UUID().uuidString + ".jpg")
        let bytes = Data([1, 2, 3])
        try bytes.write(to: image)
        try bytes.write(to: unrelated)
        let settings = ChatPreferenceChanges(wallpaper: .photo(photo))
        try await repo.update("a", preferences: settings, manualUnread: nil)
        try await repo.delete(in: "a")
        #expect(try Data(contentsOf: image) == bytes)
        try await repo.update("b", preferences: settings, manualUnread: nil)
        try await repo.delete(in: "a", removeConversation: true)
        #expect(try Data(contentsOf: image) == bytes)

        // 在移除背景记录之后令事务失败，确认回滚不会丢失原图或引用。
        try await db.pool.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER fail_hide BEFORE UPDATE OF is_hidden ON conversation
                BEGIN SELECT RAISE(ABORT, '取消删除'); END
                """)
        }
        await #expect(throws: DatabaseError.self) { try await repo.delete(in: "b", removeConversation: true) }
        #expect(try Data(contentsOf: image) == bytes)
        try await db.pool.write { db in try db.execute(sql: "DROP TRIGGER fail_hide") }
        try await repo.delete(in: "b", removeConversation: true)
        #expect(!files.fileExists(atPath: image.path))
        #expect(try Data(contentsOf: unrelated) == bytes)
    }

    /// 损坏的路径和伪装成图片的目录都不属于可回收的壁纸。
    @Test func wallpaperCleanupRejectsUnexpectedPathsAndDirectories() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        let photo = UUID()
        let settings = ChatPreferenceChanges(wallpaper: .photo(photo))
        let folder = db.directory.appendingPathComponent("Wallpapers")
        let directory = folder.appendingPathComponent(photo.uuidString + ".jpg")
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        await #expect(throws: IMFailure.invalidContent) {
            try await repo.update("a", preferences: settings, manualUnread: nil)
        }
        // 绕过保存时的校验，模拟数据库中既有的损坏路径，仍需验证删除时的保护。
        try await repo.update("a", preferences: .init(wallpaper: .system), manualUnread: nil)
        try await db.pool.write { db in
            try db.execute(sql: "UPDATE chat_background SET local_path=? WHERE conversation_id='a'",
                           arguments: [directory.lastPathComponent])
        }
        try await repo.delete(in: "a", removeConversation: true)
        #expect(files.fileExists(atPath: directory.path))

        let outside = db.directory.appendingPathComponent(photo.uuidString + ".jpg")
        try Data([1]).write(to: outside)
        try await repo.update("b", preferences: .init(wallpaper: .system), manualUnread: nil)
        try await db.pool.write { db in
            try db.execute(sql: "UPDATE chat_background SET local_path=? WHERE conversation_id='b'",
                           arguments: ["../" + outside.lastPathComponent])
        }
        try await repo.delete(in: "b", removeConversation: true)
        #expect(files.fileExists(atPath: outside.path))
    }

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
        // 观察任务可能仍持有读连接，删除临时目录前先关闭连接池。
        defer {
            do { try db.pool.close() }
            catch { Issue.record("关闭测试数据库失败，错误为 \(error)") }
        }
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

extension ChatDatabase {
    /// 仅对隔离样本执行全库检查，不增加日常启动或发送路径的开销。
    func verifyRecoveryIntegrity() async throws {
        let files = try await pool.read { db throws -> [String] in
            #expect(try String.fetchAll(db, sql: "PRAGMA integrity_check") == ["ok"])
            try db.checkForeignKeys()
            // 使用实际可见行独立核对会话末条与未读数。手动标未读不修改消息级计数。
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM conversation c
                WHERE c.last_message_id IS NOT (
                    SELECT message_id FROM message m WHERE m.conversation_id=c.conversation_id AND is_deleted=0
                    ORDER BY sort_bucket DESC,timeline_order DESC,local_id DESC LIMIT 1)
                OR c.unread_count != (
                    SELECT COUNT(*) FROM message m WHERE m.conversation_id=c.conversation_id
                    AND is_deleted=0 AND direction=2 AND read_status=0)
                """) == 0)
            // 从两个方向检查任务，防止出现孤立发件任务或丢失重试入口的消息。
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM pending_job j LEFT JOIN message m ON m.message_id=j.ref_id
                WHERE j.job_type=1 AND (m.message_id IS NULL OR m.direction!=1 OR m.is_deleted!=0
                    OR j.status!=m.send_status OR m.send_status=2)
                """) == 0)
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM message m WHERE direction=1 AND is_deleted=0 AND send_status!=2
                    AND (SELECT COUNT(*) FROM pending_job j WHERE j.job_type=1 AND j.ref_id=m.message_id)!=1
                """) == 0)
            return try String.fetchAll(db, sql: """
                WITH refs(id) AS (
                    SELECT media_id FROM draft_attachment UNION SELECT media_id FROM message_file
                    UNION SELECT media_id FROM message_voice UNION SELECT media_id FROM message_image
                    UNION SELECT media_id FROM message_video UNION SELECT media_id FROM message_media_item
                    UNION SELECT paired_video_media_id FROM message_media_item WHERE paired_video_media_id IS NOT NULL
                ), live AS (SELECT local_path,thumb_path FROM media_resource JOIN refs ON media_id=refs.id)
                SELECT local_path FROM live UNION SELECT thumb_path FROM live WHERE thumb_path IS NOT NULL
                """)
        }
        let storage = ChatMediaStorage(database: self)
        for name in files {
            let token = try #require(URL(string: name))
            let url = try storage.resolve(token)
            #expect(try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true)
        }
    }
}

extension ChatRecoveryTests {
    /// 新附件刚写入时中断保存。旧附件、快照和修订号必须一起保留，重开后仍能继续编辑。
    @Test func interruptedDraftReplacementKeepsLastRecording() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ChatDatabase(account: "me", root: root)
        let drafts = ChatDraftRepository(database: database)
        let file = root.appendingPathComponent("audio.m4a")
        let original = Data([1, 2, 3])
        try original.write(to: file)
        let audio = AudioAttachment(fileURL: file, duration: 2, waveform: [0.3, 0.8])
        let revision = try await drafts.save(.init(conversationID: "a", audio: audio), expected: 0)
        let directory = ChatMediaStorage(database: database).root
        let files = try Set(FileManager.default.contentsOfDirectory(atPath: directory.path))
        try await database.pool.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER interrupt_draft AFTER INSERT ON draft_attachment
                BEGIN SELECT RAISE(ABORT,'中断草稿替换'); END
                """)
        }
        try Data([4, 5, 6]).write(to: file)
        let replacement = AudioAttachment(fileURL: file, duration: 1, waveform: [0.5])
        do {
            _ = try await drafts.save(.init(conversationID: "a", audio: replacement), expected: revision)
            Issue.record("中断后不得提交新的录音草稿")
        } catch let error as DatabaseError {
            #expect(error.message == "中断草稿替换")
        }
        try FileManager.default.removeItem(at: file)
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: directory.path)) == files)
        try database.pool.close()

        let reopened = try ChatDatabase(account: "me", root: root)
        try await ChatMediaStorage(database: reopened).sweepBeforeOpening(reopened)
        let recovered = ChatDraftRepository(database: reopened)
        let (result, current) = try await recovered.load("a", into: root)
        let restored = try #require(result.snapshot?.audio)
        #expect(current == revision)
        #expect(restored.id == audio.id)
        #expect(try Data(contentsOf: restored.fileURL) == original)
        try await reopened.verifyRecoveryIntegrity()
        let next = try await recovered.save(.init(conversationID: "a", segments: [.text("继续编辑")]), expected: revision)
        #expect(next == revision + 1)
    }

    /// 同一批的消息、游标、水位和索引任务必须一起提交。仅在本次写连接上注入失败，重开即消失。
    @Test func interruptedReceiveReopensRepairsGapAndSurvivesReplay() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: first)
        _ = try await repo.commit([incoming(1)], cursor: "1", continuous: true)
        let index = ChatSearchIndex(database: first)
        let initial = try await index.matching("来信", conversation: "a")
        try #require(initial.count == 1)
        try await first.pool.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER interrupt_page BEFORE UPDATE OF cursor ON sync_checkpoint
                BEGIN SELECT RAISE(ABORT,'中断本批增量'); END
                """)
        }
        do {
            _ = try await repo.commit([incoming(3), incoming(2)], cursor: "3", continuous: true)
            Issue.record("游标提交失败时必须回滚整批收件")
        } catch let error as DatabaseError {
            #expect(error.message == "中断本批增量")
        }
        try await first.verifyRecoveryIntegrity()
        try await first.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message") == 1)
            #expect(try String.fetchOne(db, sql: "SELECT cursor FROM sync_checkpoint") == "1")
            #expect(try Int.fetchOne(db, sql: "SELECT last_contiguous_seq FROM conversation_sync_state") == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pending_job WHERE job_type=6") == 0)
        }
        await index.close()
        try first.pool.close()

        let reopened = try ChatDatabase(account: "me", root: root)
        let recovered = ChatMessageRepository(database: reopened)
        let gap = try await recovered.commit([incoming(3)], cursor: "3", continuous: true)
        #expect(gap)
        let remaining = try await recovered.commit([incoming(2), incoming(3)], cursor: "3", continuous: true)
        #expect(!remaining)
        try await recovered.markRead("a", through: Int(initial[0]))
        try await reopened.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT last_contiguous_seq FROM conversation_sync_state") == 3)
            #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation") == 3)
        }
        let search = ChatSearchIndex(database: reopened)
        let hits = try await search.matching("来信", conversation: "a")
        #expect(Set(hits).count == 3)
        try await reopened.verifyRecoveryIntegrity()
        try await recovered.delete(in: "a", removeConversation: true)
        try await recovered.merge([incoming(1), incoming(2), incoming(3)])
        let deleted = try await search.matching("来信", conversation: "a")
        #expect(deleted.isEmpty)
        try await recovered.merge([incoming(4), incoming(4)], cursor: "4")
        let live = try await search.matching("来信", conversation: "a")
        #expect(live.count == 1 && Set(live).isDisjoint(with: hits))
        try await reopened.verifyRecoveryIntegrity()
        await search.close()
        try reopened.pool.close()
    }

    /// 离线提交混合消息后切换账号，重登时首条被拒绝。下一次重试丢失确认也只能提交一次。
    @MainActor @Test func offlineMediaSurvivesSwitchRejectionAndLostConfirmation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = ChatAccountSession(root: root)
        let id = "demo.chat"
        let offline = try MockIMProvider(autoReply: false, delay: { _ in })
        let a = try await session.login(account: "A", transport: offline)
        let first = try await a.service.value
        let database = first.repository.database
        let log = database.directory.appendingPathComponent("mock.db")
        let file = root.appendingPathComponent("sample.txt")
        let data = Data("附件原文".utf8)
        try data.write(to: file)
        let attachment = FileAttachment(id: UUID(), fileURL: file, displayName: "样例.txt",
                                        typeIdentifier: "public.plain-text", byteCount: Int64(data.count))
        let draft = ChatDraftSnapshot(conversationID: id, segments: [.text("离线样例"), .attachment(attachment.id)],
                                      documents: [.file(attachment)])
        let revision = try await ChatDraftRepository(database: database).save(draft, expected: 0)
        try await database.verifyRecoveryIntegrity()
        await first.disconnect()
        let contents: [MessageContent] = [.userText("离线样例"), .attachment(.file(attachment))]
        let storage = ChatMediaStorage(database: database)
        let before = try Set(FileManager.default.contentsOfDirectory(atPath: storage.root.path))
        try #require(before.count == 1)
        // 过期草稿在入队末尾才会被拒绝，已暂存文件和已插入的消息也要一起回滚。
        await #expect(throws: IMFailure.identityConflict) {
            try await first.submit(contents, to: id, draftRevision: revision - 1, lastClientID: "file")
        }
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: storage.root.path)) == before)
        try await database.pool.read { db throws in
            #expect(try Int64.fetchOne(db, sql: "SELECT revision FROM draft") == revision)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message") == 0)
        }
        try await first.submit(contents, to: id, draftRevision: revision, lastClientID: "file")
        try await first.drain()
        try FileManager.default.removeItem(at: file)
        let clients = try await database.pool.read { db throws -> [String] in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM draft") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pending_job WHERE job_type=1 AND status=0") == 2)
            return try String.fetchAll(db, sql: "SELECT client_msg_id FROM message")
        }
        try #require(clients.count == 2)
        try await database.verifyRecoveryIntegrity()
        let b = try await session.login(account: "B")
        let second = try await b.service.value
        #expect(try await second.repository.page(id).messages.isEmpty)
        #expect(try await second.index.matching("离线样例", conversation: id).isEmpty)
        try await second.repository.database.verifyRecoveryIntegrity()

        let reject = try MockIMProvider(logURL: log, autoReply: false, fault: .reject, delay: { _ in })
        let back = try await session.login(account: "A", transport: reject)
        let resumed = try await back.service.value
        let failed = try await resumed.repository.database.pool.read { db in
            try String.fetchOne(db, sql: "SELECT message_id FROM message WHERE send_status=3")
        }
        let retryID = try #require(failed)
        try await resumed.repository.database.verifyRecoveryIntegrity()
        await session.logout()
        let lost = try MockIMProvider(logURL: log, autoReply: false, fault: .loseConfirmation, delay: { _ in })
        let last = try await session.login(account: "A", transport: lost)
        let restored = try await last.service.value
        try await restored.retry(retryID)
        try await restored.synchronize()
        try await restored.retry(retryID)
        let batch = try await lost.changes(after: nil, limit: 10)
        #expect(batch.messages.count == 2)
        #expect(Set(batch.messages.map(\.request.clientID)) == Set(clients))
        #expect(try await restored.index.matching("离线样例", conversation: id).count == 1)
        let page = try await restored.repository.page(id)
        #expect(page.messages.count == 2)
        let urls = page.messages.compactMap { message -> URL? in
            guard case .attachment(.file(let value)) = message.content else { return nil }
            return value.fileURL
        }
        let restoredURL = try #require(urls.first)
        #expect(try Data(contentsOf: restoredURL) == data)
        try await restored.repository.database.verifyRecoveryIntegrity()
        try await restored.repository.database.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pending_job WHERE job_type=1") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(DISTINCT server_msg_id) FROM message WHERE send_status=2") == 2)
        }
        await session.logout()
    }
}

@testable import ChatCore
@testable import ChatMock
@testable import ChatRuntime
@testable import ChatStorage
import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatStoredDraftTests {
    /// 模拟后台重开时只能使用真正的示例序号。相同前缀的普通来信可以没有序号。
    @Test func sampleFloorIgnoresLookalikeMessages() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        try await repo.insertSamples([.init(direction: .incoming, body: .text("示例"), time: 1)],
                                     in: "a", markRead: true)
        let numbered = IMSendRequest(conversation: "a", sender: "a", clientID: "sample.v1.a.7",
                                     body: .text("普通来信"), time: 2)
        let unordered = IMSendRequest(conversation: "b", sender: "b", clientID: "sample.v1.b.pending",
                                      body: .text("无序号来信"), time: 3)
        try await repo.merge([.init(request: numbered, serverID: "server-a", sequence: 8, time: 2),
                              .init(request: unordered, serverID: "server-b", sequence: nil, time: 3)])
        #expect(try await repo.sampleSequenceFloor() == ["a": 1])
        #expect(try await repo.inboxRow("b")?.unread == 1)
    }

    /// 预筛选后新消息先到达。示例不能把它标为已读，准备好的副本也不能遗留在账号目录。
    @Test func incomingDuringSamplePreparationPreservesUnread() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        let media = ChatMediaStorage(database: db)
        try await repo.bootstrapContacts(["a"], visible: ["a"])
        #expect(try await repo.conversationsNeedingSamples(["a"]) == ["a"])
        let source = root.appendingPathComponent("sample.m4a")
        try Data([1, 2, 3]).write(to: source)
        let audio = AudioAttachment(fileURL: source, duration: 1, waveform: [])
        await #expect(throws: ChatMessageRepository.SampleImportError.superseded) {
            try await media.prepare([.attachment(.audio(audio))]) { bodies in
                let request = IMSendRequest(conversation: "a", sender: "a", clientID: "live", body: .text("新消息"), time: 1)
                try await repo.merge([.init(request: request, serverID: "live", sequence: 1, time: 1)])
                try await repo.insertSamples([.init(direction: .incoming, body: try #require(bodies.first), time: 2)],
                                             in: "a", markRead: true)
            }
        }
        #expect(try await repo.inboxRow("a")?.unread == 1)
        #expect(try await repo.page("a").messages.map(\.content) == [.userText("新消息")])
        #expect(try await repo.sampleSequenceFloor().isEmpty)
        #expect(try files.contentsOfDirectory(atPath: media.root.path).isEmpty)
        #expect(files.fileExists(atPath: source.path))
    }

    /// 模拟草稿关联行丢失。只要快照还引用原件，启动清理就不能把它当作孤立文件。
    @Test func sweepProtectsDraftManifestWithoutResourceRow() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let drafts = ChatDraftRepository(database: db)
        let storage = ChatMediaStorage(database: db)
        let source = root.appendingPathComponent("voice.m4a")
        try Data([1, 2, 3]).write(to: source)
        let value = ChatDraftSnapshot(conversationID: "a", audio: .init(fileURL: source, duration: 1, waveform: []))
        let saved = try await drafts.persist(value, expected: 0, reusing: [:])
        let token = try #require(saved.files[source])
        let original = try storage.resolve(token)
        try await db.pool.write { db in
            try db.execute(sql: "DELETE FROM draft_attachment WHERE conversation_id='a'")
        }
        let orphan = storage.root.appendingPathComponent(UUID().uuidString + ".m4a")
        try Data([4]).write(to: orphan)
        // 清单也损坏时引用范围不明。保留本轮候选，恢复清单后才允许区分原件与孤立文件。
        let json = try await db.pool.write { db in
            let json = try #require(try String.fetchOne(db, sql: "SELECT content_json FROM draft WHERE conversation_id='a'"))
            try db.execute(sql: "UPDATE draft SET content_json='{' WHERE conversation_id='a'")
            return json
        }
        try await storage.sweepBeforeOpening(db)
        #expect(FileManager.default.fileExists(atPath: orphan.path))
        #expect(FileManager.default.fileExists(atPath: original.path))
        try await db.pool.write { db in
            try db.execute(sql: "UPDATE draft SET content_json=? WHERE conversation_id='a'", arguments: [json])
        }
        try await storage.sweepBeforeOpening(db)
        #expect(!FileManager.default.fileExists(atPath: orphan.path))
        let (result, revision) = try await drafts.load("a", into: root)
        #expect(!result.hasMissingAttachments)
        let audio = try #require(result.snapshot?.audio)
        #expect(try Data(contentsOf: audio.fileURL) == Data([1, 2, 3]))
        _ = try await drafts.save(.init(conversationID: "a"), expected: revision)
        try await storage.sweepBeforeOpening(db)
        #expect(!FileManager.default.fileExists(atPath: original.path))
        try await db.verifyRecoveryIntegrity()
    }

    /// 两个窗口同时编辑同一会话，过期的窗口不能覆盖新内容或在发送后复活旧草稿。
    @Test func revisionProtectsEditsAcrossSendAndRestart() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let drafts = ChatDraftRepository(database: db)
        let messages = ChatMessageRepository(database: db)
        let draft = ChatDraftSnapshot(conversationID: "b", segments: [.text("  中文\n")])
        let revision = try await drafts.save(draft, expected: 0)
        let reopened = ChatDraftRepository(database: try ChatDatabase(account: "me", root: root))
        let (stored, recovered) = try await reopened.load("b", into: root)
        #expect(stored.snapshot?.segments == draft.segments)
        #expect(revision == recovered)
        await #expect(throws: IMFailure.identityConflict) {
            try await messages.enqueue([.text("旧消息")], to: "b", draftRevision: 0)
        }
        let page = try await messages.page("b")
        #expect(page.messages.isEmpty)
        try await messages.enqueue([.text("新消息")], to: "b", draftRevision: revision)
        await #expect(throws: IMFailure.identityConflict) { try await drafts.save(draft, expected: revision) }
        let (after, current) = try await reopened.load("b", into: root)
        #expect(after.snapshot == nil)
        #expect(current == revision + 1)
    }

    /// 从账号资源目录恢复时重新生成页面副本，页面侧删除不应影响已提交的草稿。
    @Test func audioDraftSurvivesPageCleanupAndSweep() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let drafts = ChatDraftRepository(database: db)
        let file = root.appendingPathComponent("audio.m4a")
        try Data([1,2,3]).write(to: file)
        let audio = AudioAttachment(fileURL: file, duration: 2, waveform: [0.3,0.8])
        let value = ChatDraftSnapshot(conversationID: "a", audio: audio)
        _ = try await drafts.save(value, expected: 0)
        try FileManager.default.removeItem(at: file)
        try await ChatMediaStorage(database: db).sweepBeforeOpening(db)
        let (result, _) = try await drafts.load("a", into: root)
        let restored = try #require(result.snapshot?.audio)
        #expect(restored.id == audio.id)
        #expect(restored.fileURL != file)
        #expect(try Data(contentsOf: restored.fileURL) == Data([1,2,3]))
    }

    /// 示例与后续模拟消息共享序号空间。重复启动和主动清空都不能重新插入样例。
    @MainActor @Test func seedOnceAndContinueMockSequence() async throws {
        guard #available(iOS 26, *) else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        let id = ChatContact.alex.rawValue
        try await repo.importSamples()
        try await repo.importSamples()
        let floor = try await repo.sampleSequenceFloor()
        let count = try #require(floor[id])
        #expect(count == 98)
        let latest = try await repo.page(id)
        #expect(latest.messages.count == 38)
        let older = try await repo.page(id, before: latest.older, limit: 20)
        #expect(older.messages.count == 20)
        #expect(Set(latest.messages.map(\.id)).isDisjoint(with: older.messages.map(\.id)))
        let provider = try MockIMProvider(autoReply: false, sequenceFloor: floor, delay: { _ in })
        let service = ChatService(database: db, provider: provider)
        try await repo.enqueue([.text("接着聊")], to: id)
        try await service.start()
        let events = try await provider.changes(after: nil, limit: 10)
        #expect(events.messages.first?.sequence == count + 1)
        let page = try await repo.page(id, limit: 200)
        #expect(page.messages.count == count + 1)
        await service.stop()
        try await repo.delete(in: id)
        try await repo.importSamples()
        let empty = try await repo.page(id)
        #expect(empty.messages.isEmpty)
    }
}

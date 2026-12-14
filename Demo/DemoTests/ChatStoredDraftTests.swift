import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatStoredDraftTests {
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

    /// 壁纸缺失时不提交标记，补全文件后可再次迁移，不覆盖导入后的编辑。
    @MainActor @Test func legacyImportResumesAndKeepsOriginals() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let old = ChatDraftStore(directory: root.appendingPathComponent("old"))
        let draft = ChatDraftSnapshot(conversationID: "b", segments: [.text("旧版草稿")])
        try await old.save(draft).value
        let photo = UUID()
        let preferences = ChatPreferences(alias: "好友", muted: true, pinned: true, wallpaper: .photo(photo), historyCleared: true)
        let source = ChatLegacyImport(drafts: old.directory, wallpapers: root, entries: [.init(id: "b", preferences: preferences)])
        do {
            try await source.migrate(into: db)
            Issue.record("缺失壁纸应阻止迁移")
        } catch let error as CocoaError {
            #expect(error.code == .fileReadNoSuchFile)
        }
        let name = photo.uuidString + ".jpg"
        try Data([3, 5]).write(to: root.appendingPathComponent(name))
        do {
            try await source.migrate(into: db)
            Issue.record("损坏壁纸不应提交迁移标记")
        } catch IMFailure.invalidContent {}
        let image = try #require(Bundle.main.url(forResource: "preview-image-03", withExtension: "jpg",
                                                 subdirectory: "AttachmentPreviewResources.bundle"))
        let photoData = try Data(contentsOf: image)
        try photoData.write(to: root.appendingPathComponent(name))
        try await source.migrate(into: db)
        let repo = ChatMessageRepository(database: db)
        var inbox = repo.inbox().makeAsyncIterator()
        let rows = try await inbox.next()
        #expect(rows?.first?.preferences == preferences)
        #expect(rows?.first?.draft?.segments == draft.segments)
        #expect(try Data(contentsOf: db.directory.appendingPathComponent("Wallpapers/" + name)) == photoData)
        try await repo.update("b", preferences: .init(alias: "新备注"), manualUnread: true)
        try await source.migrate(into: db)
        var updated = repo.inbox().makeAsyncIterator()
        let result = try await updated.next()
        #expect(result?.first?.preferences.alias == "新备注")
        #expect(result?.first?.manualUnread == true)
        let originals = try await old.summaries(ids: ["b"]).value
        #expect(originals["b"]?.segments == draft.segments)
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

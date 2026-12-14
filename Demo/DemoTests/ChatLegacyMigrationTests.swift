import Foundation
import GRDB
import Testing
@testable import Demo

/// 复用正式建库入口和旧存储 API，所有文件与偏好使用测试专属目录和套件。
@MainActor
struct ChatLegacyMigrationTests {
    @Test func localAccountImportsRealFilesOnlyOnce() async throws {
        guard #available(iOS 26, *) else { return }
        let suite = "chat.legacy." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let store = ChatDraftStore(directory: root.appendingPathComponent("ChatDrafts"))
        var settings = ChatPreferencesStore(defaults: defaults)
        settings.photoDirectory = root.appendingPathComponent("ChatWallpapers")
        let image = try #require(Bundle.main.url(forResource: "preview-image-03", withExtension: "jpg",
                                                 subdirectory: "AttachmentPreviewResources.bundle"))
        let photo = try settings.storePhoto(Data(contentsOf: image))
        let preferences = ChatPreferences(alias: "本机备注", muted: true, pinned: true, wallpaper: photo, historyCleared: true)
        settings.save(preferences, for: .alex)
        let id = ChatContact.alex.rawValue
        let temporary = PageAttachmentStore()
        let samples = try await SampleChatHistory.load(store: temporary)
        let groups = samples.compactMap { entry -> MediaGroupAttachment? in
            guard case .attachment(.mediaGroup(let value)) = entry.content,
                  value.items.first?.livePhotoVideoURL != nil else { return nil }
            return value
        }
        let group = try #require(groups.first)
        let snapshot = ChatDraftSnapshot(conversationID: id, segments: [.text("保留草稿")], media: group)
        try await store.save(snapshot).value
        temporary.removeAll()

        let first = ChatEnvironment.localDemo(support: root, defaults: defaults)
        let service = try await first.service.value
        let repo = service.repository
        var inbox = repo.inbox().makeAsyncIterator()
        let rows = try await inbox.next()
        let alex = try #require(rows?.first { $0.conversation == id })
        #expect(alex.preferences == preferences)
        #expect(alex.last == nil)
        #expect(alex.draft?.segments == snapshot.segments)
        let oldPhoto = try #require(settings.photoURL(photo))
        #expect(try Data(contentsOf: first.wallpapers.appendingPathComponent(oldPhoto.lastPathComponent)) == Data(contentsOf: oldPhoto))
        let drafts = ChatDraftRepository(database: repo.database)
        let (stored, revision) = try await drafts.load(id, into: root.appendingPathComponent("restored"))
        let pair = try #require(stored.snapshot?.media?.items.first?.livePhotoVideoURL)
        #expect(FileManager.default.fileExists(atPath: pair.path))
        #expect(!stored.hasMissingAttachments)
        #expect(revision == 1)
        _ = try await drafts.save(.init(conversationID: id, segments: [.text("新的内容")]), expected: revision)
        try await repo.update(id, preferences: .init(alias: "新备注"), manualUnread: nil)
        await service.stop()

        // 故意破坏已导入的旧偏好，确认再次启动不解析旧记录，也不会用旧草稿覆盖新内容。
        #expect(settings.read(.alex) == preferences)
        defaults.set(Data([0]), forKey: ChatPreferencesStore.key(for: id))
        let second = ChatEnvironment.localDemo(support: root, defaults: defaults)
        let reopened = try await second.service.value
        var list = reopened.repository.inbox().makeAsyncIterator()
        let latest = try await list.next()?.first { $0.conversation == id }
        #expect(latest?.preferences.alias == "新备注")
        #expect(latest?.draft?.segments == [.text("新的内容")])
        #expect(latest?.last == nil)
        let originals = try await store.summaries(ids: [id]).value
        #expect(originals[id]?.segments == snapshot.segments)
        await reopened.stop()

        // 即使名称相同，开发目录也不能读到本机账号的旧数据。
        let isolated = ChatEnvironment(account: "local-demo", root: root.appendingPathComponent("Chat/Development"))
        let isolatedService = try await isolated.service.value
        var independent = isolatedService.repository.inbox().makeAsyncIterator()
        let other = try await independent.next()?.first { $0.conversation == id }
        #expect(other?.preferences == ChatPreferences())
        #expect(other?.draft == nil)
        await isolatedService.stop()
    }

    @Test func failedImportCanResumeWithoutOverwritingExistingState() async throws {
        guard #available(iOS 26, *) else { return }
        let suite = "chat.recovery." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let db = try ChatDatabase(account: "local-demo", root: root.appendingPathComponent("Chat/Accounts"))
        let repo = ChatMessageRepository(database: db)
        let settings = ChatPreferencesStore(defaults: defaults)
        let id = ChatContact.alex.rawValue
        let broken = ChatContact.lin.rawValue
        try await repo.update(id, preferences: .init(alias: "库内设置"), manualUnread: nil)
        let draft = ChatDraftRepository(database: db)
        _ = try await draft.save(.init(conversationID: id, segments: [.text("库内草稿")]), expected: 0)
        settings.save(.init(alias: "过时备注"), for: .alex)
        let legacy = ChatDraftStore(directory: root.appendingPathComponent("ChatDrafts"))
        try await legacy.save(.init(conversationID: id, segments: [.text("过时内容")])).value
        defaults.set(Data([1]), forKey: ChatPreferencesStore.key(for: broken))
        do {
            try await ChatLegacyImport.localDemo(support: root, defaults: defaults).migrate(into: db)
            Issue.record("损坏的旧偏好不应标记为已导入")
        } catch is DecodingError {}
        let keys = try await db.pool.read { try String.fetchAll($0, sql: "SELECT key FROM migration_meta WHERE key LIKE 'legacy.v1.%'") }
        #expect(keys == ["legacy.v1." + id])
        settings.save(.init(alias: "恢复后"), for: .lin)
        try await ChatLegacyImport.localDemo(support: root, defaults: defaults).migrate(into: db)
        var inbox = repo.inbox().makeAsyncIterator()
        let rows = try await inbox.next()
        #expect(rows?.first { $0.conversation == id }?.preferences.alias == "库内设置")
        #expect(rows?.first { $0.conversation == id }?.draft?.segments == [.text("库内草稿")])
        #expect(rows?.first { $0.conversation == broken }?.preferences.alias == "恢复后")
    }
}

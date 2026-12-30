@testable import ChatCore
@testable import ChatMock
@testable import ChatRuntime
@testable import ChatStorage
import GRDB
import os
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Demo

@MainActor
@Suite(.serialized, .enabled(if: ChatTestAvailability.isSupported))
struct ConversationDirectoryTests {
    /// 测试包没有宿主素材。指定其他资源包时不能偷偷回到主包，缺图沿用动态系统背景。
    @Test func missingHostResourcesKeepWallpaperFallback() {
        final class Marker {}
        let resources = ChatResources(bundle: Bundle(for: Marker.self))
        #expect(resources.attachmentDirectory == nil)
        #expect(ChatArtwork.mountains.image(resources: resources) == nil)
        #expect(ChatArtwork.mountains.image(thumbnail: true, resources: resources) == nil)
        #expect(ChatWallpaper.artwork(.mountains).color == UIColor.systemBackground)
        #expect(ChatResources.host.attachmentDirectory != nil)
    }

    /// 发送方时钟存在偏差时，列表的时间与顺序都应采用已提交的会话末条时间。
    @Test func summaryUsesCommittedTimeDespiteSenderClockSkew() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root, transport: try MockIMProvider())
        let directory = ConversationDirectory(session: environment)
        defer { directory.stopObserving(); await environment.close(after: []) }
        try await environment.ready()
        let repo = try await environment.service.value.repository
        func incoming(_ contact: ChatContact, local: Int64, server: Int64) -> IMEnvelope {
            let id = contact.rawValue
            return .init(request: .init(conversation: id, sender: id, clientID: id, body: .text(id), time: local),
                         serverID: id, sequence: 1, time: server)
        }
        try await repo.merge([incoming(.maya, local: 1000, server: 5000), incoming(.noor, local: 4000, server: 2000)])
        directory.observe(environment)
        try #require(await waitForCondition { directory.entries[.maya]?.lastMessage != nil && directory.entries[.noor]?.lastMessage != nil })
        let order = directory.contacts(matching: "").filter { $0 == .maya || $0 == .noor }
        #expect(order == [.maya, .noor])
        #expect(directory.entries[.maya]?.lastMessage?.sentAt == Date(timeIntervalSince1970: 5))
        directory.update(.noor) { $0.pinned = true }
        #expect(directory.contacts(matching: "").first == .noor)
        await directory.resetForLogout()?.value
    }

    /// 暂停另一个窗口的观察，让它在删除已提交后才发出旧编辑。只清空记录时仍应接受设置。
    @Test(arguments: ["clear", "hidden", "reopened", "deleteAgain"])
    func staleWindowAfterRemoval(action: String) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root, transport: try MockIMProvider())
        let directory = ConversationDirectory(session: environment)
        defer { await environment.close(after: []) }
        try await environment.ready()
        let repo = try await environment.service.value.repository
        let id = ChatContact.maya.rawValue
        try await repo.enqueue([.text("旧消息")], to: id)
        directory.observe(environment)
        try #require(await waitForCondition { directory.entries[.maya]?.lastMessage != nil })
        directory.stopObserving()
        let originalRevision = try #require(directory.deletionRevisions[.maya])
        try await repo.delete(in: id, removeConversation: action != "clear")
        if action == "reopened" || action == "deleteAgain" {
            try await repo.enqueue([.text("新消息")], to: id)
            try await repo.update(id, preferences: .init(alias: "新备注"), manualUnread: nil)
            // 旧详情确认清空的回调也不能清掉重建后的新消息。
            let service = try await environment.service.value
            await #expect(throws: IMFailure.identityConflict) {
                try await service.delete(in: id, localID: nil, expectedDeletionRevision: originalRevision)
            }
        }
        if action == "deleteAgain" {
            directory.removeFromDatabase(.maya, environment: environment)
        } else {
            directory.update(.maya) {
                $0.preferences.alias = "迟到编辑"
                $0.pinned = true
                $0.preferences.muted = true
                $0.unread = 1
            }
        }
        await directory.resetForLogout()?.value
        if action == "hidden" { try await repo.enqueue([.text("新消息")], to: id) }
        let row = try #require(try await repo.inboxRow(id))
        let clear = action == "clear"
        let expectedAlias = clear ? "迟到编辑" : (action == "hidden" ? "" : "新备注")
        #expect(row.preferences.alias == expectedAlias)
        #expect(row.deletionRevision == originalRevision + (clear ? 0 : 1))
        #expect(row.preferences.pinned == clear)
        #expect(row.preferences.muted == clear)
        #expect(row.manualUnread == clear)
        #expect(row.last?.content == (clear ? nil : .userText("新消息")))
        try await repo.database.verifyRecoveryIntegrity()
    }

    /// 本地已显示的编辑落库后不应再次刷新。另一窗口的修改和删除仍需送达。
    @Test func inboxPublishesOnlyChangedEntries() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "directory-updates", root: root)
        let directory = ConversationDirectory(session: environment)
        let peer = ConversationDirectory(session: environment)
        for window in [directory, peer] {
            window.observe(environment)
            try #require(await waitForCondition { window.entries[.lin] != nil && window.entries[.chen] != nil })
        }
        directory.open(.maya)
        var updates = 0
        var removed: [ChatContact] = []
        directory.changed = { updates += 1 }
        directory.contactRemoved = { removed.append($0) }

        // 用另一窗口看到的提交作为进度标记，避免依赖固定的回调延时。
        var draft = ChatDraftSnapshot(conversationID: ChatContact.maya.rawValue)
        draft.segments = [.text("未发送")]
        directory.update(.maya) { $0.draft = draft }
        try await ChatDraftEditor(environment: environment).save(draft).value
        try #require(await waitForCondition { peer.entries[.maya]?.draft?.segments == draft.segments })
        let pinned = try #require(directory.entries[.lin]).pinned
        directory.update(.lin) { $0.pinned.toggle() }
        try #require(await waitForCondition { peer.entries[.lin]?.pinned == !pinned })
        peer.update(.chen) { $0.preferences.alias = "新备注" }
        try #require(await waitForCondition { directory.entries[.chen]?.preferences.alias == "新备注" })
        #expect(directory.entries[.maya]?.draft == draft)
        #expect(updates == 3)

        // 新会话首次入库时内容可能完全相同，仍要记住它，以便识别后续删除。
        try await environment.service.value.repository.delete(in: draft.conversationID, removeConversation: true)
        try #require(await waitForCondition { directory.entries[.maya] == nil })
        #expect(removed == [.maya])
        #expect(updates == 4)
        directory.stopObserving()
        peer.stopObserving()
        await environment.close(after: [])
    }

    /// 两个目录在同一轮主线程操作中登记同一张图，两个事务都失败时由最后一笔回收。
    @Test func twoRejectedWallpaperWritesReleaseSharedImport() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "two-windows", root: root)
        try await environment.ready()
        let repo = try await environment.service.value.repository
        let first = ConversationDirectory(session: environment)
        let second = ConversationDirectory(session: environment)
        for window in [first, second] {
            window.observe(environment)
            try #require(await waitForCondition { window.entries[.lin] != nil && window.entries[.chen] != nil })
        }
        try await repo.database.pool.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER refuse_both BEFORE INSERT ON chat_background
                BEGIN SELECT RAISE(ABORT, '拒绝两笔设置'); END
                """)
        }
        try first.applyPhoto(Data([1]), to: .lin)
        let photo = try #require(first.entries[.lin]?.preferences.wallpaper)
        let file = try #require(first.preferencesStore.photoURL(photo))
        second.update(.chen) { $0.preferences.wallpaper = photo }
        let left = first.resetForLogout()
        let right = second.resetForLogout()
        await left?.value
        await right?.value
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let rows = try await repo.database.pool.read { try repo.loadInbox($0) }
        #expect(rows.allSatisfy { $0.preferences.wallpaper == .system })
        await environment.close(after: [])
    }

    /// 另一笔事务已先提交该原图时，即使本窗口没有排队使用者也必须保留文件。
    @Test func failedImportPreservesCommittedWallpaper() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "shared", root: root)
        try await environment.ready()
        let repo = try await environment.service.value.repository
        let store = ChatWallpaperStore(photoDirectory: environment.wallpapers)
        let photo = try store.storePhoto(Data([3]))
        let file = try #require(store.photoURL(photo))
        let imports = environment.wallpaperImports
        let id = try #require(imports.reserve(photo, created: true))
        try await repo.update(ChatContact.chen.rawValue, preferences: .init(wallpaper: photo), manualUnread: nil)
        await imports.failed(id, repository: repo)
        #expect(try Data(contentsOf: file) == Data([3]))
        await environment.close(after: [])
    }

    /// 先写入有效的新图，再拒绝设置事务。排在后面的会话仍要能提交同一张图。
    @Test(arguments: [false, true])
    func rejectedPhotoOnlyReclaimsUnusedCreation(shared: Bool) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "photos", root: root)
        try await environment.ready()
        let repo = try await environment.service.value.repository
        let directory = ConversationDirectory(session: environment)
        let store = directory.preferencesStore
        let original = try store.storePhoto(Data([1]))
        let unrelated = try store.storePhoto(Data([2]))
        let id = ChatContact.lin.rawValue
        try await repo.update(id, preferences: .init(wallpaper: original), manualUnread: nil)
        directory.observe(environment)
        try #require(await waitForCondition {
            directory.entries[.lin]?.preferences.wallpaper == original && directory.entries[.chen] != nil
        })
        try await repo.database.pool.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER reject_wallpaper BEFORE UPDATE ON chat_background
                WHEN NEW.conversation_id='chat.lin' BEGIN SELECT RAISE(ABORT, '拒绝换图'); END
                """)
        }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(withCompressionQuality: 0.9) {
            UIColor.blue.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        try directory.applyPhoto(image, to: .lin)
        let fresh = try #require(directory.entries[.lin]?.preferences.wallpaper)
        let file = try #require(store.photoURL(fresh))
        #expect(try Data(contentsOf: file) == image)
        if shared { directory.update(.chen) { $0.preferences.wallpaper = fresh } }
        await directory.resetForLogout()?.value
        let rows = try await repo.database.pool.read { try repo.loadInbox($0) }
        #expect(rows.first { $0.conversation == id }?.preferences.wallpaper == original)
        #expect(rows.first { $0.conversation == ChatContact.chen.rawValue }?.preferences.wallpaper == (shared ? fresh : .system))
        #expect(FileManager.default.fileExists(atPath: file.path) == shared)
        let originalFile = try #require(store.photoURL(original))
        let unrelatedFile = try #require(store.photoURL(unrelated))
        #expect(try Data(contentsOf: originalFile) == Data([1]))
        #expect(try Data(contentsOf: unrelatedFile) == Data([2]))
        await environment.close(after: [])
    }

    /// 删除一行失败时，另一行的未提交草稿和已打开的背景页仍应属于原会话。
    @Test func deleteRollbackPreservesOtherEditor() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "rollback", root: root)
        let directory = ConversationDirectory(session: environment)
        defer {
            await directory.resetForLogout()?.value
            await environment.close(after: [])
        }
        try await environment.ready()
        let repo = try await environment.service.value.repository
        directory.observe(environment)
        try #require(await waitForCondition { directory.entries[.lin] != nil && directory.entries[.chen] != nil })
        directory.open(.chen)
        let id = ChatContact.chen.rawValue
        let draft = ChatDraftSnapshot(conversationID: id, segments: [.text("编辑中")])
        directory.update(.chen) { $0.draft = draft }
        let original = try #require(directory.entries[.chen])
        let page = ChatBackgroundController(entry: original, directory: directory)
        page.tableView(page.tableView, didSelectRowAt: IndexPath(row: 1, section: 2))
        let apply = try #require(page.navigationItem.rightBarButtonItem)
        let action = try #require(apply.action)
        try await repo.database.pool.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER reject_delete BEFORE UPDATE OF is_hidden ON conversation
                WHEN NEW.is_hidden=1 BEGIN SELECT RAISE(ABORT, '保留会话'); END
                """)
        }
        var failed = false
        directory.operationFailed = { if case .deleteConversation = $0 { failed = true } }
        directory.removeFromDatabase(.lin, environment: environment)
        directory.remove(.lin)
        try #require(await waitForCondition { failed && directory.entries[.lin] != nil })
        #expect(directory.entries[.chen]?.instanceID == original.instanceID)
        #expect(directory.entries[.chen]?.draft == draft)
        UIApplication.shared.sendAction(action, to: apply.target, from: apply, for: nil)
        await environment.enqueueSettings(for: ChatContact.chen.rawValue, after: nil) {}.value
        let row = try #require(try await repo.inboxRow(id))
        #expect(row.preferences.wallpaper == .mist)
    }

    /// 在真实窗口分别触发设置、删除和目录读取失败，检查提示与用户刚执行的操作一致。
    @Test func directoryFailuresPresentMatchingAlerts() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = ChatAccountSession(root: root)
        let environment = try await session.login(account: "alerts")
        try await environment.ready()
        let repo = try await environment.service.value.repository
        let split = ChatSplitViewController(chat: ChatSection(accountSession: session))
        let window = try await makeAppearedChatWindow(rootViewController: split)
        defer { window.isHidden = true }
        let directory = split.directory
        let id = ChatContact.lin.rawValue
        try #require(await waitForCondition { directory.entries[.lin] != nil })

        func checkAlert(_ key: String) async throws {
            try #require(await waitForCondition {
                guard let alert = split.presentedViewController as? UIAlertController else { return false }
                return alert.viewIfLoaded?.window === window && !alert.isBeingPresented && alert.transitionCoordinator == nil
            })
            let alert = try #require(split.presentedViewController as? UIAlertController)
            #expect(alert.message == Localization.text(key))
            #expect(alert.message != Localization.text("imessage.draft.restoreFailed"))
            split.dismiss(animated: false)
            try #require(await waitForCondition { split.presentedViewController == nil })
        }

        directory.update(.lin) { $0.preferences.wallpaper = .photo(UUID()) }
        try await checkAlert("chats.settings.saveFailed")
        try await repo.database.pool.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER reject_delete BEFORE UPDATE OF is_hidden ON conversation
                WHEN NEW.is_hidden=1 BEGIN SELECT RAISE(ABORT, '保留会话'); END
                """)
        }
        let peer = ChatSection(accountSession: session)
        try #require(await waitForCondition { peer.directory.entries[.lin] != nil })
        peer.directory.update(.lin) { $0.preferences.alias = "保留编辑" }
        split.remove(.lin)
        try await checkAlert("chats.deleteFailed")
        try #require(await waitForCondition { directory.entries[.lin]?.preferences.alias == "保留编辑" })
        peer.disconnectWindow()
        try await repo.update(id, preferences: .init(wallpaper: .mist), manualUnread: nil)
        try await repo.database.pool.write { db in
            try db.execute(sql: "UPDATE chat_background SET color_value='invalid' WHERE conversation_id=?", arguments: [id])
        }
        try await checkAlert("chats.loadFailed")
        // 单个损坏的背景仍要提示，但不能结束整个目录的订阅。
        try await repo.update(ChatContact.chen.rawValue, preferences: .init(alias: "其他会话更新"), manualUnread: nil)
        try #require(await waitForCondition { directory.entries[.chen]?.preferences.alias == "其他会话更新" })
        #expect(directory.entries[.lin]?.preferences.wallpaper == .system)
        #expect(split.presentedViewController == nil)
        let stored = try await repo.database.pool.read { db in
            try String.fetchOne(db, sql: "SELECT color_value FROM chat_background WHERE conversation_id=?", arguments: [id])
        }
        #expect(stored == "invalid")
        try await repo.update(id, preferences: .init(wallpaper: .sage), manualUnread: nil)
        try #require(await waitForCondition { directory.entries[.lin]?.preferences.wallpaper == .sage })
        await session.logout()
    }

    /// 窗口断开后立刻退出，不能在草稿队列放行之前关闭原账号数据库。
    @Test func disconnectedWindowFlushesDraftBeforeLogout() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = ChatAccountSession(root: root)
        let environment = try await session.login(account: "first")
        let service = try await environment.service.value
        let section = ChatSection(accountSession: session)
        try #require(await waitForCondition { section.directory.entries[.lin] != nil })
        section.select(.lin)
        let page = try #require(section.selectedChat)
        page.loadViewIfNeeded()
        try #require(await waitForCondition { !page.isRestoringDraft })
        let drafts = try #require(page.databaseTimeline?.drafts)
        let id = ChatContact.lin.rawValue
        // 只暂停这个页面的队列，数据库写队列保持畅通。取消占位操作，不推进草稿修订号。
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let blocker: Task<Void, Error> = drafts.enqueue(for: id) { _ in
            for await _ in gate.stream {}
            throw CancellationError()
        }
        page.composerView.textView.insertText("断开前的草稿")
        let expected = page.makeDraftSnapshot()
        try #require(!expected.isEmpty)
        section.disconnectWindow()
        var finished = false
        let logout = Task {
            await session.logout()
            finished = true
        }
        for _ in 0..<200 {
            if await service.connection == .stopped { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(await service.connection == .stopped)
        #expect(await waitForCondition(attempts: 25) { finished } == false)
        gate.continuation.finish()
        _ = await blocker.result
        await logout.value
        let reopened = try await session.login(account: "first")
        let row = try await reopened.service.value.repository.inboxRow(id)
        #expect(row?.draft?.segments == expected.segments)
        await session.logout()
    }

    /// 让第一笔备注停在真实写事务内，确保第二笔在服务停止时仍排在窗口队列中。
    @Test func queuedSettingsSurviveLogout() async throws {
        try await checkQueuedSettings(disconnect: false)
    }

    /// 已断开的窗口不再收到退出回调，原账号仍需等待整条设置队列。
    @Test func disconnectedWindowFlushesSettingsBeforeLogout() async throws {
        try await checkQueuedSettings(disconnect: true)
    }

    private func checkQueuedSettings(disconnect: Bool) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = ChatAccountSession(root: root)
        let environment = try await session.login(account: "first")
        let service = try await environment.service.value
        let section = ChatSection(accountSession: session)
        let directory = section.directory
        try #require(await waitForCondition { directory.entries[.lin] != nil })
        try await logoutWithPausedEdit(session, service: service, directory: directory) {
            directory.update(.lin) { $0.preferences.alias = "第二笔" }
            if disconnect { section.disconnectWindow() }
        }
        #expect(directory.entries.isEmpty)
        await #expect(throws: CancellationError.self) {
            try await service.update(ChatContact.lin.rawValue, preferences: .init(alias: "迟到"), manualUnread: nil)
        }
        for (account, expected) in [("second", ""), ("first", "第二笔")] {
            let next = try await session.login(account: account)
            if disconnect { #expect(section.environment == nil) }
            let repo = try await next.service.value.repository
            let alias = try await repo.database.pool.read { db in
                try repo.loadInbox(db, conversations: [ChatContact.lin.rawValue]).first?.preferences.alias
            }
            #expect(alias == expected)
        }
        await session.logout()
        withExtendedLifetime(section) {}
    }

    /// 同账号另一窗口删除后，即使原窗口断开并立即退出，重建的会话也不能带回旧设置。
    @Test func queuedSettingsCannotSurvivePeerDeletion() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = ChatAccountSession(root: root)
        let environment = try await session.login(account: "first")
        let service = try await environment.service.value
        let left = ChatSection(accountSession: session)
        let right = ChatSection(accountSession: session)
        try #require(await waitForCondition {
            left.directory.entries[.lin] != nil && right.directory.entries[.lin] != nil
        })
        let store = left.directory.preferencesStore
        let wallpaper = try store.storePhoto(Data([1]))
        let file = try #require(store.photoURL(wallpaper))
        try await logoutWithPausedEdit(session, service: service, directory: left.directory) {
            left.directory.update(.lin) {
                $0.preferences = .init(alias: "删除前", muted: true, pinned: true, wallpaper: wallpaper)
                $0.unread = 1
            }
            right.remove(.lin)
            left.disconnectWindow()
        }

        let next = try await session.login(account: "first")
        let repo = try await next.service.value.repository
        let id = ChatContact.lin.rawValue
        try #require(try await repo.inboxRow(id) == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try await repo.enqueue([.text("重建会话")], to: id)
        let row = try #require(try await repo.inboxRow(id))
        #expect(row.preferences.alias.isEmpty)
        #expect(!row.preferences.pinned)
        #expect(!row.preferences.muted)
        #expect(row.preferences.wallpaper == .system)
        #expect(!row.manualUnread)

        // 删除只清除旧设置，重建后的编辑仍然可以保存，清空记录也应保留这些设置。
        try #require(await waitForCondition { right.directory.entries[.lin] != nil })
        right.directory.update(.lin) { $0.preferences.alias = "重建后" }
        await right.directory.resetForLogout()?.value
        try await repo.delete(in: id)
        let cleared = try #require(try await repo.inboxRow(id))
        #expect(cleared.preferences.alias == "重建后")
        #expect(cleared.last == nil)
        await session.logout()
    }

    /// 让首笔备注停留在真实写事务内。后续操作入队并停服后才放行，以稳定覆盖关库前的等待顺序。
    private func logoutWithPausedEdit(_ session: ChatAccountSession, service: ChatService,
                                      directory: ConversationDirectory, enqueue: () -> Void) async throws {
        let entered = OSAllocatedUnfairLock(initialState: false)
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        try await service.repository.database.pool.write { db in
            db.add(function: DatabaseFunction("pause_edit", argumentCount: 0) { _ in
                entered.withLock { $0 = true }
                guard release.wait(timeout: .now() + 10) == .success else { throw CancellationError() }
                return 1
            })
            try db.execute(sql: """
                CREATE TEMP TRIGGER pause_first BEFORE INSERT ON conversation_setting
                WHEN NEW.alias='第一笔' BEGIN SELECT pause_edit(); END
                """)
        }
        directory.update(.lin) { $0.preferences.alias = "第一笔" }
        try #require(await waitForCondition { entered.withLock { $0 } })
        enqueue()
        let logout = Task { await session.logout() }
        for _ in 0..<200 {
            if await service.connection == .stopped { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(await service.connection == .stopped)
        release.signal()
        await logout.value
    }

    /// 覆盖两个阈值的两侧，并验证辅助字号可独立触发单栏。
    @Test func layoutHysteresisAndDynamicType() {
        guard #available(iOS 26.0, *) else { return }
        for width in [320, 390, 600, 719, 720, 759, 760, 834, 1024] {
            #expect(ChatSplitViewController.expands(width: CGFloat(width), previous: nil, accessibilitySize: false) == (width >= 760))
            #expect(ChatSplitViewController.expands(width: CGFloat(width), previous: true, accessibilitySize: false) == (width >= 720))
            #expect(!ChatSplitViewController.expands(width: CGFloat(width), previous: true, accessibilitySize: true))
        }
    }

    /// 在同一个已挂载的分栏实例上连续变宽、变窄，检查 UIKit 的真实折叠状态和详情生命周期。
    @Test func resizingMountedSplitPreservesDetailAndDraft() async throws {
        guard #available(iOS 26.0, *) else { return }
        let split = ChatSplitViewController()
        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host, size: CGSize(width: 1024, height: 780))
        defer { window.isHidden = true }
        host.addChild(split)
        host.view.addSubview(split.view)
        split.didMove(toParent: host)
        for (width, collapsed) in [(390, true), (834, false), (750, false), (680, true), (750, true), (834, false)] {
            // 测试给出的是可读宽度。横向 Duo 的系统栏可能占用左缘，从宿主安全区起点放置容器。
            split.view.frame = CGRect(x: host.view.safeAreaLayoutGuide.layoutFrame.minX, y: 0, width: CGFloat(width), height: 720)
            split.view.setNeedsLayout()
            split.view.layoutIfNeeded()
            let reachedExpectedMode = await waitForCondition { split.isCollapsed == collapsed }
            #expect(reachedExpectedMode, "目标宽度 \(width)，实际安全区 \(split.view.safeAreaLayoutGuide.layoutFrame)，窗口 \(window.bounds)，水平尺寸类别 \(split.traitCollection.horizontalSizeClass.rawValue)，期望折叠 \(collapsed)")
            if split.selectedChat == nil {
                split.select(.lin)
                let detail = try #require(split.selectedChat)
                detail.loadViewIfNeeded()
                // 栈顶在动画开始时就会变化。等页面真实可交互后再点击，避免连续推入两个控制器。
                func visible(_ page: UIViewController) -> Bool {
                    guard let navigation = page.navigationController else { return false }
                    return navigation.topViewController === page && page.viewIfLoaded?.window === window
                        && navigation.transitionCoordinator == nil
                }
                try #require(await waitForCondition { !detail.isRestoringDraft && visible(detail) })
                detail.composerView.textView.insertText("Resize with draft")
                detail.showSettings()
                let settings = try #require(detail.settingsPage)
                try #require(await waitForCondition { visible(settings) })
                try #require(split.directory.entries[.lin] != nil)
                settings.tableView(settings.tableView, didSelectRowAt: IndexPath(row: 0, section: 2))
                try #require(await waitForCondition {
                    guard let gallery = detail.navigationController?.topViewController as? ChatBackgroundController else { return false }
                    return visible(gallery)
                })
                let gallery = try #require(detail.navigationController?.topViewController as? ChatBackgroundController)
                gallery.tableView(gallery.tableView, didSelectRowAt: IndexPath(row: 3, section: 2))
            } else {
                let gallery = try #require(split.selectedChat?.navigationController?.topViewController as? ChatBackgroundController)
                #expect(gallery.navigationItem.rightBarButtonItem?.isEnabled == true)
                #expect(split.directory.entries[.lin]?.preferences.wallpaper == .system)
                #expect(split.selectedChat?.composerView.plainDraftText == "Resize with draft")
                #expect(split.selectedChat?.hasCleanedUpChat == false)
            }
            // 设置页覆盖详情时也要同步栏位，返回详情后窄屏只保留系统返回按钮。
            let leading = split.selectedChat?.navigationItem.leftBarButtonItem
            #expect((leading?.accessibilityIdentifier == "chats.sidebar") == !collapsed)
        }
    }

    @Test func clearingMessageFilesRespectsDraftsAndActiveFileLeases() throws {
        guard #available(iOS 26.0, *) else { return }
        let store = PageAttachmentStore()
        defer { store.removeAll() }
        let owned = store.makeFileURL(prefix: "sent", pathExtension: "caf")
        let draftURL = store.makeFileURL(prefix: "draft", pathExtension: "caf")
        try Data([1]).write(to: owned)
        try Data([2]).write(to: draftURL)
        let sent = ChatCore.Attachment.audio(.init(fileURL: owned, duration: 1, waveform: []))
        let draft = ChatCore.Attachment.audio(.init(fileURL: draftURL, duration: 1, waveform: []))
        store.registerCommitted(sent)
        store.registerDraft(draft)
        let release = store.acquireFileLease()
        store.clearMessageFiles([Message(id: 1, direction: .incoming, content: .attachment(draft), sentAt: .now, deliveryState: nil)])
        #expect(FileManager.default.fileExists(atPath: owned.path))
        release()
        #expect(!FileManager.default.fileExists(atPath: owned.path))
        #expect(FileManager.default.fileExists(atPath: draftURL.path))
        #expect(store.commitDraft(id: draft.id))
    }

    @Test func importedPhotoIsPreviewedBeforeApplyAndFailureCanRetry() async throws {
        guard #available(iOS 26.0, *) else { return }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = ChatSession(account: "preview", root: folder)
        defer { await session.close() }
        try await session.ready()
        let directory = ConversationDirectory(session: session)
        directory.open(.lin)
        directory.open(.chen)
        let entry = try #require(directory.entries[.chen])
        let root = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let window = try makeVisibleTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let page = ChatBackgroundController(entry: entry, directory: directory)
        func transitionState(_ stage: String) -> String {
            let scenes = UIApplication.shared.connectedScenes.map {
                "\($0.session.persistentIdentifier.prefix(8))=\($0.activationState.rawValue)"
            }
            return "\(stage) 场景 \(scenes)，目标 \(window.windowScene?.session.persistentIdentifier.prefix(8) ?? "-")，挂载 \(page.viewIfLoaded?.window === window)，返回 \(root.viewIfLoaded?.window === window)，转场 \(nav.transitionCoordinator != nil)"
        }
        print(transitionState("壁纸入栈前"))
        nav.pushViewController(page, animated: false)
        let png = try #require(Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
            .appending(path: "preview-image-03.jpg")
        // 控制器入栈后可能尚未挂到窗口，提示框出现和消失也各有独立转场。
        let mounted = await waitForCondition {
            page.viewIfLoaded?.window === window && nav.transitionCoordinator == nil
        }
        try #require(mounted, "\(transitionState("壁纸入栈"))")
        page.importPhoto(from: NSItemProvider())
        try #require(await waitForCondition {
            guard let alert = page.presentedViewController as? UIAlertController else { return false }
            return alert.viewIfLoaded?.window != nil && !alert.isBeingPresented && alert.transitionCoordinator == nil
        })
        page.dismiss(animated: false)
        try #require(await waitForCondition {
            page.presentedViewController == nil && page.transitionCoordinator == nil && nav.transitionCoordinator == nil
        })
        let provider = NSItemProvider()
        provider.registerFileRepresentation(forTypeIdentifier: UTType.jpeg.identifier, fileOptions: [], visibility: .all) { finish in
            finish(png, false, nil)
            return nil
        }
        page.importPhoto(from: provider)
        let item = try #require(page.navigationItem.rightBarButtonItem)
        try #require(await waitForCondition { item.isEnabled })
        #expect(directory.entries[.chen]?.preferences.wallpaper == .system)
        let action = try #require(item.action)
        UIApplication.shared.sendAction(action, to: item.target, from: item, for: nil)
        // 同时验证应用成功后确实返回上一页，避免只验证写入而漏掉导航失败。
        let returned = await waitForCondition {
            nav.topViewController === root && root.viewIfLoaded?.window === window && nav.transitionCoordinator == nil
        }
        try #require(returned, "\(transitionState("壁纸返回"))")
        let applied = try #require(directory.entries[.chen]?.preferences.wallpaper)
        let photo = try #require(directory.preferencesStore.photoURL(applied))
        #expect(UIImage(contentsOfFile: photo.path) != nil)
        #expect(directory.entries[.lin]?.preferences.wallpaper == .system)
    }

    @Test func photoBackgroundRemainsLegibleInDarkAndLightContainers() async throws {
        guard #available(iOS 26.0, *) else { return }
        let directory = ConversationDirectory()
        directory.open(.lin)
        var entry = try #require(directory.entries[.lin])
        entry.preferences.wallpaper = .artwork(.botanical)
        let page = ChatBackgroundController(entry: entry, directory: directory)
        let window = try await makeAppearedChatWindow(rootViewController: UINavigationController(rootViewController: page))
        defer { window.isHidden = true }
        for style in [UIUserInterfaceStyle.dark, .light] {
            window.overrideUserInterfaceStyle = style
            window.layoutIfNeeded()
            page.tableView.layoutIfNeeded()
            let cell = try #require(page.tableView.cellForRow(at: IndexPath(row: 0, section: 0)))
            let background = try #require(cell.backgroundView as? ChatWallpaperView)
            #expect(background.traitCollection.userInterfaceStyle == style)
            let expected = UIColor.systemBackground.resolvedColor(with: background.traitCollection)
            #expect(background.backgroundColor?.resolvedColor(with: background.traitCollection) == expected)
            let image = try #require(background.subviews.compactMap { $0 as? UIImageView }.first)
            #expect(image.image != nil && image.alpha < 0.5)
            let capture = UIGraphicsImageRenderer(bounds: cell.bounds).image { _ in
                cell.drawHierarchy(in: cell.bounds, afterScreenUpdates: true)
            }
            Testing.Attachment.record(capture, named: style == .dark ? "wallpaper-dark.png" : "wallpaper-light.png")
        }
    }

    @Test func everyBundledWallpaperRendersAndRestoresByIdentity() throws {
        guard #available(iOS 26.0, *) else { return }
        #expect(ChatArtwork.allCases.count == 9)
        for art in ChatArtwork.allCases {
            let image = try #require(art.image())
            #expect(art.image(thumbnail: true)?.size.height == 420)
            #expect(image.size.height >= 1024)
            let wallpaper = ChatWallpaper.artwork(art)
            #expect(try JSONDecoder().decode(ChatWallpaper.self, from: JSONEncoder().encode(wallpaper)) == wallpaper)
        }
    }

    @Test func settingsRestoreForEachContactAndReplacePhotoSafely() async throws {
        guard #available(iOS 26.0, *) else { return }
        let name = UUID().uuidString
        let folder = URL.temporaryDirectory.appending(path: name)
        defer { try? FileManager.default.removeItem(at: folder) }
        let environment = ChatSession(account: "me", root: folder, seed: true)
        let directory = ConversationDirectory(session: environment)
        directory.observe(environment)
        try #require(await waitForCondition { directory.entries[.chen]?.lastMessage != nil })
        let store = directory.preferencesStore
        directory.open(.maya)
        let original = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 100)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 100))
        }
        let file = URL.temporaryDirectory.appending(path: name + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        try original.pngData()?.write(to: file)
        let data = try #require(ChatBackgroundController.photoData(at: file))
        #expect(UIImage(data: data)?.cgImage?.width == 2048)
        let wallpaper = try store.storePhoto(data)
        let photo = try #require(store.photoURL(wallpaper))
        directory.update(.maya) { $0.preferences = .init(alias: "Sky", muted: true, pinned: true, wallpaper: wallpaper) }
        await directory.resetForLogout()?.value
        try await environment.service.value.repository.delete(in: ChatContact.chen.rawValue)
        await environment.close(after: [])
        let reopened = ChatSession(account: "me", root: folder, seed: true)
        let restored = ConversationDirectory(session: reopened)
        restored.observe(reopened)
        try #require(await waitForCondition { restored.entries[.maya] != nil })
        #expect(restored.contacts(matching: "").first == .maya)
        #expect(restored.contacts(matching: "sky") == [.maya])
        #expect(restored.contacts(matching: "Maya") == [.maya])
        #expect(restored.entries[.maya]?.preferences.muted == true)
        #expect(restored.entries[.maya]?.preferences.wallpaper == wallpaper)
        #expect(restored.entries[.chen]?.preferences.historyCleared == true)
        #expect(restored.entries[.chen]?.unread == 0)
        #expect(restored.entries[.chen]?.lastMessage == nil)
        #expect(restored.entries[.lin]?.lastMessage != nil)
        #expect(ChatBackgroundController.photoData(at: folder) == nil)
        #expect(FileManager.default.fileExists(atPath: photo.path))
        restored.update(.maya) { $0.preferences.wallpaper = .system }
        await restored.resetForLogout()?.value
        #expect(!FileManager.default.fileExists(atPath: photo.path))
        await reopened.close(after: [])
    }

    /// A 的离屏回调只能更新 A；删除后重建同一联系人必须得到新的空会话。
    @Test func switchingAndDeletingIsolatesSessionResources() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "me", root: root)
        let session = ChatAccountSession(root: root, initial: environment)
        let split = ChatSplitViewController(chat: ChatSection(accountSession: session))
        try await environment.ready()
        let repo = try await environment.service.value.repository
        try #require(await waitForCondition { split.directory.entries[.lin] != nil })
        split.select(.lin)
        let lin = try #require(split.selectedChat)
        lin.loadViewIfNeeded()
        try #require(await waitForCondition { !lin.isRestoringDraft })
        lin.composerView.textView.insertText("unsent note")
        split.select(.maya)
        let maya = try #require(split.selectedChat)
        maya.loadViewIfNeeded()
        #expect(maya.viewModel.messages.isEmpty)
        #expect(maya.composerView.plainDraftText.isEmpty)
        // 对方消息从仓库进入，验证离屏未读和仍未发送第一条消息的当前会话。
        let id = ChatContact.lin.rawValue
        let request = IMSendRequest(conversation: id, sender: id, clientID: "incoming", body: .text("收到"), time: 10)
        try await repo.merge([.init(request: request, serverID: "incoming", sequence: 1, time: 10)])
        #expect(await waitForCondition { split.directory.entries[.lin]?.unread == 1 })
        #expect(split.directory.entries[.maya]?.unread == 0)
        split.select(.lin)
        #expect(split.selectedChat === lin)
        #expect(lin.composerView.plainDraftText == "unsent note")
        split.remove(.lin)
        #expect(lin.hasCleanedUpChat)
        split.select(.lin)
        #expect(split.selectedChat !== lin)
        #expect(split.selectedChat?.viewModel.messages.isEmpty == true)
        await session.logout()
    }

    /// 导入失败保留原槽位，重新提供可读文件后重试；期间切换会话不会消费或移动草稿。
    @Test func failedMediaCanRetryAfterSwitchingConversations() async throws {
        guard #available(iOS 26.0, *) else { return }
        let split = ChatSplitViewController()
        split.select(.maya)
        let chat = try #require(split.selectedChat)
        chat.loadViewIfNeeded()
        let picker = chat.photoController
        let entry = PhotoPickerController.DraftEntry(assetIdentifier: nil, waitsForDisplaySize: true)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        let provider = NSItemProvider()
        provider.registerFileRepresentation(forTypeIdentifier: UTType.png.identifier, fileOptions: [], visibility: .all) { completion in
            completion(file, false, nil)
            return Progress(totalUnitCount: 1)
        }
        picker.entries = [entry]
        picker.pendingImports.append(.init(provider: provider, entry: entry, generation: picker.generation))
        picker.drainImports()
        #expect(await waitForCondition { entry.content == .failed })
        #expect(picker.draft?.canSend == false)
        #expect(picker.draft?.visibleItems.first?.id == entry.id)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        try image.pngData()?.write(to: file)
        #expect(picker.retryImport(id: entry.id))
        split.select(.noor)
        #expect(await waitForCondition { picker.draft?.canSend == true })
        #expect(split.selectedChat?.photoController.draft == nil)
        split.select(.maya)
        #expect(split.selectedChat?.photoController.draft?.items.first?.id == entry.id)
    }

    /// 编辑草稿不改变排序；重启读取清单后，原本没有示例消息的联系人也可重新进入。
    @Test func pinningDraftsAndRestoration() async throws {
        guard #available(iOS 26.0, *) else { return }
        let directory = ConversationDirectory()
        directory.open(.maya)
        directory.open(.maya)
        let initial = directory.contacts(matching: "")
        var draft = ChatDraftSnapshot(conversationID: ChatContact.maya.rawValue)
        draft.segments = [.text("Keep this draft")]
        directory.update(.maya) { $0.draft = draft }
        #expect(directory.contacts(matching: "") == initial)
        directory.update(.maya) { $0.pinned = true }
        #expect(directory.contacts(matching: "").first == .maya)
        #expect(directory.contacts(matching: "aya") == [.maya])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "me", root: root)
        try await ChatDraftEditor(environment: environment).save(draft).value
        await environment.close(after: [])
        let reopened = ChatSession(account: "me", root: root)
        let restored = ConversationDirectory(session: reopened)
        restored.observe(reopened)
        try #require(await waitForCondition { restored.entries[.maya]?.draft != nil })
        #expect(restored.entries[.maya]?.summary.contains("Keep this draft") == true)
        #expect(restored.entries.values.compactMap(\.draft).count == 1)
        restored.stopObserving()
        await reopened.close(after: [])
    }
}

extension ConversationDirectoryTests {
    /// 两个窗口从同一张照片开始，暂停观察模拟另一窗口尚未收到数据库通知。
    @Test(arguments: [false, true])
    func concurrentPinAndWallpaper(photoFirst: Bool) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "me", root: root)
        try await environment.ready()
        let repo = try await environment.service.value.repository
        let left = ConversationDirectory(session: environment)
        let right = ConversationDirectory(session: environment)
        let store = left.preferencesStore
        let old = try store.storePhoto(Data([1]))
        let new = try store.storePhoto(Data([2]))
        let oldFile = try #require(store.photoURL(old))
        let newFile = try #require(store.photoURL(new))
        let id = ChatContact.maya.rawValue
        try await repo.update(id, preferences: .init(wallpaper: old), manualUnread: nil)
        for window in [left, right] {
            window.observe(environment)
            try #require(await waitForCondition { window.entries[.maya]?.preferences.wallpaper == old })
            window.stopObserving()
        }
        for window in photoFirst ? [left, right] : [right, left] {
            window.update(.maya) { entry in
                if window === left {
                    entry.preferences.wallpaper = new
                } else {
                    entry.pinned = true
                    entry.preferences.muted = true
                    entry.preferences.alias = "朋友"
                }
            }
            await window.resetForLogout()?.value
        }
        // 已回收的旧文件不能覆盖新设置，也不能触发第二次回收。
        await #expect(throws: IMFailure.invalidContent) {
            try await repo.update(id, preferences: .init(wallpaper: old), manualUnread: nil)
        }
        var inbox = repo.inbox(conversations: [id]).makeAsyncIterator()
        let row = try await inbox.next()?.first
        #expect(row?.preferences == ChatPreferences(alias: "朋友", muted: true, pinned: true, wallpaper: new))
        #expect(!FileManager.default.fileExists(atPath: oldFile.path))
        #expect(try Data(contentsOf: newFile) == Data([2]))
        await environment.close(after: [])
    }
}

extension ConversationDirectoryTests {
    /// 保存前失效的壁纸不能留在窗口里，恢复文件后应允许重选同一张照片。
    @Test(arguments: [false, true]) func wallpaperRollback(missing: Bool) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let env = ChatSession(account: "me", root: root)
        // 直接取仓库不会标记宿主已就绪，导入壁纸前须走正式登录路径。
        try await env.ready()
        let repo = try await env.service.value.repository
        let directory = ConversationDirectory(session: env)
        let store = directory.preferencesStore
        let previous = try store.storePhoto(Data([1]))
        let new = try store.storePhoto(Data([2]))
        let file = try #require(store.photoURL(new))
        let original = try #require(store.photoURL(previous))
        let id = ChatContact.maya.rawValue
        try await repo.update(id, preferences: .init(wallpaper: previous), manualUnread: nil)
        directory.observe(env)
        try #require(await waitForCondition { directory.entries[.maya]?.preferences.wallpaper == previous })
        if missing { try FileManager.default.removeItem(at: file) }
        var rejected = false
        directory.operationFailed = { failure in
            #expect(failure == .saveSettings)
            rejected = true
        }
        directory.update(.maya) { $0.preferences.wallpaper = new }
        if missing {
            try #require(await waitForCondition { rejected })
            #expect(directory.entries[.maya]?.preferences.wallpaper == previous)
            #expect(FileManager.default.fileExists(atPath: original.path))
            let saved = try await repo.database.pool.read { db in
                try repo.loadInbox(db, conversations: [id]).first?.preferences.wallpaper
            }
            #expect(saved == previous)
            try Data([2]).write(to: file)
            directory.update(.maya) { $0.preferences.wallpaper = new }
        }
        await directory.resetForLogout()?.value
        let result = try await repo.database.pool.read { db in
            try repo.loadInbox(db, conversations: [id]).first?.preferences.wallpaper
        }
        #expect(result == new)
        await env.close(after: [])
    }
}

extension ConversationDirectoryTests {
    /// 另一窗口替换并回收原图后，失败的多字段写入要回到主库，并保留后续编辑。
    @Test(arguments: ["alias", "photo", "logout"])
    func failedWallpaperWithQueuedEdit(action: String) async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let env = ChatSession(account: "me", root: root)
        try await env.ready()
        let repo = try await env.service.value.repository
        let left = ConversationDirectory(session: env)
        let right = ConversationDirectory(session: env)
        let store = left.preferencesStore
        let id = ChatContact.maya.rawValue
        let old = try store.storePhoto(Data([1]))
        let other = try store.storePhoto(Data([2]))
        let valid = try store.storePhoto(Data([3]))
        try await repo.update(id, preferences: .init(wallpaper: old), manualUnread: nil)
        for directory in [left, right] {
            directory.observe(env)
            try #require(await waitForCondition { directory.entries[.maya]?.preferences.wallpaper == old })
            directory.stopObserving()
        }
        right.update(.maya) { $0.preferences.wallpaper = other }
        await right.resetForLogout()?.value
        let expected = action == "photo" ? valid : other
        var rejected = false
        left.operationFailed = { failure in
            #expect(failure == .saveSettings)
            rejected = true
            #expect(left.entries[.maya]?.preferences.wallpaper == expected)
            #expect(left.entries[.maya]?.preferences.alias == "新备注")
            #expect(left.entries[.maya]?.pinned == false)
            #expect(left.entries[.maya]?.unread == 0)
        }
        left.update(.maya) {
            $0.preferences.wallpaper = .photo(UUID())
            $0.pinned = true
            $0.unread = 1
        }
        if action != "logout" {
            left.update(.maya) {
                $0.preferences.alias = "新备注"
                if action == "photo" { $0.preferences.wallpaper = valid }
            }
            try #require(await waitForCondition { rejected })
        }
        await left.resetForLogout()?.value
        #expect(left.entries.isEmpty)
        #expect(rejected == (action != "logout"))
        let saved = try await repo.database.pool.read { db in
            try repo.loadInbox(db, conversations: [id]).first
        }
        #expect(saved?.preferences == ChatPreferences(alias: action == "logout" ? "" : "新备注", wallpaper: expected))
        #expect(saved?.manualUnread == false)
        let file = try #require(store.photoURL(expected))
        #expect(FileManager.default.fileExists(atPath: file.path))
        await env.close(after: [])
    }
}

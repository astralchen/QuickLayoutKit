import GRDB
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Demo

@MainActor
@Suite(.serialized, .enabled(if: ChatTestAvailability.isSupported))
struct ConversationDirectoryTests {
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
        let sent = Demo.Attachment.audio(.init(fileURL: owned, duration: 1, waveform: []))
        let draft = Demo.Attachment.audio(.init(fileURL: draftURL, duration: 1, waveform: []))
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
        let directory = ConversationDirectory(photoDirectory: folder)
        directory.open(.lin)
        directory.open(.chen)
        let entry = try #require(directory.entries[.chen])
        let root = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let window = try makeVisibleTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let page = ChatBackgroundController(entry: entry, directory: directory)
        nav.pushViewController(page, animated: false)
        let png = try #require(Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
            .appending(path: "preview-image-03.jpg")
        // 控制器入栈后可能尚未挂到窗口，提示框出现和消失也各有独立转场。
        try #require(await waitForCondition {
            page.viewIfLoaded?.window === window && nav.transitionCoordinator == nil
        })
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
        try #require(await waitForCondition {
            nav.topViewController === root && root.viewIfLoaded?.window === window && nav.transitionCoordinator == nil
        })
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
        let environment = ChatEnvironment(account: "me", root: folder, seed: true)
        let directory = ConversationDirectory(photoDirectory: environment.wallpapers)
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
        let reopened = ChatEnvironment(account: "me", root: folder, seed: true)
        let restored = ConversationDirectory(photoDirectory: reopened.wallpapers)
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
        let environment = ChatEnvironment(account: "me", root: root)
        let session = ChatAccountSession(root: root, initial: environment)
        let split = ChatSplitViewController(chat: ChatSection(accountSession: session))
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
        let environment = ChatEnvironment(account: "me", root: root)
        try await DatabaseDraftStore(environment: environment).save(draft).value
        await environment.close(after: [])
        let reopened = ChatEnvironment(account: "me", root: root)
        let restored = ConversationDirectory(photoDirectory: reopened.wallpapers)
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
        let environment = ChatEnvironment(account: "me", root: root)
        let repo = try await environment.service.value.repository
        let left = ConversationDirectory(photoDirectory: environment.wallpapers)
        let right = ConversationDirectory(photoDirectory: environment.wallpapers)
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
        let env = ChatEnvironment(account: "me", root: root)
        let repo = try await env.service.value.repository
        let directory = ConversationDirectory(photoDirectory: env.wallpapers)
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
        directory.observationFailed = { rejected = true }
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
        let env = ChatEnvironment(account: "me", root: root)
        let repo = try await env.service.value.repository
        let left = ConversationDirectory(photoDirectory: env.wallpapers)
        let right = ConversationDirectory(photoDirectory: env.wallpapers)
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
        left.observationFailed = {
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

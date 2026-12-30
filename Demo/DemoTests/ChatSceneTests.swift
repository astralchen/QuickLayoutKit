@testable import ChatCore
@testable import ChatMock
@testable import ChatRuntime
@testable import ChatStorage
#if targetEnvironment(simulator)
import Testing
import UIKit
@testable import Demo

/// 仅由隔离脚本启用。在宿主应用内请求真实的第二个系统场景，不用同一 Scene 上的两个 UIWindow 代替。
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_SCENES"] == "1"), .serialized)
struct ChatSceneTests {
    private var application: UIApplication { .shared }

    private func waitUntil(_ ready: () -> Bool) async throws -> Bool {
        for _ in 0..<300 {
            if ready() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return ready()
    }

    private func root(_ scene: UIWindowScene) -> PadSplitViewController? {
        (scene.delegate as? SceneDelegate)?.window?.rootViewController as? PadSplitViewController
    }

    @available(iOS 26, *)
    private func openWindow(from first: UIWindowScene) async throws -> UIWindowScene {
        let existing = application.connectedScenes
        let options = UIScene.ActivationRequestOptions()
        options.requestingScene = first
        application.activateSceneSession(for: .init(options: options)) { error in
            Issue.record("无法创建第二个场景 \(error)")
        }
        // 新场景挂载根视图时，系统可能还在执行窗口出现转场。进入前台后再切换标签和列。
        func added() -> UIWindowScene? {
            application.connectedScenes.subtracting(existing).compactMap { $0 as? UIWindowScene }
                .first { scene in
                    guard scene.activationState == .foregroundActive, let host = root(scene) else { return false }
                    return host.viewIfLoaded?.window != nil && host.transitionCoordinator == nil
                }
        }
        let connected = try await waitUntil { added() != nil }
        try #require(connected)
        return try #require(added())
    }

    /// 两个窗口分别跟随尾页和阅读历史。覆盖单批两页及订阅交接时分批到达两种情况。
    @available(iOS 26, *)
    private func verifyBurst(_ repository: ChatMessageRepository, latest: ChatViewController,
                             reader: ChatViewController, conversation: String, split: Bool = false) async throws {
        let view = reader.conversationView
        let list = view.collectionView
        // 删除先更新模型，列表快照随即提交。待项目数对齐再滚动，避免被旧快照的阅读位置覆盖。
        try #require(await waitUntil {
            list.numberOfSections > 0 && list.numberOfItems(inSection: 0) == reader.viewModel.state.timeline.count &&
                !list.hasUncommittedUpdates && list.layer.animationKeys()?.isEmpty != false
        })
        if !view.isNearBottom { view.scrollToBottom(animated: false) }
        let positioned = list.bounds
        let ready = try await waitUntil { view.isNearBottom && !reader.hasNewMessages && !list.isScrollAnimating }
        try #require(ready, "分批 \(split)，底部 \(view.isNearBottom)，提醒 \(reader.hasNewMessages)，滚动 \(list.isScrollAnimating)，定位 \(positioned) → \(list.bounds)，内容 \(list.contentSize)")
        // 上一轮提醒可能刚跳回尾页。与手动上拉一致，先取消待执行的底部跟随，再定位历史消息。
        view.scrollViewWillBeginDragging(list)
        list.scrollToItem(at: IndexPath(item: split ? 0 : 10, section: 0), at: .top, animated: false)
        list.layoutIfNeeded()
        let anchor = try #require(view.readingMessageID)
        func position() -> CGFloat? {
            guard let index = reader.viewModel.state.timeline.firstIndex(where: { $0.id == .message(anchor) }),
                  let item = list.layoutAttributesForItem(at: IndexPath(item: index, section: 0)) else { return nil }
            return item.frame.minY - list.contentOffset.y
        }
        let original = try #require(position())
        let time = Int64(Date().timeIntervalSince1970 * 1000)
        let total = split ? 21 : 40
        let batch = (1...total).map { n -> IMEnvelope in
            let key = "burst-\(total)-\(n)"
            let request = IMSendRequest(conversation: conversation, sender: conversation, clientID: key,
                                        body: .text("批量来信\(n)"), time: time + Int64(n))
            return .init(request: request, serverID: key, sequence: nil, time: request.time)
        }
        #if DEBUG
        if split {
            try #require(reader.viewModel.messages.first?.id == anchor)
            let binding = try #require(reader.databaseTimeline)
            let last = try #require(batch.last)
            binding.beforeAnchorObservation = { try await repository.merge([last]) }
        }
        #endif
        try await repository.merge(split ? Array(batch.dropLast()) : batch)
        let tailContent = MessageContent.userText("批量来信\(total)")
        let delivered = try await waitUntil {
            latest.viewModel.messages.last?.content == tailContent && reader.hasNewMessages &&
                (reader.databaseTimeline?.hasLaterMessages == true || reader.viewModel.messages.last?.content == tailContent) &&
                reader.viewModel.historyState != .loading
        }
        try #require(delivered, "分批 \(split)，阅读页 \(reader.viewModel.messages.count) 条，锚点 \(String(describing: view.readingMessageID))，提醒 \(reader.hasNewMessages)")
        if !split { try #require(reader.databaseTimeline?.hasLaterMessages == true) }
        let restored = try await waitUntil {
            view.readingMessageID == anchor && view.isMessageVisible(anchor) &&
                position().map { abs($0 - original) <= 1 } == true
        }
        #expect(restored, "锚点 \(anchor)，偏移 \(original) → \(String(describing: position()))")
        // 未满容量的历史窗口继续向上翻页时，保留现有上界和提醒。
        let tail = reader.viewModel.messages.last?.id
        let count = reader.viewModel.messages.count
        reader.databaseTimeline?.observe(loadingEarlier: true)
        try #require(await waitUntil { reader.viewModel.messages.count > count })
        #expect(reader.viewModel.messages.last?.id == tail)
        #expect(reader.hasNewMessages)
        func reminder(in root: UIView) -> UIButton? {
            if root.accessibilityIdentifier == "chats.newMessages" { return root as? UIButton }
            for child in root.subviews {
                if let button = reminder(in: child) { return button }
            }
            return nil
        }
        reader.view.layoutIfNeeded()
        let button = try #require(reminder(in: reader.view))
        button.sendActions(for: .touchUpInside)
        // 列表首帧可先于快照完成回调到达底部。末条实际连续可见后，才开始下一轮阅读。
        var bottomFrames = 0
        let probe = ChatInitialFrameProbe {
            guard let last = reader.viewModel.messages.last, last.content == tailContent,
                  view.isMessageVisible(last.id), view.isNearBottom, !reader.hasNewMessages,
                  !list.isScrollAnimating, list.layer.animationKeys()?.isEmpty != false else {
                bottomFrames = 0
                return
            }
            bottomFrames += 1
        }
        probe.start()
        defer { probe.stop() }
        try #require(await waitUntil { bottomFrames >= 3 })
    }

    /// 模拟目录比详情慢，先让空会话首次入库，再从另一个写入方删除并重建。
    @Test func firstInsertThenRecreate() async throws {
        guard #available(iOS 26.0, *) else { return }
        try #require(application.supportsMultipleScenes)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root, transport: try MockIMProvider(autoReply: false))
        let session = ChatAccountSession(root: root, initial: environment)
        defer { await session.logout() }
        let repo = try await environment.service.value.repository
        let id = ChatContact.maya.rawValue
        let split = ChatSplitViewController(chat: ChatSection(accountSession: session))
        try #require(await waitForCondition { split.directory.entries[.lin] != nil })
        try #require(split.directory.entries[.maya] == nil)
        split.select(.maya)
        let old = try #require(split.selectedChat)
        old.loadViewIfNeeded()
        try #require(await waitForCondition { !old.isRestoringDraft && old.viewModel.historyState != .loading })
        try await repo.enqueue([.text("初次入库")], to: id)
        try #require(await waitForCondition {
            split.directory.deletionRevisions[.maya] == 0 && old.viewModel.messages.last?.content == .userText("初次入库")
        })
        split.directory.stopObserving()
        try await repo.delete(in: id, removeConversation: true)
        try await repo.enqueue([.text("重建消息")], to: id)
        try #require(await waitForCondition {
            old.hasCleanedUpChat || old.viewModel.messages.last?.content == .userText("重建消息")
        })
        #expect(old.viewModel.messages.last?.content != .userText("重建消息"))
        #expect(old.hasCleanedUpChat)
    }

    /// 删除后由联系人重新打开的会话保留非零版本。首次保存草稿、清空历史均不能让新详情失效。
    @Test func hiddenConversationKeepsVersionOnFirstDraft() async throws {
        guard #available(iOS 26.0, *) else { return }
        try #require(application.supportsMultipleScenes)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root, transport: try MockIMProvider(autoReply: false))
        let session = ChatAccountSession(root: root, initial: environment)
        defer { await session.logout() }
        let repo = try await environment.service.value.repository
        let id = ChatContact.maya.rawValue
        try await repo.enqueue([.text("旧会话")], to: id)
        try await repo.delete(in: id, removeConversation: true)
        let split = ChatSplitViewController(chat: ChatSection(accountSession: session))
        try #require(await waitForCondition { split.directory.entries[.lin] != nil })
        try #require(split.directory.entries[.maya] == nil)
        split.select(.maya)
        let chat = try #require(split.selectedChat)
        chat.loadViewIfNeeded()
        try #require(await waitForCondition { !chat.isRestoringDraft && chat.viewModel.historyState != .loading })
        let drafts = try #require(chat.databaseTimeline?.drafts)
        try #require(drafts.expectedDeletionRevision == 1)
        let settings = ChatSettingsController(chat: chat, directory: split.directory)
        try await drafts.save(.init(conversationID: id, segments: [.text("新草稿")])).value
        try #require(await waitForCondition { split.directory.deletionRevisions[.maya] == 1 })
        settings.tableView(settings.tableView, didSelectRowAt: IndexPath(row: 1, section: 1))
        try #require(split.directory.entries[.maya]?.pinned == true)
        try await repo.enqueue([.text("临时消息")], to: id)
        try #require(await waitForCondition { !chat.viewModel.messages.isEmpty })
        try await repo.delete(in: id, expectedDeletionRevision: 1)
        try #require(await waitForCondition { chat.viewModel.messages.isEmpty })
        #expect(!chat.hasCleanedUpChat && split.selectedChat === chat)
        #expect(try await repo.inboxRow(id)?.draft?.segments == [.text("新草稿")])
    }

    /// 保持旧页面仍存活，只替换同名目录项，单独验证开关与已打开的备注编辑器。
    @Test func settingsRejectReplacementEntry() async throws {
        guard #available(iOS 26.0, *) else { return }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(account: "me", root: root)
        defer { await environment.close(after: []) }
        let directory = ConversationDirectory()
        directory.open(.maya)
        let chat = ChatViewController(contact: .maya, environment: environment)
        let settings = ChatSettingsController(chat: chat, directory: directory)
        let navigation = UINavigationController(rootViewController: settings)
        settings.loadViewIfNeeded()
        let cell = settings.tableView(settings.tableView, cellForRowAt: IndexPath(row: 0, section: 1))
        let toggle = try #require(cell.accessoryView as? UISwitch)
        toggle.isOn = true
        toggle.sendActions(for: .valueChanged)
        try #require(directory.entries[.maya]?.preferences.muted == true)
        settings.tableView(settings.tableView, didSelectRowAt: IndexPath(row: 0, section: 0))
        let editor = try #require(navigation.topViewController as? UITableViewController)
        try #require(editor !== settings)
        editor.loadViewIfNeeded()
        let row = editor.tableView(editor.tableView, cellForRowAt: IndexPath(row: 0, section: 0))
        let field = try #require(row.contentView.subviews.compactMap { $0 as? UITextField }.first)
        field.text = "过期备注"
        directory.remove(.maya)
        directory.open(.maya)
        let fresh = try #require(directory.entries[.maya])
        try #require(!chat.hasCleanedUpChat)
        toggle.sendActions(for: .valueChanged)
        #expect(directory.entries[.maya]?.preferences.muted == fresh.preferences.muted)
        _ = field.delegate?.textFieldShouldReturn?(field)
        #expect(directory.entries[.maya]?.preferences.alias == fresh.preferences.alias)
    }

    /// 一个目录暂停在旧版本，另一个正常跟随。分别模拟晚打开旧记录和旧控件在新记录出现后才回调。
    @Test func delayedActionsAfterRecreation() async throws {
        guard #available(iOS 26.0, *) else { return }
        try #require(application.supportsMultipleScenes)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root, transport: try MockIMProvider(autoReply: false))
        let session = ChatAccountSession(root: root, initial: environment)
        defer { await session.logout() }
        let repo = try await environment.service.value.repository
        let id = ChatContact.maya.rawValue
        try await repo.enqueue([.text("原消息")], to: id)
        let delayed = ChatSplitViewController(chat: ChatSection(accountSession: session))
        let live = ChatSplitViewController(chat: ChatSection(accountSession: session))
        try #require(await waitForCondition {
            delayed.directory.entries[.maya]?.lastMessage != nil && live.directory.entries[.maya]?.lastMessage != nil
        })
        delayed.directory.stopObserving()
        live.select(.maya)
        let old = try #require(live.selectedChat)
        let entry = try #require(live.directory.entries[.maya])
        let settings = ChatSettingsController(chat: old, directory: live.directory)
        let cell = settings.tableView(settings.tableView, cellForRowAt: IndexPath(row: 0, section: 1))
        let mute = try #require(cell.accessoryView as? UISwitch)
        let background = ChatBackgroundController(entry: entry, directory: live.directory)
        background.tableView(background.tableView, didSelectRowAt: IndexPath(row: 1, section: 2))
        let apply = try #require(background.navigationItem.rightBarButtonItem)
        let action = try #require(apply.action)
        // 保留旧行创建的辅助功能动作。滑动和长按菜单使用相同的操作。
        let inbox = ConversationListController(directory: live.directory)
        var requestedDelete = false
        inbox.delete = { _ in requestedDelete = true }
        let window = try makeVisibleTestWindow(rootViewController: inbox)
        defer { window.isHidden = true }
        func oldActions() -> [UIAccessibilityCustomAction]? {
            inbox.view.allSubviews(of: UICollectionViewListCell.self)
                .first { $0.accessibilityIdentifier == "chats.row." + id }?.accessibilityCustomActions
        }
        try #require(await waitUntil { oldActions()?.count == 3 })
        let actions = try #require(oldActions())

        try await repo.delete(in: id, removeConversation: true)
        try await repo.enqueue([.text("新消息")], to: id)
        let fresh = ChatDraftEditor(environment: environment)
        _ = try await fresh.load(conversationID: id, into: root).value
        try await fresh.save(.init(conversationID: id, segments: [.text("新草稿")])).value
        try #require(await waitForCondition {
            old.hasCleanedUpChat && live.selectedChat == nil && live.directory.entries[.maya]?.draft != nil
        })
        live.select(.maya)
        let current = try #require(live.selectedChat)
        current.loadViewIfNeeded()
        try #require(await waitForCondition { !current.isRestoringDraft && !current.viewModel.messages.isEmpty })
        #expect(current !== old)
        mute.isOn = true
        mute.sendActions(for: .valueChanged)
        UIApplication.shared.sendAction(action, to: apply.target, from: apply, for: nil)
        for item in actions {
            let perform = try #require(item.actionHandler)
            _ = perform(item)
        }
        #expect(!requestedDelete)
        #expect(live.directory.entries[.maya]?.pinned == false)
        #expect(live.directory.entries[.maya]?.unread == 0)
        #expect(live.directory.entries[.maya]?.preferences.muted == false)
        #expect(live.directory.entries[.maya]?.preferences.wallpaper == .system)

        delayed.select(.maya)
        let stale = try #require(delayed.selectedChat)
        stale.loadViewIfNeeded()
        try #require(await waitForCondition {
            stale.hasCleanedUpChat || (!stale.isRestoringDraft && stale.viewModel.historyState != .loading)
        })
        #expect(stale.viewModel.messages.isEmpty)
        #expect(stale.composerView.plainDraftText.isEmpty)
        #expect(stale.hasCleanedUpChat && delayed.selectedChat == nil)
        let store = try #require(stale.databaseTimeline?.drafts)
        await #expect(throws: ChatClientError.identityConflict) {
            try await store.save(.init(conversationID: id, segments: [.text("迟到编辑")])).value
        }
        #expect(store.conflictingRevision == nil)
        #expect(current.composerView.plainDraftText == "新草稿")
        #expect(live.selectedChat === current)
        await environment.enqueueSettings(for: ChatContact.maya.rawValue, after: nil) {}.value
        let row = try #require(try await repo.inboxRow(id))
        #expect(row.preferences.muted == false)
        #expect(!row.preferences.pinned && !row.manualUnread)
        #expect(row.preferences.wallpaper == .system)
        #expect(row.last?.content == .userText("新消息"))
        #expect(row.draft?.segments == [.text("新草稿")])
    }

    /// 在上一页仍有输入焦点时从另一场景删除。只等删除事务完成，直接以新来信恢复同名会话。
    @available(iOS 26, *)
    private func verifyRecreation(left: ChatSection, right: ChatSection, old: ChatViewController,
                                  repository: ChatMessageRepository) async throws {
        let environment = try #require(left.environment)
        let revision = try #require(right.directory.deletionRevisions[.lin])
        let id = ChatContact.lin.rawValue
        try #require(await waitUntil { old.isChatWindowActive && old.viewIfLoaded?.window != nil && old.transitionCoordinator == nil })
        try #require(old.composerView.textView.becomeFirstResponder())
        left.remove(.lin)
        await environment.enqueueSettings(for: ChatContact.lin.rawValue, after: nil) {}.value
        // 无序号消息按时间判定是否已清空，重建消息必须严格晚于删除事务。
        let message = IMSendRequest(conversation: id, sender: id, clientID: "recreated",
                                    body: .text("重建后的来信"), time: ChatMessageRepository.now + 1)
        try await repository.merge([.init(request: message, serverID: "recreated", sequence: nil, time: message.time)])
        let rebuilt = try #require(try await repository.inboxRow(id))
        try #require(rebuilt.deletionRevision == revision + 1 && rebuilt.last?.content == .userText("重建后的来信"))
        let released = try await waitUntil {
            old.hasCleanedUpChat && !old.composerView.textView.isFirstResponder &&
                [left, right].allSatisfy { $0.selectedChat == nil && $0.directory.deletionRevisions[.lin] == revision + 1 }
        }
        try #require(released, "旧页清理 \(old.hasCleanedUpChat)，旧输入焦点 \(old.composerView.textView.isFirstResponder)")
        right.select(.lin)
        let current = try #require(right.selectedChat)
        try #require(current !== old)
        try #require(await waitUntil {
            current.viewIfLoaded?.window != nil && !current.isRestoringDraft && current.transitionCoordinator == nil &&
                current.viewModel.messages.last?.content == .userText("重建后的来信")
        })
        #expect(current.makeDraftSnapshot().isEmpty)
        #expect(!current.composerView.textView.isFirstResponder)
        try #require(current.composerView.textView.becomeFirstResponder())
        current.composerView.insertContents([.text("重建后的草稿")])
        current.draftContentDidChange(immediately: true)
        await current.draftCoordinator?.operation?.value
        // 已失效的页面收到延迟生命周期回调时，不能显示旧提示、抢焦点、清空新消息或覆盖草稿。
        old.pendingDraftNotice = "imessage.draft.saveFailed"
        old.presentPendingDraftNotice()
        old.flushDraftBeforeLeaving()
        old.clearChatHistory()
        right.windowDidActivate()
        #expect(old.presentedViewController == nil && current.presentedViewController == nil)
        #expect(current.composerView.textView.isFirstResponder)
        let row = try #require(try await repository.inboxRow(id))
        #expect(row.draft?.segments == [.text("重建后的草稿")])
        #expect(row.last?.content == .userText("重建后的来信"))
    }

    @Test func twoScenesHaveIndependentNavigation() async throws {
        guard #available(iOS 26, *) else { Issue.record("双窗口聊天需要 iPadOS 26 或以上版本"); return }
        try #require(application.supportsMultipleScenes)
        try #require(ChatSession.current != nil)
        let first = try #require(application.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let originalScenes = application.connectedScenes
        do {
            try await verifyWindows(from: first)
        } catch {
            // 中途断言失败也要交还原场景，避免失效的窗口继续承接后续测试。
            if first.activationState != .foregroundActive {
                application.activateSceneSession(for: .init(session: first.session))
            }
            _ = try? await waitUntil {
                first.activationState == .foregroundActive && application.connectedScenes.isSubset(of: originalScenes)
            }
            throw error
        }
    }

    @available(iOS 26, *)
    private func verifyWindows(from first: UIWindowScene) async throws {
        let primary = try #require(root(first))
        // 全屏模式下，打开第二个场景后首个场景可能已进后台。先让首个聊天页真正显示并开始观察。
        func selectTab(_ tab: AppTab, in host: PadSplitViewController) async throws {
            let previous = try #require(host.tabs.selectedViewController)
            host.tabs.select(tab)
            try #require(await waitUntil {
                previous.viewIfLoaded?.window == nil && host.tabs.selectedViewController?.viewIfLoaded?.window != nil &&
                    host.transitionCoordinator == nil && host.tabs.transitionCoordinator == nil &&
                    host.section.detail.transitionCoordinator == nil && host.section.list.transitionCoordinator == nil
            })
        }
        #expect(primary.tabs.selectedFeature == .examples)
        let left = try #require(primary.tabs.sections[.chat] as? ChatSection)
        try await selectTab(.chat, in: primary)
        try #require(await waitUntil { left.directory.entries[.alex] != nil })
        left.select(.alex)
        let a = try #require(left.selectedChat)
        try #require(await waitUntil {
            a.viewIfLoaded?.window != nil && a.transitionCoordinator == nil &&
                a.viewModel.messages.count == 38 && !a.isRestoringDraft
        })
        let second = try await openWindow(from: first)
        defer {
            if application.openSessions.contains(second.session) {
                application.requestSceneSessionDestruction(second.session, options: nil)
            }
        }
        let secondary = try #require(root(second))
        #expect(first.session.persistentIdentifier != second.session.persistentIdentifier)
        #expect(primary !== secondary)
        #expect(secondary.tabs.selectedFeature == .examples)
        try await selectTab(.chat, in: secondary)
        #expect(secondary.tabs.selectedFeature == .chat)
        try await selectTab(.examples, in: secondary)
        #expect(secondary.tabs.selectedFeature == .examples)
        #expect(primary.tabs.selectedFeature == .chat)

        let right = try #require(secondary.tabs.sections[.chat] as? ChatSection)
        let account = try #require(left.environment)
        let peer = try #require(right.environment)
        #expect(account === peer)
        let service = try await account.service.value
        let shared = try await peer.service.value
        #expect(service === shared)
        #expect(service.repository.database.pool === shared.repository.database.pool)
        #expect(left.directory !== right.directory)
        let loaded = try await waitUntil {
            left.directory.entries[.alex] != nil && right.directory.entries[.alex] != nil
        }
        try #require(loaded)
        try await selectTab(.chat, in: secondary)
        right.select(.alex)
        let b = try #require(right.selectedChat)
        #expect(a !== b)
        let ready = try await waitUntil {
            a.viewModel.messages.count == 38 && b.viewModel.messages.count == 38 &&
                !a.isRestoringDraft && !b.isRestoringDraft
        }
        try #require(ready, "两个窗口的消息数 \(a.viewModel.messages.count)、\(b.viewModel.messages.count)，草稿恢复中 \(a.isRestoringDraft)、\(b.isRestoringDraft)")

        // 一个窗口向前翻页，另一个窗口保持自己的首页和选中项。
        b.databaseTimeline?.observe(loadingEarlier: true)
        let expanded = try await waitUntil { b.viewModel.messages.count == 58 && b.conversationView.initialPresentation.isPresented }
        try #require(expanded)
        #expect(a.viewModel.messages.count == 38)
        let list = b.conversationView.collectionView
        list.layoutIfNeeded()
        list.scrollToItem(at: IndexPath(item: 18, section: 0), at: .centeredVertically, animated: false)
        list.layoutIfNeeded()
        let historyVisible = try await waitUntil { !b.conversationView.isNearBottom }
        try #require(historyVisible)
        let visible = try #require(b.viewModel.messages.first { b.conversationView.isMessageVisible($0.id) })
        left.select(.lin)
        #expect(left.directory.selected == .lin)
        #expect(right.directory.selected == .alex)
        #expect(b.conversationView.isMessageVisible(visible.id))
        left.select(.alex)
        #expect(left.selectedChat === a)
        #expect(a.viewModel.messages.count == 38)
        #expect(b.viewModel.messages.count == 58)
        let foreground = try await waitUntil { b.isChatWindowActive }
        try #require(foreground)
        try #require(b.composerView.textView.becomeFirstResponder())
        #expect(!a.composerView.textView.isFirstResponder)
        b.composerView.textView.resignFirstResponder()

        // 两个编辑器从同一修订开始。后提交的窗口不能静默覆盖，也不能用旧版本发送。
        let id = ChatContact.alex.rawValue
        let drafts = ChatDraftRepository(database: service.repository.database)
        let storeA = try #require(a.databaseTimeline?.drafts)
        let storeB = try #require(b.databaseTimeline?.drafts)
        try await storeA.save(.init(conversationID: id, segments: [.text("窗口一")])).value
        b.composerView.insertContents([.text("窗口二")])
        b.draftContentDidChange(immediately: true)
        await b.draftCoordinator?.operation?.value
        let observed = try #require(storeB.conflictingRevision)
        let alerted = try await waitUntil { b.presentedViewController is UIAlertController && b.transitionCoordinator == nil }
        try #require(alerted)
        #expect(a.presentedViewController == nil)
        #expect(b.makeDraftSnapshot().segments == [.text("窗口二")])
        b.dismiss(animated: false)
        do {
            try await b.databaseTimeline?.submit([.userText("过期发送")]).value
            Issue.record("旧版本不应发送成功")
        } catch ChatClientError.identityConflict {}
        // 确认期间又有修改，事务仍要比较版本。新一轮明确确认才可写入。
        try await storeA.save(.init(conversationID: id, segments: [.text("窗口一更新")])).value
        try #require(storeB.confirmReplacement(of: observed))
        do {
            try await storeB.save(b.makeDraftSnapshot()).value
            Issue.record("过期确认不应生效")
        } catch ChatClientError.identityConflict {}
        let saved = try await drafts.load(id, into: FileManager.default.temporaryDirectory)
        #expect(saved.0.snapshot?.segments == [.text("窗口一更新")])
        b.replaceConflictingDraft(expected: saved.1)
        await b.draftCoordinator?.operation?.value
        let replaced = try await drafts.load(id, into: FileManager.default.temporaryDirectory)
        #expect(replaced.0.snapshot?.segments == [.text("窗口二")])
        #expect(replaced.1 == saved.1 + 1)

        // 另一窗口发送时，历史阅读窗口仍需按消息身份保持位置。
        // 等键盘与草稿冲突提示的布局完成后记录第一条可见消息。
        let settled = try await waitUntil {
            b.presentedViewController == nil && b.transitionCoordinator == nil &&
                b.conversationView.collectionView.layer.animationKeys()?.isEmpty != false
        }
        try #require(settled)
        list.layoutIfNeeded()
        let reading = try #require(b.viewModel.messages.first { b.conversationView.isMessageVisible($0.id) })
        let before = list.bounds
        try #require(!b.conversationView.isNearBottom)
        _ = try await service.send([.text("跨窗口同步")], to: id)
        let replicated = try await waitUntil {
            [a, b].allSatisfy { chat in chat.viewModel.messages.contains { $0.content == .userText("跨窗口同步") } }
        }
        try #require(replicated)
        let sent = try #require(a.viewModel.messages.first { $0.content == .userText("跨窗口同步") })
        let received = try await waitUntil {
            [a, b].allSatisfy { chat in
                guard let last = chat.viewModel.messages.last else { return false }
                return last.direction == .incoming && last.id > sent.id
            }
        }
        try #require(received)
        #expect(b.hasNewMessages)
        // 数据模型先于列表差异提交更新。等待可见性恢复后仍须是原消息。
        let anchored = try await waitUntil { b.conversationView.isMessageVisible(reading.id) }
        #expect(anchored, "原消息 \(reading.id)，当前锚点 \(String(describing: b.conversationView.readingMessageID))，视口 \(before) → \(list.bounds)")
        #expect(!b.conversationView.isNearBottom)
        try await service.repository.delete(in: id, localID: sent.id)
        let deleted = try await waitUntil {
            [a, b].allSatisfy { !$0.viewModel.messages.contains { $0.id == sent.id } }
        }
        try #require(deleted)
        try await verifyBurst(service.repository, latest: a, reader: b, conversation: id)
        #if DEBUG
        try await verifyBurst(service.repository, latest: a, reader: b, conversation: id, split: true)
        #endif
        try await service.repository.delete(in: id)
        let cleared = try await waitUntil { a.viewModel.messages.isEmpty && b.viewModel.messages.isEmpty }
        try #require(cleared)
        #expect(!b.hasNewMessages)
        #expect(b.makeDraftSnapshot().segments == [.text("窗口二")])
        let afterClear = try await drafts.load(id, into: FileManager.default.temporaryDirectory)
        #expect(afterClear.0.snapshot?.segments == [.text("窗口二")])

        // 双方都在 Lin 页面时，一侧删除会话，另一侧旧页面和未提交的编辑必须同时失效。
        left.select(.lin)
        right.select(.lin)
        let lin = try #require(right.selectedChat)
        let linReady = try await waitUntil { lin.isViewLoaded && !lin.isRestoringDraft }
        try #require(linReady)
        lin.composerView.insertContents([.text("删除后不能复活")])
        try await verifyRecreation(left: left, right: right, old: lin, repository: service.repository)
        let recreatedLin = try #require(right.selectedChat)
        left.select(.lin)
        left.remove(.lin)
        let removed = try await waitUntil {
            right.directory.selected == nil && right.directory.entries[.lin] == nil && recreatedLin.hasCleanedUpChat
        }
        try #require(removed)
        #expect(left.selectedChat == nil)
        left.select(.alex)
        right.select(.alex)
        #expect(left.selectedChat === a)
        #expect(right.selectedChat === b)

        // 关闭时保留尚在防抖中的编辑。等待系统断开并丢弃会话后再验证存活窗口。
        b.composerView.insertContents([.text("重开")])
        b.draftContentDidChange()
        let finalDraft = b.makeDraftSnapshot()
        try #require(finalDraft.segments != replaced.0.snapshot?.segments)
        application.requestSceneSessionDestruction(second.session, options: nil) { error in
            Issue.record("无法关闭第二个场景 \(error)")
        }
        let closed = try await waitUntil {
            !application.connectedScenes.contains(second) && !application.openSessions.contains(second.session)
                && b.hasCleanedUpChat && right.selectedChat == nil
        }
        try #require(closed)
        #expect(!a.hasCleanedUpChat)
        #expect(left.selectedChat === a)
        await b.draftCoordinator?.operation?.value
        _ = try await service.send([.text("关闭后仍可收发")], to: id)
        let continued = try await waitUntil {
            a.viewModel.messages.contains { $0.content == .userText("关闭后仍可收发") } &&
                a.viewModel.messages.last?.direction == .incoming
        }
        try #require(continued)
        #expect(b.viewModel.messages.isEmpty)

        // 重新创建的是独立场景。手动进入同一会话后，从主库恢复已提交的消息与草稿。
        let third = try await openWindow(from: first)
        defer {
            if application.openSessions.contains(third.session) {
                application.requestSceneSessionDestruction(third.session, options: nil)
            }
        }
        #expect(third.session.persistentIdentifier != second.session.persistentIdentifier)
        let reopened = try #require(root(third))
        #expect(reopened.tabs.selectedFeature == .examples)
        #expect(primary.tabs.selectedFeature == .chat)
        let previousTab = try #require(reopened.tabs.selectedViewController)
        reopened.tabs.select(.chat)
        let restored = try #require(reopened.tabs.sections[.chat] as? ChatSection)
        #expect(restored.environment === account)
        // 目录和草稿数据可能先于 UIKit 的列切换完成。等当前页面真正显示后再发起下一次导航。
        func hasFinishedTransition(_ page: UIViewController?) -> Bool {
            guard let page else { return false }
            return page.viewIfLoaded?.window != nil && page.transitionCoordinator == nil &&
                reopened.tabs.transitionCoordinator == nil &&
                restored.host?.transitionCoordinator == nil && restored.list.transitionCoordinator == nil &&
                restored.detail.transitionCoordinator == nil
        }
        let inboxReady = try await waitUntil {
            // 标签页交叉淡入时新列表已挂载，旧页仍在窗口中，等旧页离开后再打开详情。
            previousTab.viewIfLoaded?.window == nil && restored.directory.entries[.alex] != nil &&
                hasFinishedTransition(restored.list.topViewController)
        }
        try #require(inboxReady)
        #expect(restored.directory.entries[.lin] == nil)
        restored.select(.alex)
        let c = try #require(restored.selectedChat)
        #expect(c !== b)
        let recovered = try await waitUntil {
            hasFinishedTransition(c) && !c.isRestoringDraft && c.makeDraftSnapshot().segments == finalDraft.segments
                && c.viewModel.messages.map(\.id) == a.viewModel.messages.map(\.id)
        }
        try #require(recovered)
        #expect(a.makeDraftSnapshot().isEmpty)

        // 从恢复页走输入栏的实际发送动作，检查原窗口只收到一份，已关闭窗口不再更新。
        let text = c.composerView.textView.text ?? ""
        try #require(!text.isEmpty)
        c.composerView.sendButtonDidTap()
        let sentOnce = try await waitUntil {
            c.makeDraftSnapshot().isEmpty && [a, c].allSatisfy { chat in
                chat.viewModel.messages.filter { $0.content == .userText(text) }.count == 1
            }
        }
        try #require(sentOnce)
        await c.draftCoordinator?.operation?.value
        let consumed = try await drafts.load(id, into: FileManager.default.temporaryDirectory)
        #expect(consumed.0.snapshot == nil)
        #expect(b.viewModel.messages.isEmpty)

        // 两个存活窗口同时换号，已经关闭的窗口不能再次参与订阅。
        let session = ChatSession.session
        c.composerView.insertContents([.text("切换前的编辑")])
        c.draftContentDidChange()
        let previous = c.makeDraftSnapshot()
        try #require(!previous.isEmpty)
        let other = try await session.login(account: UUID().uuidString)
        #expect(left.environment === other)
        #expect(restored.environment === other)
        #expect(right.environment !== other)
        #expect(a.hasCleanedUpChat && c.hasCleanedUpChat)
        #expect(left.selectedChat == nil && restored.selectedChat == nil)
        let empty = try await waitUntil {
            [left, restored].allSatisfy {
                $0.directory.entries[.alex] != nil && $0.directory.entries[.alex]?.lastMessage == nil
                    && $0.directory.entries[.alex]?.draft == nil
            }
        }
        try #require(empty)
        // 重开的场景位于前台，原场景此时可能已被系统移到后台。
        let listShown = try await waitUntil {
            hasFinishedTransition(restored.list.topViewController)
        }
        try #require(listShown, "列表窗口 \(restored.list.viewIfLoaded?.window != nil)，折叠 \(restored.isCollapsed)，场景 \(third.activationState.rawValue)")
        restored.select(.alex)
        let otherPage = try #require(restored.selectedChat)
        let otherReady = try await waitUntil {
            hasFinishedTransition(otherPage) && !otherPage.isRestoringDraft
        }
        try #require(otherReady, "折叠状态 \(restored.isCollapsed)，详情在窗口内 \(otherPage.viewIfLoaded?.window != nil)，草稿恢复中 \(otherPage.isRestoringDraft)")
        #expect(otherPage.makeDraftSnapshot().isEmpty)
        #expect(otherPage.viewModel.messages.isEmpty)
        await session.logout()
        #expect(otherPage.hasCleanedUpChat)
        #expect(left.environment == nil && restored.environment == nil)
        #expect(left.directory.entries.isEmpty && restored.directory.entries.isEmpty)
        left.select(.alex)
        #expect(left.selectedChat == nil)
        let returned = try await session.login(account: account.account)
        #expect(returned !== account)
        #expect(left.environment === returned && restored.environment === returned)
        let back = try await waitUntil {
            left.directory.entries[.alex]?.draft?.segments == previous.segments &&
                restored.directory.entries[.alex]?.draft?.segments == previous.segments
        }
        try #require(back)
        let returnedList = try await waitUntil {
            hasFinishedTransition(restored.list.topViewController)
        }
        try #require(returnedList)
        restored.select(.alex)
        let finalPage = try #require(restored.selectedChat)
        let editable = try await waitUntil {
            hasFinishedTransition(finalPage) && !finalPage.isRestoringDraft &&
                finalPage.makeDraftSnapshot().segments == previous.segments &&
                finalPage.viewModel.messages.filter { $0.content == .userText(text) }.count == 1
        }
        try #require(editable)

        // 断开后直接退出，不在测试里代替账号等待页面的保存任务。
        finalPage.composerView.insertContents([.text("断开后立即退出")])
        let pendingDraft = finalPage.makeDraftSnapshot()
        try #require(pendingDraft.segments != previous.segments)
        application.requestSceneSessionDestruction(third.session, options: nil) { error in
            Issue.record("无法关闭重建的场景 \(error)")
        }
        // 全屏下关闭最后一个前台窗口后，系统可能停在主屏幕。趁场景请求仍可提交，恢复原测试窗口。
        application.activateSceneSession(for: .init(session: first.session)) { error in
            Issue.record("无法恢复原测试场景 \(error)")
        }
        try #require(await waitUntil { finalPage.hasCleanedUpChat && restored.environment == nil })
        await session.logout()
        let next = try await session.login(account: account.account)
        let row = try await next.service.value.repository.inboxRow(id)
        #expect(row?.draft?.segments == pendingDraft.segments)
        #expect(restored.environment == nil)
        #expect(left.environment === next)
        // 等系统完成销毁和激活后再交还宿主，避免后续导航测试在后台场景上挂载。
        try #require(await waitUntil {
            !application.connectedScenes.contains(third) && !application.openSessions.contains(third.session) &&
                first.activationState == .foregroundActive && primary.viewIfLoaded?.window?.windowScene === first
        })
    }
}
#endif

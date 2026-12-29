import QuickLayoutKit
import UIKit

/// Demo 宿主的聊天导航适配。目录保存业务身份，控制器管理列、导航转场和活动页面。
@available(iOS 26.0, *)
final class ChatSection: NavigationSection, ChatAccountWindow {
    private let accountSession: ChatAccountSession
    private let windowHost: ChatWindowHost
    /// 每个场景单独持有导航和会话页，账号服务由各窗口复用。
    private(set) var environment: ChatEnvironment?
    private(set) var directory: ConversationDirectory
    private var inbox: ConversationListController
    /// 本地目录规模有限，按需保留已打开的详情。切换联系人时沿用原模型、编辑器及附件租约。
    private var sessions: [ChatContact: ChatViewController] = [:]
    /// 用户主动收起列表的偏好只在此场景生效，系统临时折叠不覆盖该值。
    private var focusDetail = false
    private var compactDetail = false
    /// 用户在双栏中把当前会话标为未读时，正在显示的消息不能立即把标记清除。
    private var manualUnread: ChatContact?
    var selectedChat: ChatViewController? { directory.selected.flatMap { sessions[$0] } }

    init(accountSession: ChatAccountSession = ChatEnvironment.session, windowHost: ChatWindowHost = .demo) {
        self.windowHost = windowHost
        self.accountSession = accountSession
        environment = accountSession.current
        directory = ConversationDirectory(photoDirectory: environment?.wallpapers)
        inbox = ConversationListController(directory: directory)
        super.init(list: AppNavigationController(rootViewController: inbox), placeholder: DetailPlaceholderViewController(tab: .chat))
        accountSession.attach(self)
        if environment == nil {
            directory.resetForLogout()
            list.setViewControllers([DetailPlaceholderViewController(tab: .chat)], animated: false)
        } else {
            bindInbox()
        }
    }

    private func bindInbox() {
        inbox.choose = { [weak self] in self?.select($0) }
        inbox.compose = { [weak self] in self?.showContacts() }
        inbox.delete = { [weak self] in self?.confirmDelete($0) }
        inbox.didMarkUnread = { [weak self] in self?.manualUnread = $0 }
        inbox.visibilityChanged = { [weak self] in
            guard let self else { return }
            if isCollapsed, inbox.navigationController?.topViewController === inbox {
                if compactDetail { selectedChat?.resignActiveTab() }
                compactDetail = false
            }
            updatePresentation()
        }
        directory.changed = { [weak self] in
            guard let self else { return }
            inbox.directoryDidChange(deferUntilVisible: isCollapsed && compactDetail)
            if let chat = selectedChat { chat.refreshSettings() }
        }
        directory.operationFailed = { [weak self] failure in
            let message = switch failure {
            case .load: ChatPresentation.strings.text("chats.loadFailed")
            case .saveSettings: ChatPresentation.strings.text("chats.settings.saveFailed")
            case .deleteConversation: ChatPresentation.strings.text("chats.deleteFailed")
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: ChatPresentation.strings.text("imessage.action.ok"), style: .default))
            self?.host?.present(alert, animated: true)
        }
        directory.contactRemoved = { [weak self] contact in
            // 数据库已提交删除，只清理本窗口，不再触发第二笔删除事务。
            self?.closeSession(contact)
        }
        if let environment { directory.observe(environment) }
    }

    override var hasDetail: Bool { selectedChat != nil }
    // 会话详情提供自己的列表开关，宿主无需再显示系统侧栏按钮。
    override var displayModeButtonVisibility: UISplitViewController.DisplayModeButtonVisibility { .never }

    override func reloadLocalization() {
        inbox.render()
        updatePresentation()
    }

    func windowWillDeactivate() {
        guard environment != nil, let chat = selectedChat, chat.isActiveChatTab,
              chat.viewIfLoaded?.window != nil else { return }
        chat.conversationView.rememberReadingPosition()
        chat.flushDraftBeforeLeaving()
    }

    func windowDidActivate() {
        guard environment != nil, let chat = selectedChat, chat.isActiveChatTab,
              chat.viewIfLoaded?.window != nil else { return }
        chat.conversationView.restoreReadingPosition()
        chat.presentPendingDraftNotice()
        chat.checkVisibleMessages()
    }

    /// 断开窗口不触发导航转场。主线程同步移交已入队的写入，其他窗口继续使用原服务。
    func disconnectWindow() {
        accountSession.detach(self)
        guard let environment else { return }
        environment.trackDisconnectedWrites(finishWindowWrites())
    }

    /// 断开场景和退出账号都要停止旧回调，并收集本窗口的设置与各会话的最后一次草稿操作。
    private func finishWindowWrites() -> [Task<Void, Never>] {
        inbox.choose = nil
        inbox.compose = nil
        inbox.delete = nil
        inbox.visibilityChanged = nil
        inbox.didMarkUnread = nil
        var writes = [Task<Void, Never>]()
        if let settings = directory.resetForLogout() { writes.append(settings) }
        for chat in sessions.values {
            chat.endConversation()
            if let save = chat.draftCoordinator?.operation { writes.append(save) }
        }
        sessions.removeAll()
        manualUnread = nil
        compactDetail = false
        focusDetail = false
        environment = nil
        return writes
    }

    /// 切换账号前撤下详情、搜索、设置及弹窗。草稿在旧连接池关闭前提交。
    func leaveAccount() -> [Task<Void, Never>] {
        let writes = finishWindowWrites()
        if inbox.appTabs?.selectedFeature == .chat {
            inbox.appTabs?.setTabBarHidden(false, animated: false)
            host?.dismiss(animated: false)
        }
        // 换号期间避免旧详情的收起动画与新账号首次打开交叠。
        UIView.performWithoutAnimation {
            detail.setViewControllers([DetailPlaceholderViewController(tab: .chat)], animated: false)
            list.setViewControllers([DetailPlaceholderViewController(tab: .chat)], animated: false)
            if isCollapsed || host?.displayMode == .secondaryOnly { host?.show(.primary) }
        }
        return writes
    }

    func enterAccount(_ environment: ChatEnvironment) {
        self.environment = environment
        directory = ConversationDirectory(photoDirectory: environment.wallpapers)
        inbox = ConversationListController(directory: directory)
        bindInbox()
        list.setViewControllers([inbox], animated: false)
        updatePresentation()
    }

    override func didAppear() {
        updatePresentation()
        selectedChat?.checkVisibleMessages()
    }

    /// 同一联系人复用原详情。切换联系人先保存旧页状态，再绑定新页的消息和草稿回调。
    func select(_ contact: ChatContact) {
        guard let environment else { return }
        manualUnread = nil
        if directory.selected != contact { selectedChat?.resignActiveTab() }
        directory.open(contact)
        let chat: ChatViewController
        if let existing = sessions[contact] {
            chat = existing
        } else {
            let multipleScenes = windowHost.supportsMultipleScenes
            let revision = multipleScenes ? directory.deletionRevisions[contact] : nil
            chat = ChatViewController(contact: contact, environment: environment, expectedDeletionRevision: revision,
                                      windowHost: windowHost)
            if multipleScenes {
                // 目录尚无记录时，首次读取可能是新联系人，也可能是删除后重新打开的隐藏会话。
                chat.databaseTimeline?.drafts.bindsInitialRevision = revision == nil
                // 只撤下发起读取的旧页，迟到回调不能关闭用户重新打开的同名会话。
                chat.databaseTimeline?.conversationReplaced = { [weak self, weak chat] in
                    guard let self, let chat, sessions[contact] === chat else { return }
                    closeSession(contact)
                }
                chat.databaseTimeline?.readingAnchor = { [weak chat] in
                    guard let chat, chat.isViewLoaded else { return nil }
                    return chat.conversationView.readingMessageID
                }
            }
            chat.directory = directory
            sessions[contact] = chat
            chat.draftChanged = { [weak self, weak chat] snapshot in
                guard let self, let chat, sessions[contact] === chat else { return }
                directory.update(contact) { $0.draft = snapshot }
            }
            chat.readLatest = { [weak self, weak chat] in
                guard let self, let chat, selectedChat === chat, manualUnread != contact else { return }
                if let binding = chat.databaseTimeline, let latest = chat.viewModel.messages.last(where: { $0.direction == .incoming }) {
                    guard directory.entries[contact]?.unread != 0 else { return }
                    chat.performDatabaseAction { try await binding.markRead(latest.id) }
                } else { directory.update(contact) { $0.unread = 0 } }
            }
            chat.didShow = { [weak self, weak chat] in
                guard let self, let chat, selectedChat === chat else { return }
                compactDetail = true
                updatePresentation()
            }
        }
        chat.refreshSettings()
        chat.opensWithoutKeyboard = chat.viewIfLoaded?.window == nil
        chat.viewIfLoaded?.endEditing(true)
        compactDetail = true
        showDetail(chat)
        updatePresentation()
        chat.checkVisibleMessages()
    }

    private func showContacts() {
        let picker = ConversationListController(directory: directory, picker: true)
        picker.choose = { [weak self, weak directory] contact in
            guard let self, let directory, self.directory === directory else { return }
            host?.dismiss(animated: true) { [weak self] in
                if self?.directory === directory { self?.select(contact) }
            }
        }
        host?.present(AppNavigationController(rootViewController: picker), animated: true)
    }

    private func confirmDelete(_ contact: ChatContact) {
        let revision = directory.deletionRevisions[contact]
        let alert = UIAlertController(title: ChatPresentation.strings.text("chats.deleteTitle", directory.entries[contact]?.displayName ?? contact.name),
                                      message: ChatPresentation.strings.text("chats.deleteBody"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: ChatPresentation.strings.text("imessage.action.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: ChatPresentation.strings.text("imessage.menu.delete"), style: .destructive) { [weak self, weak directory] _ in
            guard let self, let directory, self.directory === directory,
                  directory.deletionRevisions[contact] == revision else { return }
            remove(contact)
        })
        host?.present(alert, animated: true)
    }

    /// 删除与草稿清理在同一数据库事务内完成，关闭页面时不能再次写回草稿。
    func remove(_ contact: ChatContact) {
        guard let environment else { return }
        closeSession(contact)
        directory.removeFromDatabase(contact, environment: environment)
        directory.remove(contact)
    }

    private func closeSession(_ contact: ChatContact) {
        let chat = sessions.removeValue(forKey: contact)
        chat?.endConversation(savingDraft: false)
        if manualUnread == contact { manualUnread = nil }
        if directory.selected == contact {
            directory.selected = nil
            chat?.presentedViewController?.dismiss(animated: false)
            compactDetail = false
            focusDetail = false
            host?.show(.primary)
            detail.setViewControllers([DetailPlaceholderViewController(tab: .chat)], animated: false)
        }
        updatePresentation()
    }

    override func resignActiveTab() {
        selectedChat?.resignActiveTab()
    }

    /// 宽栏显示当前选中项和列表开关；窄栏只在详情或搜索中隐藏全局 Tab。
    private func updatePresentation() {
        inbox.adapt(expanded: !isCollapsed)
        let highlighted = isCollapsed ? nil : directory.selected
        if inbox.highlighted != highlighted {
            inbox.highlighted = highlighted
            inbox.render()
        }
        if let chat = selectedChat {
            if isCollapsed {
                // 窄屏返回由系统导航栈管理。只在宽栏收起时撤下自己的按钮，
                // 避免在首次入栈和显示完成时反复改写原生返回区域。
                if chat.navigationItem.leftBarButtonItem?.accessibilityIdentifier == "chats.sidebar" {
                    chat.setBarButtonItems(for: .topBarLeading) {}
                }
            } else {
                let button = UIBarButtonItem(image: UIImage(systemName: "sidebar.leading"), primaryAction: UIAction { [weak self] _ in
                    guard let self else { return }
                    focusDetail.toggle()
                    // 在展开布局中，hide(.primary) 收起会话列表，让详情使用腾出的宽度；show(.primary) 恢复列表。
                    if focusDetail { host?.hide(.primary) } else { host?.show(.primary) }
                    updatePresentation()
                })
                button.accessibilityLabel = ChatPresentation.strings.text(focusDetail ? "chats.showList" : "chats.hideList")
                button.accessibilityIdentifier = "chats.sidebar"
                chat.setBarButtonItems(for: .topBarLeading) { button }
            }
        }
        updateTabBarVisibility()
    }

    override var hidesTabsInDirectory: Bool { inbox.searching }

    override func didChangeColumns() {
        if isCollapsed { compactDetail = selectedChat != nil }
        else if focusDetail { host?.hide(.primary) }
        updatePresentation()
    }
}

@available(iOS 26.0, *)
final class ChatSplitViewController: AdaptiveSplitViewController {
    let chat: ChatSection
    var directory: ConversationDirectory { chat.directory }
    var selectedChat: ChatViewController? { chat.selectedChat }
    func select(_ contact: ChatContact) { chat.select(contact) }
    func remove(_ contact: ChatContact) { chat.remove(contact) }

    init(chat: ChatSection = ChatSection()) {
        self.chat = chat
        super.init(section: chat)
        install(primary: chat.list)
    }
    required init?(coder: NSCoder) { fatalError() }
}

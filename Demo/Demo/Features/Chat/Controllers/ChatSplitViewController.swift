import AppLocalization
import QuickLayoutKit
import UIKit

/// 聊天 Tab 的原生双列容器。目录保存业务身份，控制器管理列、导航转场和活动页面。
@available(iOS 26.0, *)
final class ChatSection: NavigationSection, ChatAccountWindow {
    private let accountSession: ChatAccountSession
    /// 每个场景单独持有导航和会话页，账号服务由各窗口复用。
    private(set) var environment: ChatEnvironment?
    private(set) var directory: ConversationDirectory
    private var inbox: ConversationListController
    /// 本地目录规模有限，按需保留已打开的详情。切换联系人时沿用原模型、编辑器及附件租约。
    private var sessions: [ChatContact: ChatViewController] = [:]
    /// 标记本次启动已被打开或删除的联系人，阻止异步磁盘摘要覆盖用户的新操作。
    private var touched: Set<ChatContact> = []
    /// 用户主动收起列表的偏好只在此场景生效，系统临时折叠不覆盖该值。
    private var focusDetail = false
    private var compactDetail = false
    /// 用户在双栏中把当前会话标为未读时，正在显示的消息不能立即把标记清除。
    private var manualUnread: ChatContact?
    var selectedChat: ChatViewController? { directory.selected.flatMap { sessions[$0] } }

    init(accountSession: ChatAccountSession = ChatEnvironment.session) {
        self.accountSession = accountSession
        environment = accountSession.current
        let persistent = !accountSession.managesAccounts && ChatViewController.usesPersistentDrafts
        var preferences = ChatPreferencesStore(defaults: persistent ? .standard : nil)
        if let environment { preferences.photoDirectory = environment.wallpapers }
        directory = ConversationDirectory(preferencesStore: preferences)
        inbox = ConversationListController(directory: directory)
        super.init(list: UINavigationController(rootViewController: inbox), placeholder: ConversationPlaceholder())
        accountSession.attach(self)
        if environment == nil && accountSession.managesAccounts {
            directory.resetForLogout()
            list.setViewControllers([ConversationPlaceholder()], animated: false)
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
        directory.observationFailed = { [weak self] in
            let alert = UIAlertController(title: nil, message: Localization.text("imessage.draft.restoreFailed"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: Localization.text("imessage.action.ok"), style: .default))
            self?.host?.present(alert, animated: true)
        }
        directory.contactRemoved = { [weak self] contact in
            // 数据库已提交删除，只清理本窗口，不再触发第二笔删除事务。
            self?.closeSession(contact)
        }
        if let environment { directory.observe(environment) }
        else { restoreDraftSummaries() }
    }

    override var hasDetail: Bool { selectedChat != nil }
    // 会话详情提供自己的列表开关，宿主无需再显示系统侧栏按钮。
    override var displayModeButtonVisibility: UISplitViewController.DisplayModeButtonVisibility { .never }

    /// 只读小型清单，直到打开详情才复制附件。返回主线程时再次检查用户是否已操作该会话。
    private func restoreDraftSummaries() {
        guard ChatViewController.usesPersistentDrafts else { return }
        let contacts = ChatContact.allCases
        let operation = ChatDraftStore.shared.summaries(ids: contacts.map(\.draftID))
        Task { [weak self, weak directory] in
            guard let drafts = try? await operation.value, let self, let directory, self.directory === directory,
                  !accountSession.managesAccounts else { return }
            for contact in contacts where !touched.contains(contact) {
                if let draft = drafts[contact.draftID] { directory.restoreDraft(draft, for: contact) }
            }
        }
    }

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

    /// 场景断开时只释放本窗口的订阅和页面，其他窗口仍需接收该账号的发送回执。
    func disconnectWindow() {
        accountSession.detach(self)
        guard environment != nil else { return }
        directory.stopObserving()
        for chat in sessions.values { chat.endConversation() }
        sessions.removeAll()
    }

    /// 切换账号前撤下详情、搜索、设置及弹窗。草稿在旧连接池关闭前提交。
    func leaveAccount() -> [Task<Void, Never>] {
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
        touched.removeAll()
        manualUnread = nil
        compactDetail = false
        focusDetail = false
        environment = nil
        if inbox.appTabs?.selectedFeature == .chat {
            inbox.appTabs?.setTabBarHidden(false, animated: false)
            host?.dismiss(animated: false)
        }
        // 换号期间避免旧详情的收起动画与新账号首次打开交叠。
        UIView.performWithoutAnimation {
            detail.setViewControllers([ConversationPlaceholder()], animated: false)
            list.setViewControllers([ConversationPlaceholder()], animated: false)
            if isCollapsed || host?.displayMode == .secondaryOnly { host?.show(.primary) }
        }
        return writes
    }

    func enterAccount(_ environment: ChatEnvironment) {
        self.environment = environment
        var preferences = ChatPreferencesStore(defaults: nil)
        preferences.photoDirectory = environment.wallpapers
        directory = ConversationDirectory(preferencesStore: preferences)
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
        guard environment != nil || !accountSession.managesAccounts else { return }
        touched.insert(contact)
        manualUnread = nil
        if directory.selected != contact { selectedChat?.resignActiveTab() }
        directory.open(contact)
        let chat: ChatViewController
        if let existing = sessions[contact] {
            chat = existing
        } else {
            guard let entry = directory.entries[contact] else { return }
            chat = ChatViewController(contact: contact, entry: entry)
            if let environment {
                chat.databaseTimeline = ChatTimelineBinding(model: chat.viewModel, environment: environment,
                                                           conversation: contact.rawValue)
                chat.conversationID = contact.rawValue
                chat.draftStore = chat.databaseTimeline?.drafts
                if UIApplication.shared.supportsMultipleScenes {
                    chat.databaseTimeline?.readingAnchor = { [weak chat] in
                        guard let chat, chat.isViewLoaded else { return nil }
                        return chat.conversationView.readingMessageID
                    }
                }
            }
            chat.directory = directory
            sessions[contact] = chat
            chat.sessionChanged = { [weak self, weak chat] reason in
                // 删除后重新创建的会话可复用联系人 ID，实例身份用于拒绝旧页面迟到的回复。
                guard let self, let chat, sessions[contact] === chat, environment == nil else { return }
                directory.update(contact) { entry in
                    if reason == .receivedMessage { entry.unread += 1 }
                    if let last = chat.viewModel.messages.last { entry.lastMessage = last }
                    else if reason == .messageDeleted { entry.lastMessage = nil }
                }
            }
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
        // 在 UIKit 准备列转场前收起标签栏，避免转场快照保留空的玻璃背景。
        updateTabBarVisibility()
        if detail.topViewController !== chat {
            detail.setViewControllers([chat], animated: false)
        }
        host?.show(.secondary)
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
        host?.present(UINavigationController(rootViewController: picker), animated: true)
    }

    private func confirmDelete(_ contact: ChatContact) {
        let alert = UIAlertController(title: Localization.text("chats.deleteTitle", directory.entries[contact]?.displayName ?? contact.name),
                                      message: Localization.text("chats.deleteBody"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: Localization.text("imessage.action.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: Localization.text("imessage.menu.delete"), style: .destructive) { [weak self, weak directory] _ in
            guard let self, let directory, self.directory === directory else { return }
            remove(contact)
        })
        host?.present(alert, animated: true)
    }

    /// 数据库删除同时废弃当前草稿；文件存储仍先提交最后的草稿操作，再在同一队列删除。
    /// 删除当前会话还要撤下详情；删除另一行时保留正在阅读的聊天。
    func remove(_ contact: ChatContact) {
        guard environment != nil || !accountSession.managesAccounts else { return }
        touched.insert(contact)
        closeSession(contact)
        if let environment {
            directory.removeFromDatabase(contact, environment: environment)
        } else if ChatViewController.usesPersistentDrafts {
            let operation = ChatDraftStore.shared.remove(conversationID: contact.draftID)
            Task { [weak self] in
                guard case .failure = await operation.result, let self else { return }
                let alert = UIAlertController(title: nil, message: Localization.text("imessage.draft.saveFailed"), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: Localization.text("imessage.action.ok"), style: .default))
                host?.present(alert, animated: true)
            }
        }
        directory.remove(contact)
    }

    private func closeSession(_ contact: ChatContact) {
        let chat = sessions.removeValue(forKey: contact)
        chat?.endConversation(savingDraft: environment == nil)
        if manualUnread == contact { manualUnread = nil }
        if directory.selected == contact {
            directory.selected = nil
            chat?.presentedViewController?.dismiss(animated: false)
            compactDetail = false
            focusDetail = false
            host?.show(.primary)
            detail.setViewControllers([ConversationPlaceholder()], animated: false)
        }
        updatePresentation()
    }

    override func resignActiveTab() {
        selectedChat?.resignActiveTab()
        inbox.appTabs?.setTabBarHidden(false, animated: false)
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
            if isCollapsed { chat.setBarButtonItems(for: .topBarLeading) {} }
            else {
                let button = UIBarButtonItem(image: UIImage(systemName: "sidebar.leading"), primaryAction: UIAction { [weak self] _ in
                    guard let self else { return }
                    focusDetail.toggle()
                    // 在展开布局中，hide(.primary) 收起会话列表，让详情使用腾出的宽度；show(.primary) 恢复列表。
                    if focusDetail { host?.hide(.primary) } else { host?.show(.primary) }
                    updatePresentation()
                })
                button.accessibilityLabel = Localization.text(focusDetail ? "chats.showList" : "chats.hideList")
                button.accessibilityIdentifier = "chats.sidebar"
                chat.setBarButtonItems(for: .topBarLeading) { button }
            }
        }
        updateTabBarVisibility()
    }

    private func updateTabBarVisibility() {
        guard let tabs = inbox.appTabs, tabs.selectedFeature == .chat else { return }
        // iPad 的详情本身会盖住主列 Tab，返回时主列由 UIKit 重新显示。
        let hidden = isCollapsed && (inbox.searching || (tabs.padHost == nil && compactDetail))
        guard tabs.isTabBarHidden != hidden else { return }
        tabs.setTabBarHidden(hidden, animated: false)
    }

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

@available(iOS 26.0, *)
/// 宽栏首次打开、或删除当前会话后的详情占位页。
private final class ConversationPlaceholder: LocalizedViewController {
    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        var state = UIContentUnavailableConfiguration.empty()
        state.image = UIImage(systemName: "bubble.left.and.bubble.right")
        state.text = Localization.text("chats.select")
        state.secondaryText = Localization.text("chats.selectHint")
        contentUnavailableConfiguration = state
        view.accessibilityIdentifier = "chats.placeholder"
    }
}

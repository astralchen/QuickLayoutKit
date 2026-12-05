import AppLocalization
import QuickLayoutKit
import UIKit

/// 聊天 Tab 的原生双列容器。目录保存业务身份，控制器管理列、导航转场和活动页面。
@available(iOS 26.0, *)
final class ChatSplitViewController: UISplitViewController, UISplitViewControllerDelegate, AppTabActivity, UIKitLocalizationApplying {
    let directory = ConversationDirectory(preferencesStore: .init(defaults: ChatViewController.usesPersistentDrafts ? .standard : nil))
    private lazy var inbox = ConversationListController(directory: directory)
    private let detail = UINavigationController()
    /// 本地目录规模有限，按需保留已打开的详情。切换联系人时沿用原模型、编辑器及附件租约。
    private var sessions: [ChatContact: ChatViewController] = [:]
    /// 标记本次启动已被打开或删除的联系人，阻止异步磁盘摘要覆盖用户的新操作。
    private var touched: Set<ChatContact> = []
    private var expanded: Bool?
    /// 用户主动收起列表的偏好只在此场景生效，系统临时折叠不覆盖该值。
    private var focusDetail = false
    private var compactDetail = false
    /// 用户在双栏中把当前会话标为未读时，正在显示的消息不能立即把标记清除。
    private var manualUnread: ChatContact?
    var selectedChat: ChatViewController? { directory.selected.flatMap { sessions[$0] } }

    init() {
        super.init(style: .doubleColumn)
        delegate = self
        preferredDisplayMode = .oneBesideSecondary
        preferredSplitBehavior = .tile
        minimumPrimaryColumnWidth = 280
        maximumPrimaryColumnWidth = 340
        preferredPrimaryColumnWidth = 300
        minimumSecondaryColumnWidth = 420
        displayModeButtonVisibility = .never
        setViewController(UINavigationController(rootViewController: inbox), for: .primary)
        detail.setViewControllers([ConversationPlaceholder()], animated: false)
        setViewController(detail, for: .secondary)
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
        restoreDraftSummaries()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 只读小型清单，直到打开详情才复制附件。返回主线程时再次检查用户是否已操作该会话。
    private func restoreDraftSummaries() {
        guard ChatViewController.usesPersistentDrafts else { return }
        let contacts = ChatContact.allCases
        let operation = ChatDraftStore.shared.summaries(ids: contacts.map(\.draftID))
        Task { [weak self] in
            guard let drafts = try? await operation.value, let self else { return }
            for contact in contacts where !touched.contains(contact) {
                if let draft = drafts[contact.draftID] { directory.restoreDraft(draft, for: contact) }
            }
        }
    }

    /// 首次达到 760 pt 才展开，已展开时可收窄至 720 pt；两个阈值避免拖动窗口时来回跳列。
    /// 辅助字号优先给列表或详情完整的阅读宽度。键盘高度不参与此判断。
    static func expands(width: CGFloat, previous: Bool?, accessibilitySize: Bool) -> Bool {
        !accessibilitySize && width >= (previous == true ? 720 : 760)
    }

    override func viewWillLayoutSubviews() {
        let area = view.safeAreaLayoutGuide.layoutFrame
        if area.width > 0 {
            var width = area.width
            #if compiler(>=6.4)
            if #available(iOS 27.1, *) {
                // 在安全区内合并竖向保留区域的水平投影，避免铰链与遮挡区重叠时重复扣宽。
                let regions = view.reservedRegions(kind: .division) + view.reservedRegions(kind: .occlusion)
                var end = area.minX
                for rect in regions.map({ area.intersection($0.frame) }).filter({ !$0.isNull && $0.height >= area.height * 0.8 }).sorted(by: { $0.minX < $1.minX }) {
                    width -= max(0, rect.maxX - max(end, rect.minX))
                    end = max(end, rect.maxX)
                }
            }
            #endif
            let wide = Self.expands(width: width, previous: expanded,
                                    accessibilitySize: traitCollection.preferredContentSizeCategory.isAccessibilityCategory)
            if wide != expanded {
                expanded = wide
                // 仅覆盖聊天容器，让 UIKit 按列角色折叠／展开，全局 Tab 仍继承系统环境。
                traitOverrides.horizontalSizeClass = wide ? .regular : .compact
            }
        }
        super.viewWillLayoutSubviews()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        updatePresentation()
        selectedChat?.checkVisibleMessages()
    }

    /// 同一联系人复用原详情。切换联系人先保存旧页状态，再绑定新页的消息和草稿回调。
    func select(_ contact: ChatContact) {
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
            chat.directory = directory
            sessions[contact] = chat
            chat.sessionChanged = { [weak self, weak chat] reason in
                // 删除后重新创建的会话可复用联系人 ID，实例身份用于拒绝旧页面迟到的回复。
                guard let self, let chat, sessions[contact] === chat else { return }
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
                directory.update(contact) { $0.unread = 0 }
            }
            chat.didShow = { [weak self] in
                guard let self else { return }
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
        show(.secondary)
        updatePresentation()
        chat.checkVisibleMessages()
    }

    private func showContacts() {
        let picker = ConversationListController(directory: directory, picker: true)
        picker.choose = { [weak self] contact in
            self?.dismiss(animated: true) { self?.select(contact) }
        }
        present(UINavigationController(rootViewController: picker), animated: true)
    }

    private func confirmDelete(_ contact: ChatContact) {
        let alert = UIAlertController(title: Localization.text("chats.deleteTitle", directory.entries[contact]?.displayName ?? contact.name),
                                      message: Localization.text("chats.deleteBody"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: Localization.text("imessage.action.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: Localization.text("imessage.menu.delete"), style: .destructive) { [weak self] _ in
            self?.remove(contact)
        })
        present(alert, animated: true)
    }

    /// 先停止页面任务并提交最后的草稿操作，再把持久化删除排到同一存储队列末尾。
    /// 删除当前会话还要撤下详情；删除另一行时保留正在阅读的聊天。
    func remove(_ contact: ChatContact) {
        touched.insert(contact)
        let wasSelected = directory.selected == contact
        let chat = sessions.removeValue(forKey: contact)
        chat?.endConversation()
        if ChatViewController.usesPersistentDrafts {
            let operation = ChatDraftStore.shared.remove(conversationID: contact.draftID)
            Task { [weak self] in
                guard case .failure = await operation.result, let self else { return }
                let alert = UIAlertController(title: nil, message: Localization.text("imessage.draft.saveFailed"), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: Localization.text("imessage.action.ok"), style: .default))
                present(alert, animated: true)
            }
        }
        directory.remove(contact)
        if wasSelected {
            compactDetail = false
            focusDetail = false
            show(.primary)
            detail.setViewControllers([ConversationPlaceholder()], animated: false)
        }
        updatePresentation()
    }

    func resignActiveTab() {
        selectedChat?.resignActiveTab()
        tabBarController?.setTabBarHidden(false, animated: false)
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
            if isCollapsed { chat.toolbar(placement: .topBarLeading) {} }
            else {
                let button = UIBarButtonItem(image: UIImage(systemName: "sidebar.leading"), primaryAction: UIAction { [weak self] _ in
                    guard let self else { return }
                    focusDetail.toggle()
                    if focusDetail { hide(.primary) } else { show(.primary) }
                    updatePresentation()
                })
                button.accessibilityLabel = Localization.text(focusDetail ? "chats.showList" : "chats.hideList")
                button.accessibilityIdentifier = "chats.sidebar"
                chat.toolbar(placement: .topBarLeading) { button }
            }
        }
        updateTabBarVisibility()
    }

    private func updateTabBarVisibility() {
        guard let tabs = tabBarController, tabs.selectedViewController === self else { return }
        let hidden = isCollapsed && (compactDetail || inbox.searching)
        guard tabs.isTabBarHidden != hidden else { return }
        tabs.setTabBarHidden(hidden, animated: false)
    }

    /// 容器收拢时继续阅读当前会话；未选择联系人时直接显示会话列表。
    func splitViewController(_ svc: UISplitViewController, topColumnForCollapsingToProposedTopColumn proposed: Column) -> Column {
        directory.selected == nil ? .primary : .secondary
    }

    func splitViewControllerDidCollapse(_ svc: UISplitViewController) {
        compactDetail = selectedChat != nil
        updatePresentation()
    }

    func splitViewControllerDidExpand(_ svc: UISplitViewController) {
        if let chat = selectedChat, !detail.viewControllers.contains(chat) {
            detail.setViewControllers([chat], animated: false)
        }
        if focusDetail { hide(.primary) }
        updatePresentation()
    }

    func applyLocalization(_ update: LocalizationUpdate) {
        Localization.applyBoundary(update.semanticContentAttribute, to: view)
        inbox.render()
        updatePresentation()
    }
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

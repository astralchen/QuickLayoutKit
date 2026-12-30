import ChatCore
import ListKit
import QuickLayout
import QuickLayoutKit
import UIKit

/// 会话列表和本地联系人选择器共用行布局。选择器只提供搜索与选择，管理操作属于会话列表。
@available(iOS 26.0, *)
final class ConversationListController: LocalizedQuickLayoutHostingController, UISearchControllerDelegate, UISearchResultsUpdating {
    private let directory: ConversationDirectory
    private let picker: Bool
    private lazy var searchController = UISearchController(searchResultsController: nil)
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
    private lazy var adapter = CollectionListAdapter<String>(collectionView: list)
    /// 开始搜索前记录列表位置；点进某条结果保留筛选，只有取消搜索才恢复原位置。
    private var beforeSearch: CGPoint?
    private(set) var searching = false
    var choose: ((ChatContact) -> Void)?
    var didMarkUnread: ((ChatContact) -> Void)?
    var compose: (() -> Void)?
    var delete: ((ChatContact) -> Void)?
    var visibilityChanged: (() -> Void)?
    var highlighted: ChatContact?
    private var hasPendingDirectoryChange = false
    private var wide = false
    private var usesShortToolbar = false
    private var unreadOnly = false
    private lazy var composeItem = UIBarButtonItem(image: UIImage(systemName: "square.and.pencil"), primaryAction: UIAction { [weak self] _ in
        self?.compose?()
    })
    private lazy var cancelItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
        self?.navigationController?.presentingViewController?.dismiss(animated: true)
    })
    private let filterButton = UIBarButtonItem()

    init(directory: ConversationDirectory, picker: Bool = false) {
        self.directory = directory
        self.picker = picker
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var localizedTitleKey: String? { picker ? "chats.newMessage" : "chats.messages" }

    override var body: Layout {
        list.resizable().safeAreaPadding(.horizontal, 0)
    }

    /// 宽栏使用内联标题；保留同一个搜索控制器与按钮，让 UIKit 延续搜索状态。
    func adapt(expanded: Bool) {
        guard wide != expanded else { return }
        wide = expanded
        guard isViewLoaded else { return }
        configureBarItems()
        render()
    }

    private func configureBarItems() {
        navigationItem.largeTitleDisplayMode = picker || wide ? .never : .always
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.preferredSearchBarPlacement = .stacked
        searchController.searchBar.placeholder = ChatPresentation.strings.text(picker ? "chats.findContact" : "chats.find")
        if navigationItem.searchController !== searchController { navigationItem.searchController = searchController }
        navigationItem.searchBarPlacementAllowsToolbarIntegration = false
        navigationItem.searchBarPlacementAllowsExternalIntegration = false
        if picker {
            setBarButtonItems(for: .topBarLeading) { cancelItem }
            return
        }

        // 复用基类安装的语言菜单，让切换语言后仍可更新同一个系统按钮。
        let language = [navigationItem.leftBarButtonItem, navigationItem.rightBarButtonItem]
            .compactMap { $0 }.first { $0.accessibilityIdentifier == "demo.language.menu" }
        composeItem.accessibilityIdentifier = "chats.compose"
        // 原生工具栏在矮窗口会把操作移入「更多」；菜单标题也必须随语言刷新。
        composeItem.title = ChatPresentation.strings.text("chats.newMessage")
        composeItem.accessibilityLabel = composeItem.title
        // 矮窗口的系统栏可能把整个后缘组收入「更多」，将首要的撰写操作放到前缘。
        setBarButtonItems(for: .topBarTrailing) {
            if usesShortToolbar { language }
            filterButton
            if !usesShortToolbar { composeItem }
        }
        setBarButtonItems(for: .topBarLeading) {
            if usesShortToolbar { composeItem } else { language }
        }
        updateFilterMenu()
    }

    private func updateFilterMenu() {
        filterButton.image = UIImage(systemName: unreadOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        filterButton.accessibilityIdentifier = "chats.filter"
        filterButton.title = ChatPresentation.strings.text("chats.filter")
        filterButton.accessibilityLabel = filterButton.title
        filterButton.menu = UIMenu(children: [false, true].map { onlyUnread in
            UIAction(title: ChatPresentation.strings.text(onlyUnread ? "chats.unread" : "chats.all"),
                     image: UIImage(systemName: onlyUnread ? "envelope.badge" : "bubble.left.and.bubble.right"),
                     state: unreadOnly == onlyUnread ? .on : .off) { [weak self] _ in
                self?.unreadOnly = onlyUnread
                self?.updateFilterMenu()
                self?.render()
            }
        })
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        definesPresentationContext = true
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.delegate = self
        searchController.searchResultsUpdater = self
        searchController.searchBar.autocapitalizationType = .none
        searchController.searchBar.searchTextField.accessibilityIdentifier = picker ? "chats.contacts.search" : "chats.search"
        list.accessibilityIdentifier = picker ? "chats.contacts" : "chats.list"
        // 安装适配器生成的布局，普通行才能占满整列，置顶分区才能按三列排布。
        list.collectionViewLayout = adapter.makeCompositionalLayout()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ConversationListController, _) in
            controller.render()
        }
        list.keyboardDismissMode = .onDrag
        view.tintColor = .systemBlue
        setContentScrollView(list, for: .top)
        setContentScrollView(list, for: .bottom)
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        configureBarItems()
        render()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        guard !picker, view.bounds.height > 0 else { return }
        let short = view.bounds.height < 500
        if usesShortToolbar != short {
            usesShortToolbar = short
            configureBarItems()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if hasPendingDirectoryChange { render() }
        if !picker { navigationController?.navigationBar.prefersLargeTitles = true }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visibilityChanged?()
        if hasPendingDirectoryChange { render() }
    }

    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: "f", modifierFlags: .command, action: #selector(focusSearch))]
    }
    @objc private func focusSearch() {
        searchController.isActive = true
        searchController.searchBar.becomeFirstResponder()
    }

    func willPresentSearchController(_ searchController: UISearchController) {
        beforeSearch = list.contentOffset
        searching = true
        visibilityChanged?()
    }

    func updateSearchResults(for searchController: UISearchController) { render() }

    func didDismissSearchController(_ searchController: UISearchController) {
        searching = false
        // 快照提交后恢复搜索前的阅读位置，避免较短的过滤结果截断偏移。
        let offset = beforeSearch
        beforeSearch = nil
        render { [weak self] in
            if let offset { self?.list.setContentOffset(offset, animated: false) }
        }
        visibilityChanged?()
    }

    /// 窄屏已经进入详情时，返回列表再提交最新目录。双栏仍立即更新。
    func directoryDidChange(deferUntilVisible: Bool) {
        if deferUntilVisible {
            hasPendingDirectoryChange = true
        } else {
            render()
        }
    }

    /// Row 的身份固定为联系人 ID；摘要、语言、筛选高亮变化仅刷新对应内容。
    func render(completion: (() -> Void)? = nil) {
        hasPendingDirectoryChange = false
        guard isViewLoaded else { return }
        let query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let contacts = picker ? ChatContact.allCases.filter { directory.matches($0, query: query) }
                           : directory.contacts(matching: query).filter { !unreadOnly || (directory.entries[$0]?.unread ?? 0) > 0 }
        if contacts.isEmpty {
            var empty = UIContentUnavailableConfiguration.empty()
            empty.image = UIImage(systemName: query.isEmpty ? "bubble.left.and.bubble.right" : "magnifyingglass")
            empty.text = ChatPresentation.strings.text(query.isEmpty ? (unreadOnly ? "chats.noUnread" : "chats.empty") : "chats.noResults")
            empty.secondaryText = query.isEmpty ? nil : ChatPresentation.strings.text("chats.tryName")
            list.backgroundView = UIContentUnavailableView(configuration: empty)
        } else {
            list.backgroundView = nil
        }
        // 搜索和辅助字号都使用完整列表行，便于阅读匹配摘要；只有普通浏览时展示置顶头像网格。
        let tiles = !picker && query.isEmpty && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            ? contacts.filter { directory.entries[$0]?.pinned == true } : []
        let pinned = Set(tiles)
        var sections: [ListSection<String>] = []
        if !tiles.isEmpty {
            sections.append(section("pins", contacts: tiles, query: query, tiles: true)
                .layout { GridLayout(tracks: 3).itemMainAxisSize(.fixed(100)) })
        }
        sections.append(section("contacts", contacts: contacts.filter { !pinned.contains($0) }, query: query, tiles: false)
            .layout { UIKitListLayout(appearance: .plain) })
        adapter.apply(sections, transaction: .disabled) { _ in completion?() }
    }

    private func section(_ id: String, contacts: [ChatContact], query: String, tiles: Bool) -> ListSection<String> {
        ListSection(id) {
            ForEach(contacts, id: \.rawValue) { contact in
                Row(contact.rawValue, model: contact, cell: UICollectionViewListCell.self) { [weak self] cell, contact, _ in
                    self?.configure(cell, contact: contact, query: query, tile: tiles)
                }
                .refreshID(rowVersion(contact, query: query))
                .onSelect { [weak self] contact, _ in
                    self?.searchController.searchBar.resignFirstResponder()
                    self?.choose?(contact)
                }
                .leadingSwipeActions { [weak self] _ in self?.swipe(contact, leading: true) }
                .trailingSwipeActions { [weak self] _ in self?.swipe(contact, leading: false) }
                .contextMenu { [weak self] _ in self?.contextMenu(contact) }
            }
        }
    }

    private func rowVersion(_ contact: ChatContact, query: String) -> String {
        let entry = directory.entries[contact]
        return [entry?.instanceID.uuidString ?? "", entry?.displayName ?? contact.name, String(entry?.preferences.muted == true), query, entry?.summary ?? "", entry?.lastMessage?.sentAt.description ?? "",
                String(entry?.unread ?? 0), String(entry?.pinned == true), String(highlighted == contact), String(wide),
                traitCollection.preferredContentSizeCategory.rawValue].joined(separator: "|")
    }

    /// 未读数和当前选择分别表达，辅助功能按名称、摘要、时间及未读数朗读。
    private func configure(_ cell: UICollectionViewListCell, contact: ChatContact, query: String, tile: Bool) {
        let entry = directory.entries[contact]
        let selected = !picker && highlighted == contact
        let displayName = entry?.displayName ?? contact.name
        let title = NSMutableAttributedString(string: displayName)
        if !query.isEmpty, let range = displayName.localizedStandardRange(of: query) {
            title.addAttribute(.foregroundColor, value: UIColor.tintColor, range: NSRange(range, in: displayName))
        }
        let time = picker ? "" : entry?.lastMessage.map { message in
            let locale = ChatPresentation.locale
            return Calendar.current.isDateInToday(message.sentAt)
                ? message.sentAt.formatted(.dateTime.hour().minute().locale(locale))
                : message.sentAt.formatted(.dateTime.month().day().locale(locale))
        } ?? ""
        cell.contentConfiguration = ConversationRowContent.Configuration(contact: contact, name: title,
            preview: picker ? nil : entry?.summary, time: time, unread: !picker && (entry?.unread ?? 0) > 0,
            muted: !picker && entry?.preferences.muted == true, pinnedTile: tile, showsChevron: !picker && !wide)
        var background = UIBackgroundConfiguration.listPlainCell()
        background.backgroundColor = selected ? view.tintColor.withAlphaComponent(0.14) : .systemBackground
        cell.backgroundConfiguration = background
        cell.accessibilityIdentifier = (picker ? "chats.contact." : "chats.row.") + contact.rawValue
        cell.accessibilityTraits = selected ? [.button, .selected] : .button
        cell.accessories = []
        cell.accessibilityCustomActions = []
        cell.accessibilityLabel = displayName
        guard !picker, let entry else { return }
        let unread = entry.unread > 0 ? ChatPresentation.strings.text("chats.unreadCount", entry.unread) : ""
        let muted = entry.preferences.muted ? ChatPresentation.strings.text("chats.settings.mute") : ""
        cell.accessibilityLabel = [displayName, entry.summary, time, unread, muted].filter { !$0.isEmpty }.joined(separator: ", ")
        cell.accessibilityCustomActions = actions(for: contact).map { action in
            UIAccessibilityCustomAction(name: action.title) { _ in action.run(); return true }
        }
    }

    private struct Action {
        let title: String
        let symbol: String
        let destructive: Bool
        let run: () -> Void
    }

    /// 滑动、长按和 VoiceOver 共用同一组业务动作，删除统一进入确认流程。
    private func actions(for contact: ChatContact) -> [Action] {
        guard !picker, let entry = directory.entries[contact] else { return [] }
        // 菜单可能仍在屏幕上。操作只属于生成菜单时的记录，包括弹出删除确认之前。
        let instanceID = entry.instanceID
        let unread = entry.unread == 0
        return [
            Action(title: ChatPresentation.strings.text(entry.pinned ? "chats.unpin" : "chats.pin"), symbol: "pin", destructive: false) { [weak self] in
                guard let self, directory.entries[contact]?.instanceID == instanceID else { return }
                directory.update(contact) { $0.pinned.toggle() }
            },
            Action(title: ChatPresentation.strings.text(entry.unread == 0 ? "chats.markUnread" : "chats.markRead"), symbol: "envelope", destructive: false) { [weak self] in
                guard let self, directory.entries[contact]?.instanceID == instanceID else { return }
                if unread { didMarkUnread?(contact) }
                directory.update(contact) { $0.unread = unread ? 1 : 0 }
            },
            Action(title: ChatPresentation.strings.text("imessage.menu.delete"), symbol: "trash", destructive: true) { [weak self] in
                guard let self, directory.entries[contact]?.instanceID == instanceID else { return }
                delete?(contact)
            }
        ]
    }

    private func swipe(_ contact: ChatContact, leading: Bool) -> UISwipeActionsConfiguration? {
        guard !picker else { return nil }
        let actions = actions(for: contact)
        let side = leading ? actions.prefix(2) : actions.suffix(1)
        let config = UISwipeActionsConfiguration(actions: side.map { action in
            let item = UIContextualAction(style: action.destructive ? .destructive : .normal, title: action.title) { _, _, finish in
                finish(true)
                action.run()
            }
            item.image = UIImage(systemName: action.symbol)
            return item
        })
        config.performsFirstActionWithFullSwipe = false
        return config
    }

    private func contextMenu(_ contact: ChatContact) -> UIContextMenuConfiguration? {
        guard !picker else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: (self?.actions(for: contact) ?? []).map { action in
                UIAction(title: action.title, image: UIImage(systemName: action.symbol),
                         attributes: action.destructive ? .destructive : []) { _ in action.run() }
            })
        }
    }
}

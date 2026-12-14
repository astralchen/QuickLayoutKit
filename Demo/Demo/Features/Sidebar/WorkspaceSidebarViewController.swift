import ListKit
import QuickLayoutKit
import UIKit

final class WorkspaceSidebarViewController: LocalizedQuickLayoutHostingController, UISearchBarDelegate {
    private static let contentInsetAtPageEdge: CGFloat = 10

    private enum Section: Hashable {
        case pinned, recent, search
    }

    private let threads: [WorkspaceThread]
    private let selectedID: String
    private let onSelect: (String) -> Void
    private let onCreate: () -> Void
    private var showsSelectionBackground = false

    private let titleLabel = UILabel()
    private let newThread = UIButton(type: .system)
    private let search = UISearchBar()
    private let table = UITableView(frame: .zero, style: .plain)
    private lazy var adapter = TableListAdapter<Section>(tableView: table)
    private let empty = UILabel()

    init(threads: [WorkspaceThread], selectedID: String, onSelect: @escaping (String) -> Void,
         onCreate: @escaping () -> Void) {
        self.threads = threads
        self.selectedID = selectedID
        self.onSelect = onSelect
        self.onCreate = onCreate
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { return nil }

    override var body: Layout {
        let trailingInset = Self.contentInsetAtPageEdge
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                titleLabel.frame(maxWidth: .infinity, alignment: .leading)
                newThread.resizable().frame(width: 44, height: 44)
            }
            .padding(.leading, 20)
            .padding(.trailing, 16 + trailingInset)
            .padding(.bottom, 8)

            search.resizable(axis: .horizontal)
                .padding(.leading, 12)
                .padding(.trailing, 8 + trailingInset)
                .padding(.bottom, 2)

            table.resizable().overlay {
                if !empty.isHidden {
                    empty.padding(.horizontal, 16)
                }
            }
        }
        .frame(maxWidth: 620)
        .safeAreaPadding(EdgeInsets(top: 12, leading: 0, bottom: 0, trailing: 0))
    }

    override func viewDidLoad() {
        quickLayoutKeyboardSafeAreaBehavior = .followsDockedKeyboard()
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 64
        table.sectionFooterHeight = .leastNormalMagnitude
        table.estimatedSectionFooterHeight = 0
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground
        view.tintColor = SidebarWorkspaceViewController.accent

        titleLabel.font = UIFontMetrics(forTextStyle: .title1).scaledFont(for: .systemFont(ofSize: 28, weight: .bold))
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityTraits.insert(.header)

        var composeStyle = UIButton.Configuration.tinted()
        composeStyle.image = UIImage(systemName: "square.and.pencil")
        composeStyle.cornerStyle = .capsule
        newThread.configuration = composeStyle
        newThread.accessibilityIdentifier = "sidebar.new"
        newThread.addTarget(self, action: #selector(createThread), for: .touchUpInside)

        search.searchBarStyle = .minimal
        search.delegate = self
        search.searchTextField.accessibilityIdentifier = "sidebar.search"
        search.searchTextField.clearButtonMode = .whileEditing

        table.backgroundColor = .clear
        table.keyboardDismissMode = .onDrag
        table.accessibilityIdentifier = "sidebar.history"

        empty.textAlignment = .center
        empty.font = .preferredFont(forTextStyle: .body)
        empty.adjustsFontForContentSizeCategory = true
        empty.textColor = .secondaryLabel
        empty.numberOfLines = 0
        setPresentedAppearance(false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setPresentedAppearance(true, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isBeingDismissed else { return }
        setPresentedAppearance(false)
        transitionCoordinator?.animate(alongsideTransition: nil) { [weak self] context in
            if context.isCancelled { self?.setPresentedAppearance(true, animated: animated) }
        }
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        titleLabel.text = Localization.text("sidebar.history")
        newThread.accessibilityLabel = Localization.text("sidebar.new")
        search.placeholder = Localization.text("sidebar.search")
        empty.text = Localization.text("sidebar.noResults")
        updateSearch(search.text ?? "")
    }

    private func setPresentedAppearance(_ settled: Bool, animated: Bool = false) {
        for action in [search, newThread] {
            action.isUserInteractionEnabled = settled
            action.accessibilityElementsHidden = !settled
        }
        // 侧栏的露出范围尚在变化时，整行选中背景会在中途被裁出直角。
        guard showsSelectionBackground != settled else { return }
        showsSelectionBackground = settled
        guard let selectedCell = table.visibleCells.first(where: {
            $0.accessibilityIdentifier == "sidebar.thread." + selectedID
        }) else { return }
        let background = rowBackground(selected: true)
        let update: () -> Void = {
            selectedCell.backgroundConfiguration = background
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.16, delay: 0, options: .beginFromCurrentState, animations: update)
        } else {
            UIView.performWithoutAnimation(update)
        }
    }

    private func rowBackground(selected: Bool) -> UIBackgroundConfiguration {
        var background = UIBackgroundConfiguration.listPlainCell()
        if selected {
            background.edgesAddingLayoutMarginsToBackgroundInsets = []
            background.backgroundInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
            background.cornerRadius = 12
        }
        background.backgroundColor = selected && showsSelectionBackground
            ? SidebarWorkspaceViewController.accent.withAlphaComponent(0.12)
            : .clear
        return background
    }

    private func updateSearch(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let sections: [(id: Section, title: String?, threads: [WorkspaceThread])]
        if query.isEmpty {
            sections = [
                (.pinned, Localization.text("sidebar.pinned"), threads.filter(\.pinned)),
                (.recent, Localization.text("sidebar.recent"), threads.filter { !$0.pinned }),
            ]
        } else {
            let matches = threads.filter {
                $0.title.localizedStandardContains(query) || $0.preview.localizedStandardContains(query)
            }
            sections = [(.search, nil, matches)]
        }
        let showsResults = sections.contains { !$0.threads.isEmpty }
        if empty.isHidden != showsResults {
            empty.isHidden = showsResults
            setNeedsQuickLayout()
        }
        adapter.apply(transaction: .disabled) {
            for section in sections where !section.threads.isEmpty {
                TableSection(section.id) {
                    for thread in section.threads {
                        threadRow(thread)
                    }
                }
                .headerTitle(section.title)
                .selectionMode(.single)
            }
        }
    }

    @objc private func createThread() {
        view.endEditing(true)
        dismiss(animated: true, completion: onCreate)
    }

    override func accessibilityPerformEscape() -> Bool {
        view.endEditing(true)
        dismiss(animated: true)
        return true
    }

    private func threadRow(_ thread: WorkspaceThread) -> some TableRowRepresentable {
        TableRow(thread.id, model: thread, cell: UITableViewCell.self) { [weak self] cell, thread, _ in
            self?.configure(cell, for: thread)
        }
        .refreshID([thread.title, thread.preview])
        .onSelect { [weak self] thread, context in
            context.tableView.deselectRow(at: context.indexPath, animated: false)
            self?.selectThread(thread.id)
        }
    }

    private func configure(_ cell: UITableViewCell, for thread: WorkspaceThread) {
        let selected = thread.id == selectedID

        var content = UIListContentConfiguration.subtitleCell()
        content.text = thread.title
        content.textProperties.numberOfLines = 0
        content.secondaryText = thread.preview
        content.secondaryTextProperties.numberOfLines = 1
        content.secondaryTextProperties.lineBreakMode = .byTruncatingTail
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: thread.symbol)
        content.imageProperties.tintColor = SidebarWorkspaceViewController.accent
        content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 10, leading: 16, bottom: 10, trailing: 12 + Self.contentInsetAtPageEdge
        )
        cell.contentConfiguration = content
        cell.accessoryType = selected ? .checkmark : .none
        cell.accessibilityIdentifier = "sidebar.thread." + thread.id
        if selected {
            cell.accessibilityTraits.insert(.selected)
        } else {
            cell.accessibilityTraits.remove(.selected)
        }
        cell.backgroundConfiguration = rowBackground(selected: selected)
    }

    private func selectThread(_ id: String) {
        view.endEditing(true)
        dismiss(animated: true) { [onSelect] in onSelect(id) }
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) { updateSearch(searchText) }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }
}

import AppLocalization
import QuickLayoutKit
import UIKit

@MainActor
final class CatalogSection: NavigationSection {
    let menuController = MainViewController()
    let viewModel = CatalogNavigationViewModel()
    private let factory = MainRouter()

    init() {
        super.init(list: UINavigationController(rootViewController: menuController), placeholder: CatalogDetailPlaceholderController())
    }
    override var hasDetail: Bool { viewModel.selectedRoute != nil }
    func select(_ route: MainRoute) {
        guard route.isAvailable, AppTab(route: route) == nil else { return }
        let destination = viewModel.select(route) ? factory.makeViewController(for: route) : detail.topViewController
        guard let page = destination else { return }
        page.navigationItem.largeTitleDisplayMode = .never
        menuController.selectedRoute = route
        showDetail(page)
    }
    override func didChangeColumns() {
        menuController.updateSplitPresentation()
        menuController.updateSelectedRoute()
        // 单栏展开时详情页从主列导航栏迁回自己的导航栏。等转场结束再挂回原按钮，
        // 避免旧导航栏在移除视图时一并带走详情页两侧的操作。
        guard !isCollapsed, let page = detail.topViewController else { return }
        let restore = { [weak self, weak page] in
            guard let self, !self.isCollapsed, let page, self.detail.topViewController === page else { return }
            @MainActor func reattach(_ buttons: [UIBarButtonItem]?, at placement: QuickLayoutBarButtonPlacement) {
                guard let buttons, !buttons.isEmpty else { return }
                page.setBarButtonItems(for: placement) {}
                page.setBarButtonItems(for: placement) { for button in buttons { button } }
            }
            reattach(page.navigationItem.leftBarButtonItems, at: .topBarLeading)
            reattach(page.navigationItem.rightBarButtonItems, at: .topBarTrailing)
        }
        if host?.transitionCoordinator?.animate(alongsideTransition: nil, completion: { _ in restore() }) != true {
            restore()
        }
    }
}

final class CatalogSplitViewController: AdaptiveSplitViewController {
    let catalog: CatalogSection
    var menuController: MainViewController { catalog.menuController }
    var detailNavigationController: UINavigationController { catalog.detail }
    var selectedRoute: MainRoute? { catalog.viewModel.selectedRoute }
    func select(_ route: MainRoute) { catalog.select(route) }

    init(catalog: CatalogSection = CatalogSection()) {
        self.catalog = catalog
        super.init(section: catalog)
        install(primary: catalog.list)
    }
    required init?(coder: NSCoder) { fatalError() }
}

private final class CatalogDetailPlaceholderController: LocalizedViewController {
    private let message = LocalizedLabel()
    override var localizedTitleKey: String? { "app.tab.examples" }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        message.font = .preferredFont(forTextStyle: .title3)
        message.adjustsFontForContentSizeCategory = true
        message.numberOfLines = 0
        message.textAlignment = .center
        message.textColor = .secondaryLabel
        message.accessibilityIdentifier = "examples.placeholder"
        message.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(message)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            message.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            message.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            message.widthAnchor.constraint(lessThanOrEqualToConstant: 540)
        ])
        reloadLocalizedContent()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        message.text = Localization.text("app.examples.select")
    }
}

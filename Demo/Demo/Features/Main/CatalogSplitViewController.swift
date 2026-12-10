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
        if viewModel.select(route), let page = factory.makeViewController(for: route) {
            page.navigationItem.largeTitleDisplayMode = .never
            detail.setViewControllers([page], animated: false)
        }
        menuController.selectedRoute = route
        host?.show(.secondary)
    }
    override func didChangeColumns() {
        menuController.updateSplitPresentation()
        menuController.updateSelectedRoute()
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

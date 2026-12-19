import AppLocalization
import QuickLayoutKit
import UIKit

/// 一个分区始终持有同一对导航栈。切换 Tab 或改变窗口尺寸只改变它们的呈现。
@MainActor
class NavigationSection: NSObject, AppTabActivity, UINavigationControllerDelegate {
    let list: UINavigationController
    let detail: UINavigationController
    weak var host: AdaptiveSplitViewController?
    // 切换到惰性加载的分区时，目录可能还没有挂入 UIKit 控制器层级。
    weak var tabs: AppTabBarController?
    private(set) var restoresDetailInSingleColumn = false

    init(list: UINavigationController, placeholder: UIViewController) {
        self.list = list
        detail = UINavigationController(rootViewController: placeholder)
        super.init()
        list.delegate = self
        // 旧系统折叠时 UIKit 会将整个详情导航器压入目录栈。
        if #unavailable(iOS 18) { detail.hidesBottomBarWhenPushed = true }
    }

    /// 搜索等临时状态可以在目录可见时收起标签栏。
    var hidesTabsInDirectory: Bool { false }

    /// 在 UIKit 创建转场快照前收起标签栏。iPad 的 Tab 位于主列内，详情本身会覆盖主列。
    func showDetail(_ page: UIViewController) {
        if !(host is PadSplitViewController) { updateTabBarVisibility(showingDetail: true) }
        if detail.topViewController !== page {
            detail.setViewControllers([page], animated: false)
        }
        host?.show(.secondary)
    }

    /// 旧系统依赖入栈时的标记。媒体页迁回双栏时清除，避免影响详情列自己的工具栏。
    func prepareMediaPage(_ page: UIViewController, in navigation: UINavigationController) {
        if #unavailable(iOS 18) { page.hidesBottomBarWhenPushed = navigation === list }
    }

    func updateTabBarVisibility(showingDetail: Bool? = nil, animated: Bool = false) {
        guard let tabs else { return }
        // 返回目录后仍会保留选中项。以当前导航栈为准，不能用 hasDetail 判断。
        let inDetail = showingDetail ?? (list.topViewController !== list.viewControllers.first)
        tabs.applyTabBarVisibility(hidden: isCollapsed && (inDetail || hidesTabsInDirectory),
                                   for: self, animated: animated)
    }

    func navigationController(_ navigationController: UINavigationController, willShow page: UIViewController, animated: Bool) {
        updateTabBarVisibility(showingDetail: page !== list.viewControllers.first, animated: animated)
    }

    func navigationController(_ navigationController: UINavigationController, didShow page: UIViewController, animated: Bool) {
        // 交互式返回取消时，按最终显示的页面恢复。
        updateTabBarVisibility()
    }

    var hasDetail: Bool { false }
    var compactColumn: UISplitViewController.Column { hasDetail ? .secondary : .primary }
    /// 系统分栏按钮可用来显示或收起目录。.automatic 让 UIKit 决定何时显示按钮。
    var displayModeButtonVisibility: UISplitViewController.DisplayModeButtonVisibility { .automatic }
    /// true 表示两列已合并到单栏导航中。宽屏上手动收起目录时，分栏仍处于展开状态。
    var isCollapsed: Bool { host?.isCollapsed ?? true }
    func didChangeColumns() {}
    func didAppear() {}
    func reloadLocalization() {}
    func rememberVisibleColumn() {
        // 目录仍可保留上次选中的会话。用户已经返回目录时，切换 Tab 应留在目录。
        restoresDetailInSingleColumn = hasDetail && (!isCollapsed || list.viewIfLoaded?.window == nil)
    }
    func resignActiveTab() {
        for case let page as AppTabActivity in list.viewControllers + detail.viewControllers { page.resignActiveTab() }
    }
}

/// 手机的一个 Tab 或 iPad 的整个窗口拥有一个分栏。UIKit 迁移两列的导航栈。
class AdaptiveSplitViewController: UISplitViewController, UISplitViewControllerDelegate,
                                   InterfaceOrientationPolicyContainer, UIKitLocalizationApplying {
    private(set) var section: NavigationSection
    private var expanded: Bool?
    private weak var detailWithSuspendedNavigationBar: UINavigationController?
    var childForInterfaceOrientationPolicy: UIViewController? {
        isCollapsed ? viewControllers.last : section.detail
    }

    init(section: NavigationSection) {
        self.section = section
        // .doubleColumn 定义目录（.primary）和详情（.secondary）两个角色。窄窗口也沿用这两个角色。
        super.init(style: .doubleColumn)
        delegate = self
        displayModeButtonVisibility = section.displayModeButtonVisibility
        // 展开时首选同时显示目录和详情。.tile 让两列分享可用宽度，目录出现时详情随之变窄。
        preferredDisplayMode = .oneBesideSecondary
        preferredSplitBehavior = .tile
        // 以分栏容器宽度的 34% 作为目录的首选宽度，上限为 400 pt，下限在布局时按窗口形态设置。
        // UIKit 会按可用空间调整，布局后可从 primaryColumnWidth 读取实际列宽（pt）。
        maximumPrimaryColumnWidth = 400
        preferredPrimaryColumnWidthFraction = 0.34
        // iOS 26 起可单独指定详情列的最小宽度，这里为详情预留 320 pt。
        if #available(iOS 26, *) { minimumSecondaryColumnWidth = 320 }
        section.host = self
    }
    required init?(coder: NSCoder) { fatalError() }

    /// setViewController(_:for:) 将控制器绑定到指定列，后续可用 show(_:) 请求显示该列。
    func install(primary: UIViewController) {
        setViewController(primary, for: .primary)
        setViewController(section.detail, for: .secondary)
    }

    func activate(_ next: NavigationSection) {
        guard next !== section else { return }
        section.host = nil
        section = next
        next.host = self
        displayModeButtonVisibility = next.displayModeButtonVisibility
        setViewController(next.detail, for: .secondary)
        restoreDetailNavigationBar()
        // 单栏时恢复上次所在的目录或详情；展开时让目录可见。具体转场由 UIKit 选择。
        if isCollapsed { show(next.restoresDetailInSingleColumn ? next.compactColumn : .primary) }
        else { show(.primary) }
        columnsChanged()
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
    }

    /// Demo 的展开门槛为 760 pt，已展开时到 720 pt 以下才收起，避免临界宽度反复切换。辅助功能字号使用单栏。
    static func expands(width: CGFloat, previous: Bool?, accessibilitySize: Bool) -> Bool {
        !accessibilitySize && width >= (previous == true ? 720 : 760)
    }

    override func viewWillLayoutSubviews() {
        if view.window != nil {
            let area = view.safeAreaLayoutGuide.layoutFrame
            if area.width > 0 && area.height > 0 {
                var width = area.width
                #if compiler(>=6.4)
                if #available(iOS 27.1, *) {
                    let regions = view.reservedRegions(kind: .division) + view.reservedRegions(kind: .occlusion)
                    var edge = area.minX
                    for rect in regions.map({ area.intersection($0.frame) })
                        .filter({ !$0.isNull && $0.height >= area.height * 0.8 }).sorted(by: { $0.minX < $1.minX }) {
                        width -= max(0, rect.maxX - max(edge, rect.minX))
                        edge = max(edge, rect.maxX)
                    }
                }
                #endif
                // 窗口形状决定竖向单栏。用内容视口校验两列宽度，键盘不参与判断。
                let wide = view.bounds.width > view.bounds.height
                    && view.bounds.height >= 500
                    && Self.expands(width: width, previous: expanded, accessibilitySize: traitCollection.preferredContentSizeCategory.isAccessibilityCategory)
                if expanded != wide {
                    expanded = wide
                    // Duo 内屏横向双栏给目录至少 350 pt；iPad 等其他布局使用 260 pt。单栏时只展示当前页。
                    minimumPrimaryColumnWidth = wide && traitCollection.userInterfaceIdiom == .phone ? 350 : 260
                    // 把窗口判断传给 UIKit：.regular 允许并排展示，.compact 触发列折叠。
                    let sizeClass: UIUserInterfaceSizeClass = wide ? .regular : .compact
                    if #available(iOS 17, *) { traitOverrides.horizontalSizeClass = sizeClass }
                    else { parent?.setOverrideTraitCollection(UITraitCollection(horizontalSizeClass: sizeClass), forChild: self) }
                }
            }
        }
        super.viewWillLayoutSubviews()
    }

    /// UIKit 在折叠前询问哪一列应显示在最上面。已有详情就继续阅读，否则显示目录。
    func splitViewController(_ svc: UISplitViewController, topColumnForCollapsingToProposedTopColumn proposed: Column) -> Column {
        let column = section.compactColumn
        let detail = section.detail
        if #available(iOS 27, *), column == .secondary, section is CatalogSection,
           detail.viewIfLoaded?.window != nil, !detail.isNavigationBarHidden,
           detailWithSuspendedNavigationBar == nil {
            // 折叠会将详情导航栈推入主导航栈。先让详情栏释放滚动观察，再由主栈接管。
            detailWithSuspendedNavigationBar = detail
            detail.setNavigationBarHidden(true, animated: false)
        }
        return column
    }
    // 这两个代理回调通知分区按新的列布局更新列表选中态、工具栏等界面。
    func splitViewControllerDidCollapse(_ svc: UISplitViewController) { columnsChanged() }
    func splitViewControllerDidExpand(_ svc: UISplitViewController) {
        restoreDetailNavigationBar()
        columnsChanged()
    }
    private func restoreDetailNavigationBar() {
        let detail = detailWithSuspendedNavigationBar
        detailWithSuspendedNavigationBar = nil
        detail?.setNavigationBarHidden(false, animated: false)
    }
    private func columnsChanged() {
        section.didChangeColumns()
        section.updateTabBarVisibility()
        invalidateInterfaceOrientationPolicy()
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        section.didAppear()
        section.updateTabBarVisibility()
    }
    func applyLocalization(_ update: LocalizationUpdate) {
        Localization.applyBoundary(update.semanticContentAttribute, to: view)
        section.reloadLocalization()
    }
}

final class PadSplitViewController: AdaptiveSplitViewController {
    let tabs: AppTabBarController

    init() {
        let tabs = AppTabBarController(usesPrimaryColumn: true)
        self.tabs = tabs
        super.init(section: tabs.sections[.examples]!)
        tabs.padHost = self
        install(primary: NavigationHost(content: tabs))
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// 给 iPad 主列的 Tab 单独提供紧凑环境；旧系统的窗口根也通过父容器设置分栏 trait。
final class NavigationHost: UIViewController, InterfaceOrientationPolicyContainer {
    let content: UIViewController
    var childForInterfaceOrientationPolicy: UIViewController? { content }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
    }
    init(content: UIViewController) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(content)
        if content is AppTabBarController {
            if #available(iOS 17, *) { content.traitOverrides.horizontalSizeClass = .compact }
            else { setOverrideTraitCollection(UITraitCollection(horizontalSizeClass: .compact), forChild: content) }
        }
        content.view.frame = view.bounds
        content.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(content.view)
        content.didMove(toParent: self)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if content is AppTabBarController { navigationController?.setNavigationBarHidden(true, animated: animated) }
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // UIKit 折叠时会把详情压入主列外层的导航栈。离开目录后恢复它的返回键和操作。
        if content is AppTabBarController { navigationController?.setNavigationBarHidden(false, animated: animated) }
    }
}

extension UIViewController {
    /// 并排显示时，媒体详情栈的第一页是列表当前选中的内容，其下方仅有占位页。
    var isExpandedMediaSelection: Bool {
        guard let split = splitViewController as? AdaptiveSplitViewController, !split.isCollapsed,
              let media = split.section as? MediaSection, navigationController === media.detail else { return false }
        return media.detail.viewControllers.dropFirst().first === self
    }

    var appTabs: AppTabBarController? {
        if let tabs = tabBarController as? AppTabBarController { return tabs }
        return (splitViewController as? PadSplitViewController)?.tabs
    }
}

/// 单栏时媒体页直接压入列表栈；双栏时在右侧替换内容，栈底表示尚未选择媒体。
@MainActor
final class MediaSection: NavigationSection {
    private let empty: MediaPlaceholder
    private weak var selection: UIViewController?

    init(tab: AppTab, list: FeatureNavigationController) {
        empty = MediaPlaceholder(tab: tab)
        super.init(list: list, placeholder: empty)
    }

    override var compactColumn: UISplitViewController.Column { .primary }
    override var hasDetail: Bool {
        guard let selection else { return false }
        return list.viewControllers.contains(selection) || detail.viewControllers.contains(selection)
    }

    func open(_ page: UIViewController, animated: Bool = true) {
        guard let host else { return }
        selection = page
        prepareMediaPage(page, in: isCollapsed ? list : detail)
        if isCollapsed {
            list.loadViewIfNeeded()
            if list.topViewController !== page, let directory = list.viewControllers.first {
                list.setViewControllers([directory, page], animated: animated)
            }
        } else {
            if detail.topViewController !== page {
                detail.setViewControllers([empty, page], animated: false)
            }
            if host.displayMode != .oneBesideSecondary { host.show(.secondary) }
        }
        updateTabBarVisibility()
    }

    override func didChangeColumns() {
        let source = isCollapsed ? detail : list
        let destination = isCollapsed ? list : detail
        if let selection, let index = source.viewControllers.firstIndex(of: selection) {
            // 同时迁移房间和它上方的资料等子页。列表、房间会话和播放器都沿用原实例。
            destination.loadViewIfNeeded()
            let path = Array(source.viewControllers[index...])
            if let root = destination.viewControllers.first {
                let media = selection as? MediaColumnMoving
                media?.isMovingBetweenMediaColumns = true
                source.setViewControllers(Array(source.viewControllers[..<index]), animated: false)
                prepareMediaPage(selection, in: destination)
                destination.setViewControllers([root] + path, animated: false)
                media?.isMovingBetweenMediaColumns = false
            }
        }
    }
}

/// 列间迁移会暂时移除控制器，此时保留正在运行的媒体会话。
@MainActor
protocol MediaColumnMoving: AnyObject {
    var isMovingBetweenMediaColumns: Bool { get set }
}

private final class MediaPlaceholder: LocalizedViewController {
    let sectionID: AppTab
    init(tab: AppTab) {
        self.sectionID = tab
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var localizedTitleKey: String? { sectionID.titleKey }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        let icon = UIImageView(image: UIImage(systemName: sectionID.symbol))
        icon.tintColor = .tertiaryLabel
        icon.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(icon)
        NSLayoutConstraint.activate([icon.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
                                     icon.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor)])
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
    }
}

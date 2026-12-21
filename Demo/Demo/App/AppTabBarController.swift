import AppLocalization
import QuickLayoutKit
import UIKit

/// 临时切离功能不销毁页面拥有的草稿和附件。
@MainActor
protocol AppTabActivity: AnyObject {
    func resignActiveTab()
}

final class AppTabBarController: UITabBarController, UITabBarControllerDelegate, UIKitLocalizationApplying {
    /// 各标签页共用的语音房浮窗协调器。
    let roomFloatingWindowCoordinator = RoomFloatingWindowCoordinator()
    let viewModel: AppNavigationViewModel
    private(set) var featureControllers: [AppTab: UIViewController] = [:]

    let sections: [AppTab: NavigationSection]
    private let usesPrimaryColumn: Bool
    weak var padHost: PadSplitViewController?

    init(viewModel: AppNavigationViewModel = AppNavigationViewModel(), usesPrimaryColumn: Bool = false) {
        self.usesPrimaryColumn = usesPrimaryColumn
        var sections: [AppTab: NavigationSection] = [.examples: CatalogSection(),
            .voiceRoom: MediaSection(tab: .voiceRoom, list: FeatureNavigationController { RoomLobbyViewController() }),
            .video: MediaSection(tab: .video, list: FeatureNavigationController { VideoLibraryViewController() })]
        if #available(iOS 26, *), viewModel.state.items.contains(where: { $0.id == .chat }) {
            sections[.chat] = ChatSection()
        }
        self.sections = sections
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        for section in sections.values { section.tabs = self }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        // 示例 Split 拥有唯一的目录侧边栏，避免再叠加全局功能侧边栏。
        if #available(iOS 18.0, *) { mode = .tabBar }
        featureControllers = sections.mapValues { section in
            // 导航栈出入详情时 UIKit 会从栈顶推导 Tab 项。用稳定的分区宿主保留图标、标题和标识。
            if usesPrimaryColumn { return NavigationHost(content: section.list) }
            if let catalog = section as? CatalogSection { return CatalogSplitViewController(catalog: catalog) }
            if #available(iOS 26, *), let chat = section as? ChatSection { return ChatSplitViewController(chat: chat) }
            let split = AdaptiveSplitViewController(section: section)
            split.install(primary: section.list)
            return split
        }
        // 在 UIKit 首次创建 Tab 布局前提供完整内容，避免空项目的布局缓存。
        setViewControllers {
            for item in viewModel.state.items {
                if let controller = featureControllers[item.id] {
                    controller.tabBarItem = makeTabItem(for: item)
                    controller
                }
            }
        }
        viewModel.bind { [weak self] state in self?.render(state) }
        applyLocalization(.init(snapshot: Localization.localizationController.currentSnapshot))
    }

    private func makeTabItem(for item: AppNavigationViewModel.State.Item) -> UITabBarItem {
        let tabItem = UITabBarItem(title: item.title, image: UIImage(systemName: item.symbol), selectedImage: nil)
        tabItem.accessibilityIdentifier = "app.tab.\(item.id.rawValue)"
        return tabItem
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
    }

    var selectedFeature: AppTab { viewModel.state.selectedTab }

    func select(_ tab: AppTab) {
        loadViewIfNeeded()
        viewModel.select(tab)
    }

    private func render(_ state: AppNavigationViewModel.State) {
        for item in state.items {
            guard let controller = featureControllers[item.id] else { continue }
            if controller.tabBarItem.title != item.title {
                // 语言变化时重新提供 item，促使系统按钮刷新其缓存的辅助功能名称。
                // 仅修改旧 item 的 title/accessibilityLabel 在 iPhone 上不会刷新该名称。
                // 控制器、页面、选中状态及系统 Tab 栏均继续复用。
                let previous = controller.tabBarItem!
                // iPad 浮动栏在 LTR → LTR（如英文 → 中文）切换时，仅替换 item
                // 会更新辅助功能名称，却可能保留旧的可见标题。先通知原 item 的
                // 标题观察者，再替换 item，兼顾浮动栏绘制与 iPhone 辅助功能刷新。
                previous.title = item.title
                previous.accessibilityLabel = item.title
                let replacement = UITabBarItem(title: item.title, image: previous.image, selectedImage: previous.selectedImage)
                replacement.accessibilityIdentifier = "app.tab.\(item.id.rawValue)"
                replacement.accessibilityLabel = item.title
                replacement.badgeValue = previous.badgeValue
                replacement.badgeColor = previous.badgeColor
                replacement.isEnabled = previous.isEnabled
                replacement.tag = previous.tag
                controller.tabBarItem = replacement
            }
        }
        guard let destination = featureControllers[state.selectedTab] else { return }
        if selectedViewController !== destination {
            deactivateSelectedFeature()
            selectedViewController = destination
            invalidateInterfaceOrientationPolicy()
        }
        if let section = sections[state.selectedTab] {
            padHost?.activate(section)
            section.updateTabBarVisibility()
        }
    }

    func applyTabBarVisibility(hidden: Bool, for section: NavigationSection, animated: Bool) {
        guard sections[selectedFeature] === section else { return }
        if #available(iOS 18, *) {
            guard isTabBarHidden != hidden else { return }
            setTabBarHidden(hidden, animated: animated)
        } else if tabBar.isHidden != hidden {
            // 分栏嵌套的导航栈可能不会把 hidesBottomBarWhenPushed 传递给外层 Tab。
            tabBar.isHidden = hidden
            view.setNeedsLayout()
        }
    }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        guard featureControllers.values.contains(where: { $0 === viewController }) else { return false }
        if selectedViewController !== viewController {
            deactivateSelectedFeature()
        }
        // 用户点击交给 UIKit 完成选择，保留原生选中态及重复点击行为。
        return true
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        guard let tab = featureControllers.first(where: { $0.value === viewController })?.key else { return }
        // UIKit 提交选择后同步状态；render 识别同一控制器，不重复切换或清理。
        viewModel.select(tab)
        invalidateInterfaceOrientationPolicy()
    }

    private func deactivateSelectedFeature() {
        guard let selected = selectedViewController else { return }
        selected.viewIfLoaded?.endEditing(true)
        if let tab = featureControllers.first(where: { $0.value === selected })?.key {
            if usesPrimaryColumn { sections[tab]?.rememberVisibleColumn() }
            sections[tab]?.resignActiveTab()
        }
    }

    func applyLocalization(_ update: LocalizationUpdate) {
        Localization.applyBoundary(update.semanticContentAttribute, to: view)
        Localization.applyBoundary(update.semanticContentAttribute, to: tabBar)
        viewModel.reloadLocalizedContent()
    }
}

/// 昂贵功能仅在第一次显示导航视图时创建；切换 Tab 保留同一实例。
final class FeatureNavigationController: AppNavigationController {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
    }

    private var rootFactory: (() -> UIViewController)?

    init(rootFactory: @escaping () -> UIViewController) {
        self.rootFactory = rootFactory
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let factory = rootFactory {
            rootFactory = nil
            setViewControllers([factory()], animated: false)
        }
    }
}

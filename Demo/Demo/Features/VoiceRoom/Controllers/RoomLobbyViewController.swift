import AppLocalization
import QuickLayoutKit
import StickyPagerKit
import UIKit

final class RoomLobbyViewController: LocalizedQuickLayoutHostingController, TabPageViewControllerDelegate {
    override var localizedTitleKey: String? { "liveRoom.lobby.title" }

    /// 房间列表独立于应用标签栏展示时使用的浮窗协调器。
    private let standaloneFloatingWindowCoordinator = RoomFloatingWindowCoordinator()
    private let model: RoomLobbyViewModel
    private lazy var pager = RoomLobbyPager(model: model) { [weak self] room, sourceView in
        self?.enter(room, sourceView: sourceView)
    }
    private lazy var host = QuickLayoutViewControllerRepresentable(pager)

    private var updateScrollEdge: ((UIScrollView?) -> Void)?

    init(viewModel: RoomLobbyViewModel = RoomLobbyViewModel()) {
        model = viewModel
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override var body: Layout {
        host.resizable()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let bar = pager.feedBar
        bar.standardAppearance.configureWithTransparentBackground()
        if #available(iOS 26.0, *) {
            let edge = UIScrollEdgeElementContainerInteraction()
            edge.edge = .top
            bar.addInteraction(edge)
            updateScrollEdge = { list in
                edge.scrollView = list
                list?.topEdgeEffect.style = .hard
            }
        } else {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithDefaultBackground()
            appearance.shadowColor = .clear
            navigationItem.standardAppearance = appearance
            navigationItem.scrollEdgeAppearance = appearance
            navigationItem.compactAppearance = appearance
            navigationItem.compactScrollEdgeAppearance = appearance
            bar.standardAppearance.backgroundEffect = appearance.backgroundEffect
            bar.standardAppearance.backgroundColor = appearance.backgroundColor
        }
        pager.delegate = self
        updateHeader(for: pager.selectedViewController)
    }

    private func updateHeader(for page: UIViewController?) {
        let list = page?.contentScrollView(for: .top)
        setContentScrollView(list, for: .top)
        updateScrollEdge?(list)
    }

    func pageViewController(_ controller: TabPageViewController, didReloadWith currentViewController: UIViewController?,
                            currentPageIndex: Int?) {
        updateHeader(for: currentViewController)
    }

    func pageViewController(_ controller: TabPageViewController, didScrollToPageAt index: Int,
                            direction: TabPageViewController.NavigationDirection, animated: Bool) {
        updateHeader(for: controller.selectedViewController)
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        view.backgroundColor = .systemBackground
        pager.refreshTitles()
    }

    private func enter(_ room: RoomListing, sourceView: @escaping () -> UIView?) {
        guard let navigationController, navigationController.topViewController === self else { return }
        let coordinator = appTabs?.roomFloatingWindowCoordinator ?? standaloneFloatingWindowCoordinator
        if coordinator.handleSelection(room) { return }
        let session = model.session(for: room)
        let stage = VoiceRoomViewController(viewModel: session, initialGiftBalance: session.giftBalance)
        stage.collapseRoomToFloatingWindow = { [weak coordinator, weak stage] in
            guard let stage else { return }
            coordinator?.collapseToFloatingWindow(stage, room: room)
        }
        stage.hidesBottomBarWhenPushed = true
        if #available(iOS 18.0, *) {
            stage.preferredTransition = .zoom { [weak self] context in
                guard context.sourceViewController === self else { return nil }
                return sourceView()
            }
        }
        if let section = (splitViewController as? AdaptiveSplitViewController)?.section as? MediaSection {
            section.open(stage)
        } else { navigationController.pushViewController(stage, animated: true) }
    }
}

private final class RoomLobbyPager: TabPageViewController, TabPageViewControllerDataSource {
    private let model: RoomLobbyViewModel
    private let enter: RoomFeedViewController.EnterRoom
    let feedBar = StickyPagerKit.TabBar()
    private let feeds = RoomLobbyViewModel.Feed.allCases
    private let items = RoomLobbyViewModel.Feed.allCases.map { _ in StickyPagerKit.TabBarItem() }

    init(model: RoomLobbyViewModel, enter: @escaping RoomFeedViewController.EnterRoom) {
        self.model = model
        self.enter = enter
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        let bar = feedBar
        bar.accessibilityIdentifier = "liveRoom.lobby.feed"
        bar.layoutConfiguration.itemSizing = .equal
        if #available(iOS 26.0, *) {
            let indicator = TabBarIndicatorView()
            let glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            glass.cornerConfiguration = .capsule()
            glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            indicator.addSubview(glass)
            bar.indicatorStyle = .custom
            bar.standardAppearance.indicatorColor = .clear
            bar.indicatorView = indicator
            bar.selectionAnimationStyle = .spring
        } else {
            bar.indicatorStyle = .capsule
            bar.tintColor = .label
        }
        dataSource = self
        addBar(bar, at: .top)
        refreshTitles()
        reloadData()
    }

    func refreshTitles() {
        guard isViewLoaded else { return }
        for (feed, item) in zip(feeds, items) {
            item.title = Localization.text("liveRoom.lobby." + feed.rawValue)
        }
        children.compactMap { $0 as? RoomFeedViewController }.forEach { $0.refresh() }
        view.setNeedsLayout()
    }

    func numberOfPages(in controller: TabPageViewController) -> Int { feeds.count }

    func pageViewController(_ controller: TabPageViewController, identifierForPageAt index: Int) -> AnyHashable { feeds[index] }

    func pageViewController(_ controller: TabPageViewController, tabBarItemAt index: Int) -> StickyPagerKit.TabBarItem { items[index] }

    func pageViewController(_ controller: TabPageViewController, viewControllerAt index: Int) -> UIViewController {
        let page = RoomFeedViewController(model: model, feed: feeds[index], enter: enter)
        page.discoverRooms = { [weak self] in self?.setSelectedIndex(0, animated: true) }
        return page
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("语音房大厅") {
    UINavigationController(rootViewController: RoomLobbyViewController(viewModel: VoiceRoomPreviewData.makeLobby()))
}
#endif

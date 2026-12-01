import AppLocalization
import QuickLayoutKit
import StickyPagerKit
import UIKit

final class RoomLobbyViewController: LocalizedQuickLayoutHostingController {
    override var localizedTitleKey: String? { "liveRoom.lobby.title" }

    private let model: RoomLobbyViewModel
    private lazy var pager = RoomLobbyPager(model: model) { [weak self] in self?.enter($0) }
    private lazy var host = QuickLayoutViewControllerRepresentable(pager)

    init(viewModel: RoomLobbyViewModel = RoomLobbyViewModel()) {
        model = viewModel
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override var body: Layout {
        GeometryReader { [host] proxy in
            let frame = RoomLobbyLayout.viewport(in: proxy)
            host.resizable().frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
        .safeAreaPadding(.horizontal, 0)
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        view.backgroundColor = .systemBackground
        pager.refreshTitles()
    }

    private func enter(_ room: RoomListing) {
        guard let navigationController, navigationController.topViewController === self else { return }
        let session = model.session(for: room)
        let stage = VoiceRoomViewController(viewModel: session, initialGiftBalance: session.giftBalance)
        stage.hidesBottomBarWhenPushed = true
        navigationController.pushViewController(stage, animated: true)
    }
}

private final class RoomLobbyPager: TabPageViewController, TabPageViewControllerDataSource {
    private let model: RoomLobbyViewModel
    private let enter: (RoomListing) -> Void
    private let feeds = RoomLobbyViewModel.Feed.allCases
    private let items = RoomLobbyViewModel.Feed.allCases.map { _ in StickyPagerKit.TabBarItem() }

    init(model: RoomLobbyViewModel, enter: @escaping (RoomListing) -> Void) {
        self.model = model
        self.enter = enter
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        let bar = StickyPagerKit.TabBar()
        bar.accessibilityIdentifier = "liveRoom.lobby.feed"
        bar.indicatorStyle = .capsule
        bar.layoutConfiguration.itemSizing = .equal
        bar.tintColor = .label
        bar.standardAppearance.backgroundColor = .secondarySystemBackground
        bar.standardAppearance.indicatorColor = .systemBackground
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

import StickyPagerKit
import UIKit

/// 内容标识固定，改变语言和窗口大小时保留分页选择。
final class VideoChannelPageViewController: TabPageViewController, TabPageViewControllerDataSource {
    private let viewModel: VideoLibraryViewModel
    private let openVideo: (VideoItem) -> Void
    private let channels = VideoChannel.allCases
    private let items = VideoChannel.allCases.map { StickyPagerKit.TabBarItem(title: $0.title) }

    init(viewModel: VideoLibraryViewModel, open: @escaping (VideoItem) -> Void) {
        self.viewModel = viewModel
        openVideo = open
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        let bar = StickyPagerKit.TabBar()
        bar.tintColor = VideoTheme.accent
        // 与搜索行共用相同系统材质，卡片从两行背后滑过时仍看得清频道文字。
        bar.standardAppearance.backgroundEffect = UIBlurEffect(style: .systemThinMaterial)
        bar.standardAppearance.backgroundColor = .clear
        bar.standardAppearance.shadowColor = .clear
        bar.layoutConfiguration.itemSizing = .content
        bar.layoutConfiguration.contentInsets = .init(top: 0, leading: 5, bottom: 0, trailing: 5)
        bar.defaultContentLayout.contentInsets = .init(top: 10, leading: 9, bottom: 10, trailing: 9)
        dataSource = self
        addBar(bar, at: .top)
        reloadData()
    }

    func refreshShelves() { children.compactMap { $0 as? VideoChannelViewController }.forEach { $0.refresh() } }

    func refreshTitles() {
        refreshShelves()
        for (channel, item) in zip(channels, items) { item.title = channel.title }
    }
    func numberOfPages(in controller: TabPageViewController) -> Int { channels.count }
    func pageViewController(_ controller: TabPageViewController, identifierForPageAt index: Int) -> AnyHashable { channels[index] }
    func pageViewController(_ controller: TabPageViewController, tabBarItemAt index: Int) -> StickyPagerKit.TabBarItem { items[index] }
    func pageViewController(_ controller: TabPageViewController, viewControllerAt index: Int) -> UIViewController {
        VideoChannelViewController(viewModel: viewModel, channel: channels[index], open: openVideo)
    }
}

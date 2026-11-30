import QuickLayoutKit
import StickyPagerKit
import UIKit

/// 分段点击与横向滑动共用分页器，三个栏目在当前影片内保留独立控制器和列表。
final class VideoDetailPageViewController: TabPageViewController,
    TabPageViewControllerDataSource, TabPageViewControllerDelegate {
    private let viewModel: VideoPlayerViewModel
    private let sections = VideoPlayerViewModel.Section.allCases
    private var lastVideo: String?
    var visibleScrollViewDidChange: ((UIScrollView?) -> Void)?

    var bottomContentInset: CGFloat = 0 {
        didSet {
            guard bottomContentInset != oldValue else { return }
            for page in children.compactMap({ $0 as? VideoDetailSectionViewController }) {
                page.setBottomContentInset(bottomContentInset)
            }
        }
    }

    init(viewModel: VideoPlayerViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        automaticallyAdjustsChildInsets = false
        maximumCachedPageCount = sections.count
        dataSource = self
        delegate = self
    }

    func render() {
        loadViewIfNeeded()
        if lastVideo != viewModel.video.id {
            // 页面标识包含影片 ID；换片时由分页器清除旧影片的页面与阅读位置。
            lastVideo = viewModel.video.id
            reloadData()
        }
        if let index = sections.firstIndex(of: viewModel.section), selectedIndex != index {
            setSelectedIndex(index, animated: false)
        }
        for page in children.compactMap({ $0 as? VideoDetailSectionViewController }) {
            page.content.render()
        }
    }

    func numberOfPages(in controller: TabPageViewController) -> Int { sections.count }

    func pageViewController(_ controller: TabPageViewController, identifierForPageAt index: Int) -> AnyHashable {
        viewModel.video.id + "." + sections[index].rawValue
    }

    func pageViewController(_ controller: TabPageViewController, viewControllerAt index: Int) -> UIViewController {
        let page = VideoDetailSectionViewController(viewModel: viewModel, section: sections[index])
        page.setBottomContentInset(bottomContentInset)
        return page
    }

    func pageViewController(_ controller: TabPageViewController, didScrollToPageAt index: Int,
                            direction: TabPageViewController.NavigationDirection, animated: Bool) {
        visibleScrollViewDidChange?((controller.selectedViewController as? VideoDetailSectionViewController)?.content.collection)
        let section = sections[index]
        if viewModel.section != section { viewModel.select(section) }
    }

    func pageViewController(_ controller: TabPageViewController, didReloadWith currentViewController: UIViewController?,
                            currentPageIndex: Int?) {
        // 首次加载和换片都会替换列表；横向切页由提交选择的回调更新。
        visibleScrollViewDidChange?((currentViewController as? VideoDetailSectionViewController)?.content.collection)
    }
}

/// 子页的视图与列表随分页控制器缓存，切回时不重新提交未变化的数据。
final class VideoDetailSectionViewController: QuickLayoutHostingController {
    let content: VideoDetailPageView

    init(viewModel: VideoPlayerViewModel, section: VideoPlayerViewModel.Section) {
        content = VideoDetailPageView(viewModel: viewModel, section: section)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        content.render()
    }

    func setBottomContentInset(_ bottom: CGFloat) {
        content.collection.contentInset.bottom = bottom
        content.collection.verticalScrollIndicatorInsets.bottom = bottom
    }

    override var body: Layout { content.resizable() }
}

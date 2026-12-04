import QuickLayoutKit
import StickyPagerKit
import UIKit

/// 播放器下方的内容区，通过子控制器承载独立栏目。
final class VideoDetailView: QuickLayoutView {
    var visibleCollection: UICollectionView? {
        (pages.selectedViewController as? VideoDetailSectionViewController)?.content.collection
    }

    private let viewModel: VideoPlayerViewModel
    private let segments = UISegmentedControl(items: ["", "", ""])
    private lazy var pages = VideoDetailPageViewController(viewModel: viewModel)
    private lazy var pagerHost = QuickLayoutViewControllerRepresentable(pages)

    init(viewModel: VideoPlayerViewModel) {
        self.viewModel = viewModel
        super.init(frame: .zero)
        backgroundColor = .systemBackground
        segments.accessibilityIdentifier = "video.sections"
        segments.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            viewModel.select(VideoPlayerViewModel.Section.allCases[segments.selectedSegmentIndex])
        }, for: .valueChanged)
    }
    required init?(coder: NSCoder) { fatalError() }

    func render() {
        for (index, section) in VideoPlayerViewModel.Section.allCases.enumerated() {
            segments.setTitle(Localization.text("video." + section.rawValue), forSegmentAt: index)
            if section == viewModel.section { segments.selectedSegmentIndex = index }
        }
        pages.render()
        setNeedsQuickLayout()
    }

    override var body: Layout {
        VStack(spacing: 0) {
            segments.resizable(axis: .horizontal).frame(maxWidth: 460)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .safeAreaPadding(.horizontal)
            pagerHost.resizable()
        }
        .safeAreaPadding(.top)
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("影片讨论 · 已收藏") {
    let viewModel = VideoPreviewData.makePlayerViewModel()
    viewModel.select(.discussion)
    let panel = VideoDetailView(viewModel: viewModel)
    viewModel.didChange = { [weak panel] in panel?.render() }
    panel.render()
    return panel
}
#endif

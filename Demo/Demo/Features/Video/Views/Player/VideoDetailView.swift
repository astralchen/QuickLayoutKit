import QuickLayoutKit
import UIKit

/// 播放器下方（宽窗中为侧边）的内容区，通过子控制器承载独立栏目。
final class VideoDetailView: QuickLayoutView {
    enum Action { case comment, export, share }
    var action: ((Action) -> Void)?
    var shareButton: UIButton { dock.share }

    private let viewModel: VideoPlayerViewModel
    private let segments = UISegmentedControl(items: ["", "", ""])
    private let dock = VideoActionBarView()
    private lazy var pages = VideoDetailPageViewController(viewModel: viewModel)
    private lazy var pagerHost = QuickLayoutViewControllerRepresentable(pages)

    init(viewModel: VideoPlayerViewModel) {
        self.viewModel = viewModel
        super.init(frame: .zero)
        backgroundColor = .systemBackground
        if #available(iOS 26.0, *) {
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.edge = .bottom
            dock.addInteraction(interaction)
            pages.visibleScrollViewDidChange = { scrollView in
                interaction.scrollView = scrollView
                scrollView?.bottomEdgeEffect.style = .soft
            }
        }
        segments.accessibilityIdentifier = "video.sections"
        segments.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            viewModel.select(VideoPlayerViewModel.Section.allCases[segments.selectedSegmentIndex])
        }, for: .valueChanged)
        dock.comment.addAction(UIAction { [weak self] _ in self?.action?(.comment) }, for: .touchUpInside)
        dock.save.addAction(UIAction { [weak self] _ in self?.viewModel.toggleSaved() }, for: .touchUpInside)
        dock.export.addAction(UIAction { [weak self] _ in self?.action?(.export) }, for: .touchUpInside)
        dock.share.addAction(UIAction { [weak self] _ in self?.action?(.share) }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    func render() {
        for (index, section) in VideoPlayerViewModel.Section.allCases.enumerated() {
            segments.setTitle(Localization.text("video." + section.rawValue), forSegmentAt: index)
            if section == viewModel.section { segments.selectedSegmentIndex = index }
        }
        dock.configure(saved: viewModel.saved)
        pages.render()
        setNeedsQuickLayout()
    }

    override var body: Layout {
        VStack(spacing: 0) {
            segments.resizable(axis: .horizontal).frame(maxWidth: 460)
                .padding(.horizontal, 14).padding(.vertical, 8)
            pagerHost.resizable().overlay(alignment: .bottom) {
                dock.resizable(axis: .horizontal).frame(maxWidth: 440)
                    .padding(.horizontal, 12).safeAreaPadding(.bottom, 6)
            }
        }
        // 详情区按自身安全区避让窗口边缘，播放器仍可铺满上方或侧边的区域。
        .safeAreaPadding([.top, .horizontal], 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 视口一直延伸到面板底部，末项和指示器仅避让一次操作栏。
        let listFrame = pagerHost.convert(pagerHost.bounds, to: self)
        let barFrame = dock.convert(dock.bounds, to: self)
        guard listFrame.intersects(barFrame) else { return }
        pages.bottomContentInset = ceil(listFrame.maxY - barFrame.minY + 6)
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

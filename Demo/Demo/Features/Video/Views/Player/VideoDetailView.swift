import AppLocalization
import QuickLayoutKit
import UIKit

/// 播放器下方（宽窗中为侧边）的内容区。切片或切换栏目时回到顶部；播放进度刷新不参与排版。
final class VideoDetailView: QuickLayoutView {
    enum Action { case comment, export, share }
    var action: ((Action) -> Void)?
    var showRemote: (() -> Void)?
    var shareButton: UIButton { dock.share }

    private let viewModel: VideoPlayerViewModel
    private let segments = UISegmentedControl(items: ["", "", ""])
    private let collection = VideoCollectionView()
    private lazy var intro = QuickLayoutView { [weak self] in self?.introduction }
    private let footnote = JournalLabel(.footnote, color: .secondaryLabel)
    private var lastIntroVersion: String?
    private let dock = VideoActionBarView()
    private let name = JournalLabel(.title2)
    private let metadata = JournalLabel(.subheadline, color: VideoTheme.accent)
    private let summary = JournalLabel(.body, color: .secondaryLabel)
    private let heading = JournalLabel(.headline)
    private let remoteButton = UIButton(type: .system)
    private let disclosure = UIButton(type: .system)
    private var expanded = false
    private var tabletop = false
    private var lastVideo: String?
    private var lastSection: VideoPlayerViewModel.Section?

    init(viewModel: VideoPlayerViewModel) {
        self.viewModel = viewModel
        super.init(frame: .zero)
        backgroundColor = .systemBackground
        segments.accessibilityIdentifier = "video.sections"
        segments.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            viewModel.select(VideoPlayerViewModel.Section.allCases[segments.selectedSegmentIndex])
        }, for: .valueChanged)
        disclosure.accessibilityIdentifier = "video.details.expand"
        disclosure.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            expanded.toggle()
            render()
        }, for: .touchUpInside)
        remoteButton.addAction(UIAction { [weak self] _ in self?.showRemote?() }, for: .touchUpInside)
        remoteButton.accessibilityIdentifier = "video.remote.return"
        dock.comment.addAction(UIAction { [weak self] _ in self?.action?(.comment) }, for: .touchUpInside)
        dock.save.addAction(UIAction { [weak self] _ in self?.viewModel.toggleSaved() }, for: .touchUpInside)
        dock.export.addAction(UIAction { [weak self] _ in self?.action?(.export) }, for: .touchUpInside)
        dock.share.addAction(UIAction { [weak self] _ in self?.action?(.share) }, for: .touchUpInside)
        collection.accessibilityIdentifier = "video.details.scroll"
        collection.openVideo = { [weak viewModel] in viewModel?.play($0) }
        name.accessibilityTraits.insert(.header)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setTabletop(_ value: Bool) {
        guard tabletop != value else { return }
        tabletop = value
        setNeedsQuickLayout()
    }

    func render() {
        let video = viewModel.video
        if lastVideo != video.id || lastSection != viewModel.section {
            collection.setContentOffset(.zero, animated: false)
            if lastVideo != video.id { expanded = false }
        }
        lastVideo = video.id
        lastSection = viewModel.section
        for (index, section) in VideoPlayerViewModel.Section.allCases.enumerated() {
            segments.setTitle(Localization.text("video." + section.rawValue), forSegmentAt: index)
            if section == viewModel.section { segments.selectedSegmentIndex = index }
        }
        name.text = video.title
        metadata.text = [video.category, video.year, video.duration].compactMap { $0 }.joined(separator: "   ·   ")
        summary.text = video.url == nil ? Localization.text("video.unavailable") : video.summary
        disclosure.setTitle(Localization.text(expanded ? "video.less" : "video.details"), for: .normal)
        remoteButton.setTitle(Localization.text("video.controls"), for: .normal)
        dock.configure(saved: viewModel.saved)
        let section = viewModel.section
        let comments = section == .discussion ? viewModel.comments : []
        // 收藏只改变操作栏。影片、栏目、语言或简介展开状态变化时才更新列表快照。
        let version = [video.id, section.rawValue, String(expanded), String(comments.count),
                       Localization.localizationController.locale.identifier].joined(separator: "|")
        guard lastIntroVersion != version else { return }
        lastIntroVersion = version
        switch section {
        case .overview:
            heading.text = Localization.text("video.related")
        case .discussion:
            heading.text = Localization.text("video.discussion") + " · " + String(comments.count)
            footnote.text = comments.isEmpty ? Localization.text("video.empty.discussion") : nil
        case .info:
            let license = video.id == "dream" ? "CC BY 2.5" : "CC BY 3.0"
            footnote.text = video.year.map { "© " + $0 + " " + video.credit + "   ·   " + license }
        }
        intro.setNeedsQuickLayout()
        collection.display(videos: section == .overview ? viewModel.recommendations : [],
                           comments: comments, header: intro, headerVersion: version)
        setNeedsQuickLayout()
    }

    private var introduction: Layout {
        VStack(alignment: .leading, spacing: 12) {
            if viewModel.section != .discussion {
                HStack(spacing: 8) {
                    name.frame(maxWidth: .infinity, alignment: .leading)
                    if viewModel.section == .overview { disclosure.frame(minHeight: 44) }
                }
                metadata
                if expanded || viewModel.section == .info || viewModel.video.url == nil { summary }
            }
            if viewModel.section != .info { heading }
            if viewModel.section != .overview && footnote.text != nil { footnote }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    override var body: Layout {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                segments.resizable(axis: .horizontal).frame(maxWidth: 460)
                if tabletop { remoteButton }
            }.padding(.horizontal, 14).padding(.vertical, 8)
            collection.resizable().overlay(alignment: .bottom) {
                dock.resizable(axis: .horizontal).frame(maxWidth: 440)
                    .padding(.horizontal, 12).safeAreaPadding(.bottom, 6)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 视口一直延伸到面板底部。仅在滚动末尾为工具栏留出实测高度，最后一项可完整滚出。
        let listFrame = collection.convert(collection.bounds, to: self)
        let barFrame = dock.convert(dock.bounds, to: self)
        let bottom = ceil(listFrame.maxY - barFrame.minY + 6)
        guard listFrame.intersects(barFrame), collection.contentInset.bottom != bottom else { return }
        collection.contentInset.bottom = bottom
        collection.verticalScrollIndicatorInsets.bottom = bottom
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

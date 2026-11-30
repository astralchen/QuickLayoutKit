import AppLocalization
import QuickLayoutKit
import UIKit

/// 每个栏目持有独立列表和简介，离开栏目后仍保留滚动位置与展开状态。
final class VideoDetailPageView: QuickLayoutView {
    let collection = VideoCollectionView()
    private let viewModel: VideoPlayerViewModel
    private let section: VideoPlayerViewModel.Section
    private lazy var intro = QuickLayoutView { [weak self] in self?.introduction }
    private let footnote = JournalLabel(.footnote, color: .secondaryLabel)
    private let name = JournalLabel(.title2)
    private let metadata = JournalLabel(.subheadline, color: VideoTheme.accent)
    private let summary = JournalLabel(.body, color: .secondaryLabel)
    private let heading = JournalLabel(.headline)
    private let disclosure = UIButton(type: .system)
    private var expanded = false
    private var lastIntroVersion: String?

    init(viewModel: VideoPlayerViewModel, section: VideoPlayerViewModel.Section) {
        self.viewModel = viewModel
        self.section = section
        super.init(frame: .zero)
        collection.accessibilityIdentifier = "video.details.scroll"
        // 操作栏已经包含底部安全区，指示器不再叠加系统边距。
        collection.automaticallyAdjustsScrollIndicatorInsets = false
        collection.openVideo = { [weak viewModel] in viewModel?.play($0) }
        name.accessibilityTraits.insert(.header)
        disclosure.accessibilityIdentifier = "video.details.expand"
        disclosure.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            expanded.toggle()
            render()
        }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    func render() {
        let video = viewModel.video
        let comments = section == .discussion ? viewModel.comments : []
        let version = [video.id, section.rawValue, String(expanded), String(comments.count),
                       Localization.localizationController.locale.identifier].joined(separator: "|")
        // 切回栏目且内容未变时，不提交快照，保留列表当前的布局和滚动位置。
        guard lastIntroVersion != version else { return }
        lastIntroVersion = version
        name.text = video.title
        metadata.text = [video.category, video.year, video.duration].compactMap { $0 }.joined(separator: "   ·   ")
        summary.text = video.url == nil ? Localization.text("video.unavailable") : video.summary
        disclosure.setTitle(Localization.text(expanded ? "video.less" : "video.details"), for: .normal)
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
    }

    private var introduction: Layout {
        VStack(alignment: .leading, spacing: 12) {
            if section != .discussion {
                HStack(spacing: 8) {
                    name.frame(maxWidth: .infinity, alignment: .leading)
                    if section == .overview { disclosure.frame(minHeight: 44) }
                }
                metadata
                if expanded || section == .info || viewModel.video.url == nil { summary }
            }
            if section != .info { heading }
            if section != .overview && footnote.text != nil { footnote }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    override var body: Layout { collection.resizable() }
}

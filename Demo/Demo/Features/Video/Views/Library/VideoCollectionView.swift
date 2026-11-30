import AppLocalization
import ListKit
import QuickLayoutKit
import UIKit

/// 片库和播放详情共用一个可滚动的列表。ListKit 只为可见的影片和短评配置单元格。
final class VideoCollectionView: UICollectionView {
    var openVideo: ((VideoItem) -> Void)?
    private lazy var adapter = CollectionListAdapter<String>(collectionView: self)
    private var previous: Content?
    private var layoutDirection: UIUserInterfaceLayoutDirection?

    private struct Content: Equatable {
        let videos: [VideoItem]
        let positions: [String: Double]
        let comments: [VideoComment]
        let headerVersion: String?
        let locale: String
    }

    init() {
        super.init(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
        backgroundColor = .systemBackground
        keyboardDismissMode = .onDrag
        alwaysBounceVertical = true
        contentInsetAdjustmentBehavior = .never
        collectionViewLayout = makeLayout()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func makeLayout() -> UICollectionViewLayout {
        // 纵向铺满视口，横向按安全区排卡片，侧边系统栏的宽度只计算一次。
        adapter.makeCompositionalLayout(configuration: .init(contentInsetsReference: .safeArea))
    }

    override func layoutSubviews() {
        // 组合布局在方向切换时重新取得逻辑起始边；宽度变化由 EnvironmentLayout 直接处理。
        if let layoutDirection, layoutDirection != effectiveUserInterfaceLayoutDirection {
            collectionViewLayout = makeLayout()
        }
        layoutDirection = effectiveUserInterfaceLayoutDirection
        super.layoutSubviews()
    }

    func display(videos: [VideoItem], positions: [String: Double] = [:], comments: [VideoComment] = [],
                 header: UIView? = nil, headerVersion: String? = nil) {
        let locale = Localization.localizationController.locale.identifier
        let content = Content(videos: videos, positions: positions, comments: comments, headerVersion: headerVersion, locale: locale)
        guard previous != content else { return }
        previous = content
        adapter.apply(transaction: .disabled) {
            if let header, let headerVersion {
                ListSection("intro") {
                    Row("intro", model: headerVersion, cell: VideoDetailHeaderCell.self) { cell, _, _ in
                        cell.display(header)
                    }
                    .refreshID([locale, headerVersion])
                }
                .selectionMode(.none)
                .layout {
                    GridLayout(tracks: 1).itemMainAxisSize(.estimated(120))
                        .sectionInsets(.init(top: 12, leading: 14, bottom: 0, trailing: 14))
                }
            }
            if !videos.isEmpty {
                ListSection("videos") {
                    ForEach(videos, id: \.id) { video in
                        let resume = positions[video.id] ?? 0
                        Row(model: video, cell: VideoCardCell.self) { cell, item, _ in
                            cell.configure(item, resume: resume)
                        }
                        .refreshID([locale, String(resume)])
                        .onSelect { [weak self] context in
                            context.collectionView.deselectItem(at: context.indexPath, animated: false)
                            self?.openVideo?(video)
                        }
                    }
                }
                .selectionMode(.single)
                .layout {
                    EnvironmentLayout(layoutKey: "video.grid") { environment in
                        let width = max(1, environment.container.effectiveContentSize.width - 28)
                        let traits = environment.traitCollection
                        let count = Self.columns(width: width, accessibility: traits.preferredContentSizeCategory.isAccessibilityCategory)
                        let cardWidth = max(1, (width - 12 * CGFloat(count - 1)) / CGFloat(count))
                        let title = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits)
                        let summary = UIFont.preferredFont(forTextStyle: .caption1, compatibleWith: traits)
                        // 封面比例与常见行数只用于首轮估算，最终行高由该行实际换行最多的卡片撑开。
                        let estimate = cardWidth * 9 / 16 + title.lineHeight + 2 * summary.lineHeight + 10
                        GridLayout(tracks: count).itemMainAxisSize(.estimated(ceil(estimate)))
                            .trackSpacing(12).lineSpacing(10)
                            .sectionInsets(.init(top: 14, leading: 14, bottom: 14, trailing: 14))
                    }
                }
            }
            if !comments.isEmpty {
                ListSection("comments") {
                    ForEach(comments, id: \.id) { comment in
                        Row(model: comment, cell: VideoCommentCell.self) { cell, note, _ in cell.configure(note) }
                            .refreshID(locale)
                    }
                }
                .selectionMode(.none)
                .layout {
                    GridLayout(tracks: 1).itemMainAxisSize(.estimated(62)).lineSpacing(12)
                        .sectionInsets(.init(top: 14, leading: 14, bottom: 14, trailing: 14))
                }
            }
        }
    }

    static func columns(width: CGFloat, accessibility: Bool) -> Int {
        min(5, max(1, Int((max(0, width) + 12) / (accessibility ? 275 : 164))))
    }
}

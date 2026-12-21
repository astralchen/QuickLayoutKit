import QuickLayoutKit
import UIKit

/// 列表拥有选择和高亮状态。卡片靠齐单元格的顶边，短简介不会使封面垂直居中。
final class VideoCardCell: QuickLayoutCollectionViewCell {
    override func quickLayoutFlexibility(for axis: Axis) -> Flexibility {
        axis == .horizontal ? .fixedSize : .fullyFlexible
    }

    private let card = VideoCardView(frame: .zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits.insert(.button)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { contentView.alpha = isHighlighted ? 0.72 : 1 }
    }

    func configure(_ video: VideoItem, resume: Double) {
        accessibilityLabel = [video.title, video.category, video.duration].joined(separator: ", ")
        accessibilityIdentifier = "video.card." + video.id
        card.configure(video: video, resume: resume)
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override var body: Layout {
        card.resizable()
    }
}

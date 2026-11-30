import AppLocalization
import QuickLayoutKit
import UIKit

/// 短评按列表给定的宽度自适应高度，仅在进入可见区域时格式化日期。
final class VideoCommentCell: QuickLayoutCollectionViewCell {
    private let author = JournalLabel(.caption1, color: .secondaryLabel)
    private let message = JournalLabel(.body)

    func configure(_ note: VideoComment) {
        let date = note.date.formatted(.dateTime.year().month().day().locale(Localization.localizationController.locale))
        author.text = Localization.text("video.me") + "   ·   " + date
        message.text = note.text
        setNeedsQuickLayout()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        quickLayoutHorizontalFlexibility = .fixedSize
    }
    required init?(coder: NSCoder) { fatalError() }

    override var body: Layout {
        VStack(alignment: .leading, spacing: 4) { author; message }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

}

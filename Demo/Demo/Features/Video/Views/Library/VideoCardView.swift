import QuickLayoutKit
import UIKit

/// 片库与相关推荐共用的卡片内容；选择和辅助功能由所属单元格处理。
final class VideoCardView: QuickLayoutView {
    private let artwork = UIImageView()
    private let name = JournalLabel(.headline)
    private let summary = JournalLabel(.caption1, color: .secondaryLabel)
    private let duration = JournalLabel(.caption2, color: .white)
    private let progress = UIProgressView(progressViewStyle: .bar)

    override init(frame: CGRect) {
        super.init(frame: frame)
        artwork.contentMode = .scaleAspectFill
        artwork.clipsToBounds = true
        artwork.layer.cornerRadius = 10
        artwork.layer.cornerCurve = .continuous
        name.numberOfLines = 2
        summary.numberOfLines = 2
        duration.backgroundColor = .black.withAlphaComponent(0.7)
        duration.layer.cornerRadius = 5
        duration.clipsToBounds = true
        progress.progressTintColor = VideoTheme.accent
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(video: VideoItem, resume: Double) {
        artwork.image = video.cover
        name.text = video.title
        summary.text = video.summary
        duration.text = "  " + video.duration + "  "
        progress.progress = Float(min(1, resume / Double(video.seconds)))
        setNeedsQuickLayout()
    }

    override var body: Layout {
        VStack(alignment: .leading, spacing: 5) {
            artwork.resizable().aspectRatio(16.0 / 9, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) { duration.padding(6) }
                .overlay(alignment: .bottom) {
                    if progress.progress > 0 { progress.resizable(axis: .horizontal).frame(height: 3) }
                }
            name
            summary
        }
        // 复用时可能短暂收到上一项的高度。按列宽测量封面和文字，再将整组内容贴顶。
        .fixedSize(axis: .vertical)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("影片封面 · 续播进度") {
    let card = VideoCardView(frame: .zero)
    card.configure(video: VideoPreviewData.film, resume: 24)
    return QuickLayoutView { card.resizable(axis: .horizontal).frame(width: 200).padding(16) }
}
#endif

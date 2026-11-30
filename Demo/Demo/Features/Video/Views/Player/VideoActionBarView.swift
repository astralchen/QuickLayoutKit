import QuickLayoutKit
import UIKit

/// 浮动操作栏的位置随详情面板移动，iPad 分享弹窗使用实际分享按钮作为锚点。
final class VideoActionBarView: QuickLayoutVisualEffectView {
    let comment = UIButton(type: .system), save = UIButton(type: .system)
    let export = UIButton(type: .system), share = UIButton(type: .system)
    init() {
        if #available(iOS 26.0, *) {
            super.init(effect: UIGlassEffect(style: .regular))
            cornerConfiguration = .capsule()
        } else {
            super.init(effect: UIBlurEffect(style: .systemChromeMaterial))
            layer.cornerCurve = .continuous
            clipsToBounds = true
        }
        // 播放页的悬浮控件沿用深色材质，浅色海报经过时仍能读清图标和文字。
        overrideUserInterfaceStyle = .dark
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #unavailable(iOS 26.0) { layer.cornerRadius = bounds.height / 2 }
    }

    /// 胶囊的圆角和按钮间的空白让下方列表接收点按与拖动。
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.contains(point),
              UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).contains(point),
              let hit = super.hitTest(point, with: event),
              [comment, save, export, share].contains(where: { hit.isDescendant(of: $0) }) else { return nil }
        return hit
    }

    func configure(saved: Bool) {
        for (button, key, icon) in [(comment, "comment", "square.and.pencil"), (save, saved ? "savedItem" : "save", saved ? "bookmark.fill" : "bookmark"),
                                    (export, "export", "square.and.arrow.down"), (share, "share", "square.and.arrow.up")] {
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: icon)
            config.imagePlacement = .top
            config.imagePadding = 3
            config.contentInsets = .init(top: 5, leading: 2, bottom: 5, trailing: 2)
            config.title = Localization.text("video." + key)
            config.titleTextAttributesTransformer = .init { original in
                var value = original
                value.font = .preferredFont(forTextStyle: .caption2)
                return value
            }
            config.baseForegroundColor = button === save && saved ? VideoTheme.accent : .label
            button.configuration = config
            button.accessibilityIdentifier = "video.action." + key
        }
        setNeedsQuickLayout()
    }
    override var body: Layout {
        HStack(spacing: 0) {
            for button in [comment, save, export, share] { button.resizable(axis: .horizontal).frame(maxWidth: .infinity, minHeight: 48) }
        }.padding(.horizontal, 6)
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("操作栏 · 已收藏") {
    let bar = VideoActionBarView()
    bar.configure(saved: true)
    return QuickLayoutView { bar.resizable(axis: .horizontal).padding(16) }
}
#endif

import QuickLayoutKit
import UIKit

/// 内嵌播放器的页面导航。只有两个按钮响应触摸，其余区域交给 AVKit。
final class VideoPlayerNavigationView: QuickLayoutView {
    private static let buttonSize: CGFloat = 44
    // 屏幕圆角靠近安全区边缘，给悬浮按钮额外留出呼吸空间。
    private static let topPadding: CGFloat = 20
    private static let sidePadding: CGFloat = 28
    /// 为下一排 AVKit 控件保留独立的触控间隔。
    static var controlsInset: CGFloat { topPadding + buttonSize + 8 }

    var goBack: (() -> Void)?
    private let back = UIButton(type: .system)
    private let language = UIButton(type: .system)

    init() {
        super.init(frame: .zero)
        for (button, symbol) in [(back, "chevron.backward"), (language, "globe")] {
            var config: UIButton.Configuration
            if #available(iOS 26.0, *) {
                config = .glass()
            } else {
                config = .filled()
                config.baseBackgroundColor = UIColor.black.withAlphaComponent(0.55)
            }
            config.cornerStyle = .capsule
            config.contentInsets = .zero
            config.baseForegroundColor = .white
            config.image = UIImage(systemName: symbol)
            config.preferredSymbolConfigurationForImage = .init(pointSize: 19, weight: .medium)
            button.overrideUserInterfaceStyle = .dark
            button.configuration = config
        }
        back.accessibilityIdentifier = "video.action.back"
        back.addAction(UIAction { [weak self] _ in self?.goBack?() }, for: .touchUpInside)
        language.accessibilityIdentifier = "demo.language.menu"
        language.showsMenuAsPrimaryAction = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func reloadLocalizedContent() {
        back.accessibilityLabel = Localization.text("video.backToLibrary")
        language.accessibilityLabel = Localization.text("language.menu.accessibility")
        language.menu = Localization.languageMenu()
    }

    override var body: Layout {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                back.resizable().frame(width: Self.buttonSize, height: Self.buttonSize)
                Spacer()
                language.resizable().frame(width: Self.buttonSize, height: Self.buttonSize)
            }
            Spacer()
        }
        .safeAreaPadding(.top, Self.topPadding)
        .safeAreaPadding(.horizontal, Self.sidePadding)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event),
              hit.isDescendant(of: back) || hit.isDescendant(of: language) else { return nil }
        return hit
    }
}

import QuickLayoutKit
import UIKit

/// 内嵌播放器的顶栏。按钮以外的区域交给播放控制层。
final class VideoPlayerNavigationView: QuickLayoutView {
    private static let buttonSize: CGFloat = 44
    // iPhone SE 真机上原生导航栏两侧按钮距安全区边缘各 16 pt。
    private static let sidePadding: CGFloat = 16

    var goBack: (() -> Void)?
    private let back = UIButton(type: .system)
    private let pictureInPictureSlot = UIView()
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

    func setBackButtonHidden(_ hidden: Bool) {
        back.isHidden = hidden
    }

    func installPictureInPictureButton(_ button: UIView) {
        pictureInPictureSlot.addSubview(button)
        button.frame = pictureInPictureSlot.bounds
        button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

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
                pictureInPictureSlot.resizable().frame(width: Self.buttonSize, height: Self.buttonSize)
                Spacer().frame(width: 8)
                language.resizable().frame(width: Self.buttonSize, height: Self.buttonSize)
            }
            Spacer()
        }
        .safeAreaPadding(.horizontal, Self.sidePadding)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event),
              hit.isDescendant(of: back) || hit.isDescendant(of: language) ||
              (hit !== pictureInPictureSlot && hit.isDescendant(of: pictureInPictureSlot)) else { return nil }
        return hit
    }
}

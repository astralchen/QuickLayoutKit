import QuickLayoutKit
import UIKit

enum AlbumPhotoFilter: String {
    case original, warm, mono

    @MainActor var title: String { Localization.text("glassAlbum." + rawValue) }
}

/// 三块玻璃始终属于同一个合成容器。收起时让它们重合，展开时让边缘间距超过融合距离。
@available(iOS 26.0, *)
final class AlbumFilterPalette: QuickLayoutView {
    var onSelect: ((AlbumPhotoFilter) -> Void)?

    private let warm = GlassControl(symbol: "sun.max", id: "warm")
    private let mono = GlassControl(symbol: "circle.lefthalf.filled", id: "mono")
    private let toggle = GlassControl(symbol: "camera.filters", id: "toggle")
    private var isExpanded = false

    private lazy var glass = QuickLayoutGlassEffectContainer(spacing: 18) { [weak self] in
        if let self {
            let separation = isExpanded ? min(152, max(0, bounds.width - 48)) : 0
            ZStack {
                warm.resizable().frame(width: 48, height: 48)
                    .padding(.trailing, separation)
                mono.resizable().frame(width: 48, height: 48)
                    .padding(.leading, separation)
                toggle.resizable().frame(width: 48, height: 48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        warm.button.addAction(UIAction { [weak self] _ in self?.onSelect?(.warm) }, for: .touchUpInside)
        mono.button.addAction(UIAction { [weak self] _ in self?.onSelect?(.mono) }, for: .touchUpInside)
        toggle.button.addAction(UIAction { [weak self] _ in self?.togglePalette() }, for: .touchUpInside)
        warm.button.alpha = 0
        mono.button.alpha = 0
        updateControls()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var body: Layout { glass.resizable() }

    func reload(filter: AlbumPhotoFilter) {
        warm.button.accessibilityLabel = AlbumPhotoFilter.warm.title
        mono.button.accessibilityLabel = AlbumPhotoFilter.mono.title
        warm.button.isSelected = filter == .warm
        mono.button.isSelected = filter == .mono
        updateToggleLabel()
    }

    private func updateToggleLabel() {
        toggle.button.accessibilityLabel = Localization.text(isExpanded ? "glassAlbum.closeFilters" : "glassAlbum.openFilters")
    }

    private func togglePalette() {
        glass.layoutIfNeeded()
        isExpanded.toggle()
        updateControls()
        glass.setNeedsQuickLayout()
        let changes = {
            self.glass.layoutIfNeeded()
            // 只淡出按钮内容，保留其玻璃材质参与整个融合动画。
            self.warm.button.alpha = self.isExpanded ? 1 : 0
            self.mono.button.alpha = self.isExpanded ? 1 : 0
        }
        if UIAccessibility.isReduceMotionEnabled {
            UIView.performWithoutAnimation(changes)
        } else {
            UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.86,
                           initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction],
                           animations: changes)
        }
    }

    private func updateControls() {
        for control in [warm, mono] {
            control.isUserInteractionEnabled = isExpanded
            control.accessibilityElementsHidden = !isExpanded
        }
        toggle.button.configuration?.image = UIImage(systemName: isExpanded ? "xmark" : "camera.filters")
        updateToggleLabel()
    }

    private final class GlassControl: QuickLayoutVisualEffectView {
        let button = UIButton(type: .system)

        init(symbol: String, id: String) {
            let material = UIGlassEffect(style: .regular)
            material.isInteractive = true
            super.init(effect: material)
            cornerConfiguration = .capsule()
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: symbol)
            configuration.baseForegroundColor = .label
            configuration.contentInsets = .zero
            button.configuration = configuration
            button.accessibilityIdentifier = "glassAlbum." + id
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override var body: Layout { button.resizable() }
    }
}

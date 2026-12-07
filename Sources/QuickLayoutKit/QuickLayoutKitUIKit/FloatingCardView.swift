import UIKit

/// 停靠卡片所在的场景窗口。键盘焦点保留在业务窗口，空白区域的触摸继续向下传递。
final class FloatingCardWindow: UIWindow {
    weak var overlay: FloatingWindowOverlay?
    override var canBecomeKey: Bool { false }

    func show(overlay: FloatingWindowOverlay) {
        let host = OverlayHostViewController()
        host.view.backgroundColor = .clear
        self.overlay = overlay
        host.show(in: self)
        host.view.addSubview(overlay)
        overlay.frame = host.view.bounds
        overlay.layoutIfNeeded()
    }

    private final class OverlayHostViewController: UIViewController {
        // 同一轮就关闭或恢复时，UIKit 仍需完成已开始的首次外观转场。
        private var appearingWindow: UIWindow?

        func show(in window: UIWindow) {
            appearingWindow = window
            NotificationCenter.default.addObserver(self, selector: #selector(sceneDidDisconnect(_:)),
                                                   name: UIScene.didDisconnectNotification, object: window.windowScene)
            window.rootViewController = self
            window.isHidden = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            finishAppearance()
        }

        @objc private func sceneDidDisconnect(_ notification: Notification) {
            finishAppearance()
        }

        private func finishAppearance() {
            NotificationCenter.default.removeObserver(self, name: UIScene.didDisconnectNotification, object: nil)
            appearingWindow = nil
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let overlay, overlay.window === self else { return nil }
        return overlay.hitTest(convert(point, to: overlay), with: event)
    }
}

/// 承载浮窗卡片和转场快照的窗口覆盖视图。
///
/// 收起为浮窗完成后，卡片以外的触摸交给下方页面处理。
final class FloatingWindowOverlay: UIView {
    var geometryDidChange: ((_ interruptsTransition: Bool) -> Void)?
    var blocksBackground = false
    private var previousBounds = CGRect.null
    private var divisions: [CGRect] = []
    private var occlusions: [CGRect] = []
    private var reservedRegionsChanged = false
    private var needsContentMeasurement = false
    /// 拖动时允许经过摄像头，避免卡片在遮挡两侧跳动。活动折叠带仍将窗口分区。
    private(set) var dragArea = FloatingWindowArea(bounds: .zero)
    /// 松手后用于停靠的区域，位于安全区内，并与其边界保持 4 点间距。
    private(set) var dockingArea = FloatingWindowArea(bounds: .zero)

    /// 贴边把手使用窗口的实际左右边缘，但仍避开上下安全区和硬件遮挡。
    private(set) var handleArea = FloatingWindowArea(bounds: .zero)

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsUpdateConstraints()
    }

    override func updateConstraints() {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            // UIKit 会跟踪约束更新时读取的保留区域，因此窗口尺寸不变时也能响应折叠姿态变化。
            let newDivisions = reservedRegions(kind: .division).map(\.frame)
            let newOcclusions = reservedRegions(kind: .occlusion).map(\.frame)
            if divisions != newDivisions || occlusions != newOcclusions {
                divisions = newDivisions
                occlusions = newOcclusions
                reservedRegionsChanged = true
                setNeedsLayout()
            }
        }
        #endif
        super.updateConstraints()
    }

    func invalidateContentSize() {
        needsContentMeasurement = true
        setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        invalidateContentSize()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safeBounds = safeAreaLayoutGuide.layoutFrame.insetBy(dx: 4, dy: 4)
        let needsDragArea = bounds != previousBounds || reservedRegionsChanged
        guard needsDragArea || dockingArea.bounds != safeBounds || needsContentMeasurement else { return }
        needsContentMeasurement = false
        let interruptsTransition = !previousBounds.isNull && (previousBounds.size != bounds.size || reservedRegionsChanged)
        reservedRegionsChanged = false
        if needsDragArea {
            dragArea = FloatingWindowArea(bounds: bounds, divisions: divisions)
        }
        previousBounds = bounds
        dockingArea = FloatingWindowArea(bounds: safeBounds, divisions: divisions, occlusions: occlusions)
        let handleBounds = CGRect(x: bounds.minX, y: safeBounds.minY, width: bounds.width, height: safeBounds.height)
        handleArea = FloatingWindowArea(bounds: handleBounds, divisions: divisions, occlusions: occlusions)
        geometryDidChange?(interruptsTransition)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self && !blocksBackground ? nil : hit
    }
}

/// 卡片在业务窗口、Zoom 来源页面和停靠窗口之间移动，按实际显示的卡面转发外观事件。
final class FloatingCardHostViewController: UIViewController {
    private var contentVisible = false
    override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    func mount(_ child: UIViewController, configuration: FloatingWindowController.Configuration) -> FloatingCardView {
        addChild(child)
        let card = FloatingCardView(content: child.view, configuration: configuration)
        view = card
        child.didMove(toParent: self)
        return card
    }

    func setContentVisible(_ visible: Bool, animated: Bool) {
        guard visible != contentVisible, let child = children.first else { return }
        contentVisible = visible
        child.beginAppearanceTransition(visible, animated: animated)
        child.endAppearanceTransition()
    }

    func unmount(animated: Bool) {
        guard let child = children.first else { return }
        child.willMove(toParent: nil)
        setContentVisible(false, animated: animated)
        child.viewIfLoaded?.removeFromSuperview()
        child.removeFromParent()
    }
}

/// 显示自定义内容或页面快照，并提供恢复、关闭和展开把手的交互。
final class FloatingCardView: UIView, UIGestureRecognizerDelegate {
    let restoreButton = UIButton(type: .custom)
    let closeButton = UIButton(type: .system)
    let revealButton = UIButton(type: .system)
    private let content: UIView
    private let closeIcon = UIImageView(image: UIImage(systemName: "xmark.circle.fill"))
    static let handleHitSize = CGSize(width: 44, height: 72)
    private let handle = UIView()
    private let grip = UIView()
    private var handleOnLeft = false

    init(content: UIView, configuration: FloatingWindowController.Configuration) {
        self.content = content
        super.init(frame: .zero)
        backgroundColor = .secondarySystemBackground
        setCornerRadius(configuration.cornerRadius)
        clipsToBounds = true
        accessibilityIdentifier = "floatingWindow.card"
        addSubview(restoreButton)
        addSubview(content)
        addSubview(closeButton)
        addSubview(revealButton)
        restoreButton.accessibilityLabel = configuration.restoreAccessibilityLabel ?? Self.text("Return to page")
        restoreButton.accessibilityIdentifier = "floatingWindow.restore"
        closeButton.accessibilityLabel = configuration.closeAccessibilityLabel ?? Self.text("Close floating window")
        closeButton.accessibilityIdentifier = "floatingWindow.close"
        closeIcon.preferredSymbolConfiguration = .init(pointSize: 19, weight: .semibold)
        closeIcon.tintColor = .white
        closeIcon.backgroundColor = UIColor.black.withAlphaComponent(0.65)
        closeIcon.layer.cornerRadius = 11
        closeIcon.clipsToBounds = true
        closeIcon.contentMode = .center
        closeButton.addSubview(closeIcon)
        revealButton.accessibilityLabel = Self.text("Expand floating window")
        revealButton.accessibilityIdentifier = "floatingWindow.reveal"
        handle.isUserInteractionEnabled = false
        handle.backgroundColor = .systemGray
        handle.layer.cornerRadius = 8
        handle.layer.cornerCurve = .continuous
        grip.backgroundColor = .white
        grip.layer.cornerRadius = 1.5
        revealButton.addSubview(handle)
        handle.addSubview(grip)
        revealButton.isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func setCornerRadius(_ cornerRadius: CGFloat) {
        let radius = cornerRadius.isFinite && cornerRadius >= 0 ? cornerRadius : FloatingWindowController.Configuration().cornerRadius
        if #available(iOS 26, *) {
            cornerConfiguration = .corners(radius: .containerConcentric(minimum: radius))
        } else {
            layer.cornerRadius = radius
            layer.cornerCurve = .continuous
        }
    }

    static func text(_ key: String) -> String {
        Bundle.module.localizedString(forKey: key, value: key, table: "FloatingWindow")
    }

    /// 根据停靠侧切换卡片与边缘把手。点按把手会先展开卡片。
    func setCollapsedToEdge(_ collapsedAtEdge: Bool, onLeft: Bool) {
        handleOnLeft = onLeft
        backgroundColor = collapsedAtEdge ? .clear : .secondarySystemBackground
        revealButton.isHidden = !collapsedAtEdge
        restoreButton.isHidden = collapsedAtEdge
        closeButton.isHidden = collapsedAtEdge
        content.isHidden = collapsedAtEdge
        clipsToBounds = !collapsedAtEdge
        handle.layer.maskedCorners = onLeft ? [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
                                            : [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        content.frame = bounds
        restoreButton.frame = bounds
        closeButton.frame = CGRect(x: bounds.maxX - 44, y: 0, width: 44, height: 44)
        closeIcon.frame = CGRect(x: 16, y: 6, width: 22, height: 22)
        revealButton.frame = bounds
        let width = min(16, bounds.width)
        let height = min(Self.handleHitSize.height, bounds.height)
        handle.frame = CGRect(x: handleOnLeft ? 0 : bounds.width - width, y: (bounds.height - height) / 2,
                              width: width, height: height)
        grip.frame = CGRect(x: (width - 3) / 2, y: (height - 16) / 2, width: 3, height: 16)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var target = touch.view
        while let view = target, view !== self {
            if view === restoreButton || view === closeButton { return true }
            if view is UIControl || view.gestureRecognizers?.isEmpty == false { return false }
            target = view.superview
        }
        return true
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !revealButton.isHidden && !revealButton.frame.contains(point) { return nil }
        guard let hit = super.hitTest(point, with: event) else { return nil }
        // 小卡片的按钮热区有重叠。沿对角线划分重叠部分，让右上角关闭卡片，中心和左下方恢复页面。
        if hit === closeButton, max(bounds.width, bounds.height) < 88,
           point.x * bounds.height <= point.y * bounds.width {
            return restoreButton
        }
        // 装饰内容上的点击用于恢复页面，内容中的控件和带手势的视图自行处理触摸。
        var ancestor: UIView? = hit
        while let view = ancestor, view !== self {
            if view is UIControl || view.gestureRecognizers?.isEmpty == false { return hit }
            ancestor = view.superview
        }
        return restoreButton
    }
}

/// 记录停靠侧和相对垂直位置，以便窗口大小变化后重新定位卡片。
struct FloatingWindowPlacement {
    private(set) var left = false
    private(set) var verticalFraction: CGFloat = 0.2

    init(left: Bool = false, verticalFraction: CGFloat = 0.2) {
        self.left = left
        self.verticalFraction = verticalFraction
    }

    func frame(in area: CGRect, preferredSize: CGSize) -> CGRect {
        let width = min(max(44, preferredSize.width), max(1, area.width))
        let height = min(max(44, preferredSize.height), max(1, area.height))
        let x = left ? area.minX : area.maxX - width
        let y = area.minY + max(0, area.height - height) * verticalFraction
        return CGRect(x: x, y: y, width: width, height: height)
    }

    mutating func dock(_ frame: CGRect, in area: CGRect, windowBounds: CGRect, allowsEdgeCollapse: Bool,
                      draggedOriginX: CGFloat? = nil) -> Bool {
        left = frame.midX < area.midX
        // 小卡片可能已到达 44 点把手的移动边界，仍需按手指松开的位置判断向外拖动的距离。
        let x = draggedOriginX ?? frame.minX
        let overhang = left ? windowBounds.minX - x : x + frame.width - windowBounds.maxX
        updateVerticalFraction(of: frame, in: area)
        return allowsEdgeCollapse && overhang > min(24, frame.width / 4)
    }

    mutating func updateVerticalFraction(of frame: CGRect, in area: CGRect) {
        verticalFraction = min(1, max(0, (frame.minY - area.minY) / max(1, area.height - frame.height)))
    }
}

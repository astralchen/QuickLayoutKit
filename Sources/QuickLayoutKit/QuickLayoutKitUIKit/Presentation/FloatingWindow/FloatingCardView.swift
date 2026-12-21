import UIKit

/// 用于显示停靠卡片的场景窗口。
///
/// 键盘焦点保留在业务窗口。卡片以外的区域允许触摸传递给下方窗口。
final class FloatingCardWindow: UIWindow {
    weak var overlay: FloatingWindowOverlay?
    override var canBecomeKey: Bool { false }

    /// 将覆盖视图安装到独立窗口的根视图中并显示窗口。
    func show(overlay: FloatingWindowOverlay) {
        let host = OverlayHostViewController()
        host.view.backgroundColor = .clear
        self.overlay = overlay
        host.show(in: self)
        host.view.addSubview(overlay)
        overlay.frame = host.view.bounds
        overlay.layoutIfNeeded()
    }

    /// 在卡片窗口中承载覆盖视图，并在首次外观转场期间持有窗口的控制器。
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

        /// 在根视图首次显示或场景断开后释放窗口，并停止监听场景通知。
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

/// 承载浮窗卡片和转场快照的覆盖视图。
///
/// 收起转场完成后，卡片以外的区域允许触摸传递给下方视图。
final class FloatingWindowOverlay: UIView {
    private weak var sourceWindow: UIWindow?
    private var keyboardContext: QuickLayoutKeyboardContext?
    private var previousKeyboardFrame = CGRect.null
    private weak var keyboardTracker: KeyboardTracker?

    /// 在输入焦点所在的业务窗口跟踪浮动键盘，避免布局指南随覆盖视图迁移并持有停靠窗口。
    private final class KeyboardTracker: UIView {
        weak var overlay: FloatingWindowOverlay?

        init(host: UIView, overlay: FloatingWindowOverlay) {
            self.overlay = overlay
            super.init(frame: host.bounds)
            autoresizingMask = [.flexibleWidth, .flexibleHeight]
            isUserInteractionEnabled = false
            let guide = keyboardLayoutGuide
            guide.followsUndockedKeyboard = true
            if #available(iOS 17.0, *) { guide.usesBottomSafeArea = false }
            let marker = UIView()
            marker.isHidden = true
            marker.translatesAutoresizingMaskIntoConstraints = false
            addSubview(marker)
            NSLayoutConstraint.activate([
                marker.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
                marker.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
                marker.topAnchor.constraint(equalTo: guide.topAnchor),
                marker.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
            ])
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            overlay?.setNeedsLayout()
        }
    }

    init(sourceWindow: UIWindow) {
        self.sourceWindow = sourceWindow
        super.init(frame: .zero)
        // 首次挂载就需要安全区，包括尚未开始键盘跟踪的窗口。
        _ = safeAreaLayoutGuide
        for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardDidChangeFrameNotification,
                     UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { nil }

    @objc private func keyboardChanged(_ notification: Notification) {
        guard let sourceWindow else { return }
        if let screen = notification.object as? UIScreen, screen !== sourceWindow.screen { return }
        let parsed = notification.name == UIResponder.keyboardDidHideNotification
            ? QuickLayoutKeyboardContext.hidden : QuickLayoutKeyboardContext(notification: notification)
        guard let context = parsed ?? (notification.name == UIResponder.keyboardWillHideNotification ? .hidden : nil) else { return }
        keyboardContext = context
        guard window != nil else { return }
        updateKeyboardTracker()
        setNeedsLayout()
        if context.event == .didChangeFrame {
            layoutIfNeeded()
            return
        }
        UIView.animate(withDuration: context.animationDuration, delay: 0,
                       options: [context.animationOptions, .beginFromCurrentState, .allowUserInteraction]) {
            self.layoutIfNeeded()
        }
    }

    private var keyboardFrame: CGRect {
        // 拖动悬浮键盘时，willChangeFrame 和 didChangeFrame 都可能报告零高度。
        // 只有明确收起时才忽略浮窗布局指南里暂存的键盘位置。
        if keyboardContext?.event == .willHide { return .null }
        // 拖动期间布局指南逐帧更新，通知只提供起止位置。
        if let tracker = keyboardTracker {
            let guide = convert(tracker.keyboardLayoutGuide.layoutFrame, from: tracker)
            if !guide.isEmpty, guide.width < bounds.width - 1, guide.minY < safeAreaLayoutGuide.layoutFrame.maxY {
                return bounds.intersection(guide)
            }
        }
        if let keyboardContext { return keyboardContext.resolved(in: self).intersection }
        // 创建浮窗时键盘可能已经显示；输入焦点仍在原业务窗口。
        guard let host = sourceWindow?.rootViewController?.viewIfLoaded else { return .null }
        let frame = host.keyboardLayoutGuide.layoutFrame
        guard !frame.isEmpty, frame.minY < host.safeAreaLayoutGuide.layoutFrame.maxY else { return .null }
        return bounds.intersection(convert(frame, from: host))
    }

    /// 可用区域或内容测量失效后，在布局期间调用的闭包。
    ///
    /// 参数为 `true` 表示窗口尺寸或保留区域已改变，进行中的转场需要重新定位。
    var geometryDidChange: ((_ interruptsTransition: Bool) -> Void)?
    /// 覆盖视图是否拦截落在卡片以外的触摸。页面转场期间启用此选项。
    var blocksBackground = false
    private var previousBounds = CGRect.null
    private var divisions: [CGRect] = []
    private var occlusions: [CGRect] = []
    private var reservedRegionsChanged = false
    private var needsContentMeasurement = false
    /// 拖动时卡片可使用的区域。避开键盘和折叠带，允许经过摄像头遮挡。
    private(set) var dragArea = FloatingWindowArea(bounds: .zero)
    /// 卡片停靠时可使用的区域。与安全区边缘和键盘均保留 4 点间距。
    private(set) var dockingArea = FloatingWindowArea(bounds: .zero)

    /// 放置边缘把手的区域。左右边界与窗口齐平，垂直范围与卡片停靠区域一致。
    private(set) var handleArea = FloatingWindowArea(bounds: .zero)

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            keyboardTracker?.removeFromSuperview()
            keyboardTracker = nil
        } else {
            updateKeyboardTracker()
        }
        setNeedsUpdateConstraints()
        setNeedsLayout()
    }

    /// 弹层出现后，底层页面的键盘布局指南可能不再更新。跟随最上层的呈现容器，
    /// 在键盘显示、移动或收起时重新确认容器，避免把指南挂到独立的停靠窗口上。
    private func updateKeyboardTracker() {
        guard traitCollection.userInterfaceIdiom == .pad, let sourceWindow, !sourceWindow.isHidden else { return }
        var host: UIView = sourceWindow
        var page = sourceWindow.rootViewController
        while let presented = page?.presentedViewController, !presented.isBeingDismissed {
            if let container = presented.presentationController?.containerView, container.window === sourceWindow {
                host = container
            }
            page = presented
        }
        guard keyboardTracker?.superview !== host else { return }
        keyboardTracker?.removeFromSuperview()
        let tracker = KeyboardTracker(host: host, overlay: self)
        host.addSubview(tracker)
        keyboardTracker = tracker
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

    /// 请求在下一个布局周期重新测量卡片内容。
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
        let safeBounds = bounds.inset(by: safeAreaInsets).insetBy(dx: 4, dy: 4)
        let keyboard = keyboardFrame
        let needsDragArea = bounds != previousBounds || reservedRegionsChanged || keyboard != previousKeyboardFrame
        guard needsDragArea || dockingArea.bounds != safeBounds || needsContentMeasurement else { return }
        needsContentMeasurement = false
        let interruptsTransition = !previousBounds.isNull && (previousBounds.size != bounds.size || reservedRegionsChanged)
        reservedRegionsChanged = false
        if needsDragArea {
            dragArea = FloatingWindowArea(bounds: bounds, divisions: divisions, occlusions: keyboard.isEmpty ? [] : [keyboard])
        }
        previousBounds = bounds
        previousKeyboardFrame = keyboard
        // 只排除键盘占据的矩形；浮动键盘周围的空间仍可停靠。
        let obstacles = keyboard.isEmpty ? occlusions : occlusions + [keyboard.insetBy(dx: -4, dy: -4)]
        dockingArea = FloatingWindowArea(bounds: safeBounds, divisions: divisions, occlusions: obstacles)
        let handleBounds = CGRect(x: bounds.minX, y: safeBounds.minY, width: bounds.width, height: safeBounds.height)
        handleArea = FloatingWindowArea(bounds: handleBounds, divisions: divisions, occlusions: obstacles)
        geometryDidChange?(interruptsTransition)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self && !blocksBackground ? nil : hit
    }
}

/// 管理卡片内容控制器并根据内容的可见性转发外观事件的容器。
final class FloatingCardHostViewController: UIViewController {
    private var contentVisible = false
    override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    /// 将子控制器挂载到容器，并返回承载其视图的浮窗卡片。
    func mount(_ child: UIViewController, configuration: FloatingWindowController.Configuration) -> FloatingCardView {
        addChild(child)
        let card = FloatingCardView(content: child.view, configuration: configuration)
        view = card
        child.didMove(toParent: self)
        return card
    }

    /// 仅在内容可见性改变时，向子控制器转发显示或消失的外观回调。
    func setContentVisible(_ visible: Bool, animated: Bool) {
        guard visible != contentVisible, let child = children.first else { return }
        contentVisible = visible
        child.beginAppearanceTransition(visible, animated: animated)
        child.endAppearanceTransition()
    }

    /// 移除卡片内容控制器。内容仍可见时，先完成消失回调。
    func unmount(animated: Bool) {
        guard let child = children.first else { return }
        child.willMove(toParent: nil)
        setContentVisible(false, animated: animated)
        child.viewIfLoaded?.removeFromSuperview()
        child.removeFromParent()
    }
}

/// 以左侧停靠为基准绘制把手，右侧停靠时镜像整个轮廓和箭头。
final class FloatingEdgeHandleView: UIVisualEffectView {
    static let size = CGSize(width: 24, height: 96)

    // 将遮罩直接交给 UIVisualEffectView，让 UIKit 同时裁剪背景采样层。
    private let outlineMask = UIImageView()
    private let arrow = UIImageView()
    var onLeft = false {
        didSet { if onLeft != oldValue { updateImages() } }
    }

    init() {
        super.init(effect: UIBlurEffect(style: .systemMaterialDark))
        isUserInteractionEnabled = false
        contentView.addSubview(arrow)
        updateImages()
    }

    required init?(coder: NSCoder) { nil }

    private func updateImages() {
        outlineMask.image = onLeft ? Self.outline : Self.outline.withHorizontallyFlippedOrientation()
        arrow.image = onLeft ? Self.chevron : Self.chevron.withHorizontallyFlippedOrientation()
        if !bounds.isEmpty { applyOutlineMask() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        arrow.frame = contentView.bounds
        if outlineMask.frame != bounds { applyOutlineMask() }
    }

    private func applyOutlineMask() {
        outlineMask.frame = bounds
        mask = outlineMask
    }

    private static let outline = UIGraphicsImageRenderer(size: size).image { _ in
        let path = UIBezierPath()
        path.move(to: .zero)
        path.addQuadCurve(to: CGPoint(x: 3, y: 3), controlPoint: CGPoint(x: 0, y: 3))
        path.addCurve(to: CGPoint(x: 24, y: 20), controlPoint1: CGPoint(x: 17, y: 3),
                      controlPoint2: CGPoint(x: 24, y: 8))
        path.addLine(to: CGPoint(x: 24, y: 76))
        path.addCurve(to: CGPoint(x: 3, y: 93), controlPoint1: CGPoint(x: 24, y: 88),
                      controlPoint2: CGPoint(x: 17, y: 93))
        path.addQuadCurve(to: CGPoint(x: 0, y: 96), controlPoint: CGPoint(x: 0, y: 93))
        path.close()
        UIColor.white.setFill()
        path.fill()
    }

    private static let chevron = UIGraphicsImageRenderer(size: size).image { _ in
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 10, y: 36.5))
        path.addLine(to: CGPoint(x: 14.5, y: 48))
        path.addLine(to: CGPoint(x: 10, y: 59.5))
        path.lineWidth = 4
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        UIColor(white: 0.95, alpha: 0.92).setStroke()
        path.stroke()
    }
}

/// 贴边转场期间垫在真实卡片下方。模糊区域与卡片同高，箭头贴着朝向屏内的一侧。
final class FloatingEdgePreview: UIView {
    private let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterialDark))
    private let handle = FloatingEdgeHandleView()

    init(card: FloatingCardView, onLeft: Bool) {
        super.init(frame: card.frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        material.clipsToBounds = true
        if #available(iOS 26, *) {
            material.cornerConfiguration = card.cornerConfiguration
        } else {
            material.layer.cornerCurve = card.layer.cornerCurve
            material.layer.cornerRadius = card.layer.cornerRadius
        }
        material.frame = bounds
        material.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(material)
        handle.onLeft = onLeft
        addSubview(handle)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = FloatingEdgeHandleView.size
        handle.frame = CGRect(x: handle.onLeft ? bounds.maxX : -size.width, y: bounds.midY - size.height / 2,
                              width: size.width, height: size.height)
    }

    // 按实际露出的卡片宽度换算。前五分之一只露出材质，之后逐渐显出内容。
    private static let fadeRange: ClosedRange<CGFloat> = 0.2...0.6

    func show(card: FloatingCardView, exposure: CGFloat) {
        let range = Self.fadeRange
        let opacity = min(1, max(0, (exposure - range.lowerBound) / (range.upperBound - range.lowerBound)))
        card.alpha = opacity
        handle.alpha = 1 - opacity
    }

    /// 松手或点按后，沿用手动拖动的显隐区间，包括从中途反向收回。
    func animateReveal(of card: FloatingCardView, from start: CGFloat, to end: CGFloat) {
        guard start != end else { return }
        let range = Self.fadeRange
        let t0 = (range.lowerBound - start) / (end - start)
        let t1 = (range.upperBound - start) / (end - start)
        let begin = max(0, min(t0, t1))
        let finish = min(1, max(t0, t1))
        guard finish > begin else { return }
        UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
            UIView.addKeyframe(withRelativeStartTime: begin, relativeDuration: finish - begin) {
                self.show(card: card, exposure: end)
            }
        }
    }
}

/// 显示自定义内容或页面快照，并提供恢复、关闭和贴边展开操作的卡片视图。
final class FloatingCardView: UIView, UIGestureRecognizerDelegate {
    let restoreButton = UIButton(type: .custom)
    let closeButton = UIButton(type: .system)
    let revealButton = UIButton(type: .system)
    private let content: UIView
    private let closeIcon = UIImageView(image: UIImage(systemName: "xmark.circle.fill"))
    /// 边缘把手的目标触摸区域，以点为单位。此区域包含可见把手及其周围的触摸空间。
    static let handleHitSize = CGSize(width: 44, height: FloatingEdgeHandleView.size.height)
    private let handle = FloatingEdgeHandleView()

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
        revealButton.addSubview(handle)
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

    /// 根据停靠侧和收起状态切换卡片内容与边缘把手。
    ///
    /// - Parameters:
    ///   - collapsedAtEdge: 为 `true` 时显示边缘把手，为 `false` 时显示完整卡片。
    ///   - onLeft: 为 `true` 时将把手放置在窗口左侧。
    func setCollapsedToEdge(_ collapsedAtEdge: Bool, onLeft: Bool) {
        handle.onLeft = onLeft
        backgroundColor = collapsedAtEdge ? .clear : .secondarySystemBackground
        revealButton.isHidden = !collapsedAtEdge
        restoreButton.isHidden = collapsedAtEdge
        closeButton.isHidden = collapsedAtEdge
        content.isHidden = collapsedAtEdge
        clipsToBounds = !collapsedAtEdge
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        content.frame = bounds
        restoreButton.frame = bounds
        closeButton.frame = CGRect(x: bounds.maxX - 44, y: 0, width: 44, height: 44)
        closeIcon.frame = CGRect(x: 16, y: 6, width: 22, height: 22)
        revealButton.frame = bounds
        let width = min(FloatingEdgeHandleView.size.width, bounds.width)
        let height = min(FloatingEdgeHandleView.size.height, bounds.height)
        handle.frame = CGRect(x: handle.onLeft ? 0 : bounds.width - width, y: (bounds.height - height) / 2,
                              width: width, height: height)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var target = touch.view
        while let view = target, view !== self {
            if view === restoreButton || view === closeButton || view === revealButton { return true }
            if view is UIControl || view.gestureRecognizers?.isEmpty == false { return false }
            target = view.superview
        }
        return true
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard !revealButton.isHidden, let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        let velocity = pan.velocity(in: self)
        return (handle.onLeft ? velocity.x : -velocity.x) > abs(velocity.y)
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

/// 卡片的水平停靠侧和相对垂直位置。
struct FloatingWindowPlacement {
    private(set) var left = false
    private(set) var verticalFraction: CGFloat = 0.2

    init(left: Bool = false, verticalFraction: CGFloat = 0.2) {
        self.left = left
        self.verticalFraction = verticalFraction
    }

    /// 根据记录的停靠侧和垂直位置，返回卡片在指定区域中的矩形。
    func frame(in area: CGRect, preferredSize: CGSize) -> CGRect {
        let width = min(max(44, preferredSize.width), max(1, area.width))
        let height = min(max(44, preferredSize.height), max(1, area.height))
        let x = left ? area.minX : area.maxX - width
        let y = area.minY + max(0, area.height - height) * verticalFraction
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// 根据拖动结束时的卡片位置更新停靠侧和垂直位置。
    ///
    /// - Returns: 卡片向外越过收起阈值且当前策略允许收起时为 `true`。
    mutating func dock(_ frame: CGRect, in area: CGRect, windowBounds: CGRect, allowsEdgeCollapse: Bool,
                      draggedOriginX: CGFloat? = nil) -> Bool {
        left = frame.midX < area.midX
        // 小卡片可能已到达 44 点把手的移动边界，仍需按手指松开的位置判断向外拖动的距离。
        let x = draggedOriginX ?? frame.minX
        let overhang = left ? windowBounds.minX - x : x + frame.width - windowBounds.maxX
        updateVerticalFraction(of: frame, in: area)
        return allowsEdgeCollapse && overhang > min(24, frame.width / 4)
    }

    /// 根据卡片顶部在可移动范围中的位置，更新下次布局使用的垂直比例。
    mutating func updateVerticalFraction(of frame: CGRect, in area: CGRect) {
        verticalFraction = min(1, max(0, (frame.minY - area.minY) / max(1, area.height - frame.height)))
    }
}

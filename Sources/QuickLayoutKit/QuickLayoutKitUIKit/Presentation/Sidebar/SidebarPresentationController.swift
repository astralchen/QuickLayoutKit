import UIKit

/// 呈现固定在底层的全高侧栏。展开时，呈现方的整个界面移向另一侧，留下可轻点的窄边。
///
/// 调用 `UIViewController.presentSidebar(_:from:animated:configure:completion:)` 展开侧栏，
/// 或使用 `UIViewController.installSidebarPresentationInteraction(from:makeViewController:configure:)` 安装拖动手势。
@MainActor
public final class SidebarPresentationController: UIPresentationController, UIGestureRecognizerDelegate {
    /// 随来源视图布局方向解析的水平边缘。
    public enum Edge: Sendable {
        case leading, trailing

        @MainActor func isRight(in view: UIView) -> Bool {
            (self == .trailing) == (view.effectiveUserInterfaceLayoutDirection == .leftToRight)
        }
    }

    /// 解析侧栏宽度时使用的当前容器环境。
    public struct DetentResolutionContext {
        public let containerSize: CGSize
        public let containerTraitCollection: UITraitCollection
        public let safeAreaInsets: UIEdgeInsets
        public let preferredContentSize: CGSize
        public let edge: Edge
        public let layoutDirection: UIUserInterfaceLayoutDirection

        /// 当前容器允许侧栏和主页之间保留的水平距离。
        public let presentingViewSpacing: CGFloat

        /// 扣除两层之间的间距和主页窄边后，侧栏布局可使用的最大宽度。
        public let maximumDetentValue: CGFloat
    }

    /// 决定侧栏完全展开时的宽度。
    public struct Detent {
        private let resolver: (@MainActor (DetentResolutionContext) -> CGFloat)?

        /// 根据容器选择宽度。优先采用有效的 `preferredContentSize.width`，并考虑呈现侧的竖向分隔带。
        ///
        /// 无首选宽度和分隔带时，紧凑布局取容器宽度的 80%。宽布局的目标为半宽，
        /// 限制在 320–480 pt 且不超过容器的 80%。容器还须预留层间距和主页窄边。
        public static func automatic() -> Self { Self(resolver: nil) }

        /// 使用指定的点数，宽度受当前容器的可用空间限制。
        public static func absolute(_ width: CGFloat) -> Self { custom { _ in width } }

        /// 使用预留间距和窄边后的可用宽度乘以指定比例。
        public static func fractional(_ fraction: CGFloat) -> Self {
            custom { $0.maximumDetentValue * fraction }
        }

        /// 根据布局环境计算宽度。闭包可能在布局期间被多次调用。
        ///
        /// 有限值限制在零到 `maximumDetentValue` 之间，非有限值回退到自动宽度。
        public static func custom(resolver: @escaping @MainActor (DetentResolutionContext) -> CGFloat) -> Self {
            Self(resolver: resolver)
        }

        @MainActor
        fileprivate func width(in context: DetentResolutionContext, automaticWidth: () -> CGFloat) -> CGFloat {
            let maximum = context.maximumDetentValue
            if let width = resolver?(context), width.isFinite {
                return min(maximum, max(0, width))
            }
            return min(maximum, automaticWidth())
        }
    }

    /// 展开时被移动的主页所使用的外观。
    public enum PresentingViewEffect: Sendable {
        /// 保留主页现有外观，整体平移以露出侧栏。
        case slide

        /// 将主页作为圆角卡片平移。圆角为 `nil` 时匹配当前容器，阴影透明度限制在 0 到 1。
        case card(cornerRadius: CGFloat? = nil, shadowOpacity: CGFloat = 0.13)
    }

    /// 侧栏依附的逻辑边缘。
    public private(set) var edge: Edge = .leading

    /// 侧栏宽度。默认使用 `.automatic()`，并在容器大小变化时重新解析。
    public var detent: Detent = .automatic() { didSet { invalidateDetent() } }

    /// 展开后为呈现方保留的最小宽度。默认为 48 pt，空间不足时上限为容器宽度的一半。
    public var minimumPeekWidth: CGFloat = 48 { didSet { invalidateDetent() } }

    /// 展开时侧栏内容与主页之间的水平间距。默认值为 8 pt，以点为单位。
    public var presentingViewSpacing: CGFloat = 8 { didSet { invalidateDetent() } }

    /// 展开时应用于主页的外观。默认使用 `.card()`。
    public var presentingViewEffect: PresentingViewEffect = .card() { didSet { invalidateDetent() } }

    /// 指定卡片效果中需要降低对比度的内容视图，供导航栏和标签栏保持原有材质。
    /// 为 `nil` 或视图不属于呈现方时，色层覆盖整个呈现方视图。
    public weak var presentingViewDimmingTarget: UIView? { didSet { invalidateDetent() } }

    /// 卡片效果所使用的圆角半径。使用 `.slide` 时返回零。
    ///
    /// 默认在 iOS 26 及以后匹配容器的同心圆角，旧系统和容器挂载前使用 28 pt。
    /// 设置时切换到卡片效果。有限值指定固定半径，`CGFloat.nan` 恢复自动解析。
    public var presentingViewCornerRadius: CGFloat {
        get {
            guard case .card(let radius, _) = presentingViewEffect else { return 0 }
            if let radius, radius.isFinite { return max(0, radius) }
            if #available(iOS 26, *), hitShield.window != nil {
                hitShield.layoutIfNeeded()
                return hitShield.effectiveRadius(corner: .allCorners)
            }
            return 28
        }
        set {
            let radius = newValue.isFinite ? max(0, newValue) : nil
            if case .card(_, let shadowOpacity) = presentingViewEffect {
                presentingViewEffect = .card(cornerRadius: radius, shadowOpacity: shadowOpacity)
            } else {
                presentingViewEffect = .card(cornerRadius: radius)
            }
        }
    }

    /// 是否允许朝侧栏边缘横拖以收起。默认为 `true`。
    public var allowsInteractiveDismissal = true

    /// 是否允许轻点呈现方的窄边以收起。默认为 `true`。
    public var dismissesOnPeekTap = true { didSet { updatePeekInteraction() } }

    private weak var source: UIViewController?
    private weak var transition: SidebarTransition?
    private let panel = SidebarPanelSurface()
    private let hitShield = UIView()
    private lazy var reveal = SidebarRevealSurface { [weak self] in self?.tapPeek() }
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
    private var originalTransform = CGAffineTransform.identity
    private var isSettledOpen = false
    private var userDismissal = false

    convenience init(presented: UIViewController, presenting: UIViewController?, source: UIViewController?,
                     edge: Edge, transition: SidebarTransition) {
        self.init(presentedViewController: presented, presenting: presenting)
        self.source = source
        self.edge = edge
        self.transition = transition
    }

    public override var shouldRemovePresentersView: Bool { false }
    public override var presentedView: UIView? { panel }
    public override var adaptivePresentationStyle: UIModalPresentationStyle { .none }

    public override func adaptivePresentationStyle(for traitCollection: UITraitCollection) -> UIModalPresentationStyle {
        .none
    }

    private var isRight: Bool {
        edge.isRight(in: source?.viewIfLoaded ?? presentingViewController.view)
    }

    /// 侧栏展开后在容器坐标系内占用的区域。
    public override var frameOfPresentedViewInContainerView: CGRect {
        containerView.map { layout(in: $0).frame } ?? .zero
    }

    var travelDistance: CGFloat {
        containerView.map { layout(in: $0).travel } ?? 0
    }

    private func layout(in containerView: UIView) -> (frame: CGRect, travel: CGFloat, onRight: Bool) {
        let bounds = containerView.bounds
        let onRight = isRight
        let peek = minimumPeekWidth.isFinite ? max(44, minimumPeekWidth) : 48
        let availableWidth = bounds.width - min(bounds.width / 2, peek)
        let requestedSpacing = presentingViewSpacing.isFinite ? max(0, presentingViewSpacing) : 8
        let spacing = min(availableWidth, requestedSpacing)
        let context = DetentResolutionContext(
            containerSize: bounds.size,
            containerTraitCollection: containerView.traitCollection,
            safeAreaInsets: containerView.safeAreaInsets,
            preferredContentSize: presentedViewController.preferredContentSize,
            edge: edge,
            layoutDirection: (source?.viewIfLoaded ?? presentingViewController.view).effectiveUserInterfaceLayoutDirection,
            presentingViewSpacing: spacing,
            maximumDetentValue: availableWidth - spacing
        )
        let width = detent.width(in: context) {
            var divisions: [CGRect] = []
            #if compiler(>=6.4)
            if #available(iOS 27.1, *) {
                divisions = containerView.reservedRegions(kind: .division).map(\.frame)
            }
            #endif
            return OverPresentationController.automaticWidth(in: bounds, traits: context.containerTraitCollection,
                divisions: divisions, onRight: onRight, preferred: context.preferredContentSize.width)
        }
        let frame = CGRect(x: onRight ? bounds.maxX - width : bounds.minX, y: bounds.minY,
                           width: width, height: bounds.height)
        return (frame, width > 0 ? width + spacing : 0, onRight)
    }

    /// 自定义档位依赖的外部输入变化时，请求在下一次布局中重新解析。
    public func invalidateDetent() {
        containerView?.setNeedsLayout()
    }

    /// 以动画更新档位、层间距、窄边宽度或主页效果。
    public func animateChanges(_ changes: @escaping @MainActor () -> Void) {
        containerView?.layoutIfNeeded()
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.3,
                       delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            changes()
            self.containerView?.layoutIfNeeded()
        }
    }

    public override func preferredContentSizeDidChange(forChildContentContainer container: any UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)
        invalidateDetent()
    }

    public override func presentationTransitionWillBegin() {
        guard let containerView else { return }
        panel.content = presentedViewController.view
        originalTransform = presentingViewController.view.transform
        hitShield.accessibilityElementsHidden = true
        if #available(iOS 26, *) {
            // 屏蔽层始终对齐容器，底页的横向位移不会改变圆角的解析基准。
            hitShield.cornerConfiguration = .corners(radius: .containerConcentric())
        }
        if #available(iOS 17, *) {
            containerView.registerForTraitChanges([
                UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self, UITraitLayoutDirection.self,
                UITraitPreferredContentSizeCategory.self, UITraitDisplayScale.self, UITraitUserInterfaceStyle.self,
            ]) { (container: UIView, _: UITraitCollection) in
                container.setNeedsLayout()
            }
        }
        containerView.insertSubview(hitShield, at: 0)
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            // 窗口尺寸不变时，折叠状态也可能改变呈现侧的可用区域。
            hitShield.addInteraction(UIHingeInteraction { [weak self] _, _ in self?.invalidateDetent() })
        }
        #endif
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        containerView.addGestureRecognizer(pan)
        updatePeekInteraction()
    }

    public override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        if isSettledOpen { apply(progress: 1) }
    }

    func apply(progress: CGFloat) {
        guard let containerView else { return }
        let (frame, travel, onRight) = layout(in: containerView)
        var transform = originalTransform
        transform.tx += (onRight ? -travel : travel) * progress
        let presenter = presentingViewController.view!
        presenter.transform = transform

        hitShield.frame = containerView.bounds
        panel.frame = frame
        panel.layoutIfNeeded()
        if panel.superview === containerView {
            // 遮罩不影响命中测试。转场期间拦下尚未露出区域里的新点击。
            if isSettledOpen {
                containerView.insertSubview(hitShield, belowSubview: panel)
            } else {
                containerView.insertSubview(hitShield, aboveSubview: panel)
            }
        }
        let radius: CGFloat?
        let shadowOpacity: CGFloat
        switch presentingViewEffect {
        case .slide:
            radius = nil
            shadowOpacity = 0
        case .card(_, let opacity):
            radius = presentingViewCornerRadius
            shadowOpacity = opacity.isFinite ? min(1, max(0, opacity)) : 0.13
        }
        let dimmingTarget = presentingViewDimmingTarget.flatMap { $0.isDescendant(of: presenter) ? $0 : nil } ?? presenter
        reveal.apply(progress: progress, travel: travel, onRight: onRight, radius: radius, shadowOpacity: shadowOpacity,
                     container: containerView, presenter: presenter, dimmingTarget: dimmingTarget, panel: panel)
    }

    public override func presentationTransitionDidEnd(_ completed: Bool) {
        isSettledOpen = completed
        apply(progress: completed ? 1 : 0)
        transition?.endInteraction()
        updatePeekInteraction()
        if !completed { tearDown() }
    }

    public override func dismissalTransitionWillBegin() {
        isSettledOpen = false
        updatePeekInteraction()
    }

    public override func dismissalTransitionDidEnd(_ completed: Bool) {
        isSettledOpen = !completed
        apply(progress: completed ? 0 : 1)
        transition?.endInteraction()
        updatePeekInteraction()
        if completed {
            if userDismissal { delegate?.presentationControllerDidDismiss?(self) }
            tearDown()
        }
        userDismissal = false
    }

    private func updatePeekInteraction() {
        reveal.updateTap(enabled: isSettledOpen && dismissesOnPeekTap, visible: dismissesOnPeekTap)
    }

    private func tearDown() {
        presentingViewController.viewIfLoaded?.transform = originalTransform
        reveal.remove()
        panel.content?.removeFromSuperview()
        panel.content = nil
        hitShield.removeFromSuperview()
        pan.view?.removeGestureRecognizer(pan)
        transition?.detach(from: presentedViewController)
    }

    private func canDismiss() -> Bool {
        guard isSettledOpen, presentedViewController.presentedViewController == nil else { return false }
        if presentedViewController.isModalInPresentation || delegate?.presentationControllerShouldDismiss?(self) == false {
            delegate?.presentationControllerDidAttemptToDismiss?(self)
            return false
        }
        return true
    }

    private func dismissFromUser() {
        userDismissal = true
        delegate?.presentationControllerWillDismiss?(self)
        presentedViewController.dismiss(animated: true)
    }

    @objc private func tapPeek() {
        if dismissesOnPeekTap, canDismiss() { dismissFromUser() }
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began {
            transition?.beginInteraction(direction: isRight ? 1 : -1)
            dismissFromUser()
        } else {
            transition?.track(gesture)
        }
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, transition != nil, allowsInteractiveDismissal, let containerView else { return false }
        let velocity = pan.velocity(in: containerView)
        guard abs(velocity.x) > abs(velocity.y), (isRight ? velocity.x : -velocity.x) > 0 else { return false }
        var view = containerView.hitTest(pan.location(in: containerView), with: nil)
        while let current = view {
            if let scroll = current as? UIScrollView, scroll.isScrollEnabled {
                let left = -scroll.adjustedContentInset.left
                let right = scroll.contentSize.width - scroll.bounds.width + scroll.adjustedContentInset.right
                if right > left + 1, isRight ? scroll.contentOffset.x > left + 1 : scroll.contentOffset.x < right - 1 {
                    return false
                }
            }
            view = current.superview
        }
        return canDismiss()
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                  shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === pan && (other.view as? UIScrollView)?.panGestureRecognizer === other
    }
}

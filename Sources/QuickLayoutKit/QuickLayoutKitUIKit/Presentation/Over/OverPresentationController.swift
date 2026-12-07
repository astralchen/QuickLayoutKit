import UIKit

/// 用于解析自定义侧栏档位的布局环境。
@MainActor
@objc public protocol OverPresentationControllerDetentResolutionContext: NSObjectProtocol {
    /// 呈现容器的完整尺寸，以点为单位。
    var containerSize: CGSize { get }

    /// 呈现容器的特征集合。
    var containerTraitCollection: UITraitCollection { get }

    /// 呈现容器的安全区域边距。
    var safeAreaInsets: UIEdgeInsets { get }

    /// 被呈现视图控制器的首选内容尺寸。
    var preferredContentSize: CGSize { get }

    /// 自定义档位允许的最大宽度，等于呈现容器的完整宽度，以点为单位。
    var maximumDetentValue: CGFloat { get }
}

// 每次解析都使用容器与被呈现视图控制器的当前布局信息。
private final class OverDetentContext: NSObject, OverPresentationControllerDetentResolutionContext {
    let containerSize: CGSize
    let containerTraitCollection: UITraitCollection
    let safeAreaInsets: UIEdgeInsets
    let preferredContentSize: CGSize
    var maximumDetentValue: CGFloat { containerSize.width }

    init(container: UIView, preferredContentSize: CGSize) {
        containerSize = container.bounds.size
        containerTraitCollection = container.traitCollection
        safeAreaInsets = container.safeAreaInsets
        self.preferredContentSize = preferredContentSize
    }
}

/// 管理从容器水平边缘滑入的全高模态侧栏。
///
/// 通过 `UIViewController.presentOver(_:from:animated:configure:completion:)` 呈现侧栏，
/// 并在配置闭包中设置宽度档位、呈现方视图的位移效果和关闭手势。
/// 将被呈现视图控制器的 `isModalInPresentation` 设为 `true`，
/// 或让委托从 `presentationControllerShouldDismiss(_:)` 返回 `false`，可以阻止用户关闭侧栏。
@MainActor
open class OverPresentationController: UIPresentationController, UIGestureRecognizerDelegate {
    /// 侧栏所依附的水平逻辑边缘。
    ///
    /// 在从左到右的布局中，`.leading` 对应左边缘，`.trailing` 对应右边缘。
    /// 在从右到左的布局中，`.leading` 对应右边缘，`.trailing` 对应左边缘。
    public enum Edge: Sendable {
        case leading, trailing

        @MainActor func isRight(in view: UIView) -> Bool {
            (self == .trailing) == (view.effectiveUserInterfaceLayoutDirection == .leftToRight)
        }
    }

    /// 侧栏完全展开时的宽度档位。
    ///
    /// 呈现控制器根据当前布局环境解析档位。
    @MainActor
    open class Detent: NSObject {
        fileprivate private(set) var resolver: (@MainActor (any OverPresentationControllerDetentResolutionContext) -> CGFloat)?
        fileprivate static let effectChanged = Notification.Name("QuickLayoutKit.OverDetent.backgroundEffectChanged")

        /// 显示在侧栏内容下方的视觉效果。
        ///
        /// 默认值为 `nil`。设为 `nil` 可移除效果。修改此属性会立即更新当前使用该档位的侧栏。
        open var backgroundEffect: UIVisualEffect? {
            didSet {
                guard oldValue !== backgroundEffect else { return }
                NotificationCenter.default.post(name: Self.effectChanged, object: self)
            }
        }

        /// 创建自动宽度档位。
        ///
        /// 档位工厂方法调用此初始化方法来创建接收类型的实例。
        public required override init() { super.init() }

        /// 创建根据可用空间自动确定宽度的档位。
        ///
        /// 优先采用被呈现视图控制器有限且大于零的 `preferredContentSize.width`，
        /// 并将其限制在呈现边缘的可用区域内。其余情况下，优先使用竖向分隔带在呈现边缘划出的可用宽度，
        /// 再根据容器尺寸与尺寸类别确定宽度。
        open class func automatic() -> Self { self.init() }

        /// 创建使用指定宽度的档位。
        ///
        /// - Parameter width: 以点为单位的宽度。有限值会限制在零到容器完整宽度之间，非有限值采用自动宽度。
        open class func absolute(_ width: CGFloat) -> Self { custom { _ in width } }

        /// 创建按呈现容器完整宽度的比例确定宽度的档位。
        ///
        /// - Parameter fraction: 容器宽度的比例。计算结果为有限值时，限制在零到容器完整宽度之间，非有限值采用自动宽度。
        open class func fractional(_ fraction: CGFloat) -> Self {
            custom { $0.maximumDetentValue * fraction }
        }

        /// 创建根据当前布局环境计算宽度的自定义档位。
        ///
        /// 解析闭包可能在布局期间被多次调用。若闭包依赖的外部输入发生变化，调用 `invalidateDetent()`。
        ///
        /// - Parameter resolver: 根据解析环境返回以点为单位的宽度。有限值会限制在零到
        ///   `maximumDetentValue` 之间，非有限值采用自动宽度。
        public static func custom(
            resolver: @escaping @MainActor (any OverPresentationControllerDetentResolutionContext) -> CGFloat
        ) -> Self {
            let detent = self.init()
            detent.resolver = resolver
            return detent
        }
    }

    /// 侧栏展开时，呈现方视图的位移方式。
    public enum PresentingViewEffect: Sendable {
        /// 将侧栏叠在呈现方视图上。
        case overlay

        /// 侧栏以导航推入的视差滑过底页。iOS 26 起，侧栏圆角跟随呈现容器。
        case push

        /// 将呈现方视图移动侧栏宽度的指定比例。`factor` 限制在 `0` 到 `1` 之间。
        case parallax(factor: CGFloat)

        fileprivate var factor: CGFloat {
            switch self {
            case .overlay: 0
            case .push: 0.3
            case .parallax(let value): min(1, max(0, value))
            }
        }
    }

    /// 侧栏所依附的水平逻辑边缘。默认值为 `.trailing`。
    open var edge: Edge { configuredEdge }

    /// 确定侧栏宽度的档位。
    ///
    /// 默认值为 `.automatic()`。设置此属性会更新背景效果，并在下一次布局时重新解析宽度。
    open var detent: Detent = .automatic() {
        didSet {
            material.effect = detent.backgroundEffect
            invalidateDetent()
        }
    }

    /// 侧栏展开时应用于呈现方视图的位移效果。
    ///
    /// 默认值为 `.push`。设置此属性后，位移在下一次布局时更新。
    open var presentingViewEffect: PresentingViewEffect = .push { didSet { invalidateDetent() } }

    /// 侧栏后方遮罩的颜色。默认为黑色，Alpha 分量为 `0.32`。
    open var backdropColor: UIColor = .black.withAlphaComponent(0.32) {
        didSet { backdrop.backgroundColor = backdropColor }
    }

    /// 是否允许用户朝呈现边缘拖动以交互式关闭侧栏。默认值为 `true`。
    open var allowsInteractiveDismissal = true

    /// 是否允许用户轻点遮罩以关闭侧栏。默认值为 `true`。
    open var dismissesOnBackdropTap = true

    private let backdrop = UIView()
    private let cornerGuide = UIView()
    private let material = UIVisualEffectView()
    private var configuredEdge: Edge = .trailing
    private var originalTransform = CGAffineTransform.identity
    private var isSettledOpen = false
    private var pendingCornerFill: Task<Void, Never>?
    private var restorePushCorners: (() -> Void)?
    private var userDismissal = false
    private weak var source: UIViewController?
    private weak var transition: OverTransition?
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))

    convenience init(presented: UIViewController, presenting: UIViewController?, source: UIViewController?,
                     edge: Edge, transition: OverTransition) {
        self.init(presentedViewController: presented, presenting: presenting)
        configuredEdge = edge
        self.source = source
        self.transition = transition
    }

    /// 返回 `false`，使呈现方视图在侧栏展开后保留在视图层级中。
    open override var shouldRemovePresentersView: Bool { false }

    /// 返回 `.none`，以保留侧栏的呈现样式。
    open override var adaptivePresentationStyle: UIModalPresentationStyle { .none }

    /// 对给定的特征集合返回 `.none`，以保留侧栏的呈现样式。
    open override func adaptivePresentationStyle(for traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }

    private var isRight: Bool {
        edge.isRight(in: source?.viewIfLoaded ?? presentingViewController.view)
    }

    /// 侧栏完全展开时在容器坐标系中的位置和尺寸。
    ///
    /// 侧栏占用容器的完整高度，宽度由当前档位决定。容器可用前返回 `.zero`。
    open override var frameOfPresentedViewInContainerView: CGRect {
        guard let containerView else { return .zero }
        let bounds = containerView.bounds
        let maximum = bounds.width
        let preferred = presentedViewController.preferredContentSize
        let onRight = isRight
        let requested = detent.resolver?(OverDetentContext(container: containerView, preferredContentSize: preferred))
        let width: CGFloat
        if let requested, requested.isFinite {
            width = min(maximum, max(0, requested))
        } else {
            var divisions: [CGRect] = []
            #if compiler(>=6.4)
            if #available(iOS 27.1, *) {
                divisions = containerView.reservedRegions(kind: .division).map(\.frame)
            }
            #endif
            width = Self.automaticWidth(in: bounds, traits: containerView.traitCollection,
                                        divisions: divisions, onRight: onRight, preferred: preferred.width)
        }
        return CGRect(x: onRight ? bounds.maxX - width : bounds.minX, y: bounds.minY, width: width, height: bounds.height)
    }

    static func automaticWidth(in bounds: CGRect, traits: UITraitCollection, divisions: [CGRect],
                               onRight: Bool, preferred: CGFloat) -> CGFloat {
        let width = bounds.width
        // 全高侧栏只受竖向分隔带限制。使用系统给出的区域边界，保留折叠处的交互边距。
        let vertical = divisions.filter { $0.height > $0.width }
        if !vertical.isEmpty {
            let regions = SheetRegionGeometry.regions(in: bounds, divisions: vertical)
            let region = onRight ? regions.last : regions.first
            guard let region, onRight ? region.maxX == bounds.maxX : region.minX == bounds.minX else { return 0 }
            if region.width < width {
                return preferred.isFinite && preferred > 0 ? min(preferred, region.width) : region.width
            }
        }
        if preferred.isFinite && preferred > 0 { return min(preferred, width) }

        let compactWidth = width * 0.8
        let wideLayout = traits.horizontalSizeClass == .regular ||
            (traits.verticalSizeClass == .compact && width > bounds.height)
        guard wideLayout else { return compactWidth }
        // 宽布局取半宽；小窗口至少露出两成底页，大窗口限制侧栏的行长。
        return min(compactWidth, max(320, min(width / 2, 480)))
    }

    /// 请求在下一次容器布局时重新计算档位宽度。
    ///
    /// 自定义档位依赖的外部输入变化时调用此方法。要以动画更新宽度，在 `animateChanges(_:)` 的闭包中调用。
    open func invalidateDetent() { containerView?.setNeedsLayout() }

    /// 以动画更新配置变化引起的侧栏布局。
    ///
    /// - Parameter changes: 要应用的配置变更，例如设置新档位或使自定义档位失效。
    open func animateChanges(_ changes: @escaping () -> Void) {
        containerView?.layoutIfNeeded()
        UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            changes()
            self.containerView?.layoutIfNeeded()
        }
    }

    /// 子内容容器的首选尺寸变化时，请求重新解析当前档位。
    open override func preferredContentSizeDidChange(forChildContentContainer container: any UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)
        invalidateDetent()
    }

    open override func presentationTransitionWillBegin() {
        guard let containerView else { return }
        originalTransform = presentingViewController.view.transform
        backdrop.backgroundColor = backdropColor
        backdrop.frame = containerView.bounds
        backdrop.alpha = 0
        if #available(iOS 26, *) {
            cornerGuide.isHidden = true
            cornerGuide.frame = containerView.bounds
            cornerGuide.cornerConfiguration = .corners(radius: .containerConcentric())
            containerView.addSubview(cornerGuide)
        }
        containerView.insertSubview(backdrop, at: 0)
        // 将材质放在遮罩与内容之间，使其透过内容的透明区域显示。
        material.isUserInteractionEnabled = false
        material.accessibilityElementsHidden = true
        material.effect = detent.backgroundEffect
        containerView.insertSubview(material, aboveSubview: backdrop)
        NotificationCenter.default.addObserver(self, selector: #selector(effectChanged(_:)), name: Detent.effectChanged, object: nil)
        if #available(iOS 17, *) {
            containerView.registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) {
                (container: UIView, _: UITraitCollection) in container.setNeedsLayout()
            }
        }
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            // 半折叠时窗口尺寸可能保持不变，仍需重新读取当前生效的分隔区域。
            backdrop.addInteraction(UIHingeInteraction { [weak self] _, _ in self?.invalidateDetent() })
        }
        #endif
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapBackdrop))
        backdrop.addGestureRecognizer(tap)
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        containerView.addGestureRecognizer(pan)
        tap.require(toFail: pan)
    }

    open override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        backdrop.frame = containerView?.bounds ?? .zero
        cornerGuide.frame = backdrop.frame
        if isSettledOpen { apply(open: true) }
    }

    // 动画与取消后的状态恢复共用同一套布局，同步更新侧栏、材质、遮罩与呈现方视图。
    func apply(open: Bool) {
        let frame = frameOfPresentedViewInContainerView
        let travel = (isRight ? 1 : -1) * frame.width
        let panelFrame = open ? frame : frame.offsetBy(dx: travel, dy: 0)
        presentedView?.frame = panelFrame
        material.frame = panelFrame
        if #available(iOS 26, *) { updatePushCorners(panelWidth: frame.width) }
        var transform = originalTransform
        if open { transform.tx -= travel * presentingViewEffect.factor }
        presentingViewController.view.transform = transform
        backdrop.alpha = open ? 1 : 0
    }

    open override func presentationTransitionDidEnd(_ completed: Bool) {
        isSettledOpen = completed
        apply(open: completed)
        transition?.endInteraction()
        if !completed { tearDown() }
    }

    open override func dismissalTransitionWillBegin() {
        pendingCornerFill?.cancel()
        pendingCornerFill = nil
        isSettledOpen = false
    }

    open override func dismissalTransitionDidEnd(_ completed: Bool) {
        isSettledOpen = !completed
        if #available(iOS 26, *), !completed, userDismissal, case .push = presentingViewEffect,
           let containerView, frameOfPresentedViewInContainerView.width == containerView.bounds.width,
           !UIAccessibility.isReduceMotionEnabled {
            // 取消回调晚于画面归位。补足系统侧滑归位后约 0.16 秒的圆角停留。
            pendingCornerFill = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: 145_000_000) } catch { return }
                guard let self else { return }
                pendingCornerFill = nil
                UIView.performWithoutAnimation { self.apply(open: true) }
            }
        }
        apply(open: !completed)
        transition?.endInteraction()
        if completed {
            if userDismissal { delegate?.presentationControllerDidDismiss?(self) }
            tearDown()
        }
        userDismissal = false
    }

    @available(iOS 26, *)
    private func updatePushCorners(panelWidth: CGFloat) {
        guard case .push = presentingViewEffect, let panel = presentedView else {
            restorePushCorners?()
            restorePushCorners = nil
            return
        }
        if restorePushCorners == nil {
            let base = presentingViewController.view!
            let baseConfiguration = base.cornerConfiguration
            let baseRadius = base.layer.cornerRadius
            base.cornerConfiguration = .uniformCorners(radius: .fixed(0))
            base.layer.cornerRadius = 0
            let surfaces = [panel, material]
            let originalMasks = surfaces.map(\.mask)
            for view in surfaces {
                let mask = UIView(frame: view.bounds)
                mask.backgroundColor = .black
                mask.layer.cornerCurve = .continuous
                view.mask = mask
            }
            restorePushCorners = {
                for (view, mask) in zip(surfaces, originalMasks) { view.mask = mask }
                base.layer.cornerRadius = baseRadius
                base.cornerConfiguration = baseConfiguration
            }
        }
        // 移动中的前景始终使用容器圆角。全宽停稳后填满四角，开始返回时恢复圆角。
        cornerGuide.layoutIfNeeded()
        let fillsContainer = containerView?.bounds.width == panelWidth
        let radius = isSettledOpen && fillsContainer && pendingCornerFill == nil ? 0 : cornerGuide.effectiveRadius(corner: .allCorners)
        for view in [panel, material] {
            view.mask?.frame = view.bounds
            view.mask?.layer.cornerRadius = radius
        }
    }

    private func tearDown() {
        pendingCornerFill?.cancel()
        pendingCornerFill = nil
        restorePushCorners?()
        restorePushCorners = nil
        NotificationCenter.default.removeObserver(self, name: Detent.effectChanged, object: nil)
        cornerGuide.removeFromSuperview()
        material.removeFromSuperview()
        pan.view?.removeGestureRecognizer(pan)
        backdrop.removeFromSuperview()
        transition?.detach(from: presentedViewController)
    }

    @objc private func effectChanged(_ notification: Notification) {
        guard notification.object as? Detent === detent else { return }
        material.effect = detent.backgroundEffect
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

    @objc private func tapBackdrop() {
        if dismissesOnBackdropTap, canDismiss() { dismissFromUser() }
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began {
            guard let transition else { return }
            transition.beginInteraction(sign: isRight ? 1 : -1)
            dismissFromUser()
        } else {
            transition?.track(gesture)
        }
    }

    /// 决定是否开始沿水平方向关闭侧栏的拖动手势。
    ///
    /// 触点所在的水平滚动视图可以沿手势方向继续滚动时，由滚动视图处理该手势。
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

    /// 使滚动视图的拖动手势等待侧栏关闭手势失败，以便在滚动边界处关闭侧栏。
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                  shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === pan && (other.view as? UIScrollView)?.panGestureRecognizer === other
    }
}

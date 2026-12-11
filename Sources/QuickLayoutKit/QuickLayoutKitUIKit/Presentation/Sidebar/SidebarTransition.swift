import UIKit

@MainActor private var sidebarTransitionKey: UInt8 = 0

@MainActor
final class SidebarTransition: NSObject, UIViewControllerTransitioningDelegate {
    private weak var source: UIViewController?
    private let edge: SidebarPresentationController.Edge
    private var configure: ((SidebarPresentationController) -> Void)?
    private weak var presentation: SidebarPresentationController?
    private var driver: SidebarInteraction?
    private var direction: CGFloat = 1

    init(source: UIViewController, edge: SidebarPresentationController.Edge,
         configure: @escaping (SidebarPresentationController) -> Void) {
        self.source = source
        self.edge = edge
        self.configure = configure
    }

    static func host(for source: UIViewController) -> UIViewController? {
        guard source.viewIfLoaded?.window != nil else { return nil }
        var controller = source
        while controller.presentedViewController == nil, !controller.isBeingDismissed {
            guard let parent = controller.parent else { return controller }
            controller = parent
        }
        return nil
    }

    func present(_ content: UIViewController, animated: Bool, completion: (() -> Void)?) {
        guard let source, let host = Self.host(for: source), content !== host,
              content.parent == nil, content.presentingViewController == nil else { return }
        objc_setAssociatedObject(content, &sidebarTransitionKey, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        content.modalPresentationStyle = .custom
        content.transitioningDelegate = self
        host.present(content, animated: animated, completion: completion)
    }

    func detach(from content: UIViewController) {
        if content.transitioningDelegate === self { content.transitioningDelegate = nil }
        objc_setAssociatedObject(content, &sidebarTransitionKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    func beginInteraction(direction: CGFloat) {
        self.direction = direction
        driver = SidebarInteraction()
    }

    func endInteraction() { driver = nil }

    func track(_ gesture: UIPanGestureRecognizer) {
        guard let driver else { return }
        // 使用窗口坐标，避免移动中的呈现方改变手势进度。
        let window = gesture.view?.window
        let width = max(1, presentation?.travelDistance ?? 1)
        let fraction = min(1, max(0, direction * gesture.translation(in: window).x / width))
        switch gesture.state {
        case .changed:
            driver.update(fraction)
        case .ended:
            let velocity = direction * gesture.velocity(in: window).x
            let projected = fraction + velocity * 0.18 / width
            driver.end(finishing: projected >= 0.5)
        case .cancelled, .failed:
            driver.end(finishing: false)
        default:
            break
        }
    }

    func presentationController(forPresented presented: UIViewController, presenting: UIViewController?,
                                source: UIViewController) -> UIPresentationController? {
        let controller = SidebarPresentationController(presented: presented, presenting: presenting,
                                                       source: self.source, edge: edge, transition: self)
        configure?(controller)
        configure = nil
        presentation = controller
        return controller
    }

    func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                             source: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        makeAnimator(opening: true)
    }

    func animationController(forDismissed dismissed: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        makeAnimator(opening: false)
    }

    private func makeAnimator(opening: Bool) -> SidebarAnimator {
        let animator = SidebarAnimator(opening: opening)
        driver?.animator = animator
        return animator
    }

    func interactionControllerForPresentation(using animator: any UIViewControllerAnimatedTransitioning)
        -> (any UIViewControllerInteractiveTransitioning)? { driver }

    func interactionControllerForDismissal(using animator: any UIViewControllerAnimatedTransitioning)
        -> (any UIViewControllerInteractiveTransitioning)? { driver }
}

@MainActor
private final class SidebarAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    let opening: Bool

    init(opening: Bool) { self.opening = opening }

    func transitionDuration(using context: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        if UIAccessibility.isReduceMotionEnabled { return context?.isInteractive == true ? 0.16 : 0 }
        if case .card? = presentation(in: context)?.presentingViewEffect { return opening ? 0.42 : 0.34 }
        return 0.38
    }

    func animateTransition(using context: any UIViewControllerContextTransitioning) {
        let controller = prepare(using: context)
        let timing: any UITimingCurveProvider = UIAccessibility.isReduceMotionEnabled
            ? UICubicTimingParameters(animationCurve: .easeOut)
            : UISpringTimingParameters(dampingRatio: 1)
        let animation = UIViewPropertyAnimator(duration: transitionDuration(using: context), timingParameters: timing)
        animation.addAnimations { [opening] in controller?.apply(progress: opening ? 1 : 0) }
        animation.addCompletion { _ in context.completeTransition(!context.transitionWasCancelled) }
        animation.startAnimation()
    }

    func prepare(using context: any UIViewControllerContextTransitioning) -> SidebarPresentationController? {
        if opening, let panel = context.view(forKey: .to) {
            context.containerView.addSubview(panel)
        }
        let controller = presentation(in: context)
        controller?.apply(progress: opening ? 0 : 1)
        return controller
    }

    private func presentation(in context: (any UIViewControllerContextTransitioning)?) -> SidebarPresentationController? {
        context?.viewController(forKey: opening ? .to : .from)?.sidebarPresentationController
    }
}

/// 拖动时直接设置各视图的位置，松手后从当时的位置继续动画。
@MainActor
private final class SidebarInteraction: NSObject, UIViewControllerInteractiveTransitioning {
    var animator: SidebarAnimator?
    private var context: (any UIViewControllerContextTransitioning)?
    private weak var controller: SidebarPresentationController?
    private var progress: CGFloat = 0
    private var shouldFinish: Bool?

    func startInteractiveTransition(_ context: any UIViewControllerContextTransitioning) {
        guard let animator else { context.completeTransition(false); return }
        self.context = context
        controller = animator.prepare(using: context)
        applyProgress()
        if let shouldFinish { settle(finishing: shouldFinish) }
    }

    func update(_ progress: CGFloat) {
        guard shouldFinish == nil else { return }
        self.progress = progress
        applyProgress()
    }

    func end(finishing: Bool) {
        guard shouldFinish == nil else { return }
        shouldFinish = finishing
        settle(finishing: finishing)
    }

    private func applyProgress() {
        guard let context, let animator else { return }
        context.updateInteractiveTransition(progress)
        UIView.performWithoutAnimation {
            controller?.apply(progress: animator.opening ? progress : 1 - progress)
        }
    }

    private func settle(finishing: Bool) {
        guard let context, let animator else { return }
        let reducesMotion = UIAccessibility.isReduceMotionEnabled
        let duration: TimeInterval
        let timing: any UITimingCurveProvider
        if finishing {
            duration = animator.transitionDuration(using: context) * (1 - progress)
            timing = UICubicTimingParameters(animationCurve: .easeOut)
            context.finishInteractiveTransition()
        } else {
            // 短拖也保留减速时间，只有接近零位移时才缩短回弹。
            let reboundDuration = reducesMotion ? 0.12 : 0.18 + 0.14 * progress
            duration = min(reboundDuration, 6 * progress)
            timing = reducesMotion
                ? UICubicTimingParameters(animationCurve: .easeOut)
                : UICubicTimingParameters(controlPoint1: CGPoint(x: 0.25, y: 0),
                                         controlPoint2: CGPoint(x: 0.15, y: 1))
            context.cancelInteractiveTransition()
        }
        let target: CGFloat = animator.opening == finishing ? 1 : 0
        let animation = UIViewPropertyAnimator(duration: duration, timingParameters: timing)
        animation.addAnimations { [weak controller] in controller?.apply(progress: target) }
        animation.addCompletion { _ in context.completeTransition(finishing) }
        self.context = nil
        animation.startAnimation()
    }
}

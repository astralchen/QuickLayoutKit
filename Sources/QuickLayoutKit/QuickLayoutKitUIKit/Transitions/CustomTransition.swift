import UIKit

/// 在目标页面声明的转场。进入与离开该页面使用同一份配置。
@MainActor
public struct CustomTransition {
    enum Style {
        case zoom(ZoomOptions, @MainActor (ZoomContext) -> UIView?)
        case custom(any CustomTransitionAnimation)
    }

    let style: Style
    let interaction: ReturnInteraction

    /// 缩放来源按需解析。列表可能复用视图，应按当前内容的稳定标识查询。
    public static func zoom(options: ZoomOptions = .init(),
                            sourceViewProvider: @escaping @MainActor (ZoomContext) -> UIView?) -> Self {
        .init(style: .zoom(options, sourceViewProvider), interaction: .none)
    }

    /// 每次导航或呈现操作均请求新的动画器，可选配交互式返回。
    public static func custom(_ animation: any CustomTransitionAnimation,
                              interaction: ReturnInteraction = .none) -> Self {
        .init(style: .custom(animation), interaction: interaction)
    }

    /// 缩略图所在页面和当前放大的页面，在两个方向中含义一致。
    public struct ZoomContext {
        public let sourceViewController: UIViewController
        public let zoomedViewController: UIViewController
    }

    /// 详情端的对齐矩形使用详情根视图的坐标。返回 nil 使用整页。
    public struct ZoomOptions {
        public struct AlignmentRectContext {
            public let sourceView: UIView
            public let zoomedViewController: UIViewController
        }
        public var alignmentRectProvider: (@MainActor (AlignmentRectContext) -> CGRect?)?
        public init() {}
    }

    /// 返回手势。逻辑边缘和移动方向随当前视图的布局方向解析。
    public struct ReturnInteraction {
        public enum Edge { case leading, trailing, top, bottom }
        public enum Direction { case up, down, leading, trailing }

        /// 位置及速度均以内容页面的根视图为坐标系，速度单位为点/秒。
        public struct Context {
            public let contentViewController: UIViewController
            public let location: CGPoint
            public let velocity: CGPoint
        }

        enum Kind { case edge(Edge), pan(Direction) }
        let kind: Kind?
        let shouldBegin: @MainActor (Context) -> Bool
        private(set) var acceptsTouch: @MainActor (UITouch) -> Bool = { _ in true }

        public static var none: Self { .init(kind: nil, shouldBegin: { _ in false }) }

        /// 从指定边缘向内拖动。
        public static func screenEdgePan(from edge: Edge,
                                         shouldBegin: @escaping @MainActor (Context) -> Bool = { _ in true }) -> Self {
            .init(kind: .edge(edge), shouldBegin: shouldBegin)
        }

        /// 从页面内沿指定方向拖动。业务可在 shouldBegin 中保留控件的触摸区域。
        public static func pan(direction: Direction,
                               shouldBegin: @escaping @MainActor (Context) -> Bool = { _ in true }) -> Self {
            .init(kind: .pan(direction), shouldBegin: shouldBegin)
        }

        /// 将从指定视图及其子视图开始的触摸留给该视图。padding 可扩大保护范围。
        /// 可连续调用以保护多个视图，手势不会延长视图的生命周期。
        public func excludingTouches(in view: UIView, padding: CGFloat = 0) -> Self {
            var policy = self
            policy.acceptsTouch = { [acceptsTouch, weak view] touch in
                guard acceptsTouch(touch) else { return false }
                guard let view, let window = view.window, touch.window === window else { return true }
                if touch.view?.isDescendant(of: view) == true { return false }
                guard padding > 0, let parent = view.superview,
                      let hit = touch.view, hit.isDescendant(of: parent),
                      !view.isHidden, view.alpha > 0.01, view.isUserInteractionEnabled else { return true }
                return !view.bounds.insetBy(dx: -padding, dy: -padding).contains(touch.location(in: view))
            }
            return policy
        }
    }
}

/// 为一次操作创建尚未启动的动画器。框架管理启动、交互和 UIKit 完成通知。
@MainActor
public protocol CustomTransitionAnimation {
    /// UIKit 在准备视图层级前查询此值，用于同步导航栏和交互动画。默认 0.35 秒。
    var transitionDuration: TimeInterval { get }
    func makeAnimator(using context: CustomTransitionContext) -> UIViewPropertyAnimator
}

public extension CustomTransitionAnimation {
    var transitionDuration: TimeInterval { 0.35 }
}

/// 当前操作的视图与完成状态。业务可通过完成回调恢复本次修改的视图属性。
@MainActor
public struct CustomTransitionContext {
    public enum Operation { case push, pop, present, dismiss }
    public enum Direction { case entering, leaving }
    public enum Outcome { case completed, cancelled }

    public let operation: Operation
    public var direction: Direction {
        operation == .push || operation == .present ? .entering : .leaving
    }
    public let isInteractive: Bool
    public let fromViewController: UIViewController
    public let toViewController: UIViewController
    public let fromView: UIView?
    public let toView: UIView?
    public let containerView: UIView
    /// 配置所属的页面及其本次参与动画的视图，进入和离开时均指向相同的一侧。
    public var contentViewController: UIViewController {
        direction == .entering ? toViewController : fromViewController
    }
    public var contentView: UIView {
        (direction == .entering ? toView : fromView) ?? contentViewController.view
    }

    let registerCompletion: (@escaping @MainActor (Outcome) -> Void) -> Void
    /// 完成与取消均通知一次。回调可清除快照、恢复透明度或提交业务操作。
    public func addCompletion(_ completion: @escaping @MainActor (Outcome) -> Void) {
        registerCompletion(completion)
    }
}

@MainActor
final class CustomTransitionAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    let animation: any CustomTransitionAnimation
    let operation: CustomTransitionContext.Operation
    private(set) weak var driver: UIPercentDrivenInteractiveTransition?
    private let finished: () -> Void
    private var running: UIViewPropertyAnimator?
    private var completions: [@MainActor (CustomTransitionContext.Outcome) -> Void] = []

    init(_ animation: any CustomTransitionAnimation, operation: CustomTransitionContext.Operation,
         driver: UIPercentDrivenInteractiveTransition?, finished: @escaping () -> Void) {
        self.animation = animation
        self.operation = operation
        self.driver = driver
        self.finished = finished
    }

    func transitionDuration(using context: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        // 模态转场会在临时容器中预查时长，此时挂载视图会使真实容器显示为空。
        running?.duration ?? animation.transitionDuration
    }

    func animateTransition(using context: any UIViewControllerContextTransitioning) {
        animator(using: context).startAnimation()
    }

    func interruptibleAnimator(using context: any UIViewControllerContextTransitioning) -> any UIViewImplicitlyAnimating {
        animator(using: context)
    }

    private func animator(using context: any UIViewControllerContextTransitioning) -> UIViewPropertyAnimator {
        if let running { return running }
        // UIKit 为每次控制器转场提供这两个端点。
        let from = context.viewController(forKey: .from)!
        let to = context.viewController(forKey: .to)!
        let entering = operation == .push || operation == .present
        let fromView = context.view(forKey: .from) ?? (entering ? nil : from.view)
        let toView = context.view(forKey: .to) ?? (entering ? to.view : nil)
        let container = context.containerView
        let insertedDestination = toView != nil && toView?.superview !== container
        if let toView {
            // 入场布局可能刷新按钮和文字配置。避免这些准备动作加入可暂停的交互动画事务。
            UIView.performWithoutAnimation {
                if !entering, let fromView, fromView.superview === container {
                    container.insertSubview(toView, belowSubview: fromView)
                } else if entering || insertedDestination {
                    container.addSubview(toView)
                }
                let frame = context.finalFrame(for: to)
                toView.frame = frame.isEmpty ? container.bounds : frame
                toView.layoutIfNeeded()
            }
        }
        let inputs = CustomTransitionContext(operation: operation, isInteractive: context.isInteractive,
            fromViewController: from, toViewController: to, fromView: fromView, toView: toView,
            containerView: container, registerCompletion: { [weak self] in self?.completions.append($0) })
        let animator = animation.makeAnimator(using: inputs)
        animator.scrubsLinearly = true
        running = animator
        animator.addCompletion { [weak self] _ in
            guard let self else { return }
            let cancelled = context.transitionWasCancelled
            if cancelled && insertedDestination { toView?.removeFromSuperview() }
            let callbacks = completions
            completions.removeAll()
            for callback in callbacks { callback(cancelled ? .cancelled : .completed) }
            // UIKit 在交互收尾期间仍可能请求同一个 animator。保持缓存直到本次适配器释放。
            context.completeTransition(!cancelled)
            finished()
        }
        return animator
    }
}

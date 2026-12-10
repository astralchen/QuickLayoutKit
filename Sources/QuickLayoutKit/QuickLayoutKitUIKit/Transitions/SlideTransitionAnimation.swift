import UIKit

public extension CustomTransition {
    /// 内容从下方以部分页面高度滑入并淡入，默认可下拉返回。
    static func card(interaction: ReturnInteraction = .pan(direction: .down)) -> Self {
        .custom(SlideTransitionAnimation(style: .card), interaction: interaction)
    }

    /// 内容从指定边缘滑入，返回时沿原路滑出。leading 和 trailing 跟随页面布局方向。
    static func slide(from edge: ReturnInteraction.Edge, interaction: ReturnInteraction = .none) -> Self {
        .custom(SlideTransitionAnimation(style: .edge(edge)), interaction: interaction)
    }
}

private struct SlideTransitionAnimation: CustomTransitionAnimation {
    enum Style { case card, edge(CustomTransition.ReturnInteraction.Edge) }
    let style: Style

    var transitionDuration: TimeInterval {
        switch style {
        case .card: UIAccessibility.isReduceMotionEnabled ? 0.18 : 0.4
        case .edge: 0.32
        }
    }

    func makeAnimator(using context: CustomTransitionContext) -> UIViewPropertyAnimator {
        let view = context.contentView
        let transform = view.transform
        let alpha = view.alpha
        let offset = offset(in: context)
        let outside = transform.translatedBy(x: offset.x, y: offset.y)
        let entering = context.direction == .entering
        if entering {
            view.transform = outside
            view.alpha = 0
        }
        context.addCompletion { _ in
            view.transform = transform
            view.alpha = alpha
        }
        let animations = {
            view.transform = entering ? transform : outside
            view.alpha = entering ? alpha : 0
        }
        switch style {
        case .card: return UIViewPropertyAnimator(duration: transitionDuration, dampingRatio: 1, animations: animations)
        case .edge: return UIViewPropertyAnimator(duration: transitionDuration, curve: .easeInOut, animations: animations)
        }
    }

    private func offset(in context: CustomTransitionContext) -> CGPoint {
        guard !UIAccessibility.isReduceMotionEnabled else { return .zero }
        let size = context.containerView.bounds.size
        switch style {
        case .card: return CGPoint(x: 0, y: size.height * 0.35)
        case .edge(.top): return CGPoint(x: 0, y: -size.height)
        case .edge(.bottom): return CGPoint(x: 0, y: size.height)
        case .edge(let edge):
            let trailing = context.contentView.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -size.width : size.width
            return CGPoint(x: edge == .leading ? -trailing : trailing, y: 0)
        }
    }
}

import QuickLayoutKit
import UIKit

extension CustomTransition {
    static var playerCard: Self {
        .custom(PlayerCardAnimation(), interaction: .pan(direction: .down) { context in
            guard let page = context.contentViewController as? TransitionPlayerPage else { return false }
            let slider = page.slider
            return !slider.isTracking && !slider.bounds.insetBy(dx: -8, dy: -8)
                .contains(slider.convert(context.location, from: page.view))
        })
    }

    static var queueSlide: Self {
        .custom(QueueSlideAnimation(), interaction: .screenEdgePan(from: .leading))
    }
}

private struct PlayerCardAnimation: CustomTransitionAnimation {
    var transitionDuration: TimeInterval { UIAccessibility.isReduceMotionEnabled ? 0.18 : 0.4 }

    func makeAnimator(using context: CustomTransitionContext) -> UIViewPropertyAnimator {
        let page = context.contentView
        let original = page.transform
        let alpha = page.alpha
        let entering = context.direction == .entering
        let reduce = UIAccessibility.isReduceMotionEnabled
        let lowered = reduce ? original : original.translatedBy(x: 0, y: context.containerView.bounds.height * 0.35)
        if entering {
            page.transform = lowered
            page.alpha = 0
        }
        context.addCompletion { outcome in
            page.transform = original
            page.alpha = alpha
            if !entering { (context.contentViewController as? TransitionPlayerPage)?.returnDidEnd(outcome) }
        }
        return UIViewPropertyAnimator(duration: transitionDuration, dampingRatio: 1) {
            page.transform = entering ? original : lowered
            page.alpha = entering ? alpha : 0
        }
    }
}

private struct QueueSlideAnimation: CustomTransitionAnimation {
    var transitionDuration: TimeInterval { 0.32 }

    func makeAnimator(using context: CustomTransitionContext) -> UIViewPropertyAnimator {
        let page = context.contentView
        let original = page.transform
        let alpha = page.alpha
        let direction: CGFloat = page.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        let offset = UIAccessibility.isReduceMotionEnabled ? 0 : context.containerView.bounds.width * direction
        let outside = original.translatedBy(x: offset, y: 0)
        let entering = context.direction == .entering
        if entering {
            page.transform = outside
            page.alpha = 0
        }
        context.addCompletion { _ in
            page.transform = original
            page.alpha = alpha
        }
        return UIViewPropertyAnimator(duration: transitionDuration, curve: .easeInOut) {
            page.transform = entering ? original : outside
            page.alpha = entering ? alpha : 0
        }
    }
}

import UIKit

/// 旧系统使用详情快照对齐两个端点。来源离屏或开启减少动态效果时使用淡变。
@MainActor
struct LegacyZoomAnimation: CustomTransitionAnimation {
    let options: CustomTransition.ZoomOptions
    let source: @MainActor (CustomTransition.ZoomContext) -> UIView?

    var transitionDuration: TimeInterval { UIAccessibility.isReduceMotionEnabled ? 0.2 : 0.4 }

    func makeAnimator(using context: CustomTransitionContext) -> UIViewPropertyAnimator {
        let entering = context.direction == .entering
        let page = context.contentView
        let container = context.containerView
        let originalAlpha = page.alpha
        let zoomed = context.contentViewController
        let other = entering ? context.fromViewController : context.toViewController
        let endpoint = source(.init(sourceViewController: other, zoomedViewController: zoomed))
        context.addCompletion { _ in page.alpha = originalAlpha }
        guard !UIAccessibility.isReduceMotionEnabled, let endpoint, endpoint.window != nil,
              endpoint.window === container.window, !endpoint.isHidden, endpoint.alpha > 0.01,
              container.bounds.intersects(endpoint.convert(endpoint.bounds, to: container)), !page.bounds.isEmpty else {
            if entering { page.alpha = 0 }
            return UIViewPropertyAnimator(duration: transitionDuration, curve: .easeInOut) { page.alpha = entering ? originalAlpha : 0 }
        }

        let full = page.convert(page.bounds, to: container)
        let region = options.alignmentRectProvider?(.init(sourceView: endpoint, zoomedViewController: zoomed))
        let aligned = region.flatMap { $0.isEmpty || $0.isInfinite ? nil : zoomed.view.convert($0, to: container) } ?? full
        let target = endpoint.convert(endpoint.bounds, to: container)
        let sx = target.width / max(aligned.width, 1)
        let sy = target.height / max(aligned.height, 1)
        let small = CGRect(x: target.minX + (full.minX - aligned.minX) * sx,
                           y: target.minY + (full.minY - aligned.minY) * sy,
                           width: full.width * sx, height: full.height * sy)
        // 裁剪窗口从封面变到整页，快照在窗口内单独对齐播放器等局部区域。
        let clip = UIView(frame: entering ? target : full)
        clip.clipsToBounds = true
        let copy = UIImageView(image: TransitionSnapshot.image(page))
        let smallContent = small.offsetBy(dx: -target.minX, dy: -target.minY)
        let fullContent = CGRect(origin: .zero, size: full.size)
        copy.frame = entering ? smallContent : fullContent
        clip.addSubview(copy)
        container.addSubview(clip)
        TransitionSnapshot.matchCorners(clip, to: entering ? endpoint : page)
        page.alpha = 0
        context.addCompletion { _ in clip.removeFromSuperview() }
        return UIViewPropertyAnimator(duration: transitionDuration, dampingRatio: 1) {
            clip.frame = entering ? full : target
            copy.frame = entering ? fullContent : smallContent
            TransitionSnapshot.matchCorners(clip, to: entering ? page : endpoint)
        }
    }
}

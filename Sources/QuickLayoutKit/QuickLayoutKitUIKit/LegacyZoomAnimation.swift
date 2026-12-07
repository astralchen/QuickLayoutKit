import UIKit

/// 旧系统使用详情快照对齐两个端点。来源不可见或开启减少动态效果时使用淡变。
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
        let full = page.convert(page.bounds, to: container)
        guard !UIAccessibility.isReduceMotionEnabled, let endpoint, !full.isEmpty,
              let target = sourceFrames(for: endpoint, in: container) else {
            if entering { page.alpha = 0 }
            return UIViewPropertyAnimator(duration: transitionDuration, curve: .easeInOut) { page.alpha = entering ? originalAlpha : 0 }
        }

        let region = options.alignmentRectProvider?(.init(sourceView: endpoint, zoomedViewController: zoomed))
        let aligned = region.flatMap { rect -> CGRect? in
            guard !rect.isEmpty, !rect.isInfinite else { return nil }
            let frame = zoomed.view.convert(rect, to: container)
            return frame.isEmpty ? nil : frame
        } ?? full
        // 以完整来源的中心做 aspect fill，滚动裁剪只改变可见范围。
        let scale = max(target.frame.width / aligned.width, target.frame.height / aligned.height)
        let smallContent = CGRect(x: target.frame.width / 2 + (full.minX - aligned.midX) * scale,
                                  y: target.frame.height / 2 + (full.minY - aligned.midY) * scale,
                                  width: full.width * scale, height: full.height * scale)
        let fullContent = CGRect(origin: .zero, size: full.size)
        let smallCover = target.frame.offsetBy(dx: -target.visible.minX, dy: -target.visible.minY)

        // 外层裁掉祖先遮住的部分，内层保留原封面的圆角和取景位置。
        let viewport = UIView(frame: entering ? target.visible : full)
        viewport.clipsToBounds = true
        let cover = UIView(frame: entering ? smallCover : fullContent)
        cover.clipsToBounds = true
        let copy = UIImageView(image: TransitionSnapshot.image(page))
        copy.frame = entering ? smallContent : fullContent
        cover.addSubview(copy)
        viewport.addSubview(cover)
        container.addSubview(viewport)
        TransitionSnapshot.matchCorners(cover, to: entering ? endpoint : page)
        page.alpha = 0
        context.addCompletion { _ in viewport.removeFromSuperview() }
        return UIViewPropertyAnimator(duration: transitionDuration, dampingRatio: 1) {
            viewport.frame = entering ? full : target.visible
            cover.frame = entering ? fullContent : smallCover
            copy.frame = entering ? fullContent : smallContent
            TransitionSnapshot.matchCorners(cover, to: entering ? page : endpoint)
        }
    }

    private func sourceFrames(for source: UIView, in container: UIView) -> (frame: CGRect, visible: CGRect)? {
        guard let window = container.window, source.window === window else { return nil }
        let frame = source.convert(source.bounds, to: container)
        var visible = container.bounds.intersection(frame)
        var ancestor: UIView? = source
        while let view = ancestor {
            guard !view.isHidden, view.alpha > 0.01 else { return nil }
            if view.clipsToBounds || view === window {
                visible = visible.intersection(view.convert(view.bounds, to: container))
            }
            guard !visible.isEmpty else { return nil }
            ancestor = view.superview
        }
        return (frame, visible)
    }
}

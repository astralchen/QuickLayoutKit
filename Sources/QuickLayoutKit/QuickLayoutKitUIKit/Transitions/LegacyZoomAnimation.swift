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
              let target = Self.sourceFrames(for: endpoint, in: container) else {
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
        let snapshot = ZoomSnapshot(image: TransitionSnapshot.image(page))
        snapshot.frame = entering ? target.visible : full
        snapshot.cover.frame = entering ? smallCover : fullContent
        snapshot.imageView.frame = entering ? smallContent : fullContent
        container.addSubview(snapshot)
        TransitionSnapshot.matchCorners(snapshot.cover, to: entering ? endpoint : page)
        page.alpha = 0
        let animator = UIViewPropertyAnimator(duration: transitionDuration, dampingRatio: 1) {
            snapshot.frame = entering ? full : target.visible
            snapshot.cover.frame = entering ? fullContent : smallCover
            snapshot.imageView.frame = entering ? fullContent : smallContent
            TransitionSnapshot.matchCorners(snapshot.cover, to: entering ? page : endpoint)
        }
        if !entering {
            let monitor = ReturnMonitor(source: endpoint, landing: target.visible, snapshot: snapshot)
            let duration = animator.duration
            animator.addAnimations { monitor.start(duration: duration) }
            context.addCompletion { _ in monitor.finish() }
        }
        context.addCompletion { _ in snapshot.removeFromSuperview() }
        return animator
    }

    private static func sourceFrames(for source: UIView, in container: UIView, displayed: Bool = false)
        -> (frame: CGRect, visible: CGRect)? {
        guard let window = container.window, source.window === window else { return nil }
        let destination = displayed ? container.layer.presentation() : nil
        func boundsInContainer(of view: UIView) -> CGRect {
            if let destination, let layer = view.layer.presentation() {
                return layer.convert(layer.bounds, to: destination)
            }
            return view.convert(view.bounds, to: container)
        }
        let frame = boundsInContainer(of: source)
        var visible = (destination?.bounds ?? container.bounds).intersection(frame)
        var ancestor: UIView? = source
        while let view = ancestor {
            let opacity = displayed ? view.layer.presentation()?.opacity : nil
            guard !view.isHidden, (opacity ?? Float(view.alpha)) > 0.01 else { return nil }
            if view.clipsToBounds || view === window {
                visible = visible.intersection(boundsInContainer(of: view))
            }
            guard !visible.isEmpty else { return nil }
            ancestor = view.superview
        }
        return (frame, visible)
    }

    @MainActor
    private final class ZoomSnapshot: UIView {
        let cover = UIView()
        let imageView: UIImageView

        init(image: UIImage?) {
            imageView = UIImageView(image: image)
            super.init(frame: .zero)
            clipsToBounds = true
            isUserInteractionEnabled = false
            cover.clipsToBounds = true
            addSubview(cover)
            cover.addSubview(imageView)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        // 三层分别在做动画。复用同一张图，固定当前帧的裁剪、圆角和取景。
        func displayedCopy() -> ZoomSnapshot? {
            guard let outer = layer.presentation(), let inner = cover.layer.presentation(),
                  let content = imageView.layer.presentation() else { return nil }
            let copy = ZoomSnapshot(image: imageView.image)
            copy.frame = outer.frame
            copy.cover.frame = inner.frame
            copy.cover.layer.cornerRadius = inner.cornerRadius
            copy.cover.layer.cornerCurve = inner.cornerCurve
            copy.cover.layer.maskedCorners = inner.maskedCorners
            copy.imageView.frame = content.frame
            return copy
        }
    }

    @MainActor
    private final class ReturnMonitor {
        weak var source: UIView?
        let landing: CGRect
        let snapshot: ZoomSnapshot
        // 主运行循环持有已注册的显示链接，转场完成回调负责持有监视器。
        private weak var displayLink: CADisplayLink?
        var deadline: CFTimeInterval = 0
        var fading: ZoomSnapshot?

        init(source: UIView, landing: CGRect, snapshot: ZoomSnapshot) {
            self.source = source
            self.landing = landing
            self.snapshot = snapshot
        }

        isolated deinit { finish() }

        func start(duration: TimeInterval) {
            guard displayLink == nil else { return }
            deadline = CACurrentMediaTime() + duration
            let link = CADisplayLink(target: DisplayLinkTarget(self), selector: #selector(DisplayLinkTarget.tick))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        // CADisplayLink 会强引用 target。弱转发避免显示链接反向持有监视器和转场快照。
        @MainActor
        private final class DisplayLinkTarget: NSObject {
            private weak var monitor: ReturnMonitor?

            init(_ monitor: ReturnMonitor) { self.monitor = monitor }

            @objc func tick(_ link: CADisplayLink) {
                guard let monitor else { link.invalidate(); return }
                monitor.checkSource()
            }
        }

        private func checkSource() {
            guard let container = snapshot.superview else {
                finish()
                return
            }
            if let source, let current = LegacyZoomAnimation.sourceFrames(for: source, in: container, displayed: true),
               !landing.intersection(current.visible).isEmpty { return }
            guard let copy = snapshot.displayedCopy() else { return }
            displayLink?.invalidate()
            displayLink = nil
            fading = copy
            UIView.performWithoutAnimation {
                container.insertSubview(copy, aboveSubview: snapshot)
                snapshot.isHidden = true
            }
            // 导航仍由原动画收尾，淡出只占用这次返回的剩余时间。
            UIView.animate(withDuration: min(0.1, max(0, deadline - CACurrentMediaTime())),
                           delay: 0, options: .curveEaseOut) { copy.alpha = 0 }
        }

        func finish() {
            displayLink?.invalidate()
            displayLink = nil
            fading?.removeFromSuperview()
            fading = nil
        }
    }
}

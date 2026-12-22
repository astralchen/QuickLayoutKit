@testable import QuickLayoutKitUIKit
import UIKit
import XCTest

@MainActor
final class LegacyZoomAnimationTests: XCTestCase {
    @MainActor private final class Scene {
        let host = UIViewController()
        let list = UIViewController()
        let detail = UIViewController()
        let viewport = UIView(frame: CGRect(x: 60, y: 90, width: 90, height: 80))
        let scroll = UIScrollView(frame: CGRect(x: 0, y: -10, width: 70, height: 100))
        let cover = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let window: UIWindow
        var artwork = CGRect(x: 35, y: 120, width: 200, height: 100)
        var completions: [@MainActor (CustomTransitionContext.Outcome) -> Void] = []

        init() throws {
            window = try makeVisibleTestWindow(rootViewController: host)
            let container = host.view!
            for page in [list, detail] {
                page.view.frame = container.bounds
                container.addSubview(page.view)
            }
            viewport.clipsToBounds = true
            list.view.addSubview(viewport)
            viewport.addSubview(scroll)
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.contentSize = CGSize(width: 200, height: 100)
            scroll.contentOffset.x = 50
            scroll.addSubview(cover)
        }

        func animator(for operation: CustomTransitionContext.Operation) -> UIViewPropertyAnimator {
            let entering = operation == .push
            let context = CustomTransitionContext(operation: operation, isInteractive: false,
                fromViewController: entering ? list : detail, toViewController: entering ? detail : list,
                fromView: entering ? list.view : detail.view, toView: entering ? detail.view : list.view,
                containerView: host.view, registerCompletion: { self.completions.append($0) })
            var options = CustomTransition.ZoomOptions()
            options.alignmentRectProvider = { _ in self.artwork }
            return LegacyZoomAnimation(options: options) { _ in self.cover }.makeAnimator(using: context)
        }

        func complete(_ outcome: CustomTransitionContext.Outcome = .completed) {
            completions.forEach { $0(outcome) }
            completions.removeAll()
        }
    }

    func testReturnFadesWhenAncestorHidesOrClipsCover() throws {
        let scene = try Scene()
        defer { scene.window.isHidden = true }
        for change in [{ scene.viewport.isHidden = true }, { scene.viewport.alpha = 0 },
                       { scene.scroll.contentOffset.x = 100 }] {
            change()
            let animator = scene.animator(for: .pop)
            XCTAssertEqual(scene.host.view.subviews.count, 2)
            animator.startAnimation()
            animator.stopAnimation(false)
            animator.finishAnimation(at: .end)
            XCTAssertEqual(scene.detail.view.alpha, 0)
            scene.complete()
            XCTAssertEqual(scene.detail.view.alpha, 1)
            scene.viewport.isHidden = false
            scene.viewport.alpha = 1
        }
    }

    func testBothDirectionsCropWideAndTallArtworkToSameVisibleSlice() throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "减少动态效果启用时使用淡变")
        let scene = try Scene()
        defer { scene.window.isHidden = true }
        // 原封面为 (10, 80, 100, 100)。滚动偏移裁去左侧，外层容器再裁去上下各 10 pt。
        let visible = CGRect(x: 60, y: 90, width: 50, height: 80)
        for size in [CGSize(width: 200, height: 100), CGSize(width: 100, height: 200)] {
            scene.artwork.size = size
            for operation in [CustomTransitionContext.Operation.push, .pop] {
                let animator = scene.animator(for: operation)
                let overlay = try XCTUnwrap(scene.host.view.subviews.last)
                XCTAssertFalse(overlay === scene.detail.view)
                if operation == .pop { finish(animator) }
                XCTAssertTrue(overlay.clipsToBounds)
                XCTAssertEqual(overlay.frame, visible)
                let image = try XCTUnwrap(snapshot(in: overlay))
                let scaleX = image.bounds.width / scene.detail.view.bounds.width
                let scaleY = image.bounds.height / scene.detail.view.bounds.height
                XCTAssertEqual(scaleX, scaleY, accuracy: 0.0001)
                let region = scene.artwork.applying(CGAffineTransform(scaleX: scaleX, y: scaleY))
                let projected = image.convert(region, to: scene.host.view)
                XCTAssertEqual(projected, CGRect(x: 60 - size.width / 2, y: 130 - size.height / 2,
                                                 width: size.width, height: size.height))
                if operation == .push { finish(animator) }
                scene.complete()
                XCTAssertNil(overlay.superview)
                XCTAssertEqual(scene.detail.view.alpha, 1)
            }
        }
    }

    func testReturnFreezesDisplayedCropWhenSourceIsLost() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled)
        let scene = try Scene()
        defer { scene.window.isHidden = true }
        defer { scene.complete() }
        scene.detail.view.layer.cornerRadius = 24
        scene.cover.layer.cornerRadius = 8
        let initialOffset = scene.scroll.contentOffset
        let initialFrame = scene.viewport.frame
        let invalidations: [() -> Void] = [
            { scene.cover.removeFromSuperview() },
            { scene.scroll.contentOffset.x = 150 },
            { scene.viewport.frame.origin.x += 110 }
        ]
        for invalidate in invalidations {
            let animator = scene.animator(for: .pop)
            let moving = try XCTUnwrap(scene.host.view.subviews.last)
            animator.startAnimation()
            let shrinking = await waitForCondition {
                guard let width = moving.layer.presentation()?.frame.width else { return false }
                return width < scene.host.view.bounds.width - 15 && width > 60
            }
            guard shrinking else { return XCTFail("未观察到返回缩放的中间帧") }
            // 固定一个中间帧，逐层比对淡出的起点。这样系统刷新率不会影响坐标断言。
            animator.pauseAnimation()
            invalidate()
            let switched = await waitForCondition { moving.isHidden }
            guard switched else { return XCTFail("来源失效后未切换到淡出") }
            let frozen = try XCTUnwrap(scene.host.view.subviews.last)
            XCTAssertFalse(frozen === moving)
            let movingCover = try XCTUnwrap(moving.subviews.first)
            let frozenCover = try XCTUnwrap(frozen.subviews.first)
            let image = try XCTUnwrap(snapshot(in: frozen))
            let movingImage = try XCTUnwrap(snapshot(in: moving))
            for (old, new) in [(moving, frozen), (movingCover, frozenCover), (movingImage, image)] {
                let displayed = try XCTUnwrap(old.layer.presentation())
                // CALayer 在呈现层和模型层之间转换时会产生亚像素舍入。
                XCTAssertTrue(displayed.frame.approximatelyEquals(new.frame, tolerance: 0.01),
                              "呈现层 \(displayed.frame)，冻结帧 \(new.frame)")
                XCTAssertEqual(displayed.cornerRadius, new.layer.cornerRadius, accuracy: 0.01)
            }
            XCTAssertGreaterThan(frozen.frame.width, 50)
            let crop = image.convert(image.bounds, to: scene.host.view)
            // 来源重新出现也只淡出一次，取景和两层裁剪不能继续向旧终点移动。
            scene.scroll.addSubview(scene.cover)
            scene.scroll.contentOffset = initialOffset
            scene.viewport.frame = initialFrame
            let fading = await waitForCondition {
                guard let opacity = frozen.layer.presentation()?.opacity else { return false }
                return opacity < 0.98 && opacity > 0
            }
            XCTAssertTrue(fading)
            XCTAssertEqual(image.convert(image.bounds, to: scene.host.view), crop)
            XCTAssertTrue(moving.isHidden)
            animator.stopAnimation(false)
            animator.finishAnimation(at: .start)
            scene.complete(.cancelled)
            XCTAssertNil(frozen.superview)
            XCTAssertNil(moving.superview)
            XCTAssertEqual(scene.detail.view.alpha, 1)
        }
    }

    func testReturnReleasesSnapshotWithoutCompletionBeforeNextFrame() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled)
        let scene = try Scene()
        defer { scene.window.isHidden = true }
        let animator = scene.animator(for: .pop)
        animator.startAnimation()
        let ended = await waitForCondition { animator.state == .inactive }
        XCTAssertTrue(ended)

        // 模拟转场上下文提前销毁。不能依赖下一帧检测到快照已移除才释放它。
        weak var moving: UIView?
        autoreleasepool {
            XCTAssertEqual(scene.host.view.subviews.count, 3)
            moving = scene.host.view.subviews.last
            scene.completions.removeAll()
            moving?.removeFromSuperview()
        }
        XCTAssertNil(moving)
    }

    func testReturnKeepsZoomWhileVisibleSourceOverlapsLanding() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled)
        let scene = try Scene()
        defer { scene.window.isHidden = true }
        let animator = scene.animator(for: .pop)
        let moving = try XCTUnwrap(scene.host.view.subviews.last)
        animator.startAnimation()
        scene.scroll.contentOffset.x += 10
        let ended = await waitForCondition { animator.state == .inactive }
        XCTAssertTrue(ended)
        XCTAssertFalse(moving.isHidden)
        XCTAssertTrue(scene.host.view.subviews.last === moving)
        scene.complete()
    }

    private func snapshot(in view: UIView) -> UIImageView? {
        if let image = view as? UIImageView { return image }
        return view.subviews.lazy.compactMap { self.snapshot(in: $0) }.first
    }

    private func finish(_ animator: UIViewPropertyAnimator) {
        animator.startAnimation()
        animator.stopAnimation(false)
        animator.finishAnimation(at: .end)
    }
}

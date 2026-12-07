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

        func complete() {
            completions.forEach { $0(.completed) }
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

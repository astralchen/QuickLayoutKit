@testable import QuickLayoutKitUIKit
import Testing
import UIKit

@MainActor
@Suite(.serialized)
struct CustomTransitionTests {
    private final class Probe: CustomTransitionAnimation {
        var transitionDuration: TimeInterval { 0.08 }
        var operations: [CustomTransitionContext.Operation] = []
        var outcomes: [CustomTransitionContext.Outcome] = []
        func makeAnimator(using context: CustomTransitionContext) -> UIViewPropertyAnimator {
            operations.append(context.operation)
            context.addCompletion { self.outcomes.append($0) }
            return UIViewPropertyAnimator(duration: transitionDuration, curve: .linear) {
                context.contentView.layoutIfNeeded()
            }
        }
    }

    private final class Delegate: NSObject, UINavigationControllerDelegate, UIViewControllerTransitioningDelegate {
        var shown: [UIViewController] = []
        func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
            shown.append(viewController)
        }
    }

    @Test func slideUsesLogicalEdgesAndRestoresContentAfterCancellation() throws {
        let source = UIViewController()
        let destination = UIViewController()
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
        let view = destination.view!
        view.semanticContentAttribute = .forceRightToLeft
        let initial = CGAffineTransform(translationX: 4, y: 8)
        view.transform = initial
        view.alpha = 0.75
        let edges: [(CustomTransition.ReturnInteraction.Edge, CGPoint)] = [
            (.leading, CGPoint(x: 320, y: 0)), (.trailing, CGPoint(x: -320, y: 0)),
            (.top, CGPoint(x: 0, y: -640)), (.bottom, CGPoint(x: 0, y: 640))
        ]
        for (edge, offset) in edges {
            guard case let .custom(animation) = CustomTransition.slide(from: edge).style else {
                Issue.record("Expected a slide animator")
                return
            }
            var completions: [@MainActor (CustomTransitionContext.Outcome) -> Void] = []
            let context = CustomTransitionContext(operation: .present, isInteractive: false,
                fromViewController: source, toViewController: destination, fromView: source.view, toView: view,
                containerView: container, registerCompletion: { completions.append($0) })
            _ = animation.makeAnimator(using: context)
            let delta = UIAccessibility.isReduceMotionEnabled ? .zero : offset
            #expect(view.transform == initial.translatedBy(x: delta.x, y: delta.y))
            #expect(view.alpha == 0)
            completions.forEach { $0(.cancelled) }
            #expect(view.transform == initial)
            #expect(view.alpha == 0.75)
        }
    }

    @Test func navigationUsesOwnerAndForwardsNotifications() async throws {
        let root = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let window = try makeVisibleTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let delegate = Delegate()
        nav.delegate = delegate
        nav.enableCustomPreferredTransitions()
        nav.enableCustomPreferredTransitions()

        let b = UIViewController()
        let c = UIViewController()
        let first = Probe()
        let second = Probe()
        b.customPreferredTransition = .custom(first)
        c.customPreferredTransition = .custom(second)
        nav.pushViewController(b, animated: false)
        // iOS 17 上窗口首次显示尚未结束时，连续 push 可能按非动画方式显示 C。
        try #require(await waitForCondition { delegate.shown.last === b && b.viewIfLoaded?.window === window })
        #expect(first.operations.isEmpty)
        nav.pushViewController(c, animated: true)
        try #require(await waitForCondition { second.outcomes.count == 1 && delegate.shown.last === c })
        nav.popToRootViewController(animated: true)
        #expect(await waitForCondition { second.outcomes.count == 2 && delegate.shown.last === root })
        #expect(second.operations == [.push, .pop])
        #expect(second.outcomes == [.completed, .completed])
        #expect(first.operations.isEmpty)
    }

    @Test func settingAndClearingPreservesExistingOwners() {
        let page = UIViewController()
        let delegate = Delegate()
        page.transitioningDelegate = delegate
        if #available(iOS 18, *) {
            let original = UIViewController.Transition.crossDissolve
            page.preferredTransition = original
            page.customPreferredTransition = .zoom { _ in nil }
            #expect(page.preferredTransition !== original)
            page.customPreferredTransition = nil
            #expect(page.preferredTransition === original)
        }
        page.customPreferredTransition = .custom(Probe())
        #expect(page.transitioningDelegate === delegate)
        page.customPreferredTransition = nil
        #expect(page.transitioningDelegate === delegate)

        page.transitioningDelegate = nil
        page.customPreferredTransition = .custom(Probe())
        weak let owner = page.transitioningDelegate
        #expect(owner != nil)
        page.customPreferredTransition = nil
        #expect(page.transitioningDelegate == nil)
        #expect(owner == nil)
    }

    @Test func fullScreenModalCompletesBothDirections() async throws {
        let presenter = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: presenter)
        defer { window.isHidden = true }
        let modal = UIViewController()
        modal.modalPresentationStyle = .fullScreen
        let probe = Probe()
        modal.customPreferredTransition = .custom(probe, interaction: .screenEdgePan(from: .leading))
        var appeared = false
        presenter.present(modal, animated: true) { appeared = true }
        try #require(await waitForCondition { appeared })
        #expect(probe.operations == [.present])
        #expect(modal.view.window === window)
        #expect(!modal.view.bounds.isEmpty)
        #expect(modal.view.alpha == 1)
        var closed = false
        modal.dismiss(animated: true) { closed = true }
        try #require(await waitForCondition { closed })
        #expect(probe.operations == [.present, .dismiss])
        #expect(probe.outcomes == [.completed, .completed])
    }

    @Test func floatingWindowTemporarilyUsesNativeZoom() async throws {
        guard #available(iOS 18, *) else { return }
        let root = UIViewController()
        let page = UIViewController()
        let probe = Probe()
        let nav = UINavigationController(rootViewController: root)
        let window = try makeVisibleTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        nav.enableCustomPreferredTransitions()
        page.customPreferredTransition = .custom(probe)
        nav.pushViewController(page, animated: false)
        let floating = FloatingWindowController(window: window)
        try #require(await waitForCondition { page.view.window === window })
        try #require(floating.collapse(page, in: nav, contentView: UIView()))
        try #require(await waitForCondition { floating.state == .floating })
        floating.restore()
        try #require(await waitForCondition { floating.state == .idle })
        #expect(nav.topViewController === page)
        #expect(probe.operations.isEmpty)
        nav.popViewController(animated: true)
        #expect(await waitForCondition { probe.outcomes == [.completed] })
        #expect(probe.operations == [.pop])
    }

    @Test(arguments: [true, false]) func legacyZoomResolvesCurrentEndpoint(available: Bool) throws {
        let list = UIViewController()
        let detail = UIViewController()
        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host)
        defer { window.isHidden = true }
        let cover = UIView(frame: CGRect(x: 20, y: 40, width: 60, height: 50))
        list.view.addSubview(cover)
        host.view.addSubview(list.view)
        host.view.addSubview(detail.view)
        list.view.frame = host.view.bounds
        detail.view.frame = host.view.bounds
        try #require(cover.window === window && !host.view.bounds.isEmpty)
        var queried = 0
        var aligned = 0
        var options = CustomTransition.ZoomOptions()
        options.alignmentRectProvider = { context in
            #expect(context.sourceView === cover)
            aligned += 1
            return CGRect(x: 0, y: 50, width: 260, height: 140)
        }
        let zoom = LegacyZoomAnimation(options: options) { context in
            #expect(context.sourceViewController === list)
            #expect(context.zoomedViewController === detail)
            queried += 1
            return available ? cover : nil
        }
        for op in [CustomTransitionContext.Operation.push, .pop] {
            let entering = op == .push
            var finish: [@MainActor (CustomTransitionContext.Outcome) -> Void] = []
            let context = CustomTransitionContext(operation: op, isInteractive: false,
                fromViewController: entering ? list : detail, toViewController: entering ? detail : list,
                fromView: entering ? list.view : detail.view, toView: entering ? detail.view : list.view,
                containerView: host.view, registerCompletion: { finish.append($0) })
            let animator = zoom.makeAnimator(using: context)
            animator.startAnimation()
            animator.stopAnimation(false)
            animator.finishAnimation(at: .end)
            finish.forEach { $0(.completed) }
            #expect(detail.view.alpha == 1)
        }
        #expect(queried == 2)
        #expect(aligned == (available && !UIAccessibility.isReduceMotionEnabled ? 2 : 0))
    }
}

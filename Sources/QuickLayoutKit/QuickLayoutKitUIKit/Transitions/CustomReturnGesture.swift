import UIKit

/// 每次拖动使用独立驱动器，交互结束后由动画完成通知释放。
@MainActor
final class CustomReturnGesture: NSObject, UIGestureRecognizerDelegate {
    private weak var page: UIViewController?
    private let policy: CustomTransition.ReturnInteraction
    private let canReturn: () -> Bool
    private var recognizers: [UIPanGestureRecognizer] = []
    private(set) var driver: UIPercentDrivenInteractiveTransition?
    private var axis = CGVector.zero
    private var travel: CGFloat = 1

    init(page: UIViewController, policy: CustomTransition.ReturnInteraction, canReturn: @escaping () -> Bool) {
        self.page = page
        self.policy = policy
        self.canReturn = canReturn
        super.init()
        switch policy.kind {
        case .edge(let edge):
            let edges: [UIRectEdge]
            switch edge {
            case .leading, .trailing: edges = [.left, .right]
            case .top: edges = [.top]
            case .bottom: edges = [.bottom]
            }
            for edge in edges {
                let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(track))
                pan.edges = edge
                recognizers.append(pan)
            }
        case .pan:
            recognizers.append(UIPanGestureRecognizer(target: self, action: #selector(track)))
        case nil: break
        }
        for recognizer in recognizers {
            recognizer.maximumNumberOfTouches = 1
            recognizer.delegate = self
            page.view.addGestureRecognizer(recognizer)
        }
    }

    func uninstall() {
        for recognizer in recognizers { recognizer.view?.removeGestureRecognizer(recognizer) }
        recognizers.removeAll()
    }

    func reset() { driver = nil }

    private func direction(in view: UIView) -> CGVector {
        let trailing: CGFloat = view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        switch policy.kind {
        case .pan(.up), .edge(.bottom): return CGVector(dx: 0, dy: -1)
        case .pan(.down), .edge(.top): return CGVector(dx: 0, dy: 1)
        case .pan(.leading), .edge(.trailing): return CGVector(dx: -trailing, dy: 0)
        case .pan(.trailing), .edge(.leading): return CGVector(dx: trailing, dy: 0)
        case nil: return .zero
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        policy.acceptsTouch(touch)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let page, let view = pan.view,
              view.window != nil, page.presentedViewController == nil,
              page.transitionCoordinator == nil, driver == nil, canReturn() else { return false }
        let axis = direction(in: view)
        if let edge = pan as? UIScreenEdgePanGestureRecognizer {
            if axis.dx > 0 && edge.edges != .left || axis.dx < 0 && edge.edges != .right { return false }
        }
        let velocity = pan.velocity(in: view)
        let forward = velocity.x * axis.dx + velocity.y * axis.dy
        let sideways = velocity.x * axis.dy - velocity.y * axis.dx
        guard forward > abs(sideways) else { return false }
        return policy.shouldBegin(.init(contentViewController: page, location: pan.location(in: view), velocity: velocity))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard let nav = page?.navigationController else { return false }
        if other === nav.interactivePopGestureRecognizer { return true }
        if #available(iOS 26, *) { return other === nav.interactiveContentPopGestureRecognizer }
        return false
    }

    @objc private func track(_ pan: UIPanGestureRecognizer) {
        guard let page, let view = pan.view else { return }
        let window = view.window
        switch pan.state {
        case .began:
            axis = direction(in: view)
            travel = max(1, axis.dx == 0 ? view.bounds.height : view.bounds.width)
            let interaction = UIPercentDrivenInteractiveTransition()
            interaction.completionCurve = .easeOut
            driver = interaction
            if let nav = page.navigationController, nav.topViewController === page, nav.viewControllers.count > 1 {
                if nav.popViewController(animated: true) == nil { reset() }
            } else {
                page.dismiss(animated: true)
            }
        case .changed, .ended:
            let delta = pan.translation(in: window)
            let fraction = min(1, max(0, (delta.x * axis.dx + delta.y * axis.dy) / travel))
            driver?.update(fraction)
            if pan.state == .ended {
                let velocity = pan.velocity(in: window)
                let projected = fraction + (velocity.x * axis.dx + velocity.y * axis.dy) * 0.18 / travel
                if projected >= 0.5 { driver?.finish() } else { driver?.cancel() }
            }
        case .cancelled, .failed: driver?.cancel()
        default: break
        }
    }
}

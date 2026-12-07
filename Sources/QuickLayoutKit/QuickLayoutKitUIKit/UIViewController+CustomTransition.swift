import UIKit

@MainActor private var transitionBindingKey: UInt8 = 0
@MainActor private var navigationTransitionKey: UInt8 = 0

@MainActor
public extension UIViewController {
    /// 当前页面的转场偏好。模态使用全屏呈现，导航由容器启用一次。
    /// 清空时还原框架接管的系统偏好和代理；业务闭包应弱引用其拥有者。
    var customPreferredTransition: CustomTransition? {
        get { customTransitionBinding?.configuration }
        set {
            if let binding = customTransitionBinding {
                binding.configure(newValue)
            } else if let newValue {
                let binding = CustomTransitionBinding(page: self)
                objc_setAssociatedObject(self, &transitionBindingKey, binding, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                binding.configure(newValue)
            }
        }
    }
}

@MainActor
private extension UIViewController {
    var customTransitionBinding: CustomTransitionBinding? {
        objc_getAssociatedObject(self, &transitionBindingKey) as? CustomTransitionBinding
    }
}

@MainActor
public extension UINavigationController {
    /// 在导航代理设置完毕后调用。可重复调用，原代理继续接收导航通知和未接管的动画请求。
    func enableCustomPreferredTransitions() {
        let bridge: CustomNavigationTransitions
        if let existing = objc_getAssociatedObject(self, &navigationTransitionKey) as? CustomNavigationTransitions {
            bridge = existing
        } else {
            bridge = CustomNavigationTransitions()
            objc_setAssociatedObject(self, &navigationTransitionKey, bridge, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        guard delegate !== bridge else { return }
        bridge.forwarded = delegate
        delegate = bridge
    }
}

@MainActor
private final class CustomNavigationTransitions: NSObject, UINavigationControllerDelegate {
    nonisolated(unsafe) weak var forwarded: (any UINavigationControllerDelegate)?

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || forwarded?.responds(to: selector) == true
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        if forwarded?.responds(to: selector) == true { return forwarded }
        return super.forwardingTarget(for: selector)
    }

    func navigationController(_ nav: UINavigationController, animationControllerFor operation: UINavigationController.Operation,
                              from fromVC: UIViewController, to toVC: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        if operation == .push || operation == .pop {
            let owner = operation == .push ? toVC : fromVC
            if let binding = owner.customTransitionBinding {
                if let animator = binding.animator(for: operation == .push ? .push : .pop) { return animator }
                if binding.usesNativeZoom { return nil }
            }
        }
        return forwarded?.navigationController?(nav, animationControllerFor: operation, from: fromVC, to: toVC)
    }

    func navigationController(_ nav: UINavigationController, interactionControllerFor animator: any UIViewControllerAnimatedTransitioning)
        -> (any UIViewControllerInteractiveTransitioning)? {
        if let animator = animator as? CustomTransitionAnimator { return animator.driver }
        return forwarded?.navigationController?(nav, interactionControllerFor: animator)
    }
}

@MainActor
private final class CustomTransitionBinding: NSObject, UIViewControllerTransitioningDelegate {
    weak var page: UIViewController?
    private(set) var configuration: CustomTransition?
    private var gestures: CustomReturnGesture?
    private var active = false
    private var needsInstallation = false
    private var nativeRestore: (() -> Void)?
    private(set) var usesNativeZoom = false

    init(page: UIViewController) { self.page = page }

    func configure(_ configuration: CustomTransition?) {
        self.configuration = configuration
        if active { needsInstallation = true } else { install() }
    }

    private func install() {
        guard let page else { return }
        gestures?.uninstall()
        gestures = nil
        nativeRestore?()
        nativeRestore = nil
        usesNativeZoom = false
        if page.transitioningDelegate === self { page.transitioningDelegate = nil }
        guard let configuration else {
            objc_setAssociatedObject(page, &transitionBindingKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return
        }

        if #available(iOS 18, *) {
            let original = page.preferredTransition
            let installed: UIViewController.Transition?
            switch configuration.style {
            case let .zoom(options, source):
                let nativeOptions = UIViewController.Transition.ZoomOptions()
                if let align = options.alignmentRectProvider {
                    nativeOptions.alignmentRectProvider = { align(.init(sourceView: $0.sourceView, zoomedViewController: $0.zoomedViewController)) }
                }
                installed = .zoom(options: nativeOptions, sourceViewProvider: {
                    source(.init(sourceViewController: $0.sourceViewController, zoomedViewController: $0.zoomedViewController))
                })
                usesNativeZoom = true
            case .custom:
                installed = nil
            }
            page.preferredTransition = installed
            nativeRestore = { [weak page] in
                if page?.preferredTransition === installed { page?.preferredTransition = original }
            }
            if usesNativeZoom { return }
        }

        if page.transitioningDelegate == nil { page.transitioningDelegate = self }
        if configuration.interaction.kind != nil {
            gestures = CustomReturnGesture(page: page, policy: configuration.interaction, canReturn: { [weak self] in
                guard let self, let page = self.page, !self.active else { return false }
                if let nav = page.navigationController, nav.topViewController === page, nav.viewControllers.count > 1 {
                    return nav.delegate is CustomNavigationTransitions && self.canAnimate
                }
                return page.presentingViewController != nil && page.transitioningDelegate === self && self.canAnimate
            })
        }
    }

    private var canAnimate: Bool {
        if #available(iOS 18, *), page?.preferredTransition != nil { return false }
        return configuration != nil
    }

    func animator(for operation: CustomTransitionContext.Operation) -> CustomTransitionAnimator? {
        guard canAnimate, let configuration else { return nil }
        let animation: any CustomTransitionAnimation
        switch configuration.style {
        case let .custom(custom): animation = custom
        case let .zoom(options, source): animation = LegacyZoomAnimation(options: options, source: source)
        }
        active = true
        let driver = operation == .pop || operation == .dismiss ? gestures?.driver : nil
        return CustomTransitionAnimator(animation, operation: operation, driver: driver) { [weak self] in
            guard let self else { return }
            self.active = false
            self.gestures?.reset()
            if self.needsInstallation {
                self.needsInstallation = false
                self.install()
            }
        }
    }

    func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                             source: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        animator(for: .present)
    }

    func animationController(forDismissed dismissed: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        animator(for: .dismiss)
    }

    func interactionControllerForDismissal(using animator: any UIViewControllerAnimatedTransitioning)
        -> (any UIViewControllerInteractiveTransitioning)? {
        (animator as? CustomTransitionAnimator)?.driver
    }
}

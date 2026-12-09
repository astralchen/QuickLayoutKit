import UIKit

/// 页面或容器的方向声明。nil 继承宿主；.all 明确允许所有方向。
@MainActor
public protocol InterfaceOrientationPolicyProviding: AnyObject {
    var interfaceOrientationPolicy: UIInterfaceOrientationMask? { get }
}

/// 指定代表这个容器的直接子控制器。返回 nil 时使用容器自身的策略。
@MainActor
public protocol InterfaceOrientationPolicyContainer: AnyObject {
    var childForInterfaceOrientationPolicy: UIViewController? { get }
}

public extension UIViewController {
    /// 沿当前容器层级查询。子页面的显式声明优先，未声明时逐层回退。
    /// 在窗口根或全屏模态的 supportedInterfaceOrientations 中使用
    /// `resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations`。
    /// 已有 UIKit 方向重写的页面可通过 InterfaceOrientationPolicyProviding 暴露同一策略。
    var resolvedInterfaceOrientationPolicy: UIInterfaceOrientationMask? {
        let child: UIViewController?
        switch self {
        case let container as any InterfaceOrientationPolicyContainer:
            child = container.childForInterfaceOrientationPolicy
        case let tabs as UITabBarController:
            child = tabs.selectedViewController
        case let navigation as UINavigationController:
            child = navigation.topViewController
        case let split as UISplitViewController:
            // 折叠时 UIKit 将当前列组合为一个可导航的栈。展开时由宿主选择代表列。
            child = split.isCollapsed ? split.viewControllers.last : nil
        default:
            child = nil
        }
        if let policy = child?.resolvedInterfaceOrientationPolicy { return policy }
        guard let policy = (self as? any InterfaceOrientationPolicyProviding)?.interfaceOrientationPolicy,
              !policy.isEmpty else { return nil }
        return policy
    }

    /// 方向声明或当前子页面发生变化时，通知包含它的控制器和来源窗口重新查询。
    func invalidateInterfaceOrientationPolicy() {
        invalidateInterfaceOrientationPolicy(in: viewIfLoaded?.window)
    }

    internal func invalidateInterfaceOrientationPolicy(in window: UIWindow?) {
        if #available(iOS 16, *) {
            let root = window?.rootViewController
            var controller: UIViewController? = self
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                if current === root { return }
                controller = current.parent
            }
            root?.setNeedsUpdateOfSupportedInterfaceOrientations()
        } else {
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

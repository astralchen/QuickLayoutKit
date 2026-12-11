import UIKit

@MainActor
extension UIViewController {
    /// 当前视图控制器作为下层侧栏呈现时使用的呈现控制器。
    @objc open var sidebarPresentationController: SidebarPresentationController? {
        presentationController as? SidebarPresentationController
    }

    /// 从指定边缘展开全高侧栏。由来源所属的最外层容器呈现，使导航栏和标签栏随主页一起移动。
    ///
    /// 来源须已加入窗口。来源或其祖先已有呈现内容，或目标已属于其他容器时，直接返回。
    /// 配置闭包在转场开始前调用，完成闭包在目标的 `viewDidAppear(_:)` 之后执行。
    public func presentSidebar(_ viewController: UIViewController, from edge: SidebarPresentationController.Edge = .leading,
                               animated: Bool = true,
                               configure: @escaping @MainActor (SidebarPresentationController) -> Void = { _ in },
                               completion: (() -> Void)? = nil) {
        SidebarTransition(source: self, edge: edge, configure: configure)
            .present(viewController, animated: animated, completion: completion)
    }

    /// 安装从指定边缘向内拖动以展开侧栏的手势。调用者需持有返回的交互对象。
    ///
    /// 手势与主动呈现共用同一内容工厂和配置。`.leading` 边缘上的导航返回手势优先。
    public func installSidebarPresentationInteraction(
        from edge: SidebarPresentationController.Edge = .leading,
        makeViewController: @escaping @MainActor () -> UIViewController,
        configure: @escaping @MainActor (SidebarPresentationController) -> Void = { _ in }
    ) -> SidebarPresentationInteraction {
        SidebarPresentationInteraction(source: self, edge: edge, makeViewController: makeViewController, configure: configure)
    }
}

/// 管理边缘手势，并允许使用同一配置主动展开侧栏。
@MainActor
public final class SidebarPresentationInteraction: NSObject, UIGestureRecognizerDelegate {
    private weak var source: UIViewController?
    private let edge: SidebarPresentationController.Edge
    private let makeViewController: @MainActor () -> UIViewController
    private let configure: @MainActor (SidebarPresentationController) -> Void
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
    private weak var active: SidebarTransition?

    /// 是否启用已安装的手势。手势停用时仍可调用 `present(animated:completion:)`。
    public var isEnabled = true {
        didSet { pan.isEnabled = isEnabled }
    }

    /// 从来源视图边缘向内可开始拖动的距离。默认在 iPhone 上为 24 pt，在 iPad 上为 44 pt。
    ///
    /// 设为 `nil` 使用设备默认值。有限值限制在零和来源视图宽度的一半之间。
    public var edgeActivationWidth: CGFloat?

    fileprivate init(source: UIViewController, edge: SidebarPresentationController.Edge,
                     makeViewController: @escaping @MainActor () -> UIViewController,
                     configure: @escaping @MainActor (SidebarPresentationController) -> Void) {
        self.source = source
        self.edge = edge
        self.makeViewController = makeViewController
        self.configure = configure
        super.init()
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        source.view.addGestureRecognizer(pan)
    }

    isolated deinit { uninstall() }

    /// 移除已安装的手势。释放交互对象时也会移除手势。
    public func uninstall() {
        pan.isEnabled = false
        pan.view?.removeGestureRecognizer(pan)
    }

    /// 使用安装交互时提供的内容工厂和配置主动展开侧栏。
    public func present(animated: Bool = true, completion: (() -> Void)? = nil) {
        start(animated: animated, direction: nil, completion: completion)
    }

    private func start(animated: Bool, direction: CGFloat?, completion: (() -> Void)?) {
        guard let source, SidebarTransition.host(for: source) != nil else { return }
        let transition = SidebarTransition(source: source, edge: edge, configure: configure)
        if let direction { transition.beginInteraction(direction: direction) }
        active = transition
        transition.present(makeViewController(), animated: animated, completion: completion)
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        if pan.state == .began, let view = pan.view {
            start(animated: true, direction: edge.isRight(in: view) ? -1 : 1, completion: nil)
        } else {
            active?.track(pan)
        }
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let view = pan.view else { return false }
        let x = touch.location(in: view).x
        let distance = edge.isRight(in: view) ? view.bounds.maxX - x : x - view.bounds.minX
        let defaultWidth: CGFloat = view.traitCollection.userInterfaceIdiom == .pad ? 44 : 24
        let requestedWidth = edgeActivationWidth ?? defaultWidth
        let width = min(view.bounds.width / 2, requestedWidth.isFinite ? max(0, requestedWidth) : defaultWidth)
        return distance >= 0 && distance <= width
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let source, SidebarTransition.host(for: source) != nil, let view = pan.view else { return false }
        let velocity = pan.velocity(in: view)
        return abs(velocity.x) > abs(velocity.y) && (edge.isRight(in: view) ? -velocity.x : velocity.x) > 0
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                  shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        guard edge == .leading, other.isEnabled, let navigation = source?.navigationController else { return false }
        if #available(iOS 26.0, *), other === navigation.interactiveContentPopGestureRecognizer { return true }
        return other === navigation.interactivePopGestureRecognizer
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                  shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === pan && (other.view as? UIScrollView)?.panGestureRecognizer === other
    }
}

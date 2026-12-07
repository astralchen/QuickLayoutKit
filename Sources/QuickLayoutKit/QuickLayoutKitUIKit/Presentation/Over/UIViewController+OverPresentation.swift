import UIKit

@MainActor
extension UIViewController {
    /// 当前视图控制器作为侧栏呈现时使用的呈现控制器。
    ///
    /// 当前的 `presentationController` 为其他类型或为 `nil` 时，返回 `nil`。
    @objc open var overPresentationController: OverPresentationController? {
        presentationController as? OverPresentationController
    }

    /// 从指定的水平边缘以全高侧栏呈现视图控制器。
    ///
    /// 由调用方所属的最外层容器发起呈现。该容器已有被呈现的视图控制器，或目标已被呈现时，直接返回。
    ///
    /// - Parameters:
    ///   - viewController: 要呈现的视图控制器。
    ///   - edge: 相对于调用方视图布局方向的水平逻辑边缘。默认值为 `.trailing`。
    ///   - animated: 是否以动画呈现侧栏。默认值为 `true`。
    ///   - configure: 在呈现控制器创建后、转场开始前调用的配置闭包。
    ///   - completion: 目标视图控制器的 `viewDidAppear(_:)` 执行后调用的闭包。
    public func presentOver(_ viewController: UIViewController, from edge: OverPresentationController.Edge = .trailing,
                     animated: Bool = true, configure: @escaping @MainActor (OverPresentationController) -> Void = { _ in },
                     completion: (() -> Void)? = nil) {
        OverTransition(source: self, edge: edge, configure: configure)
            .present(viewController, animated: animated, completion: completion)
    }

    /// 安装从水平边缘向内拖动以交互式呈现侧栏的手势。
    ///
    /// 此方法会按需加载调用方的视图。持有返回的交互对象，以保持手势有效。
    ///
    /// - Parameters:
    ///   - edge: 相对于调用方视图布局方向的水平逻辑边缘。默认值为 `.trailing`。
    ///   - makeViewController: 每次发起呈现时返回目标视图控制器的闭包。
    ///   - configure: 在呈现控制器创建后、转场开始前调用的配置闭包。
    /// - Returns: 用于启用、停用或移除手势的交互对象。
    public func installOverPresentationInteraction(
        from edge: OverPresentationController.Edge = .trailing,
        makeViewController: @escaping @MainActor () -> UIViewController,
        configure: @escaping @MainActor (OverPresentationController) -> Void = { _ in }
    ) -> OverPresentationInteraction {
        OverPresentationInteraction(source: self, edge: edge, makeViewController: makeViewController, configure: configure)
    }
}

/// 管理侧栏的边缘呈现手势，并提供使用同一配置主动呈现侧栏的方法。
@MainActor
public final class OverPresentationInteraction: NSObject, UIGestureRecognizerDelegate {
    private weak var source: UIViewController?
    private let edge: OverPresentationController.Edge
    private let makeViewController: @MainActor () -> UIViewController
    private let configure: @MainActor (OverPresentationController) -> Void
    private var recognizers: [UIScreenEdgePanGestureRecognizer] = []
    private weak var active: OverTransition?

    /// 是否启用已安装的边缘手势。默认值为 `true`。
    public var isEnabled = true {
        didSet { recognizers.forEach { $0.isEnabled = isEnabled } }
    }

    fileprivate init(source: UIViewController, edge: OverPresentationController.Edge,
                     makeViewController: @escaping @MainActor () -> UIViewController,
                     configure: @escaping @MainActor (OverPresentationController) -> Void) {
        self.source = source
        self.edge = edge
        self.makeViewController = makeViewController
        self.configure = configure
        super.init()
        // 手势开始时按当前布局方向选择物理边缘，以响应布局方向的变化。
        for side: UIRectEdge in [.left, .right] {
            let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(drag(_:)))
            pan.edges = side
            pan.delegate = self
            source.view.addGestureRecognizer(pan)
            recognizers.append(pan)
        }
    }

    isolated deinit { uninstall() }

    /// 从来源视图移除边缘手势识别器。
    ///
    /// 如需暂时停用手势，设置 `isEnabled`。释放交互对象也会移除手势。
    public func uninstall() {
        for pan in recognizers {
            pan.isEnabled = false
            pan.view?.removeGestureRecognizer(pan)
        }
        recognizers.removeAll()
    }

    /// 使用安装交互时提供的配置主动呈现侧栏。
    ///
    /// 来源视图须已加入窗口，且来源视图控制器及其父控制器须处于可呈现状态。
    /// 即使边缘手势已停用或移除，也可调用此方法。
    ///
    /// - Parameters:
    ///   - animated: 是否以动画呈现侧栏。默认值为 `true`。
    ///   - completion: 目标视图控制器的 `viewDidAppear(_:)` 执行后调用的闭包。
    public func present(animated: Bool = true, completion: (() -> Void)? = nil) {
        start(animated: animated, sign: nil, completion: completion)
    }

    private var canPresent: Bool {
        guard let source, source.viewIfLoaded?.window != nil else { return false }
        var current: UIViewController? = source
        while let controller = current {
            if controller.presentedViewController != nil || controller.isBeingDismissed { return false }
            current = controller.parent
        }
        return true
    }

    private func start(animated: Bool, sign: CGFloat?, completion: (() -> Void)?) {
        guard canPresent, let source else { return }
        let transition = OverTransition(source: source, edge: edge, configure: configure)
        if let sign { transition.beginInteraction(sign: sign) }
        active = transition
        transition.present(makeViewController(), animated: animated, completion: completion)
    }

    @objc private func drag(_ pan: UIScreenEdgePanGestureRecognizer) {
        if pan.state == .began {
            start(animated: true, sign: pan.edges == .right ? -1 : 1, completion: nil)
        } else {
            active?.track(pan)
        }
    }

    /// 在来源可发起呈现且手势来自当前布局方向所对应的边缘时，允许手势开始。
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIScreenEdgePanGestureRecognizer, let view = pan.view else { return false }
        return canPresent && (pan.edges == .right) == edge.isRight(in: view)
    }

    /// 从 `.leading` 边缘打开侧栏时，优先处理导航控制器的交互式返回手势。
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                  shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        guard edge == .leading, let navigation = source?.navigationController else { return false }
        if #available(iOS 26.0, *), other === navigation.interactiveContentPopGestureRecognizer { return true }
        return other === navigation.interactivePopGestureRecognizer
    }
}

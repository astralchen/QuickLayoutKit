import UIKit

/// 接收浮窗转场和拖动事件。
@MainActor
public protocol FloatingWindowControllerDelegate: AnyObject {
    /// 状态已更新。代理可通过 controller.state 同步读取新状态。
    func floatingWindowController(_ controller: FloatingWindowController, didChangeStateFrom oldState: FloatingWindowController.State,
                                  to newState: FloatingWindowController.State)

    /// 已接受显示请求，状态为 `.collapsingToFloatingWindow`，即将移出原页面。
    func floatingWindowController(_ controller: FloatingWindowController, willShowFloatingWindowFor page: UIViewController)

    /// 导航收起已取消，原页面仍在栈中。控制器已回到 `.idle`。
    func floatingWindowController(_ controller: FloatingWindowController, didCancelCollapseOf page: UIViewController)

    /// 即将尝试重新挂载原页面，状态为 `.restoring`。宿主仍可拒绝本次恢复。
    func floatingWindowController(_ controller: FloatingWindowController, willRestore page: UIViewController)

    /// 拖动开始时发送卡片在窗口中的起始位置。
    func floatingWindowController(_ controller: FloatingWindowController, didBeginDragging page: UIViewController, frameInWindow: CGRect)

    /// 每次拖动手势更新位置后调用，提供应用布局约束后的卡片矩形，坐标系为绑定的窗口。
    func floatingWindowController(_ controller: FloatingWindowController, didDrag page: UIViewController, frameInWindow: CGRect)

    /// 拖动结束时发送停靠或回弹前的卡片位置与结束原因。
    func floatingWindowController(_ controller: FloatingWindowController, didEndDragging page: UIViewController,
                                  frameInWindow: CGRect, reason: FloatingWindowController.DragEndReason)

    /// 停靠完成后发送当前形态在绑定窗口中的矩形。贴边收起时为把手的范围，展开时为完整浮窗的范围。
    func floatingWindowController(_ controller: FloatingWindowController, didDock page: UIViewController,
                                  frameInWindow: CGRect, isCollapsedToEdge: Bool)

    /// 浮窗已显示并可交互，控制器状态为 `.floating`。
    func floatingWindowController(_ controller: FloatingWindowController, didShowFloatingWindowFor page: UIViewController)

    /// 原页面已恢复，浮窗已移除，控制器状态为 `.idle`。
    func floatingWindowController(_ controller: FloatingWindowController, didRestore page: UIViewController)

    /// 浮窗已移除，状态为 `.idle`。此事件在宿主的 onClose 闭包之前发送。
    func floatingWindowController(_ controller: FloatingWindowController, didClose page: UIViewController)

    /// 本次恢复失败。宿主拒绝、导航条件暂未满足或导航取消时可重试，其余原因表示控制器已清理浮窗。
    func floatingWindowController(_ controller: FloatingWindowController, didFailToRestore page: UIViewController,
                                  reason: FloatingWindowController.RestoreFailureReason)
}

public extension FloatingWindowControllerDelegate {
    func floatingWindowController(_ controller: FloatingWindowController, didChangeStateFrom oldState: FloatingWindowController.State,
                                  to newState: FloatingWindowController.State) {}

    func floatingWindowController(_ controller: FloatingWindowController, willShowFloatingWindowFor page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, didCancelCollapseOf page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, willRestore page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, didBeginDragging page: UIViewController, frameInWindow: CGRect) {}

    func floatingWindowController(_ controller: FloatingWindowController, didDrag page: UIViewController, frameInWindow: CGRect) {}

    func floatingWindowController(_ controller: FloatingWindowController, didEndDragging page: UIViewController,
                                  frameInWindow: CGRect, reason: FloatingWindowController.DragEndReason) {}

    func floatingWindowController(_ controller: FloatingWindowController, didDock page: UIViewController,
                                  frameInWindow: CGRect, isCollapsedToEdge: Bool) {}

    func floatingWindowController(_ controller: FloatingWindowController, didShowFloatingWindowFor page: UIViewController) {}
    func floatingWindowController(_ controller: FloatingWindowController, didRestore page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, didClose page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, didFailToRestore page: UIViewController,
                                  reason: FloatingWindowController.RestoreFailureReason) {}
}

/// 在指定窗口中将页面收起为可拖动的浮窗，并管理恢复和关闭转场。
///
/// 浮窗显示期间，宿主应持有此控制器。控制器保留原页面，宿主负责在回调中更新导航层级，
/// 并在关闭浮窗时清理页面关联的资源。
/// 卡片内容控制器的外观回调使用本次可见性切换实际执行的动画标记。贴边后直接恢复原页面时，
/// 内容已经消失，因此不会重复发送消失回调。
@MainActor
public final class FloatingWindowController: NSObject {
    /// 拖动手势的结束方式。
    public enum DragEndReason: Equatable, Sendable {
        /// 用户正常松手。
        case released
        /// 手势被取消，或当前拖动因关闭或恢复浮窗而中断。
        case cancelled
    }

    /// 已显示的浮窗无法恢复原页面的原因。
    public enum RestoreFailureReason: Equatable, Sendable {
        /// 宿主的恢复或准备回调返回 false，浮窗继续显示。
        case hostDeclined
        /// 当前没有可用的导航栈，或页面暂时无法推入目标栈。浮窗保留，可稍后重试。
        case navigationUnavailable
        /// UIKit 取消了恢复转场，浮窗继续显示。
        case navigationCancelled
        /// 控制器绑定的窗口已经释放。
        case windowUnavailable
        /// 恢复目标视图未加载。
        case targetViewUnavailable
        /// 恢复目标视图未挂载到控制器绑定的窗口。
        case targetNotInWindow
        /// 恢复目标视图的 bounds 为空。
        case targetBoundsEmpty
    }

    /// 浮窗当前所处的展示阶段。
    public enum State: Sendable {
        /// 控制器空闲，可以接收页面收起请求。
        case idle
        /// 正在从来源页面过渡到浮窗。
        case collapsingToFloatingWindow
        /// 完整小窗已显示。
        case floating
        /// 正在向当前停靠侧收起。
        case collapsingToEdge
        /// 仅显示可点按的边缘把手。
        case collapsedToEdge
        /// 正在从边缘把手展开为小窗。
        case expandingFromEdge
        /// 正在将浮窗恢复为原页面。
        case restoring
        /// 正在移除浮窗，完成后调用宿主的关闭回调。
        case closing
    }

    /// 浮窗在拖动结束时使用的停靠方式。
    public enum Docking: Sendable {
        /// 将整张卡片停靠在安全区内的可用边缘。
        case visible
        /// 允许向窗口左右边缘外拖动，将卡片收起为可点按的把手。
        case allowsEdgeCollapse
    }

    /// 控制器测量浮窗内容时提供的布局环境。
    public struct ContentSizeContext {
        /// 当前候选停靠区域可容纳的最大尺寸，单位为点。
        ///
        /// 该尺寸已经扣除安全区边距，并避开活动折叠带和摄像头等遮挡。
        public let maximumContentSize: CGSize
        /// 浮窗所在视图的特征集合，可用于按尺寸类别或动态字体大小测量内容。
        public let traitCollection: UITraitCollection
    }

    /// 根据候选停靠区域和视图特征返回期望尺寸的闭包。控制器在主线程上调用此闭包。
    public typealias ContentSizeProvider = @MainActor @Sendable (ContentSizeContext) -> CGSize

    /// 没有手动停靠记录时使用的初始位置，水平方向随界面语言镜像。
    public struct DockingPosition: Sendable {
        public enum Edge: Sendable {
            case leading, trailing
        }

        public let edge: Edge
        /// 在卡片可移动高度内的比例。0 为顶部，1 为底部。
        public let verticalFraction: CGFloat

        public init(edge: Edge = .trailing, verticalFraction: CGFloat = 0.2) {
            self.edge = edge
            self.verticalFraction = verticalFraction.isFinite ? min(1, max(0, verticalFraction)) : 0.2
        }
    }

    /// 一次浮窗展示所使用的内容尺寸、停靠方式和辅助功能设置。
    public struct Configuration: Sendable {
        /// 卡片的首选尺寸，单位为点。默认值为 104 × 144 点。
        ///
        /// 控制器根据停靠区域约束最终尺寸。空间充足时，宽和高至少各为 44 点。
        /// 若首选尺寸的任一维度无效，则使用默认尺寸。
        public var preferredContentSize = CGSize(width: 104, height: 144)

        /// 浮窗卡片圆角，单位为点，默认 14。iOS 26 起用作各角的同心圆角最小值，
        /// 更早系统用作固定半径。支持 0。负数和非有限值在展示时回退到默认值。
        public var cornerRadius: CGFloat = 14

        /// 根据当前布局环境测量卡片内容的闭包。默认值为 `nil`，表示使用首选尺寸。
        ///
        /// 同一轮测量会复用相同可用尺寸的结果。闭包返回的宽或高为非正数或非有限值时，
        /// 控制器回退到首选尺寸。闭包依赖的外部内容变化后，调用 ``FloatingWindowController/invalidateContentSize()``。
        public var contentSizeProvider: ContentSizeProvider?

        /// 未设置时自动停靠在尾侧、距顶部约 20% 的可移动高度处。
        public var initialDockingPosition: DockingPosition?

        /// 松手后浮窗的停靠方式。默认值为 `.visible`。
        public var docking: Docking = .visible

        /// 辅助技术用于描述恢复按钮的本地化标签。值为 `nil` 时使用组件提供的“返回页面”文案。
        public var restoreAccessibilityLabel: String?

        /// 关闭按钮的本地化标签。默认使用“关闭浮窗”。宿主可提供具体动作，例如“离开房间”。
        public var closeAccessibilityLabel: String?

        /// 创建使用默认尺寸、圆角和停靠方式的浮窗配置。
        public init() {}
    }

    /// 接收浮窗转场和拖动事件的代理。
    public weak var delegate: (any FloatingWindowControllerDelegate)?

    /// 当前展示状态。初始值为 `.idle`。
    public private(set) var state: State = .idle {
        didSet {
            if state != oldValue { delegate?.floatingWindowController(self, didChangeStateFrom: oldValue, to: state) }
        }
    }

    private var isDockedOrDocking: Bool {
        switch state {
        case .floating, .collapsedToEdge, .collapsingToEdge, .expandingFromEdge: true
        default: false
        }
    }

    private weak var window: UIWindow?
    private let overlay = FloatingWindowOverlay()
    private let usesSeparateWindow: Bool
    private var dockingWindow: FloatingWindowDockingWindow?
    // 卡片是容器的根视图，在系统 Zoom 和独立窗口之间移动时，内容控制器始终属于同一个容器。
    private var cardHost: FloatingWindowCardHost?
    private var card: FloatingWindowCardView?
    private var session: Session?
    private var configuration = Configuration()
    private var transition: UIViewPropertyAnimator?
    private var snap: UIViewPropertyAnimator?
    private var outgoingFace: UIView?
    private var placement = FloatingWindowPlacement()
    // 恢复被宿主拒绝或导航取消时，回到发起恢复的显示形态。
    private var restoringFromEdge = false
    private var showsEdgeHandle: Bool {
        state == .collapsedToEdge || state == .collapsingToEdge || (state == .restoring && restoringFromEdge)
    }
    private let positionStorageKey: String?
    private var manualPlacement: FloatingWindowPlacement?
    private var isDragging = false
    private var dragOrigin = CGPoint.zero
    private var measurements: [(maximum: CGSize, preferred: CGSize)] = []

    /// 点开浮窗时选择导航栈。宿主可在弹层展示完成后回传目标，传入 nil 会保留浮窗。
    public typealias RestoreNavigationController = @MainActor (@escaping @MainActor (UINavigationController?) -> Void) -> Void

    @MainActor private struct NavigationHost {
        weak var controller: UINavigationController?
        let prepare: () -> Bool
        let destination: RestoreNavigationController?
    }

    private var navigationHost: NavigationHost?
    private var pendingCloseAnimated: Bool?

    private struct Session {
        let page: UIViewController
        weak var source: UIView?
        // 指定过的子视图可能在恢复之前释放。此时根视图提供快照，转场使用无来源回退。
        let hasCustomSource: Bool
        let attach: (UIViewController) -> Bool
        let close: (UIViewController) -> Void
    }

    /// 创建绑定到指定窗口的浮窗控制器。
    ///
    /// - Parameter window: 承载浮窗和转场的窗口。控制器弱引用此窗口。
    /// - Parameter positionStorageKey: 指定后跨控制器和应用启动保存手动停靠位置。
    /// - Parameter usesSeparateWindow: 停靠时在同一场景的透明窗口显示卡片，覆盖后来展示的业务弹层。
    public init(window: UIWindow, positionStorageKey: String? = nil, usesSeparateWindow: Bool = false) {
        self.positionStorageKey = positionStorageKey
        self.usesSeparateWindow = usesSeparateWindow
        self.window = window
        super.init()
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.geometryDidChange = { [weak self] interruptsTransition in
            self?.geometryChanged(interruptsTransition: interruptsTransition)
        }
    }

    isolated deinit {
        cardHost?.unmount(animated: false)
        card?.removeFromSuperview()
        overlay.removeFromSuperview()
        dockingWindow?.isHidden = true
    }

    private enum CardContent {
        case view(UIView?)
        case controller(UIViewController)

        @MainActor func canMount(for page: UIViewController) -> Bool {
            guard case let .controller(child) = self else { return true }
            return child !== page && child.parent == nil && child.presentingViewController == nil
                && child.presentedViewController == nil && child.viewIfLoaded?.superview == nil
                && child.viewIfLoaded?.window == nil
        }
    }

    /// 将页面收起为浮窗，并在恢复或关闭时将原页面交回宿主。
    ///
    /// 控制器先捕获来源视图的快照，再调用 `onCollapse`。宿主应在收起为浮窗和恢复回调中
    /// 同步更新导航层级，并关闭宿主自身的导航动画，由浮窗控制器完成视觉转场。
    ///
    /// - Parameters:
    ///   - page: 要收起为浮窗的页面。控制器在展示期间持有此实例。
    ///   - sourceView: 快照和缩放转场使用的视图。传入 `nil` 时使用页面已加载的根视图。
    ///     已滚出屏幕或隐藏的视图仍提供缩放位置。指定的视图脱离窗口后，改用页面快照在中心缩放并淡入淡出。
    ///   - contentView: 显示在浮窗中的自定义视图。传入 `nil` 时显示来源视图的静态快照。
    ///   - configuration: 本次展示的尺寸、停靠方式和辅助功能设置。
    ///   - animated: 是否使用动画收起页面。默认值为 `true`。
    ///   - onCollapse: 快照完成后、收起转场开始前调用。宿主在此处从可见层级移出页面。
    ///   - onRestore: 恢复转场前调用。宿主将传入的原页面装回窗口后返回 `true`。
    ///     返回 `false` 时，浮窗继续显示。
    ///   - onClose: 关闭浮窗并清理展示状态后调用，参数为原页面。宿主可在此结束关联的会话。
    /// - Returns: 控制器接受展示请求时返回 `true`。控制器正忙、窗口已释放、
    ///   来源视图尚未加载、位于其他窗口或没有可用尺寸时返回 `false`。
    @discardableResult
    public func collapseToFloatingWindow(_ page: UIViewController, sourceView: UIView? = nil, contentView: UIView? = nil,
                                         configuration: Configuration = .init(), animated: Bool = true,
                                         onCollapse: () -> Void, onRestore: @escaping (UIViewController) -> Bool,
                                         onClose: @escaping (UIViewController) -> Void) -> Bool {
        collapseToFloatingWindow(page, sourceView: sourceView, content: .view(contentView), configuration: configuration,
                                 animated: animated, onCollapse: onCollapse, onRestore: onRestore, onClose: onClose)
    }

    /// 使用独立的子控制器显示卡片。传入原页面或已挂载的控制器时返回 false。
    @discardableResult
    public func collapseToFloatingWindow(_ page: UIViewController, sourceView: UIView? = nil, contentViewController: UIViewController,
                                         configuration: Configuration = .init(), animated: Bool = true,
                                         onCollapse: () -> Void, onRestore: @escaping (UIViewController) -> Bool,
                                         onClose: @escaping (UIViewController) -> Void) -> Bool {
        collapseToFloatingWindow(page, sourceView: sourceView, content: .controller(contentViewController), configuration: configuration,
                                 animated: animated, onCollapse: onCollapse, onRestore: onRestore, onClose: onClose)
    }

    private func collapseToFloatingWindow(_ page: UIViewController, sourceView: UIView?, content: CardContent,
                                         configuration: Configuration, animated: Bool,
                                         onCollapse: () -> Void, onRestore: @escaping (UIViewController) -> Bool,
                                         onClose: @escaping (UIViewController) -> Void) -> Bool {
        guard state == .idle, let window else { return false }
        let missingSource = sourceView != nil && sourceView?.window == nil
        guard let source = (missingSource ? nil : sourceView) ?? page.viewIfLoaded,
              source.window === window, !source.bounds.isEmpty, content.canMount(for: page) else { return false }

        let image = Self.snapshot(source)
        let preview = Self.imageView(image)
        let session = Session(page: page, source: sourceView, hasCustomSource: sourceView != nil,
                              attach: onRestore, close: onClose)
        let card = prepareCard(in: window, source: source, content: content, snapshot: image,
                               configuration: configuration, session: session)
        preview.frame = source.convert(source.bounds, to: overlay)
        overlay.addSubview(preview)
        Self.matchSnapshotCorners(preview, to: source)
        delegate?.floatingWindowController(self, willShowFloatingWindowFor: page)
        onCollapse()
        window.bringSubviewToFront(overlay)
        let reduce = UIAccessibility.isReduceMotionEnabled
        let fallback = missingSource || card.window !== window
        card.alpha = 0
        animate(animated, with: snapshotAnimator(reduceMotion: reduce, fallback: fallback),
                fadeDelay: reduce || fallback ? 0 : 0.65) {
            if !reduce {
                if fallback {
                    preview.transform = Self.collapsedScale
                } else {
                    preview.frame = card.convert(card.bounds, to: self.overlay)
                    Self.matchSnapshotCorners(preview, to: card)
                }
            }
        } fade: {
            preview.alpha = 0
            card.alpha = 1
        } completion: { wasAnimated in
            preview.removeFromSuperview()
            self.showCard(card, animated: wasAnimated)
            self.delegate?.floatingWindowController(self, didShowFloatingWindowFor: page)
        }
        return true
    }

    /// 将导航栈顶页面收起为浮窗。iOS 18 起由 UINavigationController 执行系统 Zoom 转场。
    /// 恢复时将同一个页面推回原导航栈，或推入 restoreNavigationController 当时返回的导航栈。
    /// 该闭包返回 nil 时保留浮窗，用户可稍后再试。
    /// prepareToRestore 返回 false 可暂缓恢复。iOS 15–17 使用组件的快照转场。
    @discardableResult
    public func collapseToFloatingWindow(_ page: UIViewController, in navigationController: UINavigationController,
                                         contentView: UIView? = nil, configuration: Configuration = .init(), animated: Bool = true,
                                         prepareToRestore: @escaping () -> Bool = { true },
                                         restoreNavigationController: (() -> UINavigationController?)? = nil,
                                         onClose: @escaping (UIViewController) -> Void = { _ in }) -> Bool {
        collapseToFloatingWindow(page, in: navigationController, content: .view(contentView), configuration: configuration,
                                 animated: animated, prepareToRestore: prepareToRestore,
                                 resolveRestoreNavigationController: Self.resolver(for: restoreNavigationController), onClose: onClose)
    }

    /// 将栈顶页面收起为由独立内容控制器管理的卡片。
    @discardableResult
    public func collapseToFloatingWindow(_ page: UIViewController, in navigationController: UINavigationController,
                                         contentViewController: UIViewController, configuration: Configuration = .init(), animated: Bool = true,
                                         prepareToRestore: @escaping () -> Bool = { true },
                                         restoreNavigationController: (() -> UINavigationController?)? = nil,
                                         onClose: @escaping (UIViewController) -> Void = { _ in }) -> Bool {
        collapseToFloatingWindow(page, in: navigationController, content: .controller(contentViewController), configuration: configuration,
                                 animated: animated, prepareToRestore: prepareToRestore,
                                 resolveRestoreNavigationController: Self.resolver(for: restoreNavigationController), onClose: onClose)
    }

    private static func resolver(for target: (() -> UINavigationController?)?) -> RestoreNavigationController? {
        guard let target else { return nil }
        return { completion in completion(target()) }
    }

    /// 宿主需要先展示导航容器时，待展示完成后调用 resolveRestoreNavigationController 收到的回调。
    @discardableResult
    public func collapseToFloatingWindow(_ page: UIViewController, in navigationController: UINavigationController,
                                         contentView: UIView? = nil, configuration: Configuration = .init(), animated: Bool = true,
                                         prepareToRestore: @escaping () -> Bool = { true },
                                         resolveRestoreNavigationController: RestoreNavigationController?,
                                         onClose: @escaping (UIViewController) -> Void = { _ in }) -> Bool {
        collapseToFloatingWindow(page, in: navigationController, content: .view(contentView), configuration: configuration,
                                 animated: animated, prepareToRestore: prepareToRestore,
                                 resolveRestoreNavigationController: resolveRestoreNavigationController, onClose: onClose)
    }

    /// 使用独立的内容控制器显示卡片，并在恢复时异步选择目标导航栈。
    @discardableResult
    public func collapseToFloatingWindow(_ page: UIViewController, in navigationController: UINavigationController,
                                         contentViewController: UIViewController, configuration: Configuration = .init(), animated: Bool = true,
                                         prepareToRestore: @escaping () -> Bool = { true },
                                         resolveRestoreNavigationController: RestoreNavigationController?,
                                         onClose: @escaping (UIViewController) -> Void = { _ in }) -> Bool {
        collapseToFloatingWindow(page, in: navigationController, content: .controller(contentViewController), configuration: configuration,
                                 animated: animated, prepareToRestore: prepareToRestore,
                                 resolveRestoreNavigationController: resolveRestoreNavigationController, onClose: onClose)
    }

    private func collapseToFloatingWindow(_ page: UIViewController, in navigationController: UINavigationController,
                                         content: CardContent, configuration: Configuration, animated: Bool,
                                         prepareToRestore: @escaping () -> Bool,
                                         resolveRestoreNavigationController: RestoreNavigationController?,
                                         onClose: @escaping (UIViewController) -> Void) -> Bool {
        guard state == .idle, let window, let source = page.viewIfLoaded, source.window === window,
              !source.bounds.isEmpty, navigationController.topViewController === page,
              navigationController.viewControllers.count > 1, navigationController.transitionCoordinator == nil,
              content.canMount(for: page) else { return false }

        let host = NavigationHost(controller: navigationController, prepare: prepareToRestore, destination: resolveRestoreNavigationController)
        if #available(iOS 18.0, *) {
            let session = Session(page: page, source: nil, hasCustomSource: false, attach: { _ in true }, close: onClose)
            let card = prepareCard(in: window, source: source, content: content, snapshot: Self.snapshot(source),
                                   configuration: configuration, session: session)
            navigationHost = host
            delegate?.floatingWindowController(self, willShowFloatingWindowFor: page)
            navigate(page, in: navigationController, card: card, restoring: false, animated: animated)
            return true
        }
        return collapseToFloatingWindow(page, sourceView: nil, content: content, configuration: configuration, animated: animated) {
            navigationHost = host
            navigationController.popViewController(animated: false)
        } onRestore: { _ in true } onClose: { original in onClose(original) }
    }

    private func prepareCard(in window: UIWindow, source: UIView, content: CardContent, snapshot: @autoclosure () -> UIImage,
                             configuration: Configuration, session: Session) -> FloatingWindowCardView {
        let card: FloatingWindowCardView
        switch content {
        case let .view(view):
            card = FloatingWindowCardView(content: view ?? Self.imageView(snapshot(), mode: .scaleAspectFit),
                                          configuration: configuration)
        case let .controller(child):
            let host = FloatingWindowCardHost()
            card = host.mount(child, configuration: configuration)
            cardHost = host
        }
        self.configuration = configuration
        measurements.removeAll()
        self.card = card
        self.session = session
        state = .collapsingToFloatingWindow
        if let positionStorageKey,
           let saved = UserDefaults.standard.dictionary(forKey: positionStorageKey),
           let left = saved["left"] as? Bool, let height = saved["height"] as? Double,
           (0...1).contains(height) {
            manualPlacement = FloatingWindowPlacement(left: left, verticalFraction: CGFloat(height))
        }
        let position = configuration.initialDockingPosition ?? DockingPosition()
        let rtl = source.effectiveUserInterfaceLayoutDirection == .rightToLeft
        placement = manualPlacement ?? FloatingWindowPlacement(left: position.edge == .trailing ? rtl : !rtl,
                                                               verticalFraction: position.verticalFraction)
        overlay.blocksBackground = true
        overlay.frame = window.bounds
        window.addSubview(overlay)
        overlay.layoutIfNeeded()
        card.frame = dockedFrame
        overlay.addSubview(card)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.delegate = card
        card.addGestureRecognizer(pan)
        card.restoreButton.addTarget(self, action: #selector(restoreTapped), for: .touchUpInside)
        card.closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        card.revealButton.addTarget(self, action: #selector(revealTapped), for: .touchUpInside)
        if configuration.docking == .allowsEdgeCollapse {
            card.restoreButton.accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: FloatingWindowCardView.text("Collapse to edge")) { [weak self] _ in
                    guard let self, state == .floating else { return false }
                    collapseToEdge()
                    return true
                }
            ]
        }
        card.isUserInteractionEnabled = false
        return card
    }

    private func updateCardFace(_ card: FloatingWindowCardView, animated: Bool) {
        card.showHandle(showsEdgeHandle, onLeft: placement.left)
        cardHost?.setContentVisible(!showsEdgeHandle, animated: animated)
    }

    private func showCard(_ card: FloatingWindowCardView, animated: Bool) {
        if usesSeparateWindow, let window, let scene = window.windowScene {
            let dock = FloatingWindowDockingWindow(windowScene: scene)
            dock.windowLevel = .init(rawValue: window.windowLevel.rawValue + 1)
            dock.backgroundColor = .clear
            dockingWindow = dock
            dock.show(overlay: overlay)
        }
        if card.superview !== overlay { overlay.addSubview(card) }
        card.isHidden = false
        card.frame = dockedFrame
        card.isUserInteractionEnabled = true
        overlay.blocksBackground = false
        updateCardFace(card, animated: animated)
        UIAccessibility.post(notification: .layoutChanged, argument: showsEdgeHandle ? card.revealButton : card.restoreButton)
        state = showsEdgeHandle ? .collapsedToEdge : .floating
    }

    /// 恢复前将端点放回执行转场的业务窗口，保留停靠位置。
    private func moveOverlayBack(to window: UIWindow) {
        guard let dock = dockingWindow else { return }
        let frame = dock.convert(overlay.convert(overlay.bounds, to: dock), to: window)
        window.addSubview(overlay)
        overlay.frame = frame
        dock.isHidden = true
        dockingWindow = nil
    }

    @available(iOS 18.0, *)
    private func navigate(_ page: UIViewController, in nav: UINavigationController, card: FloatingWindowCardView,
                          restoring: Bool, animated: Bool) {
        // UIKit 在缩小的一端取源视图。把同一张卡片临时交给该页面，并保留用户拖动后的窗口坐标。
        let shouldAnimate = animated && UIView.areAnimationsEnabled
        let original = page.preferredTransition
        // 展开时由卡片保留起点的圆角，透明子视图为 UIKit 提供同一位置的页面缩放端点。
        let expansionSource = restoring && shouldAnimate ? UIView(frame: card.bounds) : nil
        if let expansionSource {
            expansionSource.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            expansionSource.isUserInteractionEnabled = false
            card.addSubview(expansionSource)
        }
        page.preferredTransition = .zoom { [weak overlay, weak card] context in
            guard let window = overlay?.window, let card, card.window === window,
                  let host = context.sourceViewController.viewIfLoaded else { return nil }
            if card.superview !== host {
                let frame = card.convert(card.bounds, to: host)
                host.addSubview(card)
                card.frame = frame
                card.layoutIfNeeded()
            }
            return expansionSource ?? card
        }
        card.isUserInteractionEnabled = false
        if restoring {
            nav.pushViewController(page, animated: shouldAnimate)
        } else {
            nav.popViewController(animated: shouldAnimate)
        }
        let finish = { [self] (wasAnimated: Bool) in
            defer { expansionSource?.removeFromSuperview() }
            guard self.card === card, state == (restoring ? .restoring : .collapsingToFloatingWindow) else { return }
            page.preferredTransition = original
            // UIKit 可能取消可交互转场，以最终导航栈为准。
            if nav.viewControllers.contains(page) {
                card.removeFromSuperview()
                reset(animated: wasAnimated)
                UIAccessibility.post(notification: .screenChanged, argument: page.viewIfLoaded)
                if restoring {
                    delegate?.floatingWindowController(self, didRestore: page)
                } else {
                    delegate?.floatingWindowController(self, didCancelCollapseOf: page)
                }
            } else {
                let closeRequest = pendingCloseAnimated
                pendingCloseAnimated = nil
                showCard(card, animated: wasAnimated)
                if restoring {
                    delegate?.floatingWindowController(self, didFailToRestore: page, reason: .navigationCancelled)
                } else {
                    delegate?.floatingWindowController(self, didShowFloatingWindowFor: page)
                }
                if let closeRequest, self.card === card { close(animated: closeRequest) }
            }
        }
        let coordinator = nav.transitionCoordinator
        let wasAnimated = shouldAnimate && coordinator?.isAnimated == true
        if let coordinator, coordinator.animate(alongsideTransition: nil, completion: { _ in finish(wasAnimated) }) { return }
        finish(wasAnimated)
    }

    /// 更新浮窗卡片的圆角，保留当前停靠位置。取值规则与 ``Configuration/cornerRadius`` 相同。
    public func updateCornerRadius(_ radius: CGFloat) {
        guard isDockedOrDocking else { return }
        configuration.cornerRadius = radius
        card?.setCornerRadius(radius)
    }

    /// 请求在下一次布局时重新测量浮窗内容。
    ///
    /// 字幕、标题等测量输入发生变化时调用此方法。同一布局周期内的多次请求会合并。
    /// 窗口几何、活动保留区域或视图特征变化时，控制器会自动重新测量。
    /// 可在页面收起转场中或浮窗停靠期间调用。
    public func invalidateContentSize() {
        guard state == .collapsingToFloatingWindow || isDockedOrDocking else { return }
        overlay.invalidateContentSize()
    }

    @objc private func restoreTapped() { restore() }
    @objc private func closeTapped() { close() }
    @objc private func revealTapped() { expandFromEdge() }

    /// 将小窗收起到当前停靠侧。主动调用适用于所有拖动停靠配置。
    public func collapseToEdge(animated: Bool = true) {
        guard state == .floating || state == .expandingFromEdge else { return }
        setEdgeCollapsed(true, animated: animated)
    }

    /// 从当前停靠侧展开完整小窗。原页面继续由浮窗控制器持有。
    public func expandFromEdge(animated: Bool = true) {
        guard state == .collapsedToEdge || state == .collapsingToEdge else { return }
        setEdgeCollapsed(false, animated: animated)
    }

    private func setEdgeCollapsed(_ collapsed: Bool, animated: Bool) {
        guard let card else { return }
        stopSnapAtCurrentPosition()
        let next: State = collapsed ? .collapsingToEdge : .expandingFromEdge
        state = next
        guard state == next, self.card === card else { return }
        endDragging(reason: .cancelled)
        guard state == next, self.card === card else { return }
        settle(animated: animated)
    }

    /// 从当前停靠位置恢复原页面。
    ///
    /// 浮窗显示或贴边切换时，控制器先调用展示时传入的恢复回调。回调成功后，
    /// 控制器使用窗口中目标视图的实际位置完成转场。
    ///
    /// - Parameter animated: 是否使用动画从浮窗返回原页面。默认值为 `true`。
    public func restore(animated: Bool = true) {
        guard isDockedOrDocking, let session else { return }
        guard let window else {
            endFailedRestore(session, reason: .windowUnavailable)
            return
        }
        stopSnapAtCurrentPosition()
        restoringFromEdge = showsEdgeHandle
        state = .restoring
        endDragging(reason: .cancelled)
        overlay.blocksBackground = true
        delegate?.floatingWindowController(self, willRestore: session.page)
        guard let host = navigationHost, let card else {
            restoreWithSnapshot(session, in: window, animated: animated, attach: session.attach)
            return
        }
        if host.destination == nil, host.controller == nil {
            endFailedRestore(session, reason: .targetNotInWindow)
            return
        }
        guard host.prepare() else {
            keepFloatingWindowAfterRestoreFailure(session, reason: .hostDeclined)
            return
        }
        var resolved = false
        let restoreTo: @MainActor (UINavigationController?) -> Void = { [weak self] nav in
            guard !resolved, let self, state == .restoring, self.card === card else { return }
            resolved = true
            guard session.page.parent == nil, let nav, nav.viewIfLoaded?.window === window, nav.transitionCoordinator == nil,
                  !nav.viewControllers.contains(session.page) else {
                keepFloatingWindowAfterRestoreFailure(session, reason: .navigationUnavailable)
                return
            }
            if #available(iOS 18.0, *) {
                moveOverlayBack(to: window)
                navigate(session.page, in: nav, card: card, restoring: true, animated: animated)
            } else {
                restoreWithSnapshot(session, in: window, animated: animated) { page in
                    nav.pushViewController(page, animated: false)
                    return true
                }
            }
        }
        if let destination = host.destination { destination(restoreTo) } else { restoreTo(host.controller) }
    }

    private func keepFloatingWindowAfterRestoreFailure(_ session: Session, reason: RestoreFailureReason) {
        overlay.blocksBackground = false
        if let card { updateCardFace(card, animated: false) }
        card?.frame = dockedFrame
        state = showsEdgeHandle ? .collapsedToEdge : .floating
        delegate?.floatingWindowController(self, didFailToRestore: session.page, reason: reason)
    }

    private func restoreWithSnapshot(_ session: Session, in window: UIWindow, animated: Bool,
                                     attach: (UIViewController) -> Bool) {
        // 保留当前窗口的背景快照，让宿主先完成目标页面、标签栏和分栏的布局。
        overlay.isHidden = true
        let background = window.snapshotView(afterScreenUpdates: true)
        overlay.isHidden = false
        if let background {
            background.frame = overlay.bounds
            background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.insertSubview(background, at: 0)
        }
        guard attach(session.page) else {
            background?.removeFromSuperview()
            keepFloatingWindowAfterRestoreFailure(session, reason: .hostDeclined)
            return
        }
        window.layoutIfNeeded()
        moveOverlayBack(to: window)
        window.bringSubviewToFront(overlay)
        if session.page.viewIfLoaded?.window !== window {
            // UIKit 有时会在下一个主运行循环才挂载推入的页面，待目标视图进入窗口后再计算终点。
            DispatchQueue.main.async { [self] in
                window.layoutIfNeeded()
                expand(session, in: window, background: background, animated: animated)
            }
        } else {
            expand(session, in: window, background: background, animated: animated)
        }
    }

    private func endFailedRestore(_ session: Session, reason: RestoreFailureReason) {
        reset(animated: false)
        delegate?.floatingWindowController(self, didFailToRestore: session.page, reason: reason)
    }

    private func expand(_ session: Session, in window: UIWindow, background: UIView?, animated: Bool) {
        guard let card, state == .restoring else { return }
        let source = session.source
        let attachedSource = source?.window === window ? source : nil
        let target = attachedSource ?? session.page.viewIfLoaded
        guard let target else {
            endFailedRestore(session, reason: .targetViewUnavailable)
            return
        }
        guard target.window === window else {
            endFailedRestore(session, reason: .targetNotInWindow)
            return
        }
        guard !target.bounds.isEmpty else {
            endFailedRestore(session, reason: .targetBoundsEmpty)
            return
        }
        let frame = target.convert(target.bounds, to: overlay)
        let preview = Self.imageView(Self.snapshot(target))
        let reduce = UIAccessibility.isReduceMotionEnabled
        let fallback = (session.hasCustomSource && attachedSource == nil) || card.window !== window
        preview.frame = reduce || fallback ? frame : card.convert(card.bounds, to: overlay)
        if fallback && !reduce { preview.transform = Self.collapsedScale }
        preview.alpha = reduce || fallback ? 0 : 1
        overlay.addSubview(preview)
        Self.matchSnapshotCorners(preview, to: reduce || fallback ? target : card)
        card.isUserInteractionEnabled = false
        if !reduce && !fallback {
            // 在页面快照上淡出卡片快照，保持展开时的视觉连续。
            let compact = Self.imageView(Self.snapshot(card))
            compact.frame = preview.bounds
            compact.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            preview.addSubview(compact)
            card.alpha = 0
            UIView.animate(withDuration: animated ? 0.14 : 0) { compact.alpha = 0 }
        }
        // 系统的页面内容先淡入，尺寸随后才收稳。透明度动画只作用于本次临时快照。
        let fadesAheadOfScale = fallback && !reduce && animated && UIView.areAnimationsEnabled
        if fadesAheadOfScale {
            let timing = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.16, y: 0),
                                                 controlPoint2: CGPoint(x: 0.13, y: 1))
            let fade = UIViewPropertyAnimator(duration: 0.37, timingParameters: timing)
            fade.addAnimations { preview.alpha = 1 }
            fade.startAnimation()
        }
        // 保持底层整页被背景覆盖，直到中心的快照已接近全屏。
        let backgroundFadeDelay: CGFloat = fallback ? 0.55 : 0.7
        animate(animated, with: snapshotAnimator(reduceMotion: reduce, fallback: fallback),
                fadeDelay: reduce ? 0 : backgroundFadeDelay) {
            preview.transform = .identity
            preview.frame = frame
            Self.matchSnapshotCorners(preview, to: target)
            if !fadesAheadOfScale { preview.alpha = 1 }
            card.alpha = 0
        } fade: {
            background?.alpha = 0
        } completion: { wasAnimated in
            self.reset(animated: wasAnimated)
            UIAccessibility.post(notification: .screenChanged, argument: target)
            self.delegate?.floatingWindowController(self, didRestore: session.page)
        }
    }

    /// 关闭当前浮窗，并在移除浮窗后调用展示时传入的关闭回调。
    ///
    /// 页面正在收起时，在浮窗显示后关闭。导航收起取消时丢弃此次关闭请求。
    /// 关闭完成后，控制器回到 `.idle`，可以用于展示另一个页面。
    ///
    /// - Parameter animated: 是否使用关闭动画。传入 `false` 也可立即结束正在进行的关闭动画。
    public func close(animated: Bool = true) {
        if #available(iOS 18.0, *), state == .collapsingToFloatingWindow, navigationHost != nil {
            pendingCloseAnimated = (pendingCloseAnimated ?? true) && animated
            return
        }
        if state == .collapsingToFloatingWindow || (state == .closing && !animated) { finishTransition() }
        guard isDockedOrDocking, let card, let session else { return }
        stopSnapAtCurrentPosition()
        state = .closing
        endDragging(reason: .cancelled)
        card.isUserInteractionEnabled = false
        animate(animated, with: UIViewPropertyAnimator(duration: 0.18, curve: .easeInOut)) {
            card.alpha = 0
            if !UIAccessibility.isReduceMotionEnabled {
                card.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
            }
        } completion: { wasAnimated in
            self.reset(animated: wasAnimated)
            self.delegate?.floatingWindowController(self, didClose: session.page)
            session.close(session.page)
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
        }
    }

    private func reset(animated: Bool) {
        cardHost?.unmount(animated: animated)
        cardHost = nil
        isDragging = false
        overlay.removeFromSuperview()
        dockingWindow?.isHidden = true
        dockingWindow = nil
        overlay.subviews.forEach { $0.removeFromSuperview() }
        session = nil
        navigationHost = nil
        pendingCloseAnimated = nil
        configuration = Configuration()
        measurements.removeAll()
        card = nil
        overlay.blocksBackground = false
        state = .idle
    }

    // 无来源时从中心淡出，末段仍保留约 4% 的页面宽度。
    private static let collapsedScale = CGAffineTransform(scaleX: 0.04, y: 0.04)

    private static func snapshot(_ view: UIView) -> UIImage {
        // UIKit Zoom 仍使用隐藏来源的内容。仅在同步绘制快照期间显示该视图。
        let wasHidden = view.isHidden
        if wasHidden { view.isHidden = false }
        defer { if wasHidden { view.isHidden = true } }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = view.traitCollection.displayScale
        return UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { context in
            if !view.drawHierarchy(in: CGRect(origin: .zero, size: view.bounds.size), afterScreenUpdates: true) {
                view.layer.render(in: context.cgContext)
            }
        }
    }

    /// 快照挂在窗口覆盖层，先从真实端点分别读取四角，避免在不同容器中解析出另一组半径。
    private static func matchSnapshotCorners(_ preview: UIView, to endpoint: UIView) {
        if #available(iOS 26, *) {
            // 卡片和快照同处覆盖层时共享动态配置，布局变化仍由 UIKit 逐角解析。
            if preview.superview === endpoint.superview {
                preview.cornerConfiguration = endpoint.cornerConfiguration
                return
            }
            endpoint.layoutIfNeeded()
            let fillsWindow = endpoint.window.map { endpoint.convert(endpoint.bounds, to: $0) == $0.bounds } ?? false
            func radius(_ corner: UIRectCorner) -> UICornerRadius {
                let effective = endpoint.effectiveRadius(corner: corner)
                // 整窗页面的可见轮廓还受窗口裁切，由 UIKit 匹配当前窗口的对应角。
                return fillsWindow ? .containerConcentric(minimum: effective) : .fixed(effective)
            }
            preview.cornerConfiguration = .corners(topLeftRadius: radius(.topLeft), topRightRadius: radius(.topRight),
                                                   bottomLeftRadius: radius(.bottomLeft), bottomRightRadius: radius(.bottomRight))
        } else {
            preview.layer.cornerRadius = endpoint.layer.cornerRadius
            preview.layer.maskedCorners = endpoint.layer.maskedCorners
        }
    }

    private static func imageView(_ image: UIImage, mode: UIView.ContentMode = .scaleAspectFill) -> UIImageView {
        let view = UIImageView(image: image)
        view.contentMode = mode
        view.clipsToBounds = true
        view.layer.cornerCurve = .continuous
        return view
    }

    private func snapshotAnimator(reduceMotion: Bool, fallback: Bool) -> UIViewPropertyAnimator {
        guard fallback && !reduceMotion else {
            return UIViewPropertyAnimator(duration: reduceMotion ? 0.16 : 0.4, curve: .easeInOut)
        }
        // 根据 iPhone Duo、iOS 27.2 的无来源 Zoom 录屏拟合。展开的最后几帧
        // 以临界阻尼靠近全屏，收起则在系统协调器报告的 0.34 秒内淡出。
        if state == .restoring {
            return UIViewPropertyAnimator(duration: 0.57, dampingRatio: 1)
        }
        let timing = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.27, y: 0),
                                             controlPoint2: CGPoint(x: 0.06, y: 1))
        return UIViewPropertyAnimator(duration: 0.34, timingParameters: timing)
    }

    private func animate(_ animated: Bool, with animator: UIViewPropertyAnimator, fadeDelay: CGFloat = 0,
                         changes: @escaping () -> Void, fade: (() -> Void)? = nil,
                         completion: @escaping (Bool) -> Void) {
        guard animated && UIView.areAnimationsEnabled else {
            UIView.performWithoutAnimation { changes(); fade?() }
            completion(false)
            return
        }
        animator.addAnimations(changes)
        if let fade { animator.addAnimations(fade, delayFactor: fadeDelay) }
        transition = animator
        animator.addCompletion { [weak self] _ in
            self?.transition = nil
            completion(true)
        }
        animator.startAnimation()
    }

    private func finishTransition() {
        guard let transition, transition.state == .active else { return }
        transition.stopAnimation(false)
        transition.finishAnimation(at: .end)
    }

    private func geometryChanged(interruptsTransition: Bool) {
        // 返回导航的首帧可能只改变安全区边距。窗口尺寸或硬件保留区域改变转场终点时，立即完成当前动画。
        measurements.removeAll()
        if interruptsTransition { finishTransition() }
        guard isDockedOrDocking else { return }
        let wasDocking = snap != nil
        stopSnapAtCurrentPosition()
        guard let card else { return }
        if let pan = card.gestureRecognizers?.first as? UIPanGestureRecognizer, pan.state == .changed || pan.state == .began {
            card.frame = draggedFrame(at: card.frame.origin)
            dragOrigin = card.frame.origin
            pan.setTranslation(.zero, in: overlay)
        } else {
            card.frame = dockedFrame
            if wasDocking { finishDocking() }
        }
    }

    private var dockedFrame: CGRect {
        let area = overlay.dockingArea
        let expanded = area.resolve(sideIsLeft: placement.left, docking: .visible, hidden: false) { maximum in
            placement.frame(in: area.bounds, preferredSize: preferredSize(for: maximum))
        }
        guard showsEdgeHandle else { return expanded }
        let size = FloatingWindowCardView.handleHitSize
        let bounds = overlay.handleArea.bounds
        let handle = CGRect(x: placement.left ? bounds.minX : bounds.maxX - size.width,
                            y: expanded.midY - size.height / 2, width: size.width, height: size.height)
        return overlay.handleArea.resolve(handle, sideIsLeft: placement.left, docking: .visible, hidden: true)
    }

    private func draggedFrame(at origin: CGPoint) -> CGRect {
        // 按手指所在分区取得已测量的尺寸，再在整窗内定位，让拖动可以越过安全区边缘。
        let area = overlay.dockingArea
        let fitted = area.resolve(sideIsLeft: nil, docking: .visible, hidden: false) { maximum in
            let size = placement.frame(in: area.bounds, preferredSize: preferredSize(for: maximum)).size
            return CGRect(origin: origin, size: size)
        }
        return overlay.dragArea.resolve(CGRect(origin: origin, size: fitted.size), docking: configuration.docking)
    }

    private func preferredSize(for maximum: CGSize) -> CGSize {
        let fixed = configuration.preferredContentSize
        let fallback = fixed.width.isFinite && fixed.height.isFinite && fixed.width > 0 && fixed.height > 0
            ? fixed : Configuration().preferredContentSize
        guard let provider = configuration.contentSizeProvider else { return fallback }
        if let cached = measurements.first(where: { $0.maximum == maximum }) { return cached.preferred }
        let size = provider(ContentSizeContext(maximumContentSize: maximum, traitCollection: overlay.traitCollection))
        let preferred = size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0 ? size : fallback
        measurements.append((maximum, preferred))
        return preferred
    }

    private func stopSnapAtCurrentPosition() {
        guard let snap else { return }
        let position = card?.layer.presentation()?.frame
        outgoingFace?.removeFromSuperview()
        outgoingFace = nil
        snap.stopAnimation(true)
        self.snap = nil
        if let position { card?.frame = position }
    }

    private func endDragging(reason: DragEndReason) {
        guard isDragging else { return }
        isDragging = false
        if let delegate, let card, let session, let window {
            delegate.floatingWindowController(self, didEndDragging: session.page,
                                              frameInWindow: card.convert(card.bounds, to: window), reason: reason)
        }
    }

    @objc func drag(_ gesture: UIPanGestureRecognizer) {
        guard state == .floating, let card else { return }
        func updateDragPosition() {
            let movement = gesture.translation(in: overlay)
            card.frame = draggedFrame(at: CGPoint(x: dragOrigin.x + movement.x, y: dragOrigin.y + movement.y))
        }
        switch gesture.state {
        case .began:
            guard !isDragging else { return }
            isDragging = true
            stopSnapAtCurrentPosition()
            dragOrigin = card.frame.origin
            if let delegate, let session, let window {
                delegate.floatingWindowController(self, didBeginDragging: session.page, frameInWindow: card.convert(card.bounds, to: window))
            }
        case .changed:
            guard isDragging else { return }
            updateDragPosition()
            if let delegate, let session, let window {
                delegate.floatingWindowController(self, didDrag: session.page, frameInWindow: card.convert(card.bounds, to: window))
            }
        case .ended:
            guard isDragging else { return }
            updateDragPosition()
            let shouldCollapse = placement.dock(card.frame, in: overlay.dockingArea.bounds, windowBounds: overlay.bounds,
                           allowsEdgeCollapse: configuration.docking == .allowsEdgeCollapse,
                           draggedOriginX: dragOrigin.x + gesture.translation(in: overlay).x)
            placement.rememberHeight(of: dockedFrame, in: overlay.dockingArea.bounds)
            manualPlacement = FloatingWindowPlacement(left: placement.left, verticalFraction: placement.verticalFraction)
            if let positionStorageKey {
                UserDefaults.standard.set(["left": placement.left, "height": Double(placement.verticalFraction)],
                                          forKey: positionStorageKey)
            }
            endDragging(reason: .released)
            guard state == .floating, self.card === card else { return }
            if shouldCollapse { collapseToEdge() } else { settle() }
        case .cancelled, .failed:
            guard isDragging else { return }
            endDragging(reason: .cancelled)
            if state == .floating && self.card === card { settle() }
        default: break
        }
    }

    private func notifyDidDock() {
        guard state == .floating || state == .collapsedToEdge, let delegate, let card, let session, let window else { return }
        delegate.floatingWindowController(self, didDock: session.page, frameInWindow: card.convert(card.bounds, to: window),
                                          isCollapsedToEdge: showsEdgeHandle)
    }

    private func finishDocking() {
        guard let card, isDockedOrDocking else { return }
        let target: State = showsEdgeHandle ? .collapsedToEdge : .floating
        if state != target {
            state = target
            guard self.card === card, state == target else { return }
            UIAccessibility.post(notification: .layoutChanged, argument: showsEdgeHandle ? card.revealButton : card.restoreButton)
        }
        notifyDidDock()
    }

    private func settle(animated: Bool = true) {
        guard let card else { return }
        stopSnapAtCurrentPosition()
        let goal = dockedFrame
        let shouldAnimate = animated && UIView.areAnimationsEnabled && !UIAccessibility.isReduceMotionEnabled
            && overlay.handleArea.canAnimate(from: card.frame, to: goal)
        if shouldAnimate, state == .collapsingToEdge || state == .expandingFromEdge,
           let face = card.snapshotView(afterScreenUpdates: false) {
            face.isUserInteractionEnabled = false
            face.accessibilityElementsHidden = true
            face.frame = card.frame
            overlay.addSubview(face)
            outgoingFace = face
        }
        updateCardFace(card, animated: shouldAnimate)
        guard shouldAnimate else {
            card.frame = goal
            finishDocking()
            return
        }
        let face = outgoingFace
        let animator = UIViewPropertyAnimator(duration: 0.22, curve: .easeOut) {
            face?.frame = goal
            face?.alpha = 0
            card.frame = goal
            card.layoutIfNeeded()
        }
        snap = animator
        animator.addCompletion { [weak self, weak animator] position in
            guard let self, let animator, snap === animator else { return }
            snap = nil
            outgoingFace?.removeFromSuperview()
            outgoingFace = nil
            if position == .end { finishDocking() }
        }
        animator.startAnimation()
    }
}

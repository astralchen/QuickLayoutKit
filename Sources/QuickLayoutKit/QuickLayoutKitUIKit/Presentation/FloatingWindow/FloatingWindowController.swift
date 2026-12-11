import UIKit

/// 浮窗控制器用于通知代理展示状态、页面转场和拖动事件的方法。
///
/// 所有方法均提供默认空实现。参数 `page` 是收起为浮窗的原页面。
@MainActor
public protocol FloatingWindowControllerDelegate: AnyObject {
    /// 通知代理浮窗的展示状态已经改变。
    ///
    /// 调用此方法时，`controller.state` 已更新为 `newState`。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - oldState: 改变前的展示状态。
    ///   - newState: 当前展示状态。
    func floatingWindowController(_ controller: FloatingWindowController, didChangeStateFrom oldState: FloatingWindowController.State,
                                  to newState: FloatingWindowController.State)

    /// 通知代理控制器即将把页面收起为浮窗。
    ///
    /// 此时状态为 `.collapsingToFloatingWindow`，原页面尚未移出。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 即将收起为浮窗的页面。
    func floatingWindowController(_ controller: FloatingWindowController, willCollapse page: UIViewController)

    /// 通知代理导航控制器已取消页面的收起转场。
    ///
    /// 原页面仍在导航栈中，浮窗控制器已回到 `.idle`。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 收起转场取消后仍在导航栈中的页面。
    func floatingWindowController(_ controller: FloatingWindowController, didCancelCollapseOf page: UIViewController)

    /// 通知代理控制器即将恢复原页面。
    ///
    /// 此时状态为 `.restoring`。宿主仍可在恢复回调中拒绝本次请求。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 即将尝试恢复的原页面。
    func floatingWindowController(_ controller: FloatingWindowController, willRestore page: UIViewController)

    /// 通知代理用户已开始拖动浮窗。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 此浮窗所对应的原页面。
    ///   - frameInWindow: 拖动开始时卡片在控制器绑定窗口坐标系中的矩形。
    func floatingWindowController(_ controller: FloatingWindowController, didBeginDragging page: UIViewController, frameInWindow: CGRect)

    /// 通知代理浮窗已随拖动手势移动。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 此浮窗所对应的原页面。
    ///   - frameInWindow: 应用布局约束后，卡片在控制器绑定窗口坐标系中的矩形。
    func floatingWindowController(_ controller: FloatingWindowController, didDrag page: UIViewController, frameInWindow: CGRect)

    /// 通知代理浮窗的拖动已经结束。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 此浮窗所对应的原页面。
    ///   - frameInWindow: 停靠或回弹前，卡片在控制器绑定窗口坐标系中的矩形。
    ///   - reason: 拖动结束的原因。
    func floatingWindowController(_ controller: FloatingWindowController, didEndDragging page: UIViewController,
                                  frameInWindow: CGRect, reason: FloatingWindowController.DragEndReason)

    /// 通知代理浮窗已完成停靠。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 此浮窗所对应的原页面。
    ///   - frameInWindow: 卡片在控制器绑定窗口坐标系中的矩形。贴边收起时为边缘把手的矩形。
    ///   - isCollapsedToEdge: 浮窗仅显示边缘把手时为 `true`。
    func floatingWindowController(_ controller: FloatingWindowController, didDock page: UIViewController,
                                  frameInWindow: CGRect, isCollapsedToEdge: Bool)

    /// 通知代理页面已收起为浮窗。
    ///
    /// 浮窗已可交互，控制器处于 `.floating` 状态。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 此浮窗所对应的原页面。
    func floatingWindowController(_ controller: FloatingWindowController, didCollapse page: UIViewController)

    /// 通知代理原页面已恢复。
    ///
    /// 浮窗已移除，控制器已回到 `.idle`。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 已恢复到窗口的原页面。
    func floatingWindowController(_ controller: FloatingWindowController, didRestore page: UIViewController)

    /// 通知代理浮窗已关闭。
    ///
    /// 控制器先回到 `.idle`，再通知代理，最后调用展示时传入的 `onClose` 闭包。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 此浮窗所对应的原页面。
    func floatingWindowController(_ controller: FloatingWindowController, didClose page: UIViewController)

    /// 通知代理控制器未能恢复原页面。
    ///
    /// - Parameters:
    ///   - controller: 发送通知的浮窗控制器。
    ///   - page: 此浮窗所对应的原页面。
    ///   - reason: 恢复失败的原因。值为 `.hostDeclined`、`.navigationUnavailable` 或 `.navigationCancelled` 时，浮窗保留，可再次尝试恢复。其他原因会使控制器移除浮窗。
    func floatingWindowController(_ controller: FloatingWindowController, didFailToRestore page: UIViewController,
                                  reason: FloatingWindowController.RestoreFailureReason)
}

public extension FloatingWindowControllerDelegate {
    func floatingWindowController(_ controller: FloatingWindowController, didChangeStateFrom oldState: FloatingWindowController.State,
                                  to newState: FloatingWindowController.State) {}

    func floatingWindowController(_ controller: FloatingWindowController, willCollapse page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, didCancelCollapseOf page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, willRestore page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, didBeginDragging page: UIViewController, frameInWindow: CGRect) {}

    func floatingWindowController(_ controller: FloatingWindowController, didDrag page: UIViewController, frameInWindow: CGRect) {}

    func floatingWindowController(_ controller: FloatingWindowController, didEndDragging page: UIViewController,
                                  frameInWindow: CGRect, reason: FloatingWindowController.DragEndReason) {}

    func floatingWindowController(_ controller: FloatingWindowController, didDock page: UIViewController,
                                  frameInWindow: CGRect, isCollapsedToEdge: Bool) {}

    func floatingWindowController(_ controller: FloatingWindowController, didCollapse page: UIViewController) {}
    func floatingWindowController(_ controller: FloatingWindowController, didRestore page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, didClose page: UIViewController) {}

    func floatingWindowController(_ controller: FloatingWindowController, didFailToRestore page: UIViewController,
                                  reason: FloatingWindowController.RestoreFailureReason) {}
}

/// 在指定窗口中管理可拖动浮窗及其原页面的控制器。
///
/// 浮窗显示期间，宿主应持有此控制器。控制器保留原页面，直至恢复或关闭浮窗。
/// 使用自定义容器时，宿主在收起和恢复回调中更新页面层级，并在关闭回调中释放页面关联的资源。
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
        case keepsCardVisible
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

    /// 根据停靠区域和视图特征返回首选内容尺寸的闭包。
    ///
    /// 控制器在主执行器上调用此闭包。返回尺寸以点为单位。
    public typealias ContentSizeProvider = @MainActor @Sendable (ContentSizeContext) -> CGSize

    /// 浮窗尚无手动停靠记录时使用的位置。
    public struct DockingPosition: Sendable {
        /// 相对于来源视图布局方向的水平边缘。
        public enum Edge: Sendable {
            /// 阅读方向的起始侧。在从左到右的布局中为左侧。
            case leading
            /// 阅读方向的末尾侧。在从左到右的布局中为右侧。
            case trailing
        }

        /// 初始停靠位置在来源视图布局方向上的边缘。
        public let edge: Edge
        /// 在卡片可移动高度内的比例。0 为顶部，1 为底部。
        public let verticalFraction: CGFloat

        /// 创建指定停靠侧和垂直位置的初始位置。
        ///
        /// - Parameters:
        ///   - edge: 相对于布局方向的停靠侧。默认值为 `.trailing`。
        ///   - verticalFraction: 卡片在可移动高度内的位置，`0` 为顶部，`1` 为底部。有限值限制在 `0...1` 内，非有限值使用默认值 `0.2`。
        public init(edge: Edge = .trailing, verticalFraction: CGFloat = 0.2) {
            self.edge = edge
            self.verticalFraction = verticalFraction.isFinite ? min(1, max(0, verticalFraction)) : 0.2
        }
    }

    /// 一次浮窗展示所使用的内容尺寸、停靠方式和辅助功能设置。
    public struct Configuration: Sendable {
        /// 卡片的首选尺寸，以点为单位。默认值为 104 × 144 点。
        ///
        /// 最终尺寸受停靠区域约束。空间充足时，每一维至少为 44 点。
        /// 任一维为非正数或非有限值时，控制器使用默认尺寸。
        public var preferredContentSize = CGSize(width: 104, height: 144)

        /// 浮窗卡片的圆角半径，以点为单位。默认值为 `14`。
        ///
        /// 在 iOS 26 及更高版本中，此值为同心圆角的最小半径。在更早版本中，此值为固定半径。
        /// 使用 `0` 显示直角。负值或非有限值使用默认半径。
        public var cornerRadius: CGFloat = 14

        /// 根据当前布局环境测量卡片内容的闭包。默认值为 `nil`，表示使用首选尺寸。
        ///
        /// 同一轮测量会复用相同可用尺寸的结果。闭包返回的宽或高为非正数或非有限值时，
        /// 控制器回退到首选尺寸。闭包依赖的外部内容变化后，调用 ``FloatingWindowController/invalidateContentSize()``。
        public var contentSizeProvider: ContentSizeProvider?

        /// 首次展示卡片时使用的停靠位置。
        ///
        /// 手动停靠记录优先于此值。默认值为 `nil`，表示使用末尾侧和 `0.2` 的垂直位置。
        public var initialDockingPosition: DockingPosition?

        /// 松手后浮窗的停靠方式。默认值为 `.keepsCardVisible`。
        public var docking: Docking = .keepsCardVisible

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

    /// 浮窗是否已显示，或正在卡片与边缘把手之间切换。
    private var isDockedOrDocking: Bool {
        switch state {
        case .floating, .collapsedToEdge, .collapsingToEdge, .expandingFromEdge: true
        default: false
        }
    }

    private weak var window: UIWindow?
    private let overlay: FloatingWindowOverlay
    private let usesSeparateWindow: Bool
    private var dockingWindow: FloatingCardWindow?
    // 卡片是容器的根视图，在系统 Zoom 和独立窗口之间移动时，内容控制器始终属于同一个容器。
    private var cardHost: FloatingCardHostViewController?
    private var card: FloatingCardView?
    private var session: Session?
    private var configuration = Configuration()
    private var transition: UIViewPropertyAnimator?
    private var snap: UIViewPropertyAnimator?
    private var edgePreview: FloatingEdgePreview?
    private var edgePull: (start: CGRect, end: CGRect)?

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

    /// 在恢复页面时提供目标导航控制器的闭包。
    ///
    /// 宿主可立即调用传入的完成闭包，也可在展示导航容器后调用。传入 `nil` 会保留浮窗以供重试。
    /// 在本次恢复期间，控制器只处理完成闭包的第一次调用。
    public typealias RestoreNavigationControllerResolver = @MainActor (@escaping @MainActor (UINavigationController?) -> Void) -> Void

    /// 导航栈收起页面后，恢复该页面所需的原导航控制器和宿主回调。
    @MainActor private struct NavigationHost {
        weak var controller: UINavigationController?
        let prepare: () -> Bool
        let destination: RestoreNavigationControllerResolver?
    }

    private var navigationHost: NavigationHost?
    /// 系统导航收起期间暂存的关闭请求。`nil` 表示没有请求，多次请求中有一次要求立即关闭时使用 `false`。
    private var pendingCloseAnimated: Bool?

    /// 一次浮窗展示期间保留的原页面、快照来源和宿主回调。
    private struct Session {
        let page: UIViewController
        weak var source: UIView?
        // 指定过的子视图可能在恢复之前释放。此时根视图提供快照，转场使用无来源回退。
        let hasCustomSource: Bool
        let attach: (UIViewController) -> Bool
        let close: (UIViewController) -> Void
    }

    /// 创建与指定窗口关联的浮窗控制器。
    ///
    /// - Parameters:
    ///   - window: 承载页面转场的窗口。控制器弱引用此窗口。
    ///   - positionStorageKey: 用于跨控制器和应用启动保存手动停靠位置的键。传入 `nil` 时，仅在当前控制器中保留位置。
    ///   - usesSeparateWindow: 传入 `true` 时，在同一场景的独立窗口中显示停靠卡片，使其位于随后展示的页面上方。默认值为 `false`。
    public init(window: UIWindow, positionStorageKey: String? = nil, usesSeparateWindow: Bool = false) {
        self.positionStorageKey = positionStorageKey
        self.usesSeparateWindow = usesSeparateWindow
        self.window = window
        overlay = FloatingWindowOverlay(sourceWindow: window)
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

    /// 卡片的内容来源。视图值为 `nil` 时使用页面快照。
    private enum CardContent {
        case view(UIView?)
        case controller(UIViewController)

        /// 返回内容能否挂载到卡片容器。
        ///
        /// 独立内容控制器必须与原页面不同，且当前没有父控制器、模态展示关系或已挂载的视图。
        @MainActor func canMount(for page: UIViewController) -> Bool {
            guard case let .controller(child) = self else { return true }
            return child !== page && child.parent == nil && child.presentingViewController == nil
                && child.presentedViewController == nil && child.viewIfLoaded?.superview == nil
                && child.viewIfLoaded?.window == nil
        }
    }

    /// 将页面收起为浮窗。
    ///
    /// 宿主在收起和恢复回调中同步更新页面层级，并关闭容器自身的导航动画，由浮窗控制器执行转场。
    ///
    /// - Parameters:
    ///   - page: 要收起的页面。控制器在浮窗显示期间持有此实例。
    ///   - sourceView: 快照和缩放转场的来源视图。传入 `nil` 时使用页面已加载的根视图。隐藏或滚出屏幕的来源视图仍提供缩放位置。指定视图脱离窗口时，控制器使用页面快照围绕页面中心缩放并淡入淡出。
    ///   - contentView: 显示在卡片中的视图。传入 `nil` 时显示来源视图的静态快照。
    ///   - configuration: 本次展示使用的浮窗配置。
    ///   - animated: 是否使用动画收起页面。默认值为 `true`。
    ///   - onCollapse: 在捕获快照后调用的闭包。宿主在此同步移出原页面。
    ///   - onRestore: 恢复时接收原页面的闭包。宿主同步装回页面后返回 `true`。返回 `false` 时保留浮窗。
    ///   - onClose: 浮窗关闭后接收原页面的闭包。宿主可在此释放页面关联的资源。
    /// - Returns: 接受收起请求时为 `true`。控制器正忙、窗口或来源视图不可用时为 `false`。
    @discardableResult
    public func collapse(_ page: UIViewController, sourceView: UIView? = nil, contentView: UIView? = nil,
                         configuration: Configuration = .init(), animated: Bool = true,
                         onCollapse: () -> Void, onRestore: @escaping (UIViewController) -> Bool,
                         onClose: @escaping (UIViewController) -> Void) -> Bool {
        collapse(page, sourceView: sourceView, content: .view(contentView), configuration: configuration,
                 animated: animated, onCollapse: onCollapse, onRestore: onRestore, onClose: onClose)
    }

    /// 将页面收起为由子控制器提供内容的浮窗。
    ///
    /// 宿主在收起和恢复回调中同步更新页面层级，并关闭容器自身的导航动画，由浮窗控制器执行转场。
    /// 卡片内容控制器按实际可见性接收外观回调，动画标记与实际转场一致。直接从边缘把手恢复页面时，卡片内容已经消失。
    ///
    /// - Parameters:
    ///   - page: 要收起的页面。控制器在浮窗显示期间持有此实例。
    ///   - sourceView: 快照和缩放转场的来源视图。传入 `nil` 时使用页面已加载的根视图。隐藏或滚出屏幕的来源视图仍提供缩放位置。指定视图脱离窗口时，控制器使用页面快照围绕页面中心缩放并淡入淡出。
    ///   - contentViewController: 提供卡片内容的独立控制器。其视图和控制器均须尚未挂载，且不能使用原页面自身。
    ///   - configuration: 本次展示使用的浮窗配置。
    ///   - animated: 是否使用动画收起页面。默认值为 `true`。
    ///   - onCollapse: 在捕获快照后调用的闭包。宿主在此同步移出原页面。
    ///   - onRestore: 恢复时接收原页面的闭包。宿主同步装回页面后返回 `true`。返回 `false` 时保留浮窗。
    ///   - onClose: 浮窗关闭后接收原页面的闭包。宿主可在此释放页面关联的资源。
    /// - Returns: 接受收起请求时为 `true`。控制器正忙、窗口或来源视图不可用或内容控制器无法挂载时为 `false`。
    @discardableResult
    public func collapse(_ page: UIViewController, sourceView: UIView? = nil, contentViewController: UIViewController,
                         configuration: Configuration = .init(), animated: Bool = true,
                         onCollapse: () -> Void, onRestore: @escaping (UIViewController) -> Bool,
                         onClose: @escaping (UIViewController) -> Void) -> Bool {
        collapse(page, sourceView: sourceView, content: .controller(contentViewController), configuration: configuration,
                 animated: animated, onCollapse: onCollapse, onRestore: onRestore, onClose: onClose)
    }

    private func collapse(_ page: UIViewController, sourceView: UIView?, content: CardContent,
                          configuration: Configuration, animated: Bool,
                          onCollapse: () -> Void, onRestore: @escaping (UIViewController) -> Bool,
                          onClose: @escaping (UIViewController) -> Void) -> Bool {
        guard state == .idle, let window else { return false }
        let missingSource = sourceView != nil && sourceView?.window == nil
        guard let source = (missingSource ? nil : sourceView) ?? page.viewIfLoaded,
              source.window === window, !source.bounds.isEmpty, content.canMount(for: page) else { return false }

        let image = TransitionSnapshot.image(source)
        let preview = Self.imageView(image)
        let session = Session(page: page, source: sourceView, hasCustomSource: sourceView != nil,
                              attach: onRestore, close: onClose)
        let card = prepareCard(in: window, source: source, content: content, snapshot: image,
                               configuration: configuration, session: session)
        preview.frame = source.convert(source.bounds, to: overlay)
        overlay.addSubview(preview)
        TransitionSnapshot.matchCorners(preview, to: source)
        delegate?.floatingWindowController(self, willCollapse: page)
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
                    TransitionSnapshot.matchCorners(preview, to: card)
                }
            }
        } fade: {
            preview.alpha = 0
            card.alpha = 1
        } completion: { wasAnimated in
            preview.removeFromSuperview()
            self.showCard(card, animated: wasAnimated)
            self.delegate?.floatingWindowController(self, didCollapse: page)
        }
        return true
    }

    /// 将导航栈顶页面收起为浮窗。
    ///
    /// 在 iOS 18 及更高版本中，导航控制器使用系统缩放转场。在更早版本中，浮窗控制器使用快照转场。
    ///
    /// - Parameters:
    ///   - page: 要收起的页面。控制器在浮窗显示期间持有此实例。
    ///   - navigationController: 包含该页面的导航控制器。页面须位于栈顶，且栈中至少还有一个页面。
    ///   - contentView: 显示在卡片中的视图。传入 `nil` 时显示来源视图的静态快照。
    ///   - configuration: 本次展示使用的浮窗配置。
    ///   - animated: 是否使用动画收起页面。默认值为 `true`。
    ///   - prepareToRestore: 恢复前调用的闭包。返回 `false` 时保留浮窗，以供稍后重试。
    ///   - restoreDestination: 恢复时返回目标导航控制器的闭包。省略此闭包时使用原导航控制器。闭包返回 `nil` 时保留浮窗。
    ///   - onClose: 浮窗关闭后接收原页面的闭包。宿主可在此释放页面关联的资源。
    /// - Returns: 接受收起请求时为 `true`。控制器正忙、窗口或来源视图不可用、导航栈无法弹出页面时为 `false`。
    @discardableResult
    public func collapse(_ page: UIViewController, in navigationController: UINavigationController,
                         contentView: UIView? = nil, configuration: Configuration = .init(), animated: Bool = true,
                         prepareToRestore: @escaping () -> Bool = { true },
                         restoreDestination: (() -> UINavigationController?)? = nil,
                         onClose: @escaping (UIViewController) -> Void = { _ in }) -> Bool {
        collapse(page, in: navigationController, content: .view(contentView), configuration: configuration,
                 animated: animated, prepareToRestore: prepareToRestore,
                 resolveRestoreDestination: Self.resolver(for: restoreDestination), onClose: onClose)
    }

    /// 将导航栈顶页面收起为由子控制器提供内容的浮窗。
    ///
    /// 在 iOS 18 及更高版本中，导航控制器使用系统缩放转场。在更早版本中，浮窗控制器使用快照转场。
    /// 卡片内容控制器按实际可见性接收外观回调，动画标记与实际转场一致。直接从边缘把手恢复页面时，卡片内容已经消失。
    ///
    /// - Parameters:
    ///   - page: 要收起的页面。控制器在浮窗显示期间持有此实例。
    ///   - navigationController: 包含该页面的导航控制器。页面须位于栈顶，且栈中至少还有一个页面。
    ///   - contentViewController: 提供卡片内容的独立控制器。其视图和控制器均须尚未挂载，且不能使用原页面自身。
    ///   - configuration: 本次展示使用的浮窗配置。
    ///   - animated: 是否使用动画收起页面。默认值为 `true`。
    ///   - prepareToRestore: 恢复前调用的闭包。返回 `false` 时保留浮窗，以供稍后重试。
    ///   - restoreDestination: 恢复时返回目标导航控制器的闭包。省略此闭包时使用原导航控制器。闭包返回 `nil` 时保留浮窗。
    ///   - onClose: 浮窗关闭后接收原页面的闭包。宿主可在此释放页面关联的资源。
    /// - Returns: 接受收起请求时为 `true`。控制器正忙、窗口或来源视图不可用、导航栈无法弹出页面或内容控制器无法挂载时为 `false`。
    @discardableResult
    public func collapse(_ page: UIViewController, in navigationController: UINavigationController,
                         contentViewController: UIViewController, configuration: Configuration = .init(), animated: Bool = true,
                         prepareToRestore: @escaping () -> Bool = { true },
                         restoreDestination: (() -> UINavigationController?)? = nil,
                         onClose: @escaping (UIViewController) -> Void = { _ in }) -> Bool {
        collapse(page, in: navigationController, content: .controller(contentViewController), configuration: configuration,
                 animated: animated, prepareToRestore: prepareToRestore,
                 resolveRestoreDestination: Self.resolver(for: restoreDestination), onClose: onClose)
    }

    private static func resolver(for target: (() -> UINavigationController?)?) -> RestoreNavigationControllerResolver? {
        guard let target else { return nil }
        return { completion in completion(target()) }
    }

    /// 将导航栈顶页面收起为浮窗，并在恢复时通过回调选择目标导航栈。
    ///
    /// 在 iOS 18 及更高版本中，导航控制器使用系统缩放转场。在更早版本中，浮窗控制器使用快照转场。
    ///
    /// - Parameters:
    ///   - page: 要收起的页面。控制器在浮窗显示期间持有此实例。
    ///   - navigationController: 包含该页面的导航控制器。页面须位于栈顶，且栈中至少还有一个页面。
    ///   - contentView: 显示在卡片中的视图。传入 `nil` 时显示来源视图的静态快照。
    ///   - configuration: 本次展示使用的浮窗配置。
    ///   - animated: 是否使用动画收起页面。默认值为 `true`。
    ///   - prepareToRestore: 恢复前调用的闭包。返回 `false` 时保留浮窗，以供稍后重试。
    ///   - resolveRestoreDestination: 恢复时接收完成闭包的回调。宿主可在展示目标导航容器后交回目标栈。向完成闭包传入 `nil` 时保留浮窗。解析器本身为 `nil` 时使用原导航控制器。
    ///   - onClose: 浮窗关闭后接收原页面的闭包。宿主可在此释放页面关联的资源。
    /// - Returns: 接受收起请求时为 `true`。控制器正忙、窗口或来源视图不可用、导航栈无法弹出页面时为 `false`。
    @discardableResult
    public func collapse(_ page: UIViewController, in navigationController: UINavigationController,
                         contentView: UIView? = nil, configuration: Configuration = .init(), animated: Bool = true,
                         prepareToRestore: @escaping () -> Bool = { true },
                         resolveRestoreDestination: RestoreNavigationControllerResolver?,
                         onClose: @escaping (UIViewController) -> Void = { _ in }) -> Bool {
        collapse(page, in: navigationController, content: .view(contentView), configuration: configuration,
                 animated: animated, prepareToRestore: prepareToRestore,
                 resolveRestoreDestination: resolveRestoreDestination, onClose: onClose)
    }

    /// 将导航栈顶页面收起为由子控制器提供内容的浮窗，并在恢复时通过回调选择目标导航栈。
    ///
    /// 在 iOS 18 及更高版本中，导航控制器使用系统缩放转场。在更早版本中，浮窗控制器使用快照转场。
    /// 卡片内容控制器按实际可见性接收外观回调，动画标记与实际转场一致。直接从边缘把手恢复页面时，卡片内容已经消失。
    ///
    /// - Parameters:
    ///   - page: 要收起的页面。控制器在浮窗显示期间持有此实例。
    ///   - navigationController: 包含该页面的导航控制器。页面须位于栈顶，且栈中至少还有一个页面。
    ///   - contentViewController: 提供卡片内容的独立控制器。其视图和控制器均须尚未挂载，且不能使用原页面自身。
    ///   - configuration: 本次展示使用的浮窗配置。
    ///   - animated: 是否使用动画收起页面。默认值为 `true`。
    ///   - prepareToRestore: 恢复前调用的闭包。返回 `false` 时保留浮窗，以供稍后重试。
    ///   - resolveRestoreDestination: 恢复时接收完成闭包的回调。宿主可在展示目标导航容器后交回目标栈。向完成闭包传入 `nil` 时保留浮窗。解析器本身为 `nil` 时使用原导航控制器。
    ///   - onClose: 浮窗关闭后接收原页面的闭包。宿主可在此释放页面关联的资源。
    /// - Returns: 接受收起请求时为 `true`。控制器正忙、窗口或来源视图不可用、导航栈无法弹出页面或内容控制器无法挂载时为 `false`。
    @discardableResult
    public func collapse(_ page: UIViewController, in navigationController: UINavigationController,
                         contentViewController: UIViewController, configuration: Configuration = .init(), animated: Bool = true,
                         prepareToRestore: @escaping () -> Bool = { true },
                         resolveRestoreDestination: RestoreNavigationControllerResolver?,
                         onClose: @escaping (UIViewController) -> Void = { _ in }) -> Bool {
        collapse(page, in: navigationController, content: .controller(contentViewController), configuration: configuration,
                 animated: animated, prepareToRestore: prepareToRestore,
                 resolveRestoreDestination: resolveRestoreDestination, onClose: onClose)
    }

    private func collapse(_ page: UIViewController, in navigationController: UINavigationController,
                          content: CardContent, configuration: Configuration, animated: Bool,
                          prepareToRestore: @escaping () -> Bool,
                          resolveRestoreDestination: RestoreNavigationControllerResolver?,
                          onClose: @escaping (UIViewController) -> Void) -> Bool {
        guard state == .idle, let window, let source = page.viewIfLoaded, source.window === window,
              !source.bounds.isEmpty, navigationController.topViewController === page,
              navigationController.viewControllers.count > 1, navigationController.transitionCoordinator == nil,
              content.canMount(for: page) else { return false }

        let host = NavigationHost(controller: navigationController, prepare: prepareToRestore, destination: resolveRestoreDestination)
        if #available(iOS 18.0, *) {
            let session = Session(page: page, source: nil, hasCustomSource: false, attach: { _ in true }, close: onClose)
            let card = prepareCard(in: window, source: source, content: content, snapshot: TransitionSnapshot.image(source),
                                   configuration: configuration, session: session)
            navigationHost = host
            delegate?.floatingWindowController(self, willCollapse: page)
            navigate(page, in: navigationController, card: card, restoring: false, animated: animated)
            return true
        }
        return collapse(page, sourceView: nil, content: content, configuration: configuration, animated: animated) {
            navigationHost = host
            navigationController.popViewController(animated: false)
        } onRestore: { _ in true } onClose: { original in onClose(original) }
    }

    /// 创建卡片并将其加入业务窗口，为页面收起转场准备终点。
    ///
    /// 优先使用手动停靠位置。只有卡片需要显示快照时才读取 `snapshot`。
    private func prepareCard(in window: UIWindow, source: UIView, content: CardContent, snapshot: @autoclosure () -> UIImage,
                             configuration: Configuration, session: Session) -> FloatingCardView {
        let card: FloatingCardView
        switch content {
        case let .view(view):
            card = FloatingCardView(content: view ?? Self.imageView(snapshot(), mode: .scaleAspectFit),
                                    configuration: configuration)
        case let .controller(child):
            let host = FloatingCardHostViewController()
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
                UIAccessibilityCustomAction(name: FloatingCardView.text("Collapse to edge")) { [weak self] _ in
                    guard let self, state == .floating else { return false }
                    collapseToEdge()
                    return true
                }
            ]
        }
        card.isUserInteractionEnabled = false
        return card
    }

    /// 根据贴边状态切换卡片内容和把手，并向内容控制器转发相应的外观事件。
    private func updateCardFace(_ card: FloatingCardView, animated: Bool) {
        card.setCollapsedToEdge(showsEdgeHandle, onLeft: placement.left)
        cardHost?.setContentVisible(!showsEdgeHandle, animated: animated)
    }

    /// 在停靠位置显示卡片并启用交互。启用独立窗口模式时，将覆盖视图移至同一场景的卡片窗口。
    private func showCard(_ card: FloatingCardView, animated: Bool) {
        if usesSeparateWindow, let window, let scene = window.windowScene {
            let dock = FloatingCardWindow(windowScene: scene)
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

    /// 使用卡片作为系统缩放转场的端点，弹出或推回原页面。
    ///
    /// 导航转场结束后，根据原页面是否位于导航栈中判断完成或取消。
    @available(iOS 18.0, *)
    private func navigate(_ page: UIViewController, in nav: UINavigationController, card: FloatingCardView,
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
                    delegate?.floatingWindowController(self, didCollapse: page)
                }
                if let closeRequest, self.card === card { close(animated: closeRequest) }
            }
        }
        let coordinator = nav.transitionCoordinator
        let wasAnimated = shouldAnimate && coordinator?.isAnimated == true
        if let coordinator, coordinator.animate(alongsideTransition: nil, completion: { _ in finish(wasAnimated) }) { return }
        finish(wasAnimated)
    }

    /// 设置当前浮窗卡片的圆角半径。
    ///
    /// 浮窗已显示或正在切换贴边状态时可调用此方法。更新圆角会保留卡片的停靠位置。
    ///
    /// - Parameter radius: 圆角半径，以点为单位。取值规则见 ``Configuration/cornerRadius``。
    public func setCornerRadius(_ radius: CGFloat) {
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

    /// 将浮窗收起为当前停靠侧的边缘把手。
    ///
    /// 两种停靠策略均支持此操作。浮窗正在从边缘展开时，调用此方法可将其重新收起。
    ///
    /// - Parameter animated: 是否使用动画收起浮窗。默认值为 `true`。
    public func collapseToEdge(animated: Bool = true) {
        guard state == .floating || state == .expandingFromEdge else { return }
        setEdgeCollapsed(true, animated: animated)
    }

    /// 将边缘把手展开为完整的浮窗卡片。
    ///
    /// 原页面继续由浮窗控制器持有。浮窗正在向边缘收起时，调用此方法可将其重新展开。
    ///
    /// - Parameter animated: 是否使用动画展开浮窗。默认值为 `true`。
    public func expandFromEdge(animated: Bool = true) {
        guard state == .collapsedToEdge || state == .collapsingToEdge else { return }
        setEdgeCollapsed(false, animated: animated)
    }

    private func setEdgeCollapsed(_ collapsed: Bool, animated: Bool, interactive: Bool = false) {
        guard let card else { return }
        let next: State = collapsed ? .collapsingToEdge : .expandingFromEdge
        state = next
        guard state == next, self.card === card else { return }
        endDragging(reason: .cancelled)
        guard state == next, self.card === card else { return }
        settle(animated: animated, interactive: interactive)
    }

    /// 从当前停靠位置恢复原页面。
    ///
    /// 使用自定义容器时，控制器先调用 `onRestore`，再根据装回窗口的目标视图完成转场。
    /// 使用导航栈时，控制器将原页面推入目标导航栈。浮窗已显示或正在切换贴边状态时可调用此方法。
    ///
    /// - Parameter animated: 是否使用动画恢复页面。默认值为 `true`。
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

    /// 将卡片恢复到请求前的展开或贴边状态，再通知代理恢复失败。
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

    /// 移除无法恢复的浮窗，并在控制器回到空闲状态后通知代理。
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
        let preview = Self.imageView(TransitionSnapshot.image(target))
        let reduce = UIAccessibility.isReduceMotionEnabled
        let fallback = (session.hasCustomSource && attachedSource == nil) || card.window !== window
        preview.frame = reduce || fallback ? frame : card.convert(card.bounds, to: overlay)
        if fallback && !reduce { preview.transform = Self.collapsedScale }
        preview.alpha = reduce || fallback ? 0 : 1
        overlay.addSubview(preview)
        TransitionSnapshot.matchCorners(preview, to: reduce || fallback ? target : card)
        card.isUserInteractionEnabled = false
        if !reduce && !fallback {
            // 在页面快照上淡出卡片快照，保持展开时的视觉连续。
            let compact = Self.imageView(TransitionSnapshot.image(card))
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
            TransitionSnapshot.matchCorners(preview, to: target)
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

    /// 关闭浮窗，并在完成后将原页面交给 `onClose`。
    ///
    /// 在收起转场期间调用此方法会在浮窗显示后执行关闭。若导航收起转场取消，关闭请求随之取消。
    /// 关闭完成时，控制器回到 `.idle` 并通知代理，随后调用 `onClose`。
    ///
    /// - Parameter animated: 是否使用动画关闭浮窗。传入 `false` 也可立即完成正在进行的关闭动画。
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

    /// 结束当前展示，移除窗口中的浮窗内容并解除内容控制器的挂载。手动停靠位置供下次展示使用。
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
        let wasDocking = snap != nil || edgePull != nil
        stopSnapAtCurrentPosition()
        guard let card else { return }
        if isDragging, let pan = card.gestureRecognizers?.first as? UIPanGestureRecognizer {
            card.frame = draggedFrame(at: card.frame.origin)
            dragOrigin = card.frame.origin
            pan.setTranslation(.zero, in: overlay)
        } else {
            card.frame = dockedFrame
            if wasDocking {
                updateCardFace(card, animated: false)
                finishDocking()
            }
        }
    }

    /// 当前显示形态在覆盖视图坐标系中的停靠矩形。展开时为卡片，收起时为边缘把手。
    private var dockedFrame: CGRect {
        let area = overlay.dockingArea
        let expanded = area.resolve(sideIsLeft: placement.left, docking: .keepsCardVisible, prefersOuterEdge: false) { maximum in
            placement.frame(in: area.bounds, preferredSize: preferredSize(for: maximum))
        }
        guard showsEdgeHandle else { return expanded }
        let size = FloatingCardView.handleHitSize
        let bounds = overlay.handleArea.bounds
        let handle = CGRect(x: placement.left ? bounds.minX : bounds.maxX - size.width,
                            y: expanded.midY - size.height / 2, width: size.width, height: size.height)
        return overlay.handleArea.resolve(handle, sideIsLeft: placement.left, docking: .keepsCardVisible, prefersOuterEdge: true)
    }

    private func draggedFrame(at origin: CGPoint) -> CGRect {
        // 按手指所在分区取得已测量的尺寸，再在整窗内定位，让拖动可以越过安全区边缘。
        let area = overlay.dockingArea
        let fitted = area.resolve(sideIsLeft: nil, docking: .keepsCardVisible, prefersOuterEdge: false) { maximum in
            let size = placement.frame(in: area.bounds, preferredSize: preferredSize(for: maximum)).size
            return CGRect(origin: origin, size: size)
        }
        return overlay.dragArea.resolve(CGRect(origin: origin, size: fitted.size), docking: configuration.docking)
    }

    /// 返回指定可用尺寸对应的首选内容尺寸。一次测量期间，相同可用尺寸复用同一结果。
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

    /// 停止吸附动画，并将卡片固定在屏幕上当前可见的位置，供下一次拖动或转场使用。
    private func stopSnapAtCurrentPosition() {
        edgePull = nil
        if let edgePreview {
            edgePreview.removeFromSuperview()
            self.edgePreview = nil
            card?.alpha = 1
        }
        guard let snap else { return }
        let position = card?.layer.presentation()?.frame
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
        if state == .collapsedToEdge, gesture.state == .began {
            setEdgeCollapsed(false, animated: true, interactive: true)
            if edgePull == nil { return }
        }
        if let pull = edgePull, let card {
            let travel = pull.end.minX - pull.start.minX
            let progress = min(1, max(0, gesture.translation(in: overlay).x / travel))
            card.frame = pull.start.offsetBy(dx: travel * progress, dy: (pull.end.minY - pull.start.minY) * progress)
            edgePreview?.frame = card.frame
            edgePreview?.show(card: card, exposure: edgeExposure(of: card.frame))
            cardHost?.setContentVisible(card.alpha > 0, animated: false)
            switch gesture.state {
            case .ended:
                let projected = progress + gesture.velocity(in: overlay).x * 0.15 / travel
                let reducedMotion = UIAccessibility.isReduceMotionEnabled || !UIView.areAnimationsEnabled
                let expand = reducedMotion ? progress * abs(travel) >= 32 : projected >= 0.5
                if expand { settle() } else { collapseToEdge() }
            case .cancelled, .failed:
                collapseToEdge()
            default: break
            }
            return
        }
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
            placement.updateVerticalFraction(of: dockedFrame, in: overlay.dockingArea.bounds)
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

    private func edgeExposure(of frame: CGRect) -> CGFloat {
        guard frame.width > 0 else { return 0 }
        let width = placement.left ? frame.maxX - overlay.bounds.minX : overlay.bounds.maxX - frame.minX
        return min(1, max(0, width / frame.width))
    }

    /// 将卡片或把手移至停靠位置。吸附路径超出同一可用区域时直接定位，避免动画穿过遮挡。
    private func settle(animated: Bool = true, interactive: Bool = false) {
        guard let card else { return }
        stopSnapAtCurrentPosition()
        let goal = dockedFrame
        let allowsMotion = interactive || (animated && UIView.areAnimationsEnabled && !UIAccessibility.isReduceMotionEnabled)
        let shouldAnimate = allowsMotion && overlay.handleArea.canAnimate(from: card.frame, to: goal)
        let isEdgeTransition = state == .collapsingToEdge || state == .expandingFromEdge
        if !shouldAnimate {
            updateCardFace(card, animated: false)
            card.frame = goal
            finishDocking()
            return
        }

        var destination = goal
        if isEdgeTransition {
            let collapsing = showsEdgeHandle
            let handleFrame = collapsing ? goal : card.frame
            let expanded = collapsing ? card.frame : goal
            // 内容以原尺寸移出窗口，把手沿着卡片朝向屏内的一侧一起移动。
            let outside = CGRect(x: placement.left ? overlay.bounds.minX - expanded.width : overlay.bounds.maxX,
                                 y: handleFrame.midY - expanded.height / 2,
                                 width: expanded.width, height: expanded.height)
            let start = !collapsing && !card.revealButton.isHidden ? outside : card.frame
            destination = collapsing ? outside : goal
            guard overlay.handleArea.canAnimate(from: start, to: destination) else {
                updateCardFace(card, animated: false)
                card.frame = goal
                finishDocking()
                return
            }
            card.setCollapsedToEdge(false, onLeft: placement.left)
            if !collapsing && !interactive { cardHost?.setContentVisible(true, animated: true) }
            card.frame = start
            card.layoutIfNeeded()

            let preview = FloatingEdgePreview(card: card, onLeft: placement.left)
            overlay.insertSubview(preview, belowSubview: card)
            preview.layoutIfNeeded()
            preview.show(card: card, exposure: edgeExposure(of: start))
            edgePreview = preview
            if interactive, abs(destination.minX - start.minX) >= 1 {
                edgePull = (start, destination)
                return
            }
        }

        let preview = edgePreview
        let initialExposure = edgeExposure(of: card.frame)
        let finalExposure = edgeExposure(of: destination)
        let animator = UIViewPropertyAnimator(duration: isEdgeTransition ? 0.28 : 0.22, curve: .easeOut) {
            preview?.frame = destination
            preview?.animateReveal(of: card, from: initialExposure, to: finalExposure)
            card.frame = destination
            card.layoutIfNeeded()
        }
        snap = animator
        animator.addCompletion { [weak self, weak animator] position in
            guard let self, let animator, snap === animator else { return }
            snap = nil
            edgePreview?.removeFromSuperview()
            edgePreview = nil
            card.alpha = 1
            if position == .end {
                card.frame = goal
                updateCardFace(card, animated: true)
                finishDocking()
            }
        }
        animator.startAnimation()
    }
}

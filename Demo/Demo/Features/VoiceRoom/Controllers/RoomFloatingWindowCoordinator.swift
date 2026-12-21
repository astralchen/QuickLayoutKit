import QuickLayoutKit
import UIKit

/// 管理当前窗口的语音房浮窗，并在房间列表与原房间页面之间协调导航。
@MainActor
final class RoomFloatingWindowCoordinator: FloatingWindowControllerDelegate {
    private(set) var floatingWindow: FloatingWindowController?
    private var roomID: String?
    private var mediaSources = Set<UUID>()
    private var collapsedForMedia = false

    /// 每个独立的媒体来源持有一个实例。释放请求时仍指向开始播放时的窗口。
    @MainActor
    final class MediaActivity {
        private let id = UUID()
        private weak var coordinator: RoomFloatingWindowCoordinator?

        func update(active: Bool, from page: UIViewController) {
            if active {
                guard coordinator == nil,
                      let tabs = page.appTabs else { return }
                coordinator = tabs.roomFloatingWindowCoordinator
                coordinator?.beginMedia(id)
            } else {
                coordinator?.endMedia(id)
                coordinator = nil
            }
        }

        isolated deinit { coordinator?.endMedia(id) }
    }

    private func beginMedia(_ id: UUID) {
        let first = mediaSources.isEmpty
        mediaSources.insert(id)
        guard first, let floatingWindow, floatingWindow.state == .floating || floatingWindow.state == .expandingFromEdge else { return }
        collapsedForMedia = true
        floatingWindow.collapseToEdge()
    }

    private func endMedia(_ id: UUID) {
        guard mediaSources.remove(id) != nil, mediaSources.isEmpty, collapsedForMedia else { return }
        floatingWindow?.expandFromEdge()
    }

    func floatingWindowController(_ controller: FloatingWindowController, didChangeStateFrom oldState: FloatingWindowController.State,
                                  to newState: FloatingWindowController.State) {
        guard controller === floatingWindow else { return }
        if newState == .expandingFromEdge {
            collapsedForMedia = false
        } else if newState == .collapsedToEdge, mediaSources.isEmpty, collapsedForMedia {
            controller.expandFromEdge()
        }
    }

    func floatingWindowController(_ controller: FloatingWindowController, didCollapse page: UIViewController) {
        if controller === floatingWindow, !mediaSources.isEmpty, controller.state == .floating {
            collapsedForMedia = true
            controller.collapseToEdge()
        }
    }

    /// 处理用户在列表中选择房间时已有的浮窗。
    ///
    /// - Returns: 当前浮窗接管同一房间的选择时返回 `true`。返回 `false` 时，列表继续打开所选房间。
    func handleSelection(_ room: RoomListing) -> Bool {
        guard let floatingWindow else { return false }
        if roomID == room.id, floatingWindow.state != .closing {
            floatingWindow.restore()
            return true
        }
        floatingWindow.close(animated: false)
        return false
    }

    /// 将位于导航栈顶的房间收起为浮窗，点开时从当前窗口的可见页面恢复。
    func collapseToFloatingWindow(_ stage: VoiceRoomViewController, room: RoomListing) {
        guard let window = stage.viewIfLoaded?.window, let nav = stage.navigationController,
              nav.topViewController === stage, floatingWindow == nil else { return }
        let controller = FloatingWindowController(window: window, positionStorageKey: "voiceRoom.floatingWindow.position",
                                                  usesSeparateWindow: true)
        let title = Localization.text(room.information.titleKey)
        let card = RoomFloatingWindowContentView(room: room, title: title)
        stage.view.endEditing(true)
        controller.delegate = self
        stage.isRetainedForFloatingWindow = true
        floatingWindow = controller
        roomID = room.id
        var configuration = FloatingWindowController.Configuration()
        configuration.contentSizeProvider = { card.sizeThatFits($0.maximumContentSize) }
        configuration.docking = .allowsEdgeCollapse
        configuration.restoreAccessibilityLabel = Localization.text("liveRoom.floatingWindow.restore", title)
        configuration.closeAccessibilityLabel = Localization.text("liveRoom.leave")
        let started = controller.collapse(stage, in: nav, contentView: card, configuration: configuration,
                                          resolveRestoreDestination: { [weak window, weak nav, weak previous = nav.viewControllers.dropLast().last] restore in
            guard let window else { return restore(nil) }
            Self.prepareRestore(in: window, originalNavigation: nav, previousPage: previous, restore: restore)
        }) { [weak self] page in
            if let stage = page as? VoiceRoomViewController {
                stage.isRetainedForFloatingWindow = false
                stage.endRoomPresentation()
            }
            self?.clear()
        }
        if !started {
            stage.isRetainedForFloatingWindow = false
            floatingWindow = nil
            roomID = nil
        }
    }

    private static func prepareRestore(in window: UIWindow, originalNavigation: UINavigationController?,
                                       previousPage: UIViewController?,
                                       restore: @escaping @MainActor (UINavigationController?) -> Void) {
        guard var visible = window.rootViewController else { return restore(nil) }
        var presenter = visible
        // 从业务窗口沿可见层级判断页面身份。跨页面时由窗口根容器或最上层弹层承载全屏房间。
        while true {
            if let transition = visible.transitionCoordinator {
                let scheduled = transition.animate(alongsideTransition: nil) { _ in
                    DispatchQueue.main.async {
                        prepareRestore(in: window, originalNavigation: originalNavigation, previousPage: previousPage, restore: restore)
                    }
                }
                if !scheduled { restore(nil) }
                return
            }
            if let presented = visible.presentedViewController {
                presenter = presented
                visible = presented
            } else if let tabs = visible as? UITabBarController, let selected = tabs.selectedViewController {
                visible = selected
            } else if let nav = visible as? UINavigationController, let top = nav.topViewController {
                visible = top
            } else if let split = visible as? UISplitViewController,
                      let column = split.viewControllers.last(where: { $0.viewIfLoaded?.window === window }) {
                visible = column
            } else {
                break
            }
        }
        guard visible.viewIfLoaded?.window === window, !presenter.isBeingDismissed,
              !presenter.isBeingPresented else { return restore(nil) }
        if visible === previousPage, let originalNavigation, originalNavigation.topViewController === visible {
            return restore(originalNavigation)
        }
        let host = RoomOverlayNavigationController()
        presenter.present(host, animated: false) {
            // UIKit 在 present 的完成回调返回后才释放本次转场的 coordinator。
            DispatchQueue.main.async {
                restore(host)
                if host.viewControllers.count == 1 { host.dismiss(animated: false) }
            }
        }
    }

    func floatingWindowController(_ controller: FloatingWindowController, didRestore page: UIViewController) {
        releaseFloatingPage(page)
    }

    func floatingWindowController(_ controller: FloatingWindowController, didCancelCollapseOf page: UIViewController) {
        releaseFloatingPage(page)
    }

    private func releaseFloatingPage(_ page: UIViewController) {
        (page as? VoiceRoomViewController)?.isRetainedForFloatingWindow = false
        clear()
    }

    private func clear() {
        mediaSources.removeAll()
        collapsedForMedia = false
        floatingWindow = nil
        roomID = nil
    }
}

/// 在当前页面或弹层上方用全屏导航执行房间的 Zoom，返回或收起为浮窗后撤下透明容器。
private final class RoomOverlayNavigationController: AppNavigationController {
    private let backdrop = UIViewController()
    private var hasShownRoom = false

    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        backdrop.view.backgroundColor = .clear
        // 占位页保持导航栏的布局高度，让房间从 Zoom 第一帧就拿到完整的顶部安全区。
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        backdrop.navigationItem.standardAppearance = appearance
        backdrop.navigationItem.scrollEdgeAppearance = appearance
        backdrop.navigationItem.compactAppearance = appearance
        backdrop.navigationItem.compactScrollEdgeAppearance = appearance
        setViewControllers([backdrop], animated: false)
    }

    required init?(coder: NSCoder) { nil }

    override func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        super.navigationController(navigationController, didShow: viewController, animated: animated)
        if viewController === backdrop {
            if hasShownRoom { dismiss(animated: false) }
        } else {
            hasShownRoom = true
        }
    }
}

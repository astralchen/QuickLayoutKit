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
                      let tabs = page.tabBarController as? AppTabBarController else { return }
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
        guard first, let floatingWindow, floatingWindow.state == .expanded || floatingWindow.state == .expandingFromEdge else { return }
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

    func floatingWindowController(_ controller: FloatingWindowController, didShow page: UIViewController) {
        if controller === floatingWindow, !mediaSources.isEmpty, controller.state == .expanded {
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
    func minimize(_ stage: VoiceRoomViewController, room: RoomListing) {
        guard let window = stage.viewIfLoaded?.window, let nav = stage.navigationController,
              nav.topViewController === stage, floatingWindow == nil else { return }
        let controller = FloatingWindowController(window: window, positionStorageKey: "voiceRoom.floatingWindow.position",
                                                  usesSeparateWindow: true)
        let title = Localization.text(room.information.titleKey)
        let card = RoomFloatingWindowContentView(room: room, title: title)
        stage.view.endEditing(true)
        controller.delegate = self
        stage.isMinimized = true
        floatingWindow = controller
        roomID = room.id
        let started = controller.minimize(stage, in: nav, contentView: card, configuration: .init(
            contentSizeProvider: { card.sizeThatFits($0.maximumContentSize) },
            docking: .allowsHiding,
            restoreAccessibilityLabel: Localization.text("liveRoom.floatingWindow.restore", title)
        ), resolveRestoreNavigationController: { [weak window, weak nav, weak previous = nav.viewControllers.dropLast().last] restore in
            guard let window else { return restore(nil) }
            Self.prepareRestore(in: window, originalNavigation: nav, previousPage: previous, restore: restore)
        }) { [weak self] page in
            if let stage = page as? VoiceRoomViewController {
                stage.isMinimized = false
                stage.endRoomPresentation()
            }
            self?.clear()
        }
        if !started {
            stage.isMinimized = false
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
        (page as? VoiceRoomViewController)?.isMinimized = false
        clear()
    }

    private func clear() {
        mediaSources.removeAll()
        collapsedForMedia = false
        floatingWindow = nil
        roomID = nil
    }
}

/// 在当前页面或弹层上方用全屏导航执行房间的 Zoom，返回或最小化后撤下透明容器。
private final class RoomOverlayNavigationController: UINavigationController, UINavigationControllerDelegate {
    private let backdrop = UIViewController()
    private var hasShownRoom = false

    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        backdrop.view.backgroundColor = .clear
        setViewControllers([backdrop], animated: false)
        setNavigationBarHidden(true, animated: false)
        delegate = self
    }

    required init?(coder: NSCoder) { nil }

    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        setNavigationBarHidden(viewController === backdrop, animated: animated)
    }

    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        if viewController === backdrop {
            if hasShownRoom { dismiss(animated: false) }
        } else {
            hasShownRoom = true
        }
    }
}

/// 显示房间封面和标题的浮窗内容视图。
private final class RoomFloatingWindowContentView: UIView {
    private let cover: UIImageView
    private let shade = CAGradientLayer()
    private let name = UILabel()

    init(room: RoomListing, title: String) {
        cover = UIImageView(image: UIImage(named: room.coverAssetName))
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        addSubview(cover)
        shade.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.85).cgColor]
        layer.addSublayer(shade)
        name.font = .preferredFont(forTextStyle: .caption1)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 2
        name.textColor = .white
        name.text = title
        addSubview(name)
    }

    required init?(coder: NSCoder) { nil }

    /// 返回适合给定空间的 3:4 封面尺寸，最大宽度为 108 点。
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = min(108, size.width, size.height * 3 / 4)
        return CGSize(width: width, height: width * 4 / 3)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cover.frame = bounds
        shade.frame = CGRect(x: 0, y: bounds.midY, width: bounds.width, height: bounds.height / 2)
        let width = max(0, bounds.width - 16)
        let height = min(name.sizeThatFits(CGSize(width: width, height: bounds.height)).height, bounds.height / 2)
        name.frame = CGRect(x: 8, y: bounds.maxY - 8 - height, width: width, height: height)
    }
}

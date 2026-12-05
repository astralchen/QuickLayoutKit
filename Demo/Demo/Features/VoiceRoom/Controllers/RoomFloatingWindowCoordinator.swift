import QuickLayoutKit
import UIKit

/// 管理当前窗口的语音房浮窗，并在房间列表与原房间页面之间协调导航。
@MainActor
final class RoomFloatingWindowCoordinator: FloatingWindowControllerDelegate {
    private var floatingWindow: FloatingWindowController?
    private var roomID: String?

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

    /// 将位于导航栈顶的房间页面收起为浮窗，并记住恢复时使用的标签页和导航控制器。
    func minimize(_ stage: VoiceRoomViewController, room: RoomListing) {
        guard let window = stage.viewIfLoaded?.window, let nav = stage.navigationController,
              nav.topViewController === stage, floatingWindow == nil else { return }
        let tabs = nav.tabBarController as? AppTabBarController
        let origin = tabs?.selectedFeature
        let controller = FloatingWindowController(window: window, positionStorageKey: "voiceRoom.floatingWindow.position")
        let title = Localization.text(room.information.titleKey)
        let card = RoomFloatingWindowContentView(room: room, title: title)
        stage.view.endEditing(true)
        controller.delegate = self
        stage.isMinimized = true
        let started = controller.minimize(stage, in: nav, contentView: card, configuration: .init(
            contentSizeProvider: { card.sizeThatFits($0.maximumContentSize) },
            restoreAccessibilityLabel: Localization.text("liveRoom.floatingWindow.restore", title)
        ), prepareToRestore: { [weak nav, weak tabs] in
            guard let nav else { return false }
            // 浮窗可能在其他标签页的面板上方被点按。先收起面板，再切回原标签页。
            let root: UIViewController = tabs ?? nav
            if root.presentedViewController != nil { root.dismiss(animated: false) }
            if let origin { tabs?.select(origin) }
            return true
        }) { [weak self] page in
            if let stage = page as? VoiceRoomViewController {
                stage.isMinimized = false
                stage.endRoomPresentation()
            }
            self?.clear()
        }
        if started {
            floatingWindow = controller
            roomID = room.id
        } else {
            stage.isMinimized = false
        }
    }

    func floatingWindowController(_ controller: FloatingWindowController, didRestore page: UIViewController) {
        (page as? VoiceRoomViewController)?.isMinimized = false
        clear()
    }

    private func clear() {
        floatingWindow = nil
        roomID = nil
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

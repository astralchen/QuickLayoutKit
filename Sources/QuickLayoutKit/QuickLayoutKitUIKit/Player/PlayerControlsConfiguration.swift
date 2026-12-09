import UIKit

public enum PlayerControlsPlacement: Sendable {
    case inline, fullscreen
}

public enum PlayerControlPart: Sendable {
    case playbackButton, timeline, fullscreenButton, moreButton, pictureInPictureButton
}

public enum PlayerControlsSlot: Sendable {
    case overlay
    case part(PlayerControlPart)
}

@MainActor
public protocol PlayerControlFactory: AnyObject {
    func makeDefaultView(for part: PlayerControlPart) -> UIView
    func bind(_ button: UIButton, to action: PlayerControlAction)
}

public enum PlayerControlAction: Sendable {
    case showMore, userBack
}

@MainActor
public protocol PlayerControlsUpdating: AnyObject {
    func updateControls(using player: VideoPlayerViewController)
}

// 整组替换返回的 UIView 可实现此协议，要求铺满可用安全区。
@MainActor
public protocol PlayerFullHeightOverlay: AnyObject {
    var interactiveViews: [UIView] { get }
    var subtitleAvoidanceViews: [UIView] { get }
}

@MainActor
public struct PlayerControlsConfiguration {
    public var allowsDoubleTapSeek = true
    public var allowsLongPressSpeed = true
    public var makeView: ((PlayerControlsSlot, PlayerControlsPlacement, any PlayerControlFactory) -> UIView?)?
    public init() {}
}

/// 全高内容的透明区域由播放器接收单击或滑动。
final class PlayerOverlayHost: UIView {
    weak var overlay: UIView?
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event), hit !== self else { return nil }
        guard let full = overlay as? any PlayerFullHeightOverlay else { return hit }
        return full.interactiveViews.contains(where: { hit.isDescendant(of: $0) }) ? hit : nil
    }
}

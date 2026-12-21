import Testing
import UIKit
@testable import Demo

@MainActor
@Suite(.serialized)
struct MediaAndRoomAdaptiveLayoutTests {
    @available(iOS 26, *)
    @Test func playbackControlsStayTogetherWhenDetailResizes() async throws {
        let item = AttachmentPreviewItem(id: UUID(), url: URL(fileURLWithPath: "/video.mp4"),
            thumbnailURL: nil, title: "Video", kind: .video)
        let preview = AttachmentPreviewController(items: [item], initialIndex: 0, playbackCoordinator: .init())
        defer { preview.completeDismissal() }
        try await verifyDetail(preview) {
            [preview.chrome.closeButton, preview.chrome.playbackControls, preview.chrome.playbackControls.slider]
        }
    }

    @available(iOS 26, *)
    @Test func roomComposerRemainsInVisibleDetail() async throws {
        let room = VoiceRoomViewController()
        try await verifyDetail(UINavigationController(rootViewController: room)) {
            if !room.isShowingMessageComposer {
                guard let message = room.actionBarView.allSubviews(of: UIControl.self).first(where: {
                    $0.accessibilityIdentifier == "liveRoom.message.button"
                }) else { return [] }
                activate(message)
                room.view.layoutIfNeeded()
            }
            let identifiers = ["liveRoom.message.input", "liveRoom.message.send", "liveRoom.message.cancel"]
            return identifiers.compactMap { id in
                room.actionBarView.allSubviews(of: UIView.self).first { $0.accessibilityIdentifier == id }
            }
        }
    }

    @available(iOS 26, *)
    private func verifyDetail(_ controller: UIViewController, controls: () -> [UIView]) async throws {
        let split = UISplitViewController(style: .doubleColumn)
        split.preferredSplitBehavior = .tile
        split.preferredDisplayMode = .oneBesideSecondary
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        if pad {
            split.setViewController(UIViewController(), for: .primary)
            split.setViewController(controller, for: .secondary)
        }
        let window = pad ? try makeVisibleTestWindow(rootViewController: split)
                         : try await makeAppearedTestWindow(rootViewController: controller)
        let detail = (controller as? UINavigationController)?.topViewController ?? controller
        let keyboard = TestKeyboard()
        let previous = window.windowScene?.keyWindow
        if detail is VoiceRoomViewController { window.makeKeyAndVisible() }
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKey()
        }
        let canTile = pad && split.traitCollection.horizontalSizeClass == .regular
        for sidebar in (canTile ? [true, false] : [false]) {
            if canTile {
                if sidebar { split.show(.primary) } else { split.hide(.primary) }
            }
            var measurements = ""
            let settled = await waitForCondition {
                window.layoutIfNeeded()
                let safe = detail.view.convert(detail.view.safeAreaLayoutGuide.layoutFrame, to: window)
                var cuts: [CGRect] = []
                #if compiler(>=6.4)
                if #available(iOS 27.1, *) { cuts = window.reservedRegions(kind: .division).map(\.frame) }
                #endif
                let frames = controls().map { $0.convert($0.bounds, to: window) }
                measurements = "window \(window.bounds), sidebar \(sidebar), safe \(safe), divisions \(cuts), controls \(frames)"
                if canTile {
                    guard split.displayMode == (sidebar ? .oneBesideSecondary : .secondaryOnly),
                          sidebar ? safe.width < window.bounds.width - 100 : safe.width > window.bounds.width - 50
                    else { return false }
                }
                return frames.count == 3 && frames.allSatisfy { frame in
                    !frame.isEmpty && window.bounds.contains(frame) && frame.minX >= safe.minX - 1
                        && frame.maxX <= safe.maxX + 1 && !cuts.contains(where: { $0.intersects(frame) })
                }
            }
            print(measurements)
            #expect(settled, "\(measurements)")
        }
        // 点击消息按钮会让输入框成为第一响应者。移除窗口前等系统结束键盘转场。
        if detail is VoiceRoomViewController { await keyboard.dismiss(in: window) }
    }
}

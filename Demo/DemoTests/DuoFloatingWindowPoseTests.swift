import UIKit
import XCTest
@testable import QuickLayoutKitUIKit
@testable import Demo

@MainActor
final class DuoFloatingWindowPoseTests: XCTestCase {
    func testVerticalDragThroughCameraKeepsHorizontalPosition() throws {
        #if compiler(>=6.4)
        guard #available(iOS 27.1, *) else { throw XCTSkip("Requires hardware reserved regions") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = try XCTUnwrap(scene.windows.first(where: \.isKeyWindow))
        let page = try XCTUnwrap(window.rootViewController)
        let controller = FloatingWindowController(window: window)
        let content = UIView()
        XCTAssertTrue(controller.collapseToFloatingWindow(page, contentView: content, animated: false,
                                          onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        defer { controller.close(animated: false) }
        let card = try XCTUnwrap(content.superview)
        let overlay = try XCTUnwrap(card.superview)
        overlay.layoutIfNeeded()
        guard let camera = overlay.reservedRegions(kind: .occlusion).first?.frame else {
            throw XCTSkip("Requires a visible camera occlusion")
        }
        let origin = card.frame.origin
        let size = card.bounds.size
        let x = min(max(overlay.bounds.minX, camera.midX - size.width / 2), overlay.bounds.maxX - size.width)
        let pan = CardTestPan()
        pan.state = .began
        controller.drag(pan)
        pan.state = .changed
        let startY = min(camera.maxY, overlay.bounds.maxY - size.height)
        let endY = max(overlay.bounds.minY, camera.minY - size.height)
        for y in stride(from: startY, through: endY, by: -1) {
            pan.movement = CGPoint(x: x - origin.x, y: y - origin.y)
            controller.drag(pan)
            XCTAssertEqual(card.frame.minX, x, accuracy: 0.01)
            XCTAssertEqual(card.frame.minY, y, accuracy: 0.01)
        }
        pan.state = .ended
        controller.drag(pan)
        XCTAssertTrue(card.frame.intersection(camera).isEmpty)
        #else
        throw XCTSkip("Requires the iOS 27.1 SDK")
        #endif
    }

    func testManualDockReturnsAfterUnfolding() async throws {
        #if compiler(>=6.4)
        guard #available(iOS 27.1, *), ProcessInfo.processInfo.environment["VERIFY_FLOATING_WINDOW_PARTIAL_POSE"] == "1" else {
            throw XCTSkip("Requires the Duo Device Hub pose driver")
        }
        continueAfterFailure = false
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let window = try XCTUnwrap(windows.first(where: \.isKeyWindow))
        let page = try XCTUnwrap(window.rootViewController)
        let controller = FloatingWindowController(window: window)
        let content = UIView()
        // 宽度超过半屏，使竖向折叠带也必定与原停靠位置相交。
        let size = CGSize(width: window.bounds.width * 0.6, height: window.bounds.height * 0.35)
        var config = FloatingWindowController.Configuration()
        config.preferredContentSize = size
        XCTAssertTrue(controller.collapseToFloatingWindow(page, contentView: content, configuration: config,
                                          animated: false, onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        defer { controller.close(animated: false) }
        let card = try XCTUnwrap(content.superview)
        let overlay = try XCTUnwrap(card.superview)
        func fold() -> CGRect? { overlay.reservedRegions(kind: .division).first?.frame }
        XCTAssertNil(fold())
        let initial = card.frame
        let pan = CardTestPan()
        pan.state = .began
        controller.drag(pan)
        pan.movement = CGPoint(x: -overlay.bounds.width, y: overlay.bounds.midY - initial.midY)
        pan.state = .ended
        controller.drag(pan)
        let docked = card.frame
        XCTAssertLessThan(docked.midX, overlay.bounds.midX)
        XCTAssertNotEqual(docked, initial)
        print("MANUAL_DOCK", docked)
        print("FLOATING_WINDOW_POSE_REQUEST partial")
        let avoided = await waitForCondition(attempts: 1500) {
            guard let region = fold() else { return false }
            return !docked.intersection(region).isEmpty && card.frame.intersection(region).isEmpty && !card.frame.isEmpty
        }
        XCTAssertTrue(avoided)
        print("FOLDED_DOCK", card.frame, "DIVISION", try XCTUnwrap(fold()))
        print("FLOATING_WINDOW_POSE_REQUEST open")
        let restored = await waitForCondition(attempts: 1500) { fold() == nil && card.frame == docked }
        print("UNFOLDED_DOCK", card.frame)
        XCTAssertTrue(restored)
        #else
        throw XCTSkip("Requires the iOS 27.1 SDK")
        #endif
    }

    /// 按测试输出的标记在 Device Hub 中半折叠、旋转和展开设备，验证两个折叠方向的实际保留区域。
    func testFloatingWindowAcrossBothPartialPoses() async throws {
        #if compiler(>=6.4)
        guard #available(iOS 27.1, *), ProcessInfo.processInfo.environment["VERIFY_FLOATING_WINDOW_PARTIAL_POSE"] == "1" else {
            throw XCTSkip("Requires the Duo Device Hub pose driver")
        }
        continueAfterFailure = false
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let window = try XCTUnwrap(windows.first(where: \.isKeyWindow))
        let page = try XCTUnwrap(window.rootViewController)
        let floatingWindow = FloatingWindowController(window: window)
        let content = UIView()
        let extent = floor(min(window.bounds.width, window.bounds.height) * 0.84)
        let size = CGSize(width: extent, height: extent)
        var config = FloatingWindowController.Configuration()
        config.contentSizeProvider = { context in
            let side = min(extent, context.maximumContentSize.width, context.maximumContentSize.height)
            return CGSize(width: side, height: side)
        }
        config.docking = .allowsEdgeCollapse
        var restored = false
        XCTAssertTrue(floatingWindow.collapseToFloatingWindow(page, contentView: content, configuration: config, animated: false,
                                             onCollapse: {}, onRestore: { original in
            restored = original === page
            return restored
        }, onClose: { _ in }))
        let card = try XCTUnwrap(content.superview as? FloatingWindowCardView)
        let overlay = try XCTUnwrap(card.superview)
        func fold() -> CGRect? { overlay.reservedRegions(kind: .division).first?.frame }
        func clearOfFold(_ fold: CGRect) -> Bool {
            let overlap = fold.intersection(card.frame)
            return overlap.isNull || overlap.isEmpty
        }
        XCTAssertNil(fold())
        let initialBounds = overlay.bounds
        print("FLOATING_WINDOW_POSE_REQUEST partial")
        let firstReady = await waitForCondition(attempts: 5000) {
            guard let rect = fold() else { return false }
            return clearOfFold(rect)
        }
        XCTAssertTrue(firstReady)
        let first = try XCTUnwrap(fold())
        XCTAssertEqual(initialBounds, overlay.bounds)
        XCTAssertNotEqual(card.bounds.size, size)
        XCTAssertEqual(card.bounds.width, card.bounds.height)
        print("FLOATING_WINDOW_POSE_FIRST", overlay.bounds, first, card.frame)
        let tuck = try XCTUnwrap(card.restoreButton.accessibilityCustomActions?.first)
        XCTAssertEqual(tuck.actionHandler?(tuck), true)
        let tucked = await waitForCondition {
            let handle = card.revealButton.convert(card.revealButton.bounds, to: overlay)
            return handle.width == 44 && handle.maxX == overlay.bounds.maxX
                && clearOfFold(first)
        }
        XCTAssertTrue(tucked)
        var rotated = false
        for turn in 1...4 {
            print("FLOATING_WINDOW_POSE_REQUEST rotate", turn)
            rotated = await waitForCondition(attempts: 650) {
                guard let rect = fold(), (rect.width > rect.height) != (first.width > first.height) else { return false }
                let handle = card.revealButton.convert(card.revealButton.bounds, to: overlay)
                return clearOfFold(rect) && overlay.bounds.contains(handle) && handle.width >= 44 && handle.height >= 44
            }
            let handle = card.revealButton.convert(card.revealButton.bounds, to: overlay)
            print("FLOATING_WINDOW_POSE_ROTATION", turn, overlay.bounds, String(describing: fold()), card.frame, handle)
            if rotated { break }
        }
        XCTAssertEqual(card.bounds.size, FloatingWindowCardView.handleHitSize)
        XCTAssertTrue(rotated, "Window \(overlay.bounds), division \(String(describing: fold())), card \(card.frame), handle \(card.revealButton.frame)")
        print("FLOATING_WINDOW_POSE_SECOND", overlay.bounds, try XCTUnwrap(fold()), card.frame)
        card.revealButton.sendActions(for: .touchUpInside)
        XCTAssertFalse(card.restoreButton.isHidden)
        print("FLOATING_WINDOW_POSE_REQUEST open")
        let opened = await waitForCondition(attempts: 5000) {
            fold() == nil && card.bounds.size == size
        }
        XCTAssertTrue(opened)
        card.restoreButton.sendActions(for: .touchUpInside)
        let finished = await waitForCondition { restored && floatingWindow.state == .idle }
        XCTAssertTrue(finished)
        #else
        throw XCTSkip("Requires the iOS 27.1 SDK")
        #endif
    }
}

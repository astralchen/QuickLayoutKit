import UIKit
import XCTest
@testable import QuickLayoutKitUIKit
@testable import Demo

@MainActor
final class DuoFloatingWindowPoseTests: XCTestCase {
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
        let config = FloatingWindowController.Configuration(contentSizeProvider: { context in
            let side = min(extent, context.maximumContentSize.width, context.maximumContentSize.height)
            return CGSize(width: side, height: side)
        }, docking: .allowsHiding)
        var restored = false
        XCTAssertTrue(floatingWindow.minimize(page, contentView: content, configuration: config, animated: false,
                                             onMinimize: {}, onRestore: { original in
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
            return handle.width == 44 && handle.maxX == overlay.safeAreaLayoutGuide.layoutFrame.maxX - 4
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
        XCTAssertEqual(card.bounds.width, card.bounds.height)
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

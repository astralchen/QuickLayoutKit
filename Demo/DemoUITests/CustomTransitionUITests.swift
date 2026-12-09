import XCTest

final class CustomTransitionUITests: XCTestCase {
    @MainActor private func openTransitionAlbum() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en", "-transition-test-events"]
        app.launch()
        let menu = app.collectionViews.firstMatch
        let route = app.cells["demo.customTransition.title"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        for _ in 0..<8 where !route.isHittable { menu.swipeUp() }
        XCTAssertTrue(route.isHittable)
        route.tap()

        let album = app.buttons["transition.album.sintel"]
        XCTAssertTrue(album.waitForExistence(timeout: 5))
        album.tap()
        return app
    }

    @MainActor func testIPadSplitPlayerFollowsDeviceAcrossFullscreenExit() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let initial = device.orientation
        defer { if initial.isLandscape || initial.isPortrait { device.orientation = initial } }
        device.orientation = .portrait
        let app = openTransitionAlbum()
        app.buttons["transition.openPlayer"].tap()
        let toggle = app.buttons["transition.playPause"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        let fullscreen = app.otherElements["playback.fullscreen.container"].firstMatch
        let button = app.buttons["playback.fullscreen"].firstMatch
        button.tap()
        XCTAssertTrue(fullscreen.waitForExistence(timeout: 5))
        device.orientation = .landscapeLeft
        let landscape = NSPredicate { _, _ in fullscreen.frame.width > fullscreen.frame.height }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landscape, object: nil)], timeout: 5), .completed)
        button.tap()
        XCTAssertTrue(fullscreen.waitForNonExistence(timeout: 5))
        XCTAssertTrue(toggle.isHittable)
        device.orientation = .portrait
        let window = app.windows.firstMatch
        let portrait = NSPredicate { _, _ in window.frame.height > window.frame.width && toggle.isHittable }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portrait, object: nil)], timeout: 5), .completed)
    }

    @MainActor func testMultilevelInteractiveCancellationAndRetry() {
        continueAfterFailure = false
        let original = XCUIDevice.shared.orientation
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = original }

        let app = openTransitionAlbum()
        let album = app.buttons["transition.album.sintel"]
        app.buttons["transition.nextAlbum"].tap()
        let open = app.buttons["transition.openPlayer"]
        open.tap()
        let queue = app.buttons["transition.openQueue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        let toggle = app.buttons["transition.playPause"]
        XCTAssertEqual(toggle.label, "Pause")
        toggle.tap()
        XCTAssertEqual(toggle.label, "Play")
        let slider = app.sliders["transition.progress"]
        slider.adjust(toNormalizedSliderPosition: 0.35)
        let progress = slider.value as? String
        XCTAssertNotNil(progress)

        queue.tap()
        let close = app.buttons["transition.closeQueue"]
        XCTAssertTrue(close.waitForExistence(timeout: 4), app.debugDescription)
        let window = app.windows.firstMatch
        func drag(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat) {
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: endX, dy: endY))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        }
        drag(0.002, 0.5, 0.82, 0.5)
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(queue.isHittable)

        drag(0.5, 0.24, 0.5, 0.37)
        // 标识仅在业务动画收到 .cancelled 后才出现，手势未起动会使断言失败。
        let resumed = app.buttons["transition.playPause.afterCancellation"]
        XCTAssertTrue(resumed.waitForExistence(timeout: 5))
        XCTAssertEqual(resumed.label, "Play")
        XCTAssertEqual(slider.value as? String, progress)
        slider.adjust(toNormalizedSliderPosition: 0.72)
        XCTAssertNotEqual(slider.value as? String, progress)
        resumed.tap()
        XCTAssertEqual(resumed.label, "Pause")

        drag(0.5, 0.24, 0.5, 0.88)
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertFalse(queue.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(album.waitForExistence(timeout: 5))
    }
}

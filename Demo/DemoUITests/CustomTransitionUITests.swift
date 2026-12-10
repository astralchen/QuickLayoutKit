import XCTest

final class CustomTransitionUITests: XCTestCase {
    @MainActor private func openProgram(language: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-quicklayoutkit.demo.locale.identifier", language, "-transition-test-events"]
        app.launch()
        let sidebar = app.buttons["Show Sidebar"]
        if sidebar.exists && sidebar.isHittable { sidebar.tap() }
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText(language == "en" ? "Custom Transitions" : "自定义转场")
        app.cells["demo.customTransition.title"].tap()
        let hide = app.buttons["Hide Sidebar"]
        if hide.exists && hide.isHittable { hide.tap() }
        XCTAssertTrue(app.buttons["transition.film.sintel"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor private func openFilmDetail() -> XCUIApplication {
        let app = openProgram()
        app.buttons["transition.film.sintel"].tap()
        return app
    }

    @MainActor func testProgramSelectionAndQueueKeepCurrentFilm() {
        continueAfterFailure = false
        let app = openProgram(language: "zh-Hans")
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }

        capture("展映片单")
        app.buttons["transition.film.bunny"].tap()
        let play = app.buttons["transition.openPlayer"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["大雄兔"].exists)
        capture("影片详情")
        play.tap()
        let control = app.buttons["transition.playPause"]
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        control.tap()
        capture("放映厅")
        let queue = app.buttons["transition.openQueue"]
        queue.tap()
        let selected = app.buttons["transition.queue.bunny"]
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertTrue(selected.isSelected)
        capture("播放队列")
        selected.tap()
        XCTAssertEqual(control.label, "播放")
        queue.tap()
        app.buttons["transition.queue.dream"].tap()
        XCTAssertTrue(app.staticTexts["大象之梦"].waitForExistence(timeout: 5))
        XCTAssertEqual(control.label, "暂停")
        queue.tap()
        XCTAssertTrue(app.buttons["transition.queue.dream"].isSelected)
        app.buttons["transition.closeQueue"].tap()
        XCTAssertTrue(control.isHittable)
    }

    @MainActor func testIPadFullscreenFitsWindowAcrossRotationAndExit() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let initial = device.orientation
        defer { if initial.isLandscape || initial.isPortrait { device.orientation = initial } }
        device.orientation = .portrait
        let app = openFilmDetail()
        app.buttons["transition.openPlayer"].tap()
        let toggle = app.buttons["transition.playPause"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        let fullscreen = app.otherElements["playback.fullscreen.container"].firstMatch
        let button = app.buttons["transition.enterFullscreen"]
        button.tap()
        XCTAssertTrue(fullscreen.waitForExistence(timeout: 5))
        device.orientation = .landscapeLeft
        // iPad 窗口化时，横持设备也可以保留窄竖窗。播放器应始终填满所属窗口。
        let window = app.windows.containing(.other, identifier: "playback.fullscreen.container").firstMatch
        let fillsWindow = NSPredicate { _, _ in
            guard window.exists, fullscreen.exists else { return false }
            return abs(fullscreen.frame.width - window.frame.width) < 2
                && abs(fullscreen.frame.height - window.frame.height) < 2
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: fillsWindow, object: nil)], timeout: 5), .completed, app.debugDescription)
        let exit = fullscreen.buttons["playback.fullscreen"].firstMatch
        if !exit.isHittable { fullscreen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(exit.isHittable, app.debugDescription)
        exit.tap()
        XCTAssertTrue(fullscreen.waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(toggle.isHittable)
        device.orientation = .portrait
        XCTAssertTrue(toggle.isHittable)
        XCTAssertEqual(toggle.label, "Play")
    }

    @MainActor func testMultilevelInteractiveCancellationAndRetry() {
        continueAfterFailure = false
        let original = XCUIDevice.shared.orientation
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = original }

        let app = openFilmDetail()
        let poster = app.buttons["transition.film.sintel"]
        app.buttons["transition.relatedFilm"].tap()
        let open = app.buttons["transition.openPlayer"]
        open.tap()
        let queue = app.buttons["transition.openQueue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        let toggle = app.buttons["transition.playPause"]
        XCTAssertEqual(toggle.label, "Pause")
        toggle.tap()
        XCTAssertEqual(toggle.label, "Play")
        let slider = app.descendants(matching: .any)["transition.progress"].firstMatch
        let firstPosition = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
        // 触摸从滑块开始，即使随后向下拖出轨道，也应由滑块持续接收。
        let belowSlider = firstPosition.withOffset(CGVector(dx: 0, dy: 100))
        firstPosition.press(forDuration: 0.15, thenDragTo: belowSlider, withVelocity: .slow, thenHoldForDuration: 0.25)
        XCTAssertTrue(toggle.isHittable)
        XCTAssertFalse(app.buttons["transition.playPause.afterCancellation"].exists)
        firstPosition.tap()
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
        let secondPosition = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.5))
        firstPosition.press(forDuration: 0.25, thenDragTo: secondPosition)
        XCTAssertNotEqual(slider.value as? String, progress)
        resumed.tap()
        XCTAssertEqual(resumed.label, "Pause")

        drag(0.5, 0.24, 0.5, 0.88)
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertFalse(queue.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(poster.waitForExistence(timeout: 5))
    }
}

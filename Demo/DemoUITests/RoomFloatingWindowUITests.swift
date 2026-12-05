import XCTest

@MainActor
final class RoomFloatingWindowUITests: XCTestCase {
    private func enterRoom() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons.matching(identifier: "app.tab.voiceRoom").element(boundBy: 0).tap()
        app.buttons["liveRoom.lobby.join.9527"].tap()
        return app
    }

    private func minimize(_ app: XCUIApplication) {
        app.buttons["liveRoom.exit.menu"].tap()
        app.buttons["最小化"].tap()
        XCTAssertTrue(app.buttons["floatingWindow.restore"].waitForExistence(timeout: 5))
    }

    func testCompareSystemAndFloatingWindowTransitions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let sidebar = app.buttons["Show Sidebar"]
        if sidebar.exists, sidebar.isHittable { sidebar.tap() }
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Floating Window Transitions")
        app.cells["demo.floatingWindow.title"].tap()
        let modes = app.segmentedControls["floatingExample.mode"]
        let open = app.buttons["floatingExample.open"]
        let minimize = app.buttons["floatingExample.minimize"]
        let restore = app.buttons["floatingWindow.restore"]
        let radius = app.sliders["floatingExample.cornerRadius"]
        XCTAssertEqual(radius.value as? String, "14 pt")
        radius.adjust(toNormalizedSliderPosition: 0.8)
        let selectedRadius = radius.value as? String
        XCTAssertNotNil(selectedRadius)
        XCTAssertNotEqual(selectedRadius, "14 pt")
        var names = ["Push", "Floating window"]
        if #available(iOS 18.0, *) { names.insert("Zoom", at: 1) }
        for mode in names {
            modes.buttons[mode].tap()
            XCTAssertEqual(radius.value as? String, selectedRadius)
            open.tap()
            XCTAssertTrue(minimize.waitForExistence(timeout: 5))
            minimize.tap()
            if mode == "Floating window" {
                XCTAssertTrue(restore.waitForExistence(timeout: 5))
                let docked = restore.frame
                radius.adjust(toNormalizedSliderPosition: 0.25)
                XCTAssertNotEqual(radius.value as? String, selectedRadius)
                XCTAssertEqual(restore.frame, docked)
                restore.tap()
                XCTAssertTrue(minimize.waitForExistence(timeout: 5))
                minimize.tap()
                app.buttons["floatingWindow.close"].tap()
            }
            XCTAssertTrue(open.waitForExistence(timeout: 5))
        }
        XCTAssertTrue(modes.buttons["Floating window"].isSelected)
    }

    func testDragAcrossTabsRestoreAndClose() {
        let app = enterRoom()
        let follow = app.buttons["liveRoom.follow.button"]
        follow.tap()
        let followed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '已关注'"), object: follow)
        XCTAssertEqual(XCTWaiter.wait(for: [followed], timeout: 5), .completed)
        minimize(app)
        let restore = app.buttons["floatingWindow.restore"]
        let frame = app.windows.firstMatch.frame
        let start = restore.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        let end = start.withOffset(CGVector(dx: frame.minX + 65 - restore.frame.midX,
                                            dy: frame.midY + 40 - restore.frame.midY))
        start.press(forDuration: 0.12, thenDragTo: end)
        XCTAssertLessThan(restore.frame.midX, frame.midX)
        let lastFrame = restore.frame
        app.buttons.matching(identifier: "app.tab.video").element(boundBy: 0).tap()
        XCTAssertEqual(restore.frame.minX, lastFrame.minX, accuracy: 2)
        XCTAssertEqual(restore.frame.minY, lastFrame.minY, accuracy: 2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Room floating window after dragging and switching tabs"
        attachment.lifetime = .keepAlways
        add(attachment)
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
        XCTAssertEqual(follow.label, "已关注")
        minimize(app)
        XCTAssertTrue(app.collectionViews["video.shelf.featured"].waitForExistence(timeout: 5))
        app.buttons["floatingWindow.close"].tap()
        XCTAssertFalse(restore.exists)
        XCTAssertTrue(app.buttons.matching(identifier: "app.tab.video").element(boundBy: 0).isSelected)
    }

    func testLeavingRestoredRoomReturnsToCurrentVideoDetail() {
        let app = enterRoom()
        minimize(app)
        app.buttons.matching(identifier: "app.tab.video").firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let sections = app.segmentedControls["video.sections"].firstMatch
        XCTAssertTrue(sections.waitForExistence(timeout: 5))
        app.buttons["floatingWindow.restore"].tap()
        let exit = app.buttons["liveRoom.exit.menu"]
        XCTAssertTrue(exit.waitForExistence(timeout: 5))
        exit.tap()
        app.buttons["离开房间"].tap()
        XCTAssertTrue(sections.waitForExistence(timeout: 5))
        XCTAssertTrue(sections.isHittable)
    }

    func testRestoringFromExamplesSplitKeepsSelectedTab() {
        let app = enterRoom()
        minimize(app)
        let examples = app.buttons.matching(identifier: "app.tab.examples").firstMatch
        examples.tap()
        app.buttons["floatingWindow.restore"].tap()
        XCTAssertTrue(app.buttons["liveRoom.exit.menu"].waitForExistence(timeout: 5))
        minimize(app)
        XCTAssertTrue(examples.isSelected)
    }

    func testRestoreAbovePresentedCommentEditorAndMinimizeBackToDraft() {
        let app = enterRoom()
        minimize(app)
        let restore = app.buttons["floatingWindow.restore"]
        app.buttons.matching(identifier: "app.tab.video").firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        app.buttons["video.action.comment"].tap()
        let editor = app.textViews["video.comment.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let draft = "Duo comment draft"
        editor.tap()
        editor.typeText(draft)
        XCTAssertTrue(restore.isHittable)
        captureDisplays("评论弹层和已输入的草稿上方的浮窗")
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.exit.menu"].waitForExistence(timeout: 5))
        captureDisplays("从评论弹层恢复的房间")
        minimize(app)
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, draft)
        XCTAssertTrue(restore.isHittable)
        editor.tap()
        editor.typeText(" saved")
        XCTAssertEqual(editor.value as? String, draft + " saved")
        captureDisplays("再次最小化后在原评论弹层继续编辑")
    }

    private func captureDisplays(_ name: String) {
        var screens: [XCUIScreen] = [.main]
        #if targetEnvironment(simulator)
        if #available(iOS 27.1, *) { screens = XCUIScreen.screens }
        #endif
        for (index, screen) in screens.enumerated() {
            let attachment = XCTAttachment(screenshot: screen.screenshot())
            attachment.name = "\(name)-display\(index)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testReleaseNearTopAndBottomReturnsCardToSafeEdges() {
        let app = enterRoom()
        minimize(app)
        let window = app.windows.firstMatch
        let restore = app.buttons["floatingWindow.restore"]
        let initial = restore.frame

        let top = window.coordinate(withNormalizedOffset: .init(dx: 0.15, dy: 0.002))
        restore.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.12, thenDragTo: top)
        XCTAssertGreaterThan(restore.frame.minY, top.screenPoint.y)
        XCTAssertLessThan(restore.frame.minY, initial.minY)
        XCTAssertLessThan(restore.frame.midX, window.frame.midX)

        let bottom = window.coordinate(withNormalizedOffset: .init(dx: 0.85, dy: 0.998))
        restore.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.12, thenDragTo: bottom)
        XCTAssertLessThan(restore.frame.maxY, bottom.screenPoint.y)
        XCTAssertGreaterThan(restore.frame.minY, initial.minY)
        XCTAssertGreaterThan(restore.frame.midX, window.frame.midX)
        XCTAssertTrue(app.buttons["floatingWindow.close"].isHittable)
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
    }

    func testSameRoomRestoresAndDifferentRoomReplacesIt() {
        let app = enterRoom()
        minimize(app)
        app.buttons["liveRoom.lobby.join.9527"].tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
        minimize(app)
        app.buttons["liveRoom.lobby.join.1038"].tap()
        XCTAssertFalse(app.buttons["floatingWindow.restore"].exists)
        app.buttons["liveRoom.room.avatar.button"].tap()
        XCTAssertEqual(app.staticTexts["liveRoom.information.roomID"].label, "1038")
    }

    func testResizePadWindowWhileMinimized() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Requires an iPad window") }
        let app = enterRoom()
        minimize(app)
        let window = app.windows.firstMatch
        let original = window.frame
        let delta = CGVector(dx: original.width < 650 ? 150 : -180, dy: original.height < 600 ? 100 : -145)
        func resize(_ offset: CGVector) {
            let corner = window.coordinate(withNormalizedOffset: .init(dx: 1, dy: 1)).withOffset(.init(dx: -9, dy: -10))
            corner.press(forDuration: 0.5, thenDragTo: corner.withOffset(offset))
        }
        resize(delta)
        XCTAssertGreaterThan(abs(window.frame.width - original.width) + abs(window.frame.height - original.height), 40)
        defer { resize(.init(dx: -delta.dx, dy: -delta.dy)) }
        let restore = app.buttons["floatingWindow.restore"]
        XCTAssertTrue(window.frame.contains(restore.frame))
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
    }

    func testDuoCrossDisplayRestore() throws {
        guard ProcessInfo.processInfo.environment["VERIFY_FLOATING_WINDOW_DUO_FOLD"] == "1" else {
            throw XCTSkip("Requires a Device Hub open/close action while the card is visible")
        }
        let app = enterRoom()
        minimize(app)
        let window = app.windows.firstMatch
        let before = window.frame
        let oldShortSide = min(before.width, before.height)
        print("FLOATING_WINDOW_DUO_READY", oldShortSide)
        // 切换显示屏时会短暂出现 155 × 226 点的过渡窗口，等待窗口到达目标屏幕的短边尺寸再验证。
        let destinationShortSide: CGFloat = oldShortSide > 550 ? 466 : 669
        let restore = app.buttons["floatingWindow.restore"]
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = window.frame
            return abs(min(frame.width, frame.height) - destinationShortSide) < 2
                && restore.isHittable && frame.contains(restore.frame)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 55), .completed)
        XCTAssertTrue(window.frame.contains(restore.frame))
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
    }

    func testWindowRotationKeepsCardReachable() {
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { device.orientation = original }
        device.orientation = .portrait
        let app = enterRoom()
        minimize(app)
        let restore = app.buttons["floatingWindow.restore"]
        let window = app.windows.firstMatch
        let initialWidth = window.frame.width
        device.orientation = .landscapeLeft
        // Duo 的窗口与浮窗可能在相邻布局周期更新，等待两者到达旋转后的最终位置。
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let bounds = window.frame
            let card = restore.frame
            return abs(bounds.width - initialWidth) > 5 && bounds.contains(card)
                && card.midX > bounds.midX && restore.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 8), .completed,
                       "Initial width \(initialWidth), window \(window.frame), restore button \(restore.frame)")
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
    }
}

import XCTest

final class RoomLobbyUITests: XCTestCase {
    @MainActor
    private func goBack(in app: XCUIApplication) {
        let back = app.buttons["BackButton"]
        if back.exists { back.tap() } else { app.navigationBars.buttons.firstMatch.tap() }
    }

    @MainActor
    func testFeaturedRoomsScrollWithinDiscoverAndOpenTheSelectedRoom() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.voiceRoom"].tap()

        let first = app.buttons["liveRoom.lobby.join.9527"]
        let second = app.buttons["liveRoom.lobby.join.1038"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.isHittable)
        XCTAssertGreaterThan(second.frame.minX, first.frame.maxX)
        XCTAssertEqual(first.frame.midY, second.frame.midY, accuracy: 1)
        let initialY = first.frame.midY

        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: second.frame.midX, dy: initialY))
        let end = origin.withOffset(CGVector(dx: first.frame.minX + 8, dy: initialY))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.buttons["tab.0"].isSelected)
        let last = app.buttons["liveRoom.lobby.join.3308"]
        for _ in 0..<5 {
            if last.exists && last.isHittable { break }
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        XCTAssertTrue(last.isHittable)
        XCTAssertEqual(last.frame.midY, initialY, accuracy: 1)
        let cardX = last.frame.midX
        last.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
        app.buttons["liveRoom.room.avatar.button"].tap()
        XCTAssertEqual(app.staticTexts["liveRoom.information.roomID"].label, "3308")
        goBack(in: app)
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
        goBack(in: app)
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertTrue(last.isHittable)
        XCTAssertEqual(last.frame.midX, cardX, accuracy: 2)
    }

    @MainActor
    func testFollowingTabGeometryAfterRotation() {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        device.orientation = .portrait
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication()
        app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.voiceRoom"].tap()

        let discover = app.buttons["tab.0"]
        let following = app.buttons["tab.1"]
        XCTAssertTrue(following.waitForExistence(timeout: 5))
        let portraitWidth = following.frame.width

        func assertTitlesCentered() {
            for button in [discover, following] {
                let title = button.staticTexts.firstMatch
                XCTAssertTrue(title.exists)
                XCTAssertEqual(title.frame.midX, button.frame.midX, accuracy: 1, button.label)
            }
        }

        let discoverList = app.collectionViews["liveRoom.lobby.list.discover"]

        let window = app.windows.containing(.collectionView, identifier: discoverList.identifier).firstMatch
        let portraitListWidth = discoverList.frame.width
        device.orientation = .landscapeLeft
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let bounds = window.frame
            guard bounds.width > bounds.height else { return false }
            // 宽屏横向导航把大厅放在主栏，单栏导航才随窗口一起变宽。
            if bounds.width >= 760 && bounds.height >= 500 {
                return discoverList.frame.width < portraitListWidth && following.frame.width < portraitWidth
            }
            return discoverList.frame == bounds && following.frame.width > portraitWidth + 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
        XCTAssertTrue(window.frame.contains(discoverList.frame))
        XCTAssertTrue(discoverList.frame.contains(following.frame))
        assertTitlesCentered()
        following.tap()
        XCTAssertTrue(app.staticTexts["还没有关注的房间"].waitForExistence(timeout: 5))

        device.orientation = .portrait
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(following.frame.width - portraitWidth) <= 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
        assertTitlesCentered()
        let followingList = app.collectionViews["liveRoom.lobby.list.following"]
        let followingWindow = app.windows.containing(.collectionView, identifier: followingList.identifier).firstMatch
        XCTAssertEqual(followingList.frame, followingWindow.frame)
        XCTAssertTrue(following.isSelected)
        XCTAssertTrue(app.staticTexts["还没有关注的房间"].isHittable)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "已关注旋转回竖屏"
        attachment.lifetime = .keepAlways
        add(attachment)

        discover.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: discover)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
        XCTAssertTrue(discoverList.cells["liveRoom.lobby.join.1038"].isHittable)
    }

    @MainActor
    func testReturnFromLastRoomPreservesReadingPosition() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.voiceRoom"].tap()
        let last = app.cells["liveRoom.lobby.join.4673"]
        let list = app.collectionViews["liveRoom.lobby.list.discover"]
        for _ in 0..<12 where !last.isHittable { list.swipeUp() }
        XCTAssertTrue(last.isHittable)
        let header = XCTAttachment(screenshot: app.screenshot())
        header.name = "声音广场列表滚动后的顶部栏"
        header.lifetime = .keepAlways
        add(header)
        let originalY = last.frame.midY
        last.tap()
        XCTAssertTrue(app.staticTexts["独立乐队排练室"].waitForExistence(timeout: 5))
        goBack(in: app)
        XCTAssertTrue(last.isHittable)
        XCTAssertEqual(last.frame.midY, originalY, accuracy: 3)
    }

    @MainActor
    func testFollowingRoomRoundTrip() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.voiceRoom"].tap()

        let discoverList = app.collectionViews["liveRoom.lobby.list.discover"]
        let radio = discoverList.cells["liveRoom.lobby.join.1038"]
        let following = app.collectionViews["liveRoom.lobby.list.following"]
        XCTAssertTrue(radio.waitForExistence(timeout: 5))
        let window = app.windows.containing(.collectionView, identifier: discoverList.identifier).firstMatch
        XCTAssertEqual(discoverList.frame, window.frame)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "声音广场"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.buttons["tab.1"].tap()
        XCTAssertTrue(app.staticTexts["还没有关注的房间"].waitForExistence(timeout: 5))
        let followingHeading = following.descendants(matching: .any)["liveRoom.lobby.heading"]
        XCTAssertFalse(followingHeading.exists)
        let emptyAttachment = XCTAttachment(screenshot: app.screenshot())
        emptyAttachment.name = "已关注空状态"
        emptyAttachment.lifetime = .keepAlways
        add(emptyAttachment)
        app.buttons["去发现房间"].tap()
        XCTAssertTrue(radio.isHittable)
        discoverList.swipeLeft()
        following.swipeRight()
        XCTAssertTrue(app.buttons["tab.0"].isSelected)
        XCTAssertTrue(radio.isHittable)
        XCTAssertFalse(app.staticTexts["还没有关注的房间"].isHittable)
        radio.tap()
        XCTAssertTrue(app.staticTexts["午夜电台"].waitForExistence(timeout: 5))
        let follow = app.buttons["liveRoom.follow.button"]
        follow.tap()
        let confirmed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '已关注'"), object: follow)
        XCTAssertEqual(XCTWaiter.wait(for: [confirmed], timeout: 5), .completed)
        goBack(in: app)
        app.buttons["tab.1"].tap()
        let followedRadio = following.cells["liveRoom.lobby.join.1038"]
        XCTAssertTrue(followedRadio.waitForExistence(timeout: 5))
        XCTAssertFalse(followingHeading.exists)
        XCTAssertFalse(following.cells["liveRoom.lobby.join.9527"].exists)
        followedRadio.tap()
        XCTAssertEqual(follow.label, "已关注")
        app.buttons["liveRoom.room.avatar.button"].tap()
        XCTAssertEqual(app.staticTexts["liveRoom.information.roomID"].label, "1038")
    }
}

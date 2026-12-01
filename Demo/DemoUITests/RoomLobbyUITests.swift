import XCTest

final class RoomLobbyUITests: XCTestCase {
    @MainActor
    func testReturnFromLastRoomPreservesReadingPosition() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.voiceRoom"].tap()
        let last = app.cells["liveRoom.lobby.join.4673"]
        let list = app.collectionViews["liveRoom.lobby.list.discover"]
        for _ in 0..<12 where !last.isHittable { list.swipeUp() }
        XCTAssertTrue(last.isHittable)
        let originalY = last.frame.midY
        last.tap()
        XCTAssertTrue(app.staticTexts["独立乐队排练室"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(last.isHittable)
        XCTAssertEqual(last.frame.midY, originalY, accuracy: 3)
    }

    @MainActor
    func testFollowingRoomRoundTrip() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.voiceRoom"].tap()

        let discoverList = app.collectionViews["liveRoom.lobby.list.discover"]
        let radio = discoverList.cells["liveRoom.lobby.join.1038"]
        let following = app.collectionViews["liveRoom.lobby.list.following"]
        XCTAssertTrue(radio.waitForExistence(timeout: 5))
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
        XCTAssertTrue(discoverList.isHittable)
        XCTAssertTrue(radio.isHittable)
        XCTAssertFalse(app.staticTexts["还没有关注的房间"].isHittable)
        radio.tap()
        XCTAssertTrue(app.staticTexts["午夜电台"].waitForExistence(timeout: 5))
        let follow = app.buttons["liveRoom.follow.button"]
        follow.tap()
        let confirmed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '已关注'"), object: follow)
        XCTAssertEqual(XCTWaiter.wait(for: [confirmed], timeout: 5), .completed)
        app.navigationBars.buttons.element(boundBy: 0).tap()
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

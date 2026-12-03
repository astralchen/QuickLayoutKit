import XCTest

final class RoomPKUITests: XCTestCase {
    @MainActor
    func testExclusiveSeatVacancyMatchesPartyRoom() throws {
        let app = launchRoomPK()
        for side in ["current", "opponent"] {
            let caption = app.staticTexts["liveRoom.seat.score.\(side).8"]
            XCTAssertTrue(caption.waitForExistence(timeout: 3))
            XCTAssertEqual(caption.label, "专属座")
            XCTAssertFalse(app.buttons["liveRoom.seat.button.\(side).8"].isEnabled)
            XCTAssertEqual(app.staticTexts["liveRoom.seat.score.\(side).5"].label, "5 号麦")
        }
        capture(app, "厅PK-两侧8号专属座")
        app.buttons["liveRoom.more.button"].tap()
        app.buttons["结束 PK"].tap()
        let partyName = app.staticTexts["liveRoom.seat.name.8"]
        XCTAssertTrue(partyName.waitForExistence(timeout: 5))
        XCTAssertEqual(partyName.label, "专属座")
        capture(app, "派对房-8号专属座")
    }

    @MainActor
    func testMenuCardsLocalGiftsAndExit() throws {
        let app = launchRoomPK()
        let more = app.buttons["liveRoom.more.button"]
        let current = app.buttons["liveRoom.seat.button.current.1"]
        let opponent = app.buttons["liveRoom.seat.button.opponent.1"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertTrue(opponent.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "liveRoom.seat.button.")).count, 18)
        capture(app, "厅PK-双房18麦")
        for (button, room) in [(current, "本房"), (opponent, "对方")] {
            button.tap()
            let seatLabel = app.staticTexts["liveRoom.userCard.seat"]
            XCTAssertTrue(seatLabel.waitForExistence(timeout: 3))
            XCTAssertEqual(seatLabel.label, "\(room) · 1 号麦")
            capture(app, "厅PK-\(room)资料卡")
            if button == current {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
            } else {
                app.buttons["liveRoom.userCard.close"].tap()
            }
            XCTAssertTrue(seatLabel.waitForNonExistence(timeout: 3))
        }
        app.buttons["liveRoom.gift.button"].tap()
        let recipient = app.buttons["liveRoom.gift.recipient.0"]
        XCTAssertTrue(recipient.waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "liveRoom.gift.recipient.")).count, 7)
        recipient.tap()
        app.buttons["liveRoom.gift.item.heart"].tap()
        let send = app.buttons["liveRoom.gift.send"]
        XCTAssertTrue(send.isEnabled)
        capture(app, "厅PK-仅本房收礼列表")
        send.tap()
        capture(app, "厅PK-本房送礼")
        // 点击面板之外的舞台关闭面板，继续验证菜单退出。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(more.isHittable)
        more.tap()
        app.buttons["结束 PK"].tap()
        XCTAssertTrue(app.buttons["liveRoom.seat.button.1"].waitForExistence(timeout: 5))
        XCTAssertFalse(opponent.exists)
        capture(app, "厅PK-恢复九麦")
    }

    @MainActor
    func testPKStageStaysFixedWhileComposing() throws {
        let app = launchRoomPK()
        let fixedViews = [
            app.buttons["liveRoom.follow.button"],
            app.buttons["liveRoom.seat.button.current.0"],
            app.buttons["liveRoom.seat.button.current.8"],
            app.buttons["liveRoom.seat.button.opponent.8"],
        ]
        let initialFrames = fixedViews.map(\.frame)
        XCTAssertTrue(initialFrames.allSatisfy { !$0.isEmpty })
        let bar = app.otherElements["liveRoom.actionBar"]
        let restingBottom = bar.frame.maxY
        app.buttons["liveRoom.message.button"].tap()
        let input = app.textViews["liveRoom.message.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        input.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        XCTAssertLessThan(bar.frame.maxY, restingBottom)
        XCTAssertLessThanOrEqual(bar.frame.maxY, keyboard.frame.minY + 1)
        XCTAssertEqual(fixedViews.map(\.frame), initialFrames)
        let singleLineHeight = input.frame.height
        input.typeText(String(repeating: "PK room ", count: 30))
        XCTAssertGreaterThan(input.frame.height, singleLineHeight * 2)
        XCTAssertLessThanOrEqual(bar.frame.maxY, keyboard.frame.minY + 1)
        XCTAssertEqual(fixedViews.map(\.frame), initialFrames)
        capture(app, "厅PK-键盘展开")
        app.buttons["liveRoom.message.cancel"].tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
        XCTAssertEqual(fixedViews.map(\.frame), initialFrames)
        capture(app, "厅PK-收起键盘")
    }

    @MainActor
    func testRoomModeLayoutTransitions() throws {
        verifyRoomModeLayoutTransitions(locale: "zh-Hans")
    }

    @MainActor
    func testRoomModeLayoutTransitionsInRTL() throws {
        verifyRoomModeLayoutTransitions(locale: "ar")
    }

    @MainActor
    private func verifyRoomModeLayoutTransitions(locale: String) {
        let app = launchRoomPK(locale: locale)
        let isRTL = locale == "ar"
        let steps: [(String, Int, String)] = [
            (isRTL ? "إنهاء التحدي" : "结束 PK", 9, "派对九麦"),
            (isRTL ? "غرفة بث فردي" : "个播房", 1, "个播默认收起"),
            (isRTL ? "فتح مقاعد الجمهور" : "开启观众席", 5, "个播展开"),
            (isRTL ? "إغلاق مقاعد الجمهور" : "关闭观众席", 1, "个播收起"),
            (isRTL ? "فتح مقاعد الجمهور" : "开启观众席", 5, "个播恢复"),
            (isRTL ? "غرفة حفلة" : "派对房", 9, "个播切回派对九麦"),
            (isRTL ? "منافسة الغرف" : "厅 PK", 18, "厅PK恢复")
        ]
        for (title, count, name) in steps {
            app.buttons["liveRoom.more.button"].tap()
            let action = app.buttons[title]
            XCTAssertTrue(action.waitForExistence(timeout: 3))
            action.tap()
            let seats = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "liveRoom.seat.button."))
            let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", count), object: seats)
            XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed)
            let messages = app.otherElements["liveRoom.publicChat.container"]
            XCTAssertTrue(messages.exists)
            let seat = seats.element(boundBy: count - 1).frame
            XCTAssertTrue(seat.maxY <= messages.frame.minY + 1 || seat.maxX <= messages.frame.minX + 1
                || messages.frame.maxX <= seat.minX + 1)
            if count == 1 {
                let firstMessage = app.staticTexts["liveRoom.publicChat.message.0"]
                XCTAssertTrue(firstMessage.waitForExistence(timeout: 3))
                XCTAssertGreaterThanOrEqual(firstMessage.frame.minY, messages.frame.minY)
                XCTAssertLessThanOrEqual(firstMessage.frame.minY, messages.frame.minY + 12,
                    "个播消息不足一屏时应紧接麦位，不能沉到底部留下空白")
            }
            capture(app, "布局API-\(locale)-\(name)")
        }
    }

    @MainActor
    private func launchRoomPK(locale: String = "zh-Hans") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", locale]
        app.launch()
        let route = app.buttons.matching(identifier: "app.tab.voiceRoom").firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 10))
        XCTAssertTrue(route.isHittable)
        route.tap()
        app.buttons["liveRoom.lobby.join.9527"].tap()
        let more = app.buttons["liveRoom.more.button"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        app.buttons[locale == "ar" ? "منافسة الغرف" : "厅 PK"].tap()
        XCTAssertTrue(app.buttons["liveRoom.seat.button.current.1"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

import XCTest

final class ChatSettingsUITests: XCTestCase {
    @MainActor func testLocalizedSettingsAndBackgroundPreview() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        continueAfterFailure = false
        let appearance = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = appearance }
        for (locale, title) in [("ar", "إعدادات المحادثة"), ("zh-Hans", "聊天设置")] {
            XCUIDevice.shared.appearance = locale == "ar" ? .dark : .light
            let app = XCUIApplication.chatRegression()
            app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", locale, "-imessage-basic-history"]
            if locale == "ar" {
                app.launchArguments += ["-UIPreferredContentSizeCategoryName",
                                        "UICTContentSizeCategoryAccessibilityL"]
            }
            app.launch()
            app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
            app.openAlexFromInbox()
            app.buttons["chats.settings"].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 4))
            let settings = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            settings.name = "Chat settings " + locale
            settings.lifetime = .keepAlways
            add(settings)
            let table = app.tables.firstMatch
            let background = app.cells["chats.settings.background"]
            if !background.isHittable { table.swipeUp() }
            background.tap()
            let choice = app.buttons["chats.artwork.woodcut"]
            if !choice.isHittable { table.swipeUp() }
            choice.tap()
            XCTAssertTrue(app.buttons["chats.background.apply"].isEnabled)
            table.swipeDown()
            let preview = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            preview.name = "Background preview " + locale
            preview.lifetime = .keepAlways
            add(preview)
            app.buttons["chats.background.apply"].tap()
            XCTAssertTrue(background.waitForExistence(timeout: 4))
            app.terminate()
        }
    }

    @MainActor func testGalleryPreservesPendingArtAcrossRotation() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        continueAfterFailure = false
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
        app.openAlexFromInbox()
        app.buttons["chats.settings"].tap()
        app.cells["chats.settings.background"].tap()
        let first = app.buttons["chats.artwork.mountains"]
        let next = app.buttons["chats.artwork.woodcut"]
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        first.tap()
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(first.waitForExistence(timeout: 6))
            XCTAssertTrue(first.isSelected)
            XCTAssertTrue(app.buttons["chats.background.apply"].isEnabled)
            XCTAssertFalse(first.frame.intersects(next.frame))
            XCTAssertGreaterThanOrEqual(first.frame.width, 44)
            XCTAssertLessThanOrEqual(first.frame.maxX, app.tables.firstMatch.frame.maxX + 1)
        }
        app.buttons["chats.background.apply"].tap()
        XCTAssertTrue(app.cells["chats.settings.background"].staticTexts["Misty Peaks"].exists)
    }

    @MainActor func testSettingsRoundTripAndClearKeepsDraft() throws {
        try verifySettingsAndDraft(database: false)
    }

    /// 两条路径使用相同的操作及断言，数据库会话使用独立账号并导入可清空的示例。
    @MainActor func testDatabaseSettingsRoundTripAndClearKeepsDraft() throws {
        try verifySettingsAndDraft(database: true)
    }

    @MainActor private func verifySettingsAndDraft(database: Bool) throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        if database {
            app.launchArguments += ["-chat-database-session", UUID().uuidString, "-chat-database-samples"]
        } else {
            app.launchArguments += ["-imessage-basic-history", "-chat-database-samples", "-chat-database-session", UUID().uuidString]
        }

        func openChat() {
            app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
            app.cells["chats.row.chat.chen"].tap()
        }
        func settings() {
            app.buttons["chats.settings"].tap()
            XCTAssertTrue(app.cells["chats.settings.alias"].waitForExistence(timeout: 4))
        }
        func back() { app.buttons["BackButton"].firstMatch.tap() }
        app.launch()
        openChat()
        let input = app.textViews["imessage.composer.text"]
        input.tap()
        input.typeText("Draft to keep")
        settings()
        let alias = app.cells["chats.settings.alias"]
        alias.tap()
        app.textFields["chats.settings.alias.field"].typeText("June")
        app.buttons["chats.settings.alias.done"].tap()
        XCTAssertTrue(alias.staticTexts["June"].exists)
        for key in ["mute", "pin"] {
            let toggle = app.switches["chats.settings." + key + ".switch"].firstMatch
            toggle.tap()
            XCTAssertEqual(toggle.value as? String, "1")
        }
        let background = app.cells["chats.settings.background"]
        background.tap()
        app.buttons["chats.artwork.dunes"].tap()
        back()
        XCTAssertTrue(background.staticTexts["System Default"].exists)
        background.tap()
        app.buttons["chats.artwork.dunes"].tap()
        app.buttons["chats.background.apply"].tap()
        XCTAssertTrue(background.staticTexts["Paper Dunes"].exists)
        let clear = app.cells["chats.settings.clear"]
        clear.tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(clear.isEnabled)
        clear.tap()
        XCTAssertTrue(app.alerts.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "June")).firstMatch.exists)
        app.alerts.buttons["Clear History"].tap()
        if database {
            // 删除事务完成后，详情订阅才刷新按钮。弹窗消失并不代表主库已提交。
            let disabled = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == YES AND enabled == NO"), object: clear)
            wait(for: [disabled], timeout: 5)
        }
        XCTAssertFalse(clear.isEnabled)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Chat settings after clearing history"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        back()
        XCTAssertEqual(input.value as? String, "Draft to keep")
        XCTAssertFalse(app.textViews["imessage.message.text"].exists)
        app.terminate()
        app.launch()
        openChat()
        settings()
        XCTAssertTrue(alias.staticTexts["June"].exists)
        XCTAssertTrue(background.staticTexts["Paper Dunes"].exists)
        XCTAssertFalse(clear.isEnabled)
        for key in ["mute", "pin"] {
            XCTAssertEqual(app.switches["chats.settings." + key + ".switch"].firstMatch.value as? String, "1")
        }
        back()
        XCTAssertEqual(input.value as? String, "Draft to keep")
        app.buttons["imessage.composer.send"].tap()
        XCTAssertTrue(app.textViews["imessage.message.text"].firstMatch.waitForExistence(timeout: 4))
    }
}

/// Run on an isolated simulator after adding a fixture image to its photo library.
final class ChatPhotoWallpaperUITests: XCTestCase {
    @MainActor func testChoosePreviewAndApplySystemPhoto() throws {
        guard #available(iOS 26.0, *), ProcessInfo.processInfo.environment["CHAT_WALLPAPER_FIXTURE"] == "1" else {
            throw XCTSkip("Requires a prepared simulator photo library")
        }
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
        app.openAlexFromInbox()
        app.buttons["chats.settings"].tap()
        let background = app.cells["chats.settings.background"]
        background.tap()
        let album = app.cells["chats.background.choosePhoto"]
        for _ in 0..<5 where !album.isHittable { app.tables.firstMatch.swipeUp() }
        album.tap()
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20))
        photo.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        let apply = app.buttons["chats.background.apply"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"),
                                              object: apply)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        apply.tap()
        XCTAssertTrue(background.staticTexts["Photo"].exists)
    }
}

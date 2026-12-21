import XCTest

final class ChatKeyboardUITests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        guard #available(iOS 26.0, *) else {
            throw XCTSkip("Chat requires iOS 26 or later")
        }
    }

    @MainActor
    func testFormattedTextMenuAndSending() throws {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history"]
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<8 where !route.exists { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        route.tap()
        app.openAlexFromInbox()
        let editor = app.textViews["imessage.composer.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("Hello rich text")
        // 在已输入的单词上双击以建立选区，长按空白处只会显示插入点菜单。
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).doubleTap()
        let selectAll = app.menuItems["Select All"]
        if selectAll.waitForExistence(timeout: 2) { selectAll.tap() }
        else {
            let button = app.buttons["Select All"]
            if button.waitForExistence(timeout: 1) { button.tap() }
        }
        let format = app.descendants(matching: .any).matching(identifier: "Text Format").firstMatch
        for _ in 0..<3 where !format.exists {
            let more = app.buttons["Next Page"]
            if more.exists { more.tap() } else { break }
        }
        XCTAssertTrue(format.waitForExistence(timeout: 3))
        format.tap()
        let menuScreenshot = XCTAttachment(screenshot: app.screenshot())
        menuScreenshot.name = "Text format selection menu"
        menuScreenshot.lifetime = .keepAlways
        add(menuScreenshot)
        let bold = app.descendants(matching: .any).matching(identifier: "Bold").firstMatch
        XCTAssertTrue(bold.waitForExistence(timeout: 3))
        bold.tap()
        let send = app.buttons["imessage.composer.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        send.tap()
        let message = app.textViews.matching(identifier: "imessage.message.text")
            .matching(NSPredicate(format: "label == %@", "Hello rich text")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, "")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Formatted message sent through selection menu"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testLinkAttachmentRecordingHintRestoresCardAndKeyboard() throws {
        try verifyRecordingHint(language: "zh-Hans", audioTitle: "音频", draft: "", linkTitle: "链接")
    }

    @MainActor
    func testMultilineRecordingHintTransitionRestoresKeyboard() throws {
        try verifyRecordingHint(language: "zh-Hans", audioTitle: "音频", draft: "one\ntwo\nthree\nfour")
    }

    @MainActor
    func testDraftShowsRecordingHintAndRestoresKeyboard() throws {
        try verifyRecordingHint(language: "zh-Hans", audioTitle: "音频", draft: "draft")
    }

    @MainActor
    func testRecordingHintInRTLAtAccessibilityTextSize() throws {
        try verifyRecordingHint(language: "ar", audioTitle: "صوت", largeText: true)
    }

    @MainActor
    private func verifyRecordingHint(
        language: String,
        audioTitle: String,
        largeText: Bool = false,
        draft: String = "draft\nsecond line",
        linkTitle: String? = nil
    ) throws {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history"]
        app.launchArguments += [
            "-AppleLanguages", "(\(language))",
            "-quicklayoutkit.demo.locale.identifier", language,
        ]
        if largeText {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL",
            ]
        }
        app.launch()
        let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<8 where !route.exists {
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(route.exists)
        route.tap()
        // 大字号下前两条会话就可能占满首屏。只在目标尚未显示时滚动真实会话列表。
        let inbox = app.collectionViews["chats.list"]
        let alex = app.cells["chats.row.demo.chat"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 8))
        for _ in 0..<3 where !alex.exists || !alex.isHittable { inbox.swipeUp() }
        app.openAlexFromInbox()
        let text = app.textViews["imessage.composer.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap()
        if !draft.isEmpty { text.typeText(draft) }
        let attachment = app.buttons["imessage.composer.attachment"]
        let card = app.buttons["imessage.attachment.link.card"]
        if let linkTitle {
            attachment.tap()
            app.buttons[linkTitle].tap()
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            alert.textFields.firstMatch.typeText("https://apple.com")
            alert.buttons.element(boundBy: 1).tap()
            XCTAssertTrue(card.waitForExistence(timeout: 10))
            // Measure the loaded link card, not its shorter URL-only placeholder.
            expectation(for: NSPredicate(format: "label CONTAINS %@", "Apple"), evaluatedWith: card)
            waitForExpectations(timeout: 25)
            app.focusTextBesideAttachment(text, card: card)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        }
        let originalText = text.value as? String
        let composer = app.otherElements["imessage.composer"]
        let originalFrame = composer.frame
        attachment.tap()
        app.buttons[audioTitle].tap()
        let hint = app.staticTexts["imessage.composer.recordingUnavailable"]
        // XCTest 的菜单退场等待可能超过两秒；瞬时状态与时长由受控计时测试验证。
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertFalse(app.buttons["imessage.composer.recording.stop"].exists)
        XCTAssertTrue(hint.waitForNonExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, originalText)
        if linkTitle != nil { XCTAssertTrue(card.exists) }
        XCTAssertTrue(attachment.isEnabled)
        XCTAssertTrue(app.buttons["imessage.composer.send"].isEnabled)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertEqual(composer.frame.maxY, originalFrame.maxY, accuracy: 1,
                       "composer=\(composer.frame), original=\(originalFrame), keyboard=\(app.keyboards.firstMatch.frame)")
        XCTAssertEqual(composer.frame.height, originalFrame.height, accuracy: 1)
        if linkTitle == nil && !draft.contains("\n") {
            XCTAssertEqual(
                app.buttons["imessage.composer.send"].frame.midY,
                text.frame.midY,
                accuracy: 0.5
            )
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "录音提示后草稿与键盘恢复-\(language)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testKeyboardToPhotoMenu() throws {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { device.orientation = original }
        device.orientation = .portrait
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history"]
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-quicklayoutkit.demo.locale.identifier", "zh-Hans",
        ]
        app.launch()
        let window = app.windows.firstMatch
        let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        for _ in 0..<8 where !route.exists { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(route.waitForExistence(timeout: 10))
        route.tap()
        app.openAlexFromInbox()
        let text = app.textViews["imessage.composer.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        let composer = app.otherElements["imessage.composer"]
        let keyboardComposerBottom = composer.frame.maxY
        // 必须实际经过附件菜单；直接调用照片控制器不会产生菜单关闭时的临时键盘通知。
        let attachment = app.buttons["imessage.composer.attachment"]
        attachment.tap()
        // 菜单会暂时收起键盘候选栏，此时输入栏也应保持原位。
        XCTAssertEqual(composer.frame.maxY, keyboardComposerBottom, accuracy: 1)
        app.buttons["照片"].tap()
        let panel = app.otherElements["imessage.picker.panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        let panelTop = panel.frame.minY
        let photoComposerBottom = composer.frame.maxY
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "键盘切换照片选择器"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        let restoredBottom = composer.frame.maxY
        print("handoff window=\(window.frame) keyboard=\(keyboardComposerBottom) panel=\(panelTop) photoComposer=\(photoComposerBottom) restored=\(restoredBottom)")
        XCTAssertEqual(photoComposerBottom, keyboardComposerBottom, accuracy: 1)
        XCTAssertEqual(panelTop, keyboardComposerBottom, accuracy: 1)
        XCTAssertEqual(restoredBottom, keyboardComposerBottom, accuracy: 1)
    }
}

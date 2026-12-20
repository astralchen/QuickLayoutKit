import OSLog
import XCTest

private let logger = Logger(subsystem: "Demo.UITests", category: "ChatKeyboardUITests+TextDetection")

extension ChatKeyboardUITests {
    @MainActor func testDetectedPhoneMenu() throws {
        try verifyDetectedItem("+1 (202) 555-0147", name: "phone", tap: false,
                               expected: ["Call", "FaceTime", "Add to Contacts", "Send Message"])
    }

    @MainActor func testDetectedDateMenu() throws {
        try verifyDetectedItem("tomorrow at 3:30 PM", name: "date", tap: false,
                               expected: ["Create Event", "Add to Calendar", "Show in Calendar", "Create Reminder"])
    }

    @MainActor func testDetectedFlightPreview() throws {
        try verifyDetectedItem("UA123", name: "flight", tap: true,
                               expected: ["Flight", "United", "No Flight Information", "Preview Flight"])
    }

    @MainActor func testDetectedShipmentMenu() throws {
        try verifyDetectedItem("1Z999AA10123456784", name: "shipment", tap: false,
                               expected: ["Track", "UPS", "Shipment", "Package"])
    }

    @MainActor func testDetectedMoneyConversion() throws {
        try verifyDetectedItem("€18.50", name: "money", tap: true,
                               expected: ["USD", "CNY", "Currency", "Convert", "¥", "$", "Dollar", "Yuan"])
    }

    @MainActor func testDetectedUnitConversion() throws {
        try verifyDetectedItem("72 °F", name: "unit", tap: true,
                               expected: ["22.2", "°C", "Celsius", "Convert"])
    }

    @MainActor
    private func verifyDetectedItem(_ text: String, name: String, tap: Bool, expected: [String]) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-imessage-basic-history", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                "-quicklayoutkit.demo.locale.identifier", "en"]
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
        editor.typeText(text)
        app.buttons["imessage.composer.send"].tap()
        let body = app.links.matching(identifier: "imessage.message.text")
            .matching(NSPredicate(format: "label == %@", text)).firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 8), app.debugDescription)
        let target = body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        if tap { target.tap() } else { target.press(forDuration: 1.2) }
        // 检查系统生成的操作或换算结果，不点击拨号、添加日历等有副作用的最终动作。
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: expected.map {
            NSPredicate(format: "label CONTAINS[cd] %@", $0)
        })
        let nativeAction = app.descendants(matching: .any).matching(predicate).firstMatch
        var recognized = nativeAction.waitForExistence(timeout: 5)
        // 点击没有提供操作时，再验证系统长按菜单；两种手势都交给 UITextView。
        if !recognized && tap {
            target.press(forDuration: 1.2)
            recognized = nativeAction.waitForExistence(timeout: 5)
        }
        // 汇率服务回退到本地数据期间，首次长按可能仅打开文本菜单。取消选择后重试。
        if name == "money" {
            for _ in 0..<2 where !recognized && app.menuItems["Copy"].exists {
                editor.tap()
                guard app.menuItems["Copy"].waitForNonExistence(timeout: 3) else { break }
                target.press(forDuration: 1.2)
                recognized = nativeAction.waitForExistence(timeout: 5)
            }
        }
        logger.notice("DETECTION \(name, privacy: .public): \(recognized ? nativeAction.label : app.debugDescription, privacy: .public)")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "System detection - \(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(recognized, "System did not expose the expected \(name) action on this runtime")
    }
}

import OSLog
import XCTest

private let logger = Logger(subsystem: "Demo.UITests", category: "ChatKeyboardUITests+TextDetection")

private let moneySample = "€18.50"
private let moneyActions = ["USD", "CNY", "Currency", "Convert", "¥", "US$"]
private let phoneSample = "+1 (202) 555-0147"
private let phoneActions = ["Call", "FaceTime", "Add to Contacts", "Send Message"]

extension ChatKeyboardUITests {
    @MainActor func testDetectedPhoneMenu() throws {
        try verifyDetectedItem(phoneSample, name: "phone", tap: false, expected: phoneActions)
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
        try verifyDetectedItem(moneySample, name: "money", tap: true, expected: moneyActions)
    }

    @MainActor func testDetectedUnitConversion() throws {
        try verifyDetectedItem("72 °F", name: "unit", tap: true,
                               expected: ["22.2", "°C", "Celsius", "Convert"])
    }

    @MainActor
    private func verifyDetectedItem(_ text: String, name: String, tap: Bool, expected: [String]) throws {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history", "-AppleLanguages", "(en)",
                                "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let body = openSentText(text, in: app)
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
        logger.notice("DETECTION \(name, privacy: .public): \(recognized ? nativeAction.label : app.debugDescription, privacy: .public)")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "System detection - \(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(recognized, "System did not expose the expected \(name) action on this runtime")
    }
}

/// 聊天对照与原有数据检测用例共用发送和定位路径，避免改变原用例的正文、坐标或断言。
@MainActor private func openSentText(_ text: String, in app: XCUIApplication) -> XCUIElement {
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
    // 键盘出现和听写按钮切换到发送按钮可能同时进行。等待实际可点击后只发送一次。
    let send = app.buttons["imessage.composer.send"]
    let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
        send.exists && send.isEnabled && send.isHittable && editor.value as? String == text
    }, object: app)
    XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
    send.tap()
    let body = app.descendants(matching: .any).matching(identifier: "imessage.message.text")
        .matching(NSPredicate(format: "label == %@", text)).firstMatch
    XCTAssertTrue(body.waitForExistence(timeout: 5), app.debugDescription)
    app.collectionViews["imessage.timeline"].swipeDown()
    return body
}

#if targetEnvironment(simulator)
/// 与聊天正文使用相同号码、手势和系统操作断言。仅观察菜单，绝不执行拨号。
final class ChatPhoneComparisonUITests: XCTestCase {
    @MainActor func testNativeTextView() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en",
                                "-chat-native-phone-control"]
        app.launch()
        let body = app.descendants(matching: .any)["chat.control.phone"]
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        XCTAssertTrue(body.label == phoneSample || body.value as? String == phoneSample)
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
        let action = app.descendants(matching: .any).matching(NSCompoundPredicate(orPredicateWithSubpredicates:
            phoneActions.map { NSPredicate(format: "label CONTAINS[cd] %@", $0) })).firstMatch
        let found = action.waitForExistence(timeout: 5)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "原生电话菜单"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(found, app.debugDescription)
        if found { print("原生电话操作 \(action.label)") }
    }
}

/// 每个手势都在新进程中执行。保留识别前后层级和截图，Link 不能代替换算操作或结果。
final class ChatMoneyComparisonUITests: XCTestCase {
    @MainActor func testNativeTextView() { compare(native: true) }
    @MainActor func testChatBubble() { compare(native: false) }

    /// 校验金额和复制操作能共存，连续开关后粘贴的是选中的原文，而非换算值。
    @MainActor func testAmountCopyAndDismissal() {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en",
                                "-imessage-basic-history"]
        app.launch()
        let body = openSentText(moneySample, in: app)
        let editor = app.textViews["imessage.composer.text"]
        // 系统上下文菜单以按钮暴露操作，编辑菜单以菜单项暴露操作。两者都必须能换算和复制。
        let actions = app.descendants(matching: .any).matching(NSPredicate(
            format: "elementType == %d OR elementType == %d",
            XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.menuItem.rawValue))
        let copy = actions.matching(NSPredicate(format: "label == %@", "Copy")).firstMatch
        for attempt in 0..<2 {
            body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
            let conversion = actions.matching(NSCompoundPredicate(orPredicateWithSubpredicates: moneyActions.map {
                NSPredicate(format: "label CONTAINS[cd] %@", $0)
            })).firstMatch
            // 消息菜单的复制可能先于换算出现。等两项都可用，且不能再叠加第二个复制菜单。
            XCTAssertTrue(conversion.waitForExistence(timeout: 5))
            XCTAssertTrue(copy.exists)
            XCTAssertEqual(actions.matching(NSPredicate(format: "label == %@", "Copy")).count, 1)
            if attempt == 0 { editor.tap() } else { copy.tap() }
            XCTAssertTrue(copy.waitForNonExistence(timeout: 4))
        }
        editor.tap()
        editor.press(forDuration: 1.1)
        let paste = app.buttons["Paste"]
        if paste.waitForExistence(timeout: 2) { paste.tap() }
        else { app.menuItems["Paste"].tap() }
        expectation(for: NSPredicate(format: "value == %@", moneySample), evaluatedWith: editor)
        waitForExpectations(timeout: 5)
    }

    @MainActor private func compare(native: Bool) {
        continueAfterFailure = false
        let source = native ? "UITextView" : "Chat"
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: moneyActions.map {
            NSPredicate(format: "label CONTAINS[cd] %@", $0)
        })
        var converted = false
        for tap in [true, false] {
            let gesture = tap ? "点击" : "长按"
            let app = native ? XCUIApplication() : XCUIApplication.chatRegression()
            app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
            app.launchArguments.append(native ? "-chat-native-money-control" : "-imessage-basic-history")
            app.launch()
            // 整段金额被识别后 UIKit 会将 UITextView 暴露为 Link，按标识定位并继续校验原文。
            let body = native ? app.descendants(matching: .any)["chat.control.money"] : openSentText(moneySample, in: app)
            XCTAssertTrue(body.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(body.label == moneySample || body.value as? String == moneySample, app.debugDescription)
            let link = app.links.matching(NSPredicate(format: "label CONTAINS %@", moneySample)).firstMatch
            let linked = link.waitForExistence(timeout: 3)
            let before = app.debugDescription
            let target = body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            if tap { target.tap() } else { target.press(forDuration: 1.2) }
            let action = app.descendants(matching: .any).matching(predicate).firstMatch
            let found = action.waitForExistence(timeout: 5)
            let result = found ? action.label : "无换算操作"
            print("金额对照 \(source) \(gesture) Link=\(linked) result=\(result)")
            let after = app.debugDescription
            for line in after.components(separatedBy: "\n") where !before.contains(line) &&
                (line.contains("Button,") || line.contains("MenuItem,") || line.contains("StaticText,")) {
                print("金额操作 \(source) \(gesture) \(line.trimmingCharacters(in: .whitespaces))")
            }
            let hierarchy = XCTAttachment(string: before + "\n---\n" + after)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            for evidence in [hierarchy, screenshot] {
                evidence.name = "\(source) \(gesture) \(result)"
                evidence.lifetime = .keepAlways
                add(evidence)
            }
            converted = converted || found
            app.terminate()
        }
        XCTAssertTrue(converted, "\(source) 点击与长按均未显示预期换算操作或结果")
    }
}
#endif

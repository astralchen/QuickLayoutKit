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
        app.launchArguments += ["-imessage-basic-history", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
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
        // 汇率服务回退到本地数据期间，首次长按可能仅打开文本菜单。取消选择后重试。
        if name == "money" {
            for _ in 0..<2 where !recognized && app.menuItems["Copy"].exists {
                app.textViews["imessage.composer.text"].tap()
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

/// 从真实会话列表打开同一个会话，返回输入框。
@MainActor private func openChatEditor(in app: XCUIApplication) -> XCUIElement {
    let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
    XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
    for _ in 0..<8 where !route.exists { app.collectionViews.firstMatch.swipeUp() }
    XCTAssertTrue(route.waitForExistence(timeout: 5))
    route.tap()
    app.openAlexFromInbox()
    let editor = app.textViews["imessage.composer.text"]
    XCTAssertTrue(editor.waitForExistence(timeout: 5))
    return editor
}

/// 聊天对照与原有数据检测用例共用发送和定位路径，避免改变原用例的正文、坐标或断言。
@MainActor private func openSentText(_ text: String, in app: XCUIApplication) -> XCUIElement {
    let editor = openChatEditor(in: app)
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
/// 通过界面切换复制来源，防止上一次剪贴板内容让这一次粘贴误通过。
final class ChatMenuTimingUITests: XCTestCase {
    @MainActor private func launch(_ fixture: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en", fixture]
        app.launch()
        return app
    }

    /// 首次长按时键盘隐藏，后续在已有草稿和键盘的情况下切换来源，再次复制富文本。
    @MainActor func testRepeatedRichTextCopyAndPaste() {
        let app = launch("-imessage-menu-fixture")
        let editor = openChatEditor(in: app)
        let bold = "Bold menu text"
        var expected = ""
        for value in [bold, "Menu text https://www.apple.com", bold] {
            let body = app.textViews.matching(NSPredicate(format: "label == %@", value)).firstMatch
            XCTAssertTrue(body.waitForExistence(timeout: 8))
            XCTAssertEqual(app.keyboards.firstMatch.exists, !expected.isEmpty)
            // 在正文开头长按，避免把混合正文里的网址当成复制目标。
            body.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).press(forDuration: 1.1)
            copyAndPaste(in: app, editor: editor, draft: expected, message: value)
            expected += value
        }
    }

    /// 第一次长按金额时保留键盘和非空草稿，必须同时出现系统换算与原文复制操作。
    @MainActor func testAmountMenuKeepsKeyboardDraft() {
        let app = launch("-imessage-basic-history")
        let body = openSentText(moneySample, in: app)
        let editor = app.textViews["imessage.composer.text"]
        editor.tap()
        let draft = "Draft "
        editor.typeText(draft)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, draft)
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: moneyActions.map {
            NSPredicate(format: "label CONTAINS[cd] %@", $0)
        })
        let conversion = app.descendants(matching: .any).matching(predicate).firstMatch
        requireStage(conversion.waitForExistence(timeout: 5), "键盘展开后未找到换算操作", in: app)
        print("键盘展开时的换算操作 \(conversion.label)")
        copyAndPaste(in: app, editor: editor, draft: draft, message: moneySample)
    }

    /// 在失败断言中断用例之前保留菜单、键盘与样例正文，不额外尝试点击或粘贴。
    @MainActor private func requireStage(_ passed: Bool, _ message: String, in app: XCUIApplication,
                                        file: StaticString = #filePath, line: UInt = #line) {
        guard !passed else { return }
        let evidence = XCTAttachment(screenshot: app.screenshot())
        evidence.name = message
        evidence.lifetime = .keepAlways
        add(evidence)
        XCTFail(message, file: file, line: line)
    }

    /// 不读取系统剪贴板。菜单消失后通过一次原生粘贴检查整段草稿和键盘状态。
    @MainActor private func copyAndPaste(in app: XCUIApplication, editor: XCUIElement,
                                         draft: String, message: String) {
        let actions = app.descendants(matching: .any).matching(NSPredicate(
            format: "elementType == %d OR elementType == %d",
            XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.menuItem.rawValue))
        let copies = actions.matching(NSPredicate(format: "label == 'Copy'"))
        let copy = copies.firstMatch
        // 菜单动画期间节点可能先出现。保持原等待上限，点击前同时检查命中和可用状态。
        func ready(_ action: XCUIElement, timeout: TimeInterval) -> Bool {
            let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                action.exists && action.isEnabled && action.isHittable
            }, object: app)
            return XCTWaiter.wait(for: [visible], timeout: timeout) == .completed
        }
        requireStage(ready(copy, timeout: 4), "复制操作不可点击", in: app)
        requireStage(copies.count == 1, "存在多个复制操作", in: app)
        copy.tap()
        requireStage(copy.waitForNonExistence(timeout: 4), "点击复制后菜单未关闭", in: app)
        // 非空草稿长按可能只移动插入点。先在末行空白处恢复焦点，再轻点同一位置打开编辑菜单。
        func endOfLine() -> XCUICoordinate {
            let frame = editor.frame
            return editor.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.width * 0.88, dy: frame.height - 21))
        }
        // 键盘仍可见也不代表输入框持有焦点，菜单可能刚刚交还第一响应者。
        endOfLine().tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let paste = actions.matching(NSPredicate(format: "label == 'Paste'")).firstMatch
        if !draft.isEmpty {
            requireStage(editor.value as? String == draft, "粘贴前草稿不匹配", in: app)
        }
        if !paste.exists {
            if draft.isEmpty { editor.press(forDuration: 1.1) }
            else { endOfLine().tap() }
        }
        requireStage(ready(paste, timeout: 2), "粘贴操作不可点击", in: app)
        paste.tap()
        let expected = draft + message
        let inserted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: editor)
        requireStage(XCTWaiter.wait(for: [inserted], timeout: 5) == .completed, "粘贴后草稿不匹配", in: app)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        print("菜单粘贴后正文 UTF-16 长度 \(expected.utf16.count)，键盘保持展开")
    }
}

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

    // 独立比较提前松手时的系统响应，不把短按结果用作原 1.2 秒用例的补救。
    @MainActor func testNativeBriefPress() { compare(native: true, gestures: [0.75]) }
    @MainActor func testChatBriefPress() { compare(native: false, gestures: [0.75]) }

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

    @MainActor private func compare(native: Bool, gestures: [TimeInterval] = [0, 1.2]) {
        continueAfterFailure = false
        let source = native ? "UITextView" : "Chat"
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: moneyActions.map {
            NSPredicate(format: "label CONTAINS[cd] %@", $0)
        })
        var converted = false
        for duration in gestures {
            let gesture = duration == 0 ? "点击" : "长按"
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
            // 分开记录手势本身和查询耗时。XCTest 等待应用空闲的时间也包含在手势内。
            let start = ProcessInfo.processInfo.systemUptime
            if duration == 0 { target.tap() } else { target.press(forDuration: duration) }
            let returned = ProcessInfo.processInfo.systemUptime
            let action = app.descendants(matching: .any).matching(predicate).firstMatch
            let found = action.waitForExistence(timeout: 5)
            let checked = ProcessInfo.processInfo.systemUptime
            let result = found ? action.label : "无换算操作"
            print("金额对照 \(source) \(gesture) Link=\(linked) result=\(result)")
            print("金额时序 \(source) 请求按压、手势返回、结果查询毫秒 " +
                  "\([duration, returned - start, checked - returned].map { Int(($0 * 1000).rounded()) })")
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

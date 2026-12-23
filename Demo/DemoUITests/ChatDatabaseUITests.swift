import XCTest

final class ChatDatabaseUITests: XCTestCase {
    /// 仅在独立模拟器运行。应用不传账号、样例或入口参数，重启后消息必须仍在且没有重复。
    @MainActor func testDefaultDatabasePersistsWithoutLaunchArguments() throws {
        #if targetEnvironment(simulator)
        guard #available(iOS 26, *), ProcessInfo.processInfo.environment["QLK_CHAT_DEFAULT_FIXTURE"] == "1" else {
            throw XCTSkip("仅在指定的隔离模拟器验证正常启动")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        let message = "Default " + UUID().uuidString.prefix(8)
        for attempt in 0...1 {
            app.launch()
            let tab = app.buttons.matching(identifier: "app.tab.chat").firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 12))
            tab.tap()
            app.openAlexFromInbox()
            let editor = app.textViews["imessage.composer.text"]
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            XCTAssertEqual(editor.value as? String ?? "", "")
            let matches = app.textViews.matching(identifier: "imessage.message.text").matching(
                NSPredicate(format: "value == %@ OR label == %@", message, message))
            if attempt == 0 {
                XCTAssertEqual(matches.count, 0)
                editor.tap()
                editor.typeText(message)
                app.buttons["imessage.composer.send"].tap()
            }
            XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 10))
            XCTAssertEqual(matches.count, 1)
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
        }
        #else
        throw XCTSkip("默认账号测试仅在隔离模拟器运行")
        #endif
    }

    /// 使用相同联系人跨三个应用进程收发。返回甲时只恢复甲的消息和未发送编辑。
    @MainActor func testAccountRoundTripAcrossProcesses() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("聊天页面需要 iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let accounts = [UUID().uuidString, UUID().uuidString]
        let markers = accounts.map { "Sent " + $0.prefix(8) }
        let drafts = accounts.map { "Draft " + $0.prefix(8) }
        func bubbles(_ text: String) -> XCUIElementQuery {
            app.textViews.matching(identifier: "imessage.message.text").matching(
                NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text))
        }

        for (step, index) in [0, 1, 0].enumerated() {
            app.launchArguments = ["-chat-database-session", accounts[index], "-quicklayoutkit.demo.locale.identifier", "en"]
            app.launch()
            let tab = app.buttons.matching(identifier: "app.tab.chat").firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 12))
            tab.tap()
            app.openAlexFromInbox()
            let editor = app.textViews["imessage.composer.text"]
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            if step < 2 {
                XCTAssertEqual(editor.value as? String ?? "", "")
                editor.tap()
                editor.typeText(markers[index])
                app.buttons["imessage.composer.send"].tap()
                XCTAssertTrue(bubbles(markers[index]).firstMatch.waitForExistence(timeout: 10))
                editor.tap()
                editor.typeText(drafts[index])
                XCTAssertEqual(editor.value as? String, drafts[index])
            } else {
                let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", drafts[index]), object: editor)
                wait(for: [restored], timeout: 10)
                XCTAssertTrue(bubbles(markers[index]).firstMatch.waitForExistence(timeout: 10))
            }
            XCTAssertEqual(bubbles(markers[index]).count, 1)
            XCTAssertEqual(bubbles(markers[1 - index]).count, 0)
            if step < 2 {
                app.returnToInboxIfCollapsed()
                let row = app.cells["chats.row.demo.chat"]
                XCTAssertTrue(row.waitForExistence(timeout: 10))
                XCUIDevice.shared.press(.home)
                XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
            }
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
        }
    }

    /// 第一次进程只收到已读。第二次启动补回漏推，第三次启动验证不重复。
    @MainActor func testMissedReplyReplaysOnceAcrossRelaunches() throws {
        #if targetEnvironment(simulator)
        guard #available(iOS 26, *) else { throw XCTSkip("聊天页面需要 iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let id = UUID().uuidString
        let text = "Gap" + id.prefix(8)
        app.launchArguments = ["-chat-database-session", id, "-quicklayoutkit.demo.locale.identifier", "en"]
        for attempt in 0...2 {
            app.launchEnvironment["QLK_CHAT_MISSED_REPLY"] = attempt == 0 ? "1" : nil
            app.launch()
            let tab = app.buttons.matching(identifier: "app.tab.chat").firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 12))
            tab.tap()
            let row = app.cells["chats.row.demo.chat"]
            if attempt > 0 {
                // 补回的消息在打开前应有一条未读。阅读后重启，不能因回执重放再出现红点。
                XCTAssertTrue(row.waitForExistence(timeout: 10))
                let expected = attempt == 1 ? "label CONTAINS '1 unread'" : "NOT (label CONTAINS 'unread')"
                wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: expected), object: row)], timeout: 10)
            }
            app.openAlexFromInbox()
            let editor = app.textViews["imessage.composer.text"]
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            let matches = app.textViews.matching(identifier: "imessage.message.text").matching(
                NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "Recovered-" + text, "Recovered-" + text))
            if attempt == 0 {
                editor.tap()
                editor.typeText(text)
                app.buttons["imessage.composer.send"].tap()
                let status = app.descendants(matching: .any).matching(identifier: "imessage.message.status").firstMatch
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Read"), object: status)
                wait(for: [ready], timeout: 12)
                XCTAssertEqual(matches.count, 0)
            } else {
                XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 10))
                XCTAssertEqual(matches.count, 1)
                if attempt == 1 {
                    app.returnToInboxIfCollapsed()
                    XCTAssertTrue(row.waitForExistence(timeout: 10))
                    let cleared = NSPredicate(format: "NOT (label CONTAINS 'unread')")
                    wait(for: [XCTNSPredicateExpectation(predicate: cleared, object: row)], timeout: 10)
                }
            }
            app.terminate()
        }
        #else
        throw XCTSkip("仅模拟器开启漏推故障")
        #endif
    }

    /// 等待发送中气泡可见再终止应用，第二次启动必须恢复待发任务，第三次不能重复展示。
    @MainActor func testInterruptedSendRecoversOnceAcrossRelaunches() throws {
        #if targetEnvironment(simulator)
        guard #available(iOS 26, *) else { throw XCTSkip("聊天页面需要 iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let id = UUID().uuidString
        let text = "Interrupted " + id.prefix(8)
        app.launchArguments = ["-chat-database-session", id, "-quicklayoutkit.demo.locale.identifier", "en"]
        for attempt in 0...2 {
            app.launchEnvironment["QLK_CHAT_HOLD_SEND"] = attempt == 0 ? "1" : nil
            app.launch()
            let tab = app.buttons.matching(identifier: "app.tab.chat").firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 12))
            tab.tap()
            app.openAlexFromInbox()
            let editor = app.textViews["imessage.composer.text"]
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            if attempt == 0 {
                editor.tap()
                editor.typeText(text)
                app.buttons["imessage.composer.send"].tap()
            }
            let status = app.descendants(matching: .any).matching(identifier: "imessage.message.status").firstMatch
            let expected = attempt == 0 ? "Sending…" : "Read"
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: status)
            wait(for: [ready], timeout: 12)
            let matches = app.textViews.matching(identifier: "imessage.message.text").matching(
                NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text))
            XCTAssertEqual(matches.count, 1)
            XCTAssertEqual(editor.value as? String ?? "", "")
            app.terminate()
        }
        #else
        throw XCTSkip("仅在模拟器中断模拟发送")
        #endif
    }

    /// 两次冷启动共享测试账号，数据库中的消息应只出现一次，输入框应保持为空。
    @MainActor func testTextMessagePersistsAcrossProcessRestart() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("聊天页面需要 iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchArguments = ["-chat-database-session", session, "-quicklayoutkit.demo.locale.identifier", "en"]
        let message = "Saved " + session.prefix(6)
        for attempt in 0...1 {
            app.launch()
            let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
            XCTAssertTrue(route.waitForExistence(timeout: 10))
            route.tap()
            app.openAlexFromInbox()
            let editor = app.textViews["imessage.composer.text"]
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            if attempt == 0 {
                editor.tap()
                editor.typeText(message)
                app.buttons["imessage.composer.send"].tap()
            }
            let matches = app.textViews.matching(identifier: "imessage.message.text").matching(
                NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", message, message))
            XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 10))
            XCTAssertEqual(matches.count, 1)
            XCTAssertEqual(editor.value as? String ?? "", "")
            app.terminate()
        }
    }

    /// 模拟离开应用后进程被回收，重新进入后应能继续编辑并发送。
    @MainActor func testDraftAfterBackgroundAndRelaunch() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("聊天页面需要 iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchArguments = ["-chat-database-session", session, "-quicklayoutkit.demo.locale.identifier", "en"]
        let message = "Draft " + session.prefix(6)
        for attempt in 0...1 {
            app.launch()
            let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
            XCTAssertTrue(route.waitForExistence(timeout: 10))
            route.tap()
            app.openAlexFromInbox()
            let editor = app.textViews["imessage.composer.text"]
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            if attempt == 0 {
                editor.tap()
                editor.typeText(message)
                XCUIDevice.shared.press(.home)
                // Duo 按主屏幕按钮后可能仍处于前台。此时切到系统设置触发后台通知，不改动任何设置。
                if !app.wait(for: .runningBackground, timeout: 5), app.state == .runningForeground {
                    XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
                    _ = app.wait(for: .runningBackground, timeout: 5)
                }
                let state = app.state
                XCTAssertTrue(state == .runningBackground || state == .runningBackgroundSuspended,
                              "未进入后台，当前应用状态为 \(state.rawValue)")
            } else {
                let restored = NSPredicate(format: "value == %@", message)
                let ready = XCTNSPredicateExpectation(predicate: restored, object: editor)
                wait(for: [ready], timeout: 8)
                app.buttons["imessage.composer.send"].tap()
                let bubble = app.textViews.matching(identifier: "imessage.message.text").matching(
                    NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", message, message))
                XCTAssertTrue(bubble.firstMatch.waitForExistence(timeout: 10))
                XCTAssertEqual(editor.value as? String ?? "", "")
            }
            app.terminate()
        }
    }
}

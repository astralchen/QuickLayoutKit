import XCTest

final class ChatDatabaseUITests: XCTestCase {
    /// 同一安装包移除数据库参数后应恢复原入口。两个入口各自保留草稿，不做反向迁移。
    @MainActor func testSwitchBackToOriginalAndReopenDatabase() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("聊天页面需要 iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        let sent = "Persisted " + session.prefix(8)
        let originalDraft = "Original " + session.prefix(8)
        let databaseDraft = "Database " + session.prefix(8)
        // 原入口也使用隔离草稿目录，重启时仅增减数据库参数。
        let common = ["-chat-draft-session", session, "-imessage-basic-history",
                      "-quicklayoutkit.demo.locale.identifier", "en"]
        for step in 0...3 {
            let database = step.isMultiple(of: 2)
            app.launchArguments = common + (database ? ["-chat-database-session", session] : [])
            app.launch()
            let tab = app.buttons.matching(identifier: "app.tab.chat").firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 12))
            tab.tap()
            app.openAlexFromInbox()
            let editor = app.textViews["imessage.composer.text"]
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            let messages = app.textViews.matching(identifier: "imessage.message.text").matching(
                NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", sent, sent))
            let draft = database ? databaseDraft : originalDraft
            if step < 2 {
                XCTAssertEqual(editor.value as? String ?? "", "")
                XCTAssertEqual(messages.count, 0)
                editor.tap()
                if database {
                    editor.typeText(sent)
                    app.buttons["imessage.composer.send"].tap()
                    XCTAssertTrue(messages.firstMatch.waitForExistence(timeout: 10))
                    editor.tap()
                }
                editor.typeText(draft)
            }
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", draft), object: editor)
            wait(for: [ready], timeout: 10)
            XCTAssertEqual(messages.count, database ? 1 : 0)
            app.returnToInboxIfCollapsed()
            XCTAssertTrue(app.cells["chats.row.demo.chat"].waitForExistence(timeout: 10))
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
        }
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

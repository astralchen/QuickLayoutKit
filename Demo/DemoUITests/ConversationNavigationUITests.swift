import XCTest

extension XCUIApplication {
    /// 每个用例独享数据库账号，复用同一应用实例启动时保留该用例的消息和草稿。
    @MainActor static func chatRegression() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["QLK_CHAT_REGRESSION_ACCOUNT"] = UUID().uuidString
        print("聊天回归使用数据库入口")
        return app
    }

    /// Duo 横向外屏的系统栏会把操作收到「更多」。通过原生菜单走完同一个撰写流程。
    @MainActor func composeFromInbox(file: StaticString = #filePath, line: UInt = #line) {
        let button = buttons["chats.compose"]
        if !button.exists, buttons["BottomOverflowBarButtonItem"].exists {
            buttons["BottomOverflowBarButtonItem"].tap()
            if !button.exists {
                let action = buttons["New Message"]
                XCTAssertTrue(action.waitForExistence(timeout: 5), file: file, line: line)
                action.tap()
                return
            }
        }
        button.tap()
    }

    @MainActor func openAlexFromInbox(file: StaticString = #filePath, line: UInt = #line) {
        let row = cells["chats.row.demo.chat"]
        XCTAssertTrue(row.waitForExistence(timeout: 8), file: file, line: line)
        row.tap()
    }

    @MainActor func returnToInboxIfCollapsed() {
        let examples = buttons.matching(identifier: "app.tab.examples").firstMatch
        if !examples.exists || !examples.isHittable {
            // iOS 27 的矮窗口由系统侧边工具栏承载返回键，仍沿用相同的原生按钮标识。
            buttons["BackButton"].firstMatch.tap()
        }
    }
}

final class ConversationNavigationUITests: XCTestCase {
    @MainActor func testFirstCompactAlexPresentation() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history"]
        app.launch()
        let chatTab = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        chatTab.tap()
        app.openAlexFromInbox()
        XCTAssertTrue(app.textViews["imessage.composer.text"].waitForExistence(timeout: 5))
        if app.buttons["chats.sidebar"].exists { throw XCTSkip("Requires collapsed navigation") }
        XCTAssertFalse(chatTab.isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Alex-first-open"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // 首次返回只点一次原生按钮。分别核对详情退出、原列表恢复和标签栏可用。
        let back = app.buttons["BackButton"].firstMatch
        XCTAssertTrue(back.isHittable)
        back.tap()
        let editor = app.textViews["imessage.composer.text"]
        let alex = app.cells["chats.row.demo.chat"]
        let closed = editor.waitForNonExistence(timeout: 5)
        if !closed || !alex.isHittable || !chatTab.isHittable {
            let result = XCTAttachment(screenshot: app.screenshot())
            result.name = "Alex-return"
            add(result)
        }
        XCTAssertTrue(closed)
        XCTAssertTrue(alex.isHittable)
        XCTAssertTrue(chatTab.isHittable)
    }

    /// 长按、滑动与辅助功能共用业务动作。这里通过系统菜单验证置顶、未读及删除确认。
    @MainActor func testManageConversationAndConfirmDeletion() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en", "-imessage-basic-history"]
        app.launch()
        app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
        let row = app.cells["chats.row.chat.chen"]
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        // 只有渲染为整行才算通过；默认流式布局下也能找到联系人，但实际内容会被压成方块。
        let list = app.collectionViews["chats.list"]
        XCTAssertGreaterThan(row.frame.width, list.frame.width * 0.85)
        XCTAssertGreaterThanOrEqual(row.frame.height, 60)
        let initial = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        initial.name = "会话列表与初始详情"
        initial.lifetime = .keepAlways
        add(initial)
        row.press(forDuration: 0.7)
        app.buttons["Pin"].tap()
        XCTAssertEqual(app.collectionViews["chats.list"].cells.firstMatch.identifier, "chats.row.chat.chen")
        XCTAssertLessThan(row.frame.width, list.frame.width / 2)
        let pins = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        pins.name = "置顶头像与会话列表"
        pins.lifetime = .keepAlways
        add(pins)
        app.buttons["chats.filter"].tap()
        app.buttons["Unread Messages"].tap()
        XCTAssertFalse(app.cells["chats.row.demo.chat"].exists)
        XCTAssertTrue(row.isHittable)
        app.buttons["chats.filter"].tap()
        app.buttons["All Messages"].tap()
        row.press(forDuration: 0.7)
        app.buttons["Mark as Read"].tap()
        XCTAssertFalse(row.label.contains("unread"))
        row.press(forDuration: 0.7)
        app.buttons["Delete"].tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(row.exists)
        row.press(forDuration: 0.7)
        app.buttons["Delete"].tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        app.composeFromInbox()
        app.cells["chats.contact.chat.chen"].tap()
        XCTAssertTrue(app.textViews["imessage.composer.text"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textViews["imessage.message.text"].exists)
    }

    /// 从联系人选择器进入空会话，验证真实发送、名称筛选与再次进入已有消息的详情。
    @MainActor func testCreateSendSearchAndReopen() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history", "-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
        app.composeFromInbox()
        let search = app.searchFields["chats.contacts.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Maya")
        app.cells["chats.contact.chat.maya"].tap()
        let editor = app.textViews["imessage.composer.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let sidebar = app.buttons["chats.sidebar"]
        if sidebar.exists && sidebar.isHittable {
            // 宽栏可主动专注详情；收起和恢复侧栏后，输入区仍属于同一联系人。
            sidebar.tap()
            let selectedRow = app.cells["chats.row.chat.maya"]
            XCTAssertFalse(selectedRow.exists && selectedRow.isHittable)
            XCTAssertTrue(editor.isHittable)
            sidebar.tap()
            XCTAssertTrue(app.cells["chats.row.chat.maya"].isHittable)
        }
        editor.tap()
        editor.typeText("Meet at six")
        app.buttons["imessage.composer.send"].tap()
        XCTAssertEqual(editor.value as? String, "")
        let detail = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        detail.name = "新建会话发送后"
        detail.lifetime = .keepAlways
        add(detail)
        app.returnToInboxIfCollapsed()
        let filter = app.searchFields["chats.search"]
        filter.tap()
        filter.typeText("Maya")
        let maya = app.cells["chats.row.chat.maya"]
        XCTAssertTrue(maya.isHittable)
        XCTAssertFalse(app.cells["chats.row.demo.chat"].exists)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Conversation search"
        attachment.lifetime = .keepAlways
        add(attachment)
        maya.tap()
        XCTAssertTrue(app.collectionViews["imessage.timeline"].waitForExistence(timeout: 5))
        let sent = app.textViews.matching(identifier: "imessage.message.text")
            .matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "Meet at six", "Meet at six")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        app.returnToInboxIfCollapsed()
        XCTAssertEqual(filter.value as? String, "Maya")
        XCTAssertTrue(maya.isHittable)
        XCTAssertFalse(app.cells["chats.row.demo.chat"].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }
}

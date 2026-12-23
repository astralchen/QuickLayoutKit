import XCTest

/// 对真实场景测量 Tab 按钮与列表、详情的屏幕坐标。Duo 的开合由 Device Hub 驱动。
@MainActor
final class NavigationPoseUITests: XCTestCase {
    private let app = XCUIApplication()
    private var row: XCUIElement { app.cells["chats.row.demo.chat"] }
    private var editor: XCUIElement { app.textViews["imessage.composer.text"] }
    private var settings: XCUIElement { app.cells["chats.settings.background"] }
    private func tab(_ id: String) -> XCUIElement { app.buttons.matching(identifier: "app.tab." + id).firstMatch }

    private func launch() {
        continueAfterFailure = false
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en",
                                "-imessage-basic-history", "-chat-database-samples", "-chat-database-session", UUID().uuidString]
        app.launch()
        app.maximizeDemoWindowIfNeeded()
        tab("chat").tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
    }

    private func waitFor(_ condition: @escaping () -> Bool) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 25), .completed)
    }

    private func checkList(_ pose: String, vertical: Bool, double: Bool, primaryTabs: Bool = false) {
        // 旋转动画中 AX 已报告新方向，但窗口和侧边 Tab 仍有中间帧。
        var lastGeometry: [CGRect] = []
        waitFor {
            let current = [self.app.windows.firstMatch.frame, self.tab("examples").frame]
            defer { lastGeometry = current }
            return current == lastGeometry && current.allSatisfy { !$0.isEmpty }
        }
        let window = app.windows.firstMatch.frame
        let frames = ["examples", "chat", "voiceRoom", "video"].map { tab($0).frame }
        print("NAVIGATION", pose, "window", window, "list", row.frame, "tabs", frames)
        for rect in frames {
            XCTAssertGreaterThan(rect.width, 0)
            XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(rect))
            if vertical {
                XCTAssertEqual(rect.midX, frames[0].midX, accuracy: 3)
                XCTAssertGreaterThan(abs(rect.midX - window.midX), window.width * 0.35)
            } else {
                XCTAssertEqual(rect.midY, frames[0].midY, accuracy: 3)
                XCTAssertGreaterThan(rect.midY, window.maxY - 100)
            }
        }
        if !vertical {
            let group = frames.reduce(CGRect.null) { $0.union($1) }
            XCTAssertEqual(group.midX, primaryTabs ? row.frame.midX : window.midX, accuracy: 30)
        }
        if double {
            XCTAssertLessThan(row.frame.width, window.width * 0.55)
            if primaryTabs { XCTAssertLessThanOrEqual(frames.map(\.maxX).max()!, row.frame.maxX + 12) }
        } else { XCTAssertGreaterThan(row.frame.width, window.width * 0.68) }
        capture(pose)
    }

    private func capture(_ name: String) {
        // 双屏设备的 main 可能仍指向熄灭的外屏，按当前窗口比例选取活动屏。
        func aspect(_ size: CGSize) -> CGFloat {
            min(size.width, size.height) / max(1, max(size.width, size.height))
        }
        let shot: XCUIScreenshot
        if XCUIScreen.screens.count > 1 {
            let target = aspect(app.windows.firstMatch.frame.size)
            shot = XCUIScreen.screens.map { $0.screenshot() }.min {
                abs(aspect($0.image.size) - target) < abs(aspect($1.image.size) - target)
            } ?? XCUIScreen.main.screenshot()
        } else {
            shot = XCUIScreen.main.screenshot()
        }
        let image = XCTAttachment(screenshot: shot)
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func openSettings() {
        row.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        app.buttons["chats.settings"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
    }

    private func checkDetail(_ pose: String, double: Bool) {
        waitFor { self.settings.isHittable && self.row.isHittable == double }
        if double {
            XCTAssertLessThanOrEqual(row.frame.maxX, settings.frame.minX + 1)
            tab("examples").tap()
            tab("chat").tap()
            XCTAssertTrue(settings.waitForExistence(timeout: 8))
        }
        capture(pose)
    }

    private func backToList() {
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        app.buttons["BackButton"].firstMatch.tap()
        waitFor { self.row.isHittable && self.tab("chat").isHittable }
    }

    func testPhoneOrPadRotationRestoresDetailPath() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Chat requires iOS 26") }
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        launch()
        checkList("portrait-single", vertical: false, double: false)
        openSettings()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        XCUIDevice.shared.orientation = .landscapeLeft
        waitFor { self.app.windows.firstMatch.frame.width > self.app.windows.firstMatch.frame.height }
        checkDetail("landscape-detail", double: pad)
        if pad { checkList("ipad-primary-tabs", vertical: false, double: true, primaryTabs: true) }
        XCUIDevice.shared.orientation = .portrait
        waitFor { self.app.windows.firstMatch.frame.height > self.app.windows.firstMatch.frame.width }
        checkDetail("portrait-restored", double: false)
        backToList()
        if !pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            waitFor { self.app.windows.firstMatch.frame.width > self.app.windows.firstMatch.frame.height }
            checkList("phone-landscape-single", vertical: false, double: false)
        } else {
            tab("examples").tap()
            tab("chat").tap()
            waitFor { self.row.isHittable && self.tab("chat").isSelected }
        }
    }

    func testPadLandscapeTabBarBelongsToListColumn() throws {
        guard #available(iOS 26, *), UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Requires an iPad with the chat tab")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        launch()
        let placeholder = app.descendants(matching: .any).matching(identifier: "chats.placeholder").firstMatch
        XCTAssertTrue(placeholder.waitForExistence(timeout: 8))
        checkList("ipad-landscape-empty-detail", vertical: false, double: true, primaryTabs: true)
        // UIKit 可让详情背景延展到主列后面，实际空态内容须在右侧可读区域居中。
        let message = app.staticTexts["Select a conversation"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        let trailing = app.windows.firstMatch.frame.maxX
        XCTAssertGreaterThan(message.frame.minX, row.frame.maxX)
        XCTAssertEqual(message.frame.midX, (row.frame.maxX + trailing) / 2, accuracy: 24)
        XCTAssertGreaterThan(placeholder.frame.maxY, tab("chat").frame.midY)
        row.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        XCTAssertTrue(row.isHittable)
        XCTAssertGreaterThan(editor.frame.midX, row.frame.maxX)
        capture("ipad-landscape-selected-chat")
    }

    func testPadChatSidebarHasOneToggle() throws {
        guard #available(iOS 26, *), UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Requires an iPad with the chat tab")
        }
        let originalOrientation = XCUIDevice.shared.orientation
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = originalOrientation }
        launch()
        row.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 8))

        let toggle = app.buttons["chats.sidebar"]
        func checkSidebar(expanded: Bool, screenshot: String) {
            waitFor { (self.row.exists && self.row.isHittable) == expanded && toggle.isHittable }
            XCTAssertEqual(toggle.label, expanded ? "Hide conversations" : "Show conversations")
            // 按实际位置统计详情导航栏前端的按钮，也能发现 UIKit 自动插入、标识不同的按钮。
            let window = app.windows.firstMatch.frame
            let leading = expanded ? row.frame.maxX : window.minX
            let midpoint = (leading + window.maxX) / 2
            let toggleFrame = toggle.frame
            let buttons = app.navigationBars.buttons.allElementsBoundByIndex.filter { button in
                let center = CGPoint(x: button.frame.midX, y: button.frame.midY)
                return center.x >= leading && center.x < midpoint - toggleFrame.width
                    && toggleFrame.minY...toggleFrame.maxY ~= center.y && button.isHittable
            }
            capture(screenshot)
            XCTAssertEqual(buttons.map(\.identifier), ["chats.sidebar"])
        }

        checkSidebar(expanded: true, screenshot: "chat-sidebar-expanded")
        toggle.tap()
        checkSidebar(expanded: false, screenshot: "chat-sidebar-hidden")
        toggle.tap()
        checkSidebar(expanded: true, screenshot: "chat-sidebar-reopened")
    }

    func testDuoPoseRoundTrip() throws {
        guard ProcessInfo.processInfo.environment["VERIFY_DUO_NAVIGATION"] == "1" else {
            throw XCTSkip("Requires Device Hub pose transitions")
        }
        launch()
        if app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height {
            XCTContext.runActivity(named: "Navigation pose rotate outer portrait") { _ in
                waitFor { self.app.windows.firstMatch.frame.height > self.app.windows.firstMatch.frame.width }
            }
        }
        XCTAssertLessThan(app.windows.firstMatch.frame.width, 500)
        checkList("outer-portrait", vertical: true, double: false)
        openSettings()
        XCTContext.runActivity(named: "Navigation pose open landscape") { _ in
            waitFor {
                let size = self.app.windows.firstMatch.frame.size
                return min(size.width, size.height) > 500
            }
        }
        if app.windows.firstMatch.frame.width < app.windows.firstMatch.frame.height {
            XCTContext.runActivity(named: "Navigation pose rotate inner landscape") { _ in
                waitFor { self.app.windows.firstMatch.frame.width > self.app.windows.firstMatch.frame.height }
            }
        }
        checkDetail("inner-landscape-detail", double: true)
        checkList("inner-landscape", vertical: true, double: true)
        XCTContext.runActivity(named: "Navigation pose rotate portrait") { _ in
            waitFor { self.app.windows.firstMatch.frame.height > self.app.windows.firstMatch.frame.width }
        }
        checkDetail("inner-portrait-detail", double: false)
        backToList()
        checkList("inner-portrait", vertical: false, double: false)
        openSettings()
        XCTContext.runActivity(named: "Navigation pose close portrait") { _ in
            waitFor { min(self.app.windows.firstMatch.frame.width, self.app.windows.firstMatch.frame.height) < 500 }
        }
        checkDetail("outer-restored", double: false)
        backToList()
        XCTContext.runActivity(named: "Navigation pose rotate outer landscape") { _ in
            waitFor { self.app.windows.firstMatch.frame.width > self.app.windows.firstMatch.frame.height }
        }
        checkList("outer-landscape", vertical: true, double: false)
    }
}

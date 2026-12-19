import XCTest

final class SidebarRevealUITests: XCTestCase {
    @MainActor
    func testOpeningCancellationPeekTapAndClosingDrag() {
        let app = launchWorkspace()
        let window = app.windows.firstMatch
        let menu = app.tables["sidebar.history"]
        let open = app.buttons["sidebar.open"]
        let peek = app.buttons["QuickLayoutKit.Sidebar.close"]
        let original = open.frame

        open.tap()
        XCTAssertTrue(peek.waitForExistence(timeout: 4))
        XCTAssertTrue(menu.isHittable)
        XCTAssertEqual(menu.frame.minX, window.frame.minX, accuracy: 1)
        XCTAssertEqual(peek.frame.minX, menu.frame.maxX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(peek.frame.width, window.frame.width * 0.2 - 1)
        XCTAssertEqual(peek.frame.maxX, window.frame.maxX, accuracy: 1)
        addScreenshot("Dispatch-Sidebar-Open", app: app)
        peek.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
        XCTAssertTrue(open.isHittable)
        XCTAssertEqual(open.frame.minX, original.minX, accuracy: 1)
        addScreenshot("Dispatch-Workspace", app: app)

        func drag(from: CGFloat, to: CGFloat) {
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.52))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.52))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        }

        drag(from: 0.028, to: 0.17)
        XCTAssertFalse(menu.exists)
        XCTAssertTrue(open.isHittable)
        drag(from: 0.028, to: 0.82)
        let openedByDrag = peek.waitForExistence(timeout: 4)
        if !openedByDrag { addScreenshot("Dispatch-After-Edge-Drag", app: app) }
        XCTAssertTrue(openedByDrag, "An inward drag from the leading edge should open the sidebar")
        let peekCenter = (peek.frame.midX - window.frame.minX) / window.frame.width
        drag(from: peekCenter, to: peekCenter - 0.12)
        XCTAssertTrue(peek.isHittable)
        let search = app.searchFields["sidebar.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        XCTAssertTrue(search.isHittable)
        XCTAssertTrue(app.buttons["sidebar.new"].isHittable)
        drag(from: 0.68, to: 0.12)
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
        XCTAssertTrue(open.isHittable)
        XCTAssertEqual(open.frame.minX, original.minX, accuracy: 1)
    }

    @MainActor
    func testSidebarControlsFitInsideVisiblePanel() {
        let app = launchWorkspace(locale: "zh-Hans")
        app.buttons["sidebar.open"].tap()
        let peek = app.buttons["QuickLayoutKit.Sidebar.close"]
        XCTAssertTrue(peek.waitForExistence(timeout: 4))

        let menu = app.tables["sidebar.history"]
        let newThread = app.buttons["sidebar.new"]
        let search = app.searchFields["sidebar.search"]
        XCTAssertTrue(menu.isHittable)
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        XCTAssertTrue(app.cells["sidebar.thread.release"].isSelected)
        XCTAssertFalse(app.cells["sidebar.thread.research"].isSelected)

        for control in [newThread, search] {
            XCTAssertTrue(control.isHittable)
            XCTAssertGreaterThan(control.frame.minX, menu.frame.minX)
            XCTAssertLessThanOrEqual(control.frame.maxX, menu.frame.maxX - 8)
        }
        XCTAssertEqual(newThread.frame.width, 44, accuracy: 1)
        XCTAssertLessThan(newThread.frame.maxY, search.frame.minY)
        XCTAssertLessThanOrEqual(search.frame.maxY, menu.frame.minY)
        XCTAssertEqual(peek.frame.minX, menu.frame.maxX, accuracy: 1)
        XCTAssertEqual(menu.frame.maxX - newThread.frame.maxX, 26, accuracy: 1)
        addScreenshot("Sidebar-Chinese-Open", app: app)
        newThread.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.textFields["sidebar.composer"].isHittable)
    }

    @MainActor
    func testSearchSelectAndCreateConversation() {
        let app = launchWorkspace()
        let open = app.buttons["sidebar.open"]
        let title = app.staticTexts["sidebar.thread.title"]
        open.tap()
        let search = app.searchFields["sidebar.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        search.typeText("customer")
        let result = app.cells["sidebar.thread.research"]
        XCTAssertTrue(result.waitForExistence(timeout: 4))
        XCTAssertFalse(app.cells["sidebar.thread.release"].exists)
        result.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        XCTAssertEqual(title.label, "Customer interviews")

        open.tap()
        let new = app.buttons["sidebar.new"]
        XCTAssertTrue(new.waitForExistence(timeout: 4))
        XCTAssertTrue(app.cells["sidebar.thread.research"].isSelected)
        XCTAssertFalse(app.cells["sidebar.thread.release"].isSelected)
        new.tap()
        let composer = app.textFields["sidebar.composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 4))
        composer.tap()
        let reply = "Review checklist"
        composer.typeText(reply)
        let completedInput = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", reply),
                                                       object: composer)
        XCTAssertEqual(XCTWaiter.wait(for: [completedInput], timeout: 4), .completed)
        app.buttons["sidebar.send"].tap()
        XCTAssertEqual(title.label, reply)
        XCTAssertEqual(app.staticTexts["sidebar.reply"].label, reply)
    }

    @MainActor
    func testRightToLeftPresentationMovesPeekToLeft() {
        let app = launchWorkspace(locale: "ar")
        let window = app.windows.firstMatch
        let open = app.buttons["sidebar.open"]
        let menu = app.tables["sidebar.history"]
        let peek = app.buttons["QuickLayoutKit.Sidebar.close"]
        let x = open.frame.minX

        open.tap()
        XCTAssertTrue(peek.waitForExistence(timeout: 4))
        XCTAssertEqual(menu.frame.maxX, window.frame.maxX, accuracy: 1)
        XCTAssertEqual(menu.frame.minX, peek.frame.maxX, accuracy: 1)
        XCTAssertEqual(peek.frame.minX, window.frame.minX, accuracy: 1)
        let newThread = app.buttons["sidebar.new"]
        XCTAssertTrue(newThread.waitForExistence(timeout: 4))
        XCTAssertEqual(newThread.frame.minX - menu.frame.minX, 26, accuracy: 1)
        peek.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
        XCTAssertEqual(open.frame.minX, x, accuracy: 1)
    }

    @MainActor
    func testIPadRotationKeepsPeekAndCancellationRestoresWorkspace() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Requires iPad") }
        let device = XCUIDevice.shared
        let originalOrientation = device.orientation
        defer {
            if originalOrientation.isLandscape || originalOrientation.isPortrait {
                device.orientation = originalOrientation
            }
        }
        let app = launchWorkspace()
        let window = app.windows.firstMatch
        let open = app.buttons["sidebar.open"]
        let menu = app.tables["sidebar.history"]
        let peek = app.buttons["QuickLayoutKit.Sidebar.close"]
        let newThread = app.buttons["sidebar.new"]
        let workspace = app.descendants(matching: .any)["sidebar.workspace"].firstMatch
        let workspaceBar = app.navigationBars.containing(.button, identifier: "sidebar.open").firstMatch
        let title = app.staticTexts["sidebar.thread.title"]
        let composer = app.textFields["sidebar.composer"]

        func rotate(_ orientation: UIDeviceOrientation) {
            let previousFrame = window.frame
            device.orientation = orientation
            let predicate = NSPredicate { _, _ in
                MainActor.assumeIsolated {
                    // 在窗口化模式下，设备横转后 App 窗口依然可能高于宽。
                    window.frame != previousFrame
                }
            }
            let change = XCTNSPredicateExpectation(predicate: predicate, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 10), .completed,
                           "Rotate to \(orientation.rawValue): \(previousFrame) → \(window.frame)")
        }

        func homeFrames() -> [CGRect] {
            let origin = window.frame.origin
            return [workspace.frame, open.frame, title.frame, composer.frame].map {
                $0.offsetBy(dx: -origin.x, dy: -origin.y)
            }
        }

        func verifyHome(_ expected: [CGRect], named state: String) {
            XCTAssertFalse(menu.exists)
            XCTAssertFalse(peek.exists)
            // 旋转后，窗口和内部控件的辅助功能坐标可能在不同帧切回最终缩放。
            let restored = NSPredicate { _, _ in
                MainActor.assumeIsolated {
                    zip(homeFrames(), expected).allSatisfy { actual, baseline in
                        abs(actual.minX - baseline.minX) <= 1 && abs(actual.minY - baseline.minY) <= 1 &&
                        abs(actual.width - baseline.width) <= 1 && abs(actual.height - baseline.height) <= 1
                    }
                }
            }
            let settled = XCTNSPredicateExpectation(predicate: restored, object: nil)
            let result = XCTWaiter.wait(for: [settled], timeout: 6)
            let frames = homeFrames()
            print("SIDEBAR_IPAD \(state) window=\(window.frame) expected=\(expected) actual=\(frames)")
            XCTAssertEqual(result, .completed, state)
            XCTAssertTrue(open.isHittable)
            // 双栏时目录也有语言按钮，必须验证工作区自己的导航栏。
            XCTAssertTrue(workspaceBar.buttons["demo.language.menu"].isHittable, state)
            XCTAssertTrue(title.isHittable)
            XCTAssertTrue(composer.isHittable)
        }

        func verifyPeek(_ state: String) {
            XCTAssertTrue(peek.waitForExistence(timeout: 4))
            XCTAssertTrue(peek.isHittable)
            XCTAssertTrue(menu.isHittable)
            let (viewport, strip) = (window.frame, peek.frame)
            // Stage Manager 可能缩放整个窗口。用侧栏内固定 44 pt 的按钮换算为逻辑点。
            XCTAssertTrue(newThread.waitForExistence(timeout: 4))
            let scale = newThread.frame.width / 44
            XCTAssertGreaterThan(scale, 0)
            let windowWidth = viewport.width / scale
            let sidebarWidth = (strip.minX - viewport.minX) / scale
            print("SIDEBAR_IPAD \(state) window=\(viewport) sidebarWidth=\(sidebarWidth)")
            XCTAssertGreaterThanOrEqual(strip.width / scale, windowWidth * 0.2 - 1, state)
            if windowWidth >= 960 {
                XCTAssertEqual(sidebarWidth, 480, accuracy: 1, state)
            }
            XCTAssertEqual(strip.maxX, viewport.maxX, accuracy: 1, state)
            XCTAssertEqual(strip.minY, viewport.minY, accuracy: 1, state)
            XCTAssertEqual(strip.maxY, viewport.maxY, accuracy: 1, state)
            addScreenshot("Sidebar-iPad-\(state)", app: app)
        }

        func drag(from x: CGFloat, y: CGFloat, by delta: CGFloat) {
            let viewport = window.frame
            let start = window.coordinate(withNormalizedOffset: CGVector(
                dx: (x - viewport.minX) / viewport.width, dy: (y - viewport.minY) / viewport.height
            ))
            let end = start.withOffset(CGVector(dx: delta, dy: 0))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }

        func verifyOpeningCancellation(_ expected: [CGRect], named state: String) {
            XCTAssertTrue(workspace.exists)
            let start = CGPoint(x: workspace.frame.minX + 36, y: workspace.frame.midY)
            drag(from: start.x, y: start.y, by: 120)
            verifyHome(expected, named: "\(state)-opening-cancelled")

            // 同一起点必须能够通过长拖展开侧栏，避免把系统拦截短拖误判为取消成功。
            let viewport = window.frame
            let distance = min(viewport.width * 0.75, viewport.maxX - start.x - 24)
            drag(from: start.x, y: start.y, by: distance)
            verifyPeek("\(state)-reopened-by-drag")
            peek.tap()
            XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
            verifyHome(expected, named: "\(state)-closed-after-gesture")
        }

        rotate(.landscapeLeft)
        let landscape = homeFrames()
        rotate(.portrait)
        let portrait = homeFrames()

        open.tap()
        verifyPeek("Portrait-open")
        rotate(.landscapeLeft)
        verifyPeek("Rotated-to-landscape")
        drag(from: menu.frame.midX, y: menu.frame.midY, by: -100)
        verifyPeek("Landscape-dismissal-cancelled")
        peek.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
        verifyHome(landscape, named: "Landscape-tap-closed")

        open.tap()
        rotate(.portrait)
        verifyPeek("Rotated-to-portrait")
        drag(from: menu.frame.midX, y: menu.frame.midY, by: -100)
        verifyPeek("Portrait-dismissal-cancelled")
        peek.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
        verifyHome(portrait, named: "Portrait-tap-closed")
        // 竖屏单栏时，窗口左边缘属于工作区。横屏双栏的窗口左边缘属于目录。
        verifyOpeningCancellation(portrait, named: "Portrait")
    }

    @MainActor
    private func launchWorkspace(locale: String = "en") -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(locale))", "-quicklayoutkit.demo.locale.identifier", locale]
        app.launch()
        let catalog = app.collectionViews.firstMatch
        let route = app.cells["demo.sidebarReveal.title"]
        XCTAssertTrue(catalog.waitForExistence(timeout: 8))
        for _ in 0..<8 where !route.isHittable { catalog.swipeUp(velocity: .slow) }
        XCTAssertTrue(route.isHittable)
        route.tap()
        XCTAssertTrue(app.buttons["sidebar.open"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func addScreenshot(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

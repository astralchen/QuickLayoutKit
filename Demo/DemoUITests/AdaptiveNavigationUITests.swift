import XCTest
import UIKit

extension XCUIApplication {
    /// iPad 分别记住横竖屏窗口尺寸，运行宽屏用例前在目标方向恢复最大化。
    @MainActor func maximizeDemoWindowIfNeeded() {
        guard #available(iOS 26, *), UIDevice.current.userInterfaceIdiom == .pad else { return }
        let window = windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        let screen = XCUIScreen.main.screenshot().image.size
        func fillsScreen() -> Bool {
            let size = window.frame.size
            return size.width >= screen.width - 30 && size.height >= screen.height - 30
        }
        guard !fillsScreen() else { return }
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        system.buttons["window-controls:com.sondra.Demo"].tap()
        let zoom = system.buttons["Zoom-button"].firstMatch
        XCTAssertTrue(zoom.waitForExistence(timeout: 5))
        zoom.tap()
        let maximized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in fillsScreen() }, object: window)
        XCTAssertEqual(XCTWaiter.wait(for: [maximized], timeout: 10), .completed)
    }
}

/// 在 iPad 和 iPhone 上运行同一组用例，验证双栏与原生返回导航。
final class AdaptiveNavigationUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    /// 旋转与窗口吸附期间，系统按钮可能已存在但还不能点击。只操作当前前台应用的窗口。
    @MainActor private func zoomDemoWindow(_ app: XCUIApplication) {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let controls = system.buttons["window-controls:com.sondra.Demo"].firstMatch
        waitFor(app) { app.state == .runningForeground && controls.exists && controls.isHittable }
        controls.tap()
        let zoom = system.buttons["Zoom-button"].firstMatch
        waitFor(app) { zoom.exists && zoom.isHittable }
        zoom.tap()
    }

    @MainActor private func launchWideMediaWindow() throws -> XCUIApplication {
        let app = launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        func isWide() -> Bool {
            let frame = window.frame
            return frame.width > frame.height && frame.width >= 760 && frame.height >= 500
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            if #available(iOS 26, *), !isWide() {
                // 全屏窗口可能仍在从竖屏转向横屏，先等待旋转，避免把已经展开的窗口反向缩小。
                let rotation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in isWide() }, object: app)
                if XCTWaiter.wait(for: [rotation], timeout: 2) != .completed { zoomDemoWindow(app) }
            }
            waitFor(app) { isWide() }
        } else if !isWide() {
            // Duo 内屏的窗口方向由设备姿态决定，和 XCUIDevice 的方向值可能相差 90°。
            XCUIDevice.shared.orientation = .portrait
            try XCTSkipUnless(isWide(), "Requires a wide landscape window to show both media columns")
        }
        return app
    }

    @MainActor func testSingleColumnMediaBackRestoresDirectoryAndTabs() throws {
        let app = launch()
        let frame = app.windows.firstMatch.frame
        try XCTSkipIf(frame.width > frame.height && frame.height >= 500 && frame.width >= 760, "Requires a single column")
        let roomTab = app.buttons["app.tab.voiceRoom"].firstMatch
        roomTab.tap()
        let room = app.buttons["liveRoom.lobby.join.9527"].firstMatch
        room.tap()
        let roomBack = app.buttons["BackButton"].firstMatch
        XCTAssertTrue(roomBack.waitForExistence(timeout: 5))
        roomBack.tap()
        waitFor(app) { room.isHittable && roomTab.isHittable }

        let videoTab = app.buttons["app.tab.video"].firstMatch
        videoTab.tap()
        let film = app.cells["video.card.sintel"].firstMatch
        film.tap()
        let back = app.buttons["video.action.back"].firstMatch
        if !back.isHittable {
            app.otherElements["video.player"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        waitFor(app) { film.isHittable && videoTab.isHittable }
    }

    @MainActor func testSingleColumnExampleEdgeSwipeCancellationAndReturn() throws {
        let app = launch()
        // 使用目录首项，确保手势前后都能直接检查同一行的可点击状态。
        try checkEdgeSwipe(in: app, tab: app.buttons["app.tab.examples"].firstMatch,
                           entry: app.cells["demo.safeAreaPadding.title"].firstMatch,
                           detail: app.buttons["safeAreaPadding.scenario"].firstMatch)
    }

    @MainActor func testSingleColumnRoomEdgeSwipeCancellationAndReturn() throws {
        let app = launch()
        let tab = app.buttons["app.tab.voiceRoom"].firstMatch
        tab.tap()
        try checkEdgeSwipe(in: app, tab: tab,
                           entry: app.buttons["liveRoom.lobby.join.9527"].firstMatch,
                           detail: app.buttons["liveRoom.room.avatar.button"].firstMatch)
    }

    @MainActor func testSingleColumnVideoEdgeSwipeCancellationAndReturn() throws {
        let app = launch()
        let tab = app.buttons["app.tab.video"].firstMatch
        tab.tap()
        try checkEdgeSwipe(in: app, tab: tab, entry: app.cells["video.card.sintel"].firstMatch,
                           detail: app.collectionViews["video.details.scroll"].staticTexts["Sintel"].firstMatch)
    }

    @MainActor private func checkEdgeSwipe(in app: XCUIApplication, tab: XCUIElement,
                                          entry: XCUIElement, detail: XCUIElement) throws {
        let window = app.windows.containing(.button, identifier: tab.identifier).firstMatch
        let frame = window.frame
        try XCTSkipIf(frame.width > frame.height && frame.height >= 500 && frame.width >= 760,
                      "Requires a single column")
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        func visible(_ element: XCUIElement) -> Bool { element.exists && element.isHittable }
        XCTAssertTrue(detail.waitForExistence(timeout: 30))
        XCTAssertFalse(visible(entry))
        XCTAssertFalse(visible(tab))
        let originalLabel = detail.label
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let appFrame = app.frame
        func position(x: CGFloat) -> XCUICoordinate {
            origin.withOffset(CGVector(dx: frame.minX - appFrame.minX + x,
                                       dy: frame.minY - appFrame.minY + frame.height * 0.52))
        }
        let edge = position(x: 2)
        func drag(to fraction: CGFloat) {
            let end = position(x: frame.width * fraction)
            edge.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 1.5)
        }
        XCTContext.runActivity(named: "Short edge drag and hold") { _ in drag(to: 0.16) }
        XCTAssertTrue(detail.waitForExistence(timeout: 30))
        XCTAssertFalse(visible(entry))
        XCTAssertFalse(visible(tab))
        XCTAssertEqual(detail.label, originalLabel)
        XCTContext.runActivity(named: "Long edge drag and hold") { _ in drag(to: 0.88) }
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        XCTAssertTrue(entry.isHittable)
        XCTAssertTrue(visible(tab))
        XCTAssertFalse(detail.exists)
    }

    @MainActor func testSplitRoomSelectionReplacesDetailAndOnlyRoomInformationShowsBack() throws {
        let device = XCUIDevice.shared
        let originalOrientation = device.orientation
        defer { device.orientation = originalOrientation }
        let app = try launchWideMediaWindow()
        app.buttons.matching(identifier: "app.tab.voiceRoom").firstMatch.tap()
        let first = app.buttons["liveRoom.lobby.join.9527"]
        let second = app.buttons["liveRoom.lobby.join.1038"]
        let avatar = app.buttons["liveRoom.room.avatar.button"]
        let back = app.buttons["BackButton"].firstMatch
        first.tap()
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        XCTAssertFalse(back.exists)
        XCTAssertTrue(second.isHittable)
        second.tap()
        XCTAssertTrue(avatar.isHittable)
        XCTAssertFalse(back.exists)
        avatar.tap()
        XCTAssertEqual(app.staticTexts["liveRoom.information.roomID"].label, "1038")
        back.tap()
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        XCTAssertFalse(back.exists)

        // Duo 的内屏旋转由 Device Hub 驱动。iPad 可以在同一个用例中切换到单栏。
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        device.orientation = .portrait
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(second.isHittable)
    }

    @MainActor func testSplitSelectionReplacesVideoWithoutShowingBackToLibrary() throws {
        let device = XCUIDevice.shared
        let originalOrientation = device.orientation
        defer { device.orientation = originalOrientation }
        let app = try launchWideMediaWindow()
        let videoTab = app.buttons["app.tab.video"].firstMatch
        videoTab.tap()
        let library = app.collectionViews["video.shelf.featured"].firstMatch
        let play = app.buttons["playback.play"].firstMatch
        let back = app.buttons["video.action.back"].firstMatch
        for (id, title) in [("sintel", "Sintel"), ("bunny", "Big Buck Bunny")] {
            library.cells["video.card." + id].firstMatch.tap()
            let details = app.collectionViews["video.details.scroll"].firstMatch
            XCTAssertTrue(details.staticTexts[title].firstMatch.waitForExistence(timeout: 5))
            XCTAssertFalse(back.exists)
            // 离开视频 Tab 会暂停播放。返回同一详情后再检查整层控件，避免自动隐藏造成假阴性。
            app.buttons["app.tab.examples"].firstMatch.tap()
            videoTab.tap()
            XCTAssertTrue(details.staticTexts[title].firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(play.isHittable)
            XCTAssertFalse(back.exists)
        }

        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        device.orientation = .portrait
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(play.isHittable)
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(library.cells["video.card.bunny"].firstMatch.isHittable)
    }

    /// 拖动 App 内部的 Split 分隔线；不修改列宽属性或注入 trait。
    @MainActor func testSplitColumnDragPreservesSelectionAndSafeContent() throws {
        guard #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Interactive split column resizing requires iPadOS 26")
        }
        let app = launch()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        waitFor(app) {
            let screen = XCUIScreen.main.screenshot().image.size
            return screen.width > screen.height
        }
        let appWindow = app.windows.firstMatch
        app.maximizeDemoWindowIfNeeded()
        waitFor(app) { appWindow.frame.width >= 760 && appWindow.frame.width > appWindow.frame.height }
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Counter")
        let route = app.cells["demo.counter.title"]
        route.tap()
        let increment = app.buttons["counter.increment"]
        XCTAssertTrue(increment.waitForExistence(timeout: 5))
        for _ in 0..<4 where !increment.isHittable { app.scrollViews.firstMatch.swipeUp() }
        increment.tap()
        let count = app.staticTexts.matching(NSPredicate(format: "label == %@ AND value == %@", "Log a glass", "4 of 8 glasses")).firstMatch
        let catalog = app.collectionViews.containing(.cell, identifier: "demo.counter.title").firstMatch
        XCTAssertTrue(catalog.exists)
        let window = app.windows.firstMatch.frame
        capture(app, "split-column-before")
        // 从当前列宽朝允许范围内部拖动，满宽窗口的目录可能已到 400 pt 上限。
        let initialDrag: CGFloat = catalog.frame.width > 330 ? -60 : 60
        for (index, offset) in [initialDrag, -initialDrag, initialDrag].enumerated() {
            let before = catalog.frame
            let origin = system.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: before.maxX, dy: before.midY))
                .press(forDuration: 0.2, thenDragTo: origin.withOffset(CGVector(dx: before.maxX + offset, dy: before.midY)), withVelocity: .slow, thenHoldForDuration: 0.2)
            waitFor(app) {
                let delta = catalog.frame.width - before.width
                return offset > 0 ? delta > 15 : delta < -15
            }
            print("SPLIT_COLUMN \(before) -> \(catalog.frame)")
            XCTAssertEqual(app.windows.firstMatch.frame, window, "只调整列宽，窗口保持不变")
            XCTAssertTrue(route.isSelected)
            XCTAssertEqual(search.value as? String, "Counter")
            XCTAssertTrue(count.exists)
            XCTAssertGreaterThanOrEqual(increment.frame.minX, catalog.frame.maxX)
            XCTAssertLessThanOrEqual(increment.frame.maxX, window.maxX)
            capture(app, "split-column-drag-\(index)")
        }
    }

    @MainActor func testExampleScrollViewAcrossColumnCollapseAndExpansion() throws {
        let device = XCUIDevice.shared
        let originalOrientation = device.orientation
        defer { device.orientation = originalOrientation }
        let app = try launchWideMediaWindow()
        let wideOrientation = device.orientation
        let narrowOrientation: UIDeviceOrientation = wideOrientation.isLandscape ? .portrait : .landscapeLeft
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Counter")
        let route = app.cells["demo.counter.title"]
        route.tap()
        let increment = app.buttons["counter.increment"]
        XCTAssertTrue(increment.waitForExistence(timeout: 5))
        increment.tap()
        let count = app.staticTexts.matching(NSPredicate(format: "label == %@ AND value == %@", "Log a glass", "4 of 8 glasses")).firstMatch
        let navigationBar = app.navigationBars["Counter"].firstMatch
        XCTAssertTrue(count.exists)

        for orientation in [narrowOrientation, wideOrientation] {
            device.orientation = orientation
            waitFor(app) {
                let frame = app.windows.firstMatch.frame
                return orientation == wideOrientation ? frame.width > frame.height : frame.height > frame.width
            }
            XCTAssertTrue(count.exists)
            XCTAssertTrue(navigationBar.isHittable)
            if orientation == narrowOrientation {
                XCTAssertFalse(route.exists && route.isHittable)
            } else {
                XCTAssertTrue(route.isHittable)
                XCTAssertTrue(route.isSelected)
            }
        }
    }

    /// 需要 iPadOS 窗口模式；并排用例的系统选择器需可见“设置”（中文或英文）。
    /// 通过 SpringBoard 窗口边框进行真实触摸缩放，不修改应用的 frame。
    @MainActor func testSystemWindowResizePreservesSelectedExample() throws {
        guard #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPadOS 26 system window controls") }
        let app = launch()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.maximizeDemoWindowIfNeeded()
        waitFor(app) { app.windows.firstMatch.frame.width > 1000 }
        let full = app.windows.firstMatch.frame
        let search = app.searchFields.firstMatch
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        search.typeText("Counter")
        app.cells["demo.counter.title"].tap()
        let increment = app.buttons["counter.increment"]
        func revealControls() {
            // 单栏重新进入详情时目录的 Tab 栏随转场消失，不能跨两次快照读取 exists 和 frame。
            XCTAssertTrue(increment.waitForExistence(timeout: 5))
            func overlapsTabBar() -> Bool {
                // 双栏时 Tab 栏只占目录列，纵坐标重叠不代表它遮挡了详情列的按钮。
                let button = increment.frame
                guard let tabs = app.tabBars.allElementsBoundByIndex.first,
                      let frame = try? tabs.snapshot().frame else { return false }
                return frame.intersects(button)
            }
            for _ in 0..<5 {
                if increment.isHittable && !overlapsTabBar() { break }
                app.scrollViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(increment.isHittable)
            XCTAssertFalse(overlapsTabBar(), "计数按钮不能被 Tab 栏遮挡")
        }
        revealControls()
        increment.tap()
        let count = app.staticTexts.matching(NSPredicate(format: "label == %@ AND value == %@", "Log a glass", "4 of 8 glasses")).firstMatch
        XCTAssertTrue(count.exists)
        let origin = system.coordinate(withNormalizedOffset: .zero)
        for (index, size) in [CGSize(width: 560, height: 520), CGSize(width: 500, height: 540), CGSize(width: 420, height: 500), CGSize(width: 650, height: 540)].enumerated() {
            let before = app.windows.firstMatch.frame
            let target = CGPoint(x: min(before.minX + size.width, full.maxX - 80), y: min(before.minY + size.height, full.maxY - 80))
            origin.withOffset(CGVector(dx: before.maxX - 8, dy: before.maxY - 8))
                .press(forDuration: 0.2, thenDragTo: origin.withOffset(CGVector(dx: target.x, dy: target.y)), withVelocity: .slow, thenHoldForDuration: 0.2)
            waitFor(app) { abs(app.windows.firstMatch.frame.width - before.width) > 20 }
            print("SYSTEM_WINDOW step \(index): \(before) -> \(app.windows.firstMatch.frame)")
            revealControls()
            XCTAssertTrue(count.exists, "窗口缩放必须保留已修改的计数")
            let window = app.windows.firstMatch.frame
            XCTAssertGreaterThanOrEqual(increment.frame.minX, window.minX)
            XCTAssertLessThanOrEqual(increment.frame.maxX, window.maxX)
            capture(app, "system-window-resize-\(index)")
            let route = app.cells["demo.counter.title"]
            if window.width < 600 && !route.isHittable {
                app.navigationBars["Counter"].buttons.firstMatch.tap()
                waitFor(app) { route.isHittable }
                XCTAssertFalse(route.isSelected, "折叠后返回目录不保留侧栏高亮")
                XCTAssertEqual(search.value as? String, "Counter")
                capture(app, "system-window-collapsed-menu-\(index)")
                route.tap()
                revealControls()
                XCTAssertTrue(count.exists, "返回目录再进入必须复用详情状态")
            }
        }
        app.maximizeDemoWindowIfNeeded()
        waitFor(app) { app.windows.firstMatch.frame.width == full.width }
        revealControls()
        XCTAssertTrue(count.exists)
        XCTAssertTrue(app.cells["demo.counter.title"].isHittable)
        XCTAssertTrue(app.cells["demo.counter.title"].isSelected, "展开后恢复当前详情的目录高亮")
        capture(app, "system-window-restored")
    }

    /// 从 iPad 窗口角实际拖到单栏，再拖回原先宽度恢复双栏；两次变化都应延续当前草稿。
    @MainActor func testChatDraftAcrossSystemWindowResize() throws {
        guard #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("需要 iPadOS 26 的窗口缩放控件")
        }
        // 上次中断后系统会记住窄窗口，先用真实窗口控件恢复可展示双栏的尺寸。
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = try launchWideMediaWindow()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // 上一轮可能停在可显示双栏的浮窗。统一从系统全屏开始，避免累积偏移。
        let window = app.windows.firstMatch
        // SpringBoard 的应用边界未必是屏幕尺寸。先处理有偏移的浮窗，再记录应用自己的基准尺寸。
        if window.frame.origin != .zero {
            zoomDemoWindow(app)
            waitFor(app) { window.frame.origin == .zero && window.frame.width > 760 }
        }
        app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
        app.openAlexFromInbox()
        let editor = app.textViews["imessage.composer.text"]
        let row = app.cells["chats.row.demo.chat"]
        waitFor(app) { editor.isHittable && row.exists && row.isSelected && row.isHittable }
        editor.tap()
        editor.typeText("Window draft")
        // 系统可能在输入事件结束后才完成键盘布局。等草稿显示后按窗口内的实际占用判断。
        waitFor(app) { editor.value as? String == "Window draft" }
        let keyboard = app.keyboards.firstMatch
        let full = window.frame
        let clearance = editor.frame.height * 3
        let covered = full.maxY - editor.frame.maxY
        print("聊天输入后窗口 \(full)，输入框 \(editor.frame)，底部占用 \(covered)")
        // 有键盘节点时只处理覆盖拖柄的停靠键盘。系统未暴露节点时按输入栏的实际占用判断。
        let handlePoint = CGPoint(x: full.maxX - 8, y: full.maxY - 8)
        if keyboard.exists ? keyboard.frame.contains(handlePoint) : covered > clearance {
            let timeline = app.collectionViews["imessage.timeline"]
            let start = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.99))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        waitFor(app) {
            app.state == .runningForeground && row.exists && row.isHittable && row.isSelected &&
                editor.isHittable && full.maxY - editor.frame.maxY <= clearance &&
                editor.value as? String == "Window draft"
        }
        let origin = system.coordinate(withNormalizedOffset: .zero)
        // 沿右下角拖柄的竖边起手，避开屏幕底部上滑进入应用切换器的手势区域。
        func handle(_ frame: CGRect) -> CGPoint {
            CGPoint(x: frame.maxX - 7, y: frame.maxY - 24)
        }
        func resize(to target: CGPoint) {
            let start = handle(window.frame)
            origin.withOffset(CGVector(dx: start.x, dy: start.y))
                .press(forDuration: 0.2, thenDragTo: origin.withOffset(CGVector(dx: target.x, dy: target.y)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        capture(app, "聊天-系统双栏拖动前")
        resize(to: CGPoint(x: full.minX + 560, y: full.minY + 520))
        defer {
            // 不能对应用切换器里的卡片执行清理手势。
            if app.state == .runningForeground, window.exists, window.frame.width < 720, editor.isHittable {
                resize(to: handle(full))
            }
        }
        // 系统窗口先变窄，分栏转场与键盘避让随后完成。同时等待实际命中，失败时也保留现场。
        let compact = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.state == .runningForeground && window.exists && window.frame.width < 720 &&
                editor.isHittable && !(row.exists && row.isHittable)
        }, object: app)
        let result = XCTWaiter.wait(for: [compact], timeout: 10)
        capture(app, "聊天-系统窄窗口")
        XCTAssertEqual(result, .completed, "应用状态 \(app.state.rawValue)，窗口 \(window.frame)，输入框 \(editor.frame)")
        let narrow = window.frame
        XCTAssertLessThan(window.frame.width, 720)
        XCTAssertEqual(editor.value as? String, "Window draft")
        XCTAssertTrue(editor.isHittable)
        XCTAssertFalse(row.exists && row.isHittable)
        resize(to: handle(full))
        // 拖动吸附到中间尺寸时可能已恢复双栏。仍须通过系统放大按钮恢复原尺寸。
        func matchesOriginalWindow() -> Bool {
            let frame = window.frame
            return frame.origin == full.origin &&
                abs(frame.width - full.width) <= 1 && abs(frame.height - full.height) <= 1
        }
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in matchesOriginalWindow() }, object: app)
        if XCTWaiter.wait(for: [restored], timeout: 2) != .completed {
            zoomDemoWindow(app)
        }
        waitFor(app) {
            app.state == .runningForeground && matchesOriginalWindow() && window.frame.width > 760 &&
                row.exists && row.isHittable && editor.isHittable
        }
        XCTAssertEqual(editor.value as? String, "Window draft")
        XCTAssertTrue(row.isSelected)
        print("聊天窗口 \(full) → \(narrow) → \(window.frame)")
        capture(app, "聊天-系统恢复双栏")
    }

    @MainActor func testSystemTilingPreservesNavigationAndSearchFocus() throws {
        guard #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPadOS 26 system window controls") }
        let app = launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.orientation = .landscapeLeft
        app.maximizeDemoWindowIfNeeded()
        waitFor(app) { app.windows.firstMatch.frame.width > 1000 }
        let frame = app.windows.firstMatch.frame
        let origin = system.coordinate(withNormalizedOffset: .zero)
        // 系统会为每个应用恢复上次的窗口大小，分别指定两个窗口的位置。
        func tile(_ target: XCUIApplication, bundleID: String, symbol: String) {
            let window = target.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 5))
            if window.frame.width >= frame.width - 30 {
                origin.withOffset(CGVector(dx: frame.maxX - 8, dy: frame.maxY - 8))
                    .press(forDuration: 0.2, thenDragTo: origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY)), withVelocity: .slow, thenHoldForDuration: 0.2)
                waitFor(target) { window.frame.width < frame.width - 30 }
            }
            system.buttons["window-controls:\(bundleID)"].tap()
            system.buttons["Zoom-button"].firstMatch.press(forDuration: 1)
            system.buttons.containing(.image, identifier: symbol).firstMatch.tap()
        }
        tile(app, bundleID: "com.sondra.Demo", symbol: "inset.filled.lefthalf.rectangle")
        waitFor(app) { app.windows.firstMatch.frame.minX >= 0 && app.windows.firstMatch.frame.width < 800 }
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        defer { settings.terminate() }
        tile(settings, bundleID: "com.apple.Preferences", symbol: "inset.filled.righthalf.rectangle")
        // 第二个应用由系统管理；只验证真实窗口，不假定“设置”内部使用 UITableView。
        XCTAssertTrue(system.otherElements["card:com.apple.Preferences:sceneID:com.apple.Preferences-default"].exists)
        waitFor(app) { settings.windows.firstMatch.frame.minX >= app.windows.firstMatch.frame.maxX }
        let search = app.searchFields.firstMatch
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        search.typeText("Frame")
        search.buttons["main.search.clear"].tap()
        search.typeText("Counter")
        XCTAssertEqual(search.value as? String, "Counter")
        app.cells["demo.counter.title"].tap()
        let increment = app.buttons["counter.increment"]
        for _ in 0..<4 where !increment.isHittable { app.scrollViews.firstMatch.swipeUp() }
        increment.tap()
        let count = app.staticTexts.matching(NSPredicate(format: "label == %@ AND value == %@", "Log a glass", "4 of 8 glasses")).firstMatch
        XCTAssertTrue(count.exists)
        capture(app, "system-two-apps-search-and-detail")
        for fraction in [0.4, 0.6] {
            let before = app.windows.firstMatch.frame
            let other = settings.windows.firstMatch.frame
            let divider = (before.maxX + other.minX) / 2
            origin.withOffset(CGVector(dx: divider, dy: before.midY))
                .press(forDuration: 0.2, thenDragTo: origin.withOffset(CGVector(dx: frame.width * fraction, dy: before.midY)), withVelocity: .slow, thenHoldForDuration: 0.2)
            waitFor(app) { abs(app.windows.firstMatch.frame.width - before.width) > 20 }
            XCTAssertTrue(count.exists)
            print("SYSTEM_TILE \(before) -> \(app.windows.firstMatch.frame)")
            capture(app, "system-divider-\(fraction)")
        }
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        capture(app, "system-two-apps-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        app.maximizeDemoWindowIfNeeded()
        waitFor(app) { app.windows.firstMatch.frame.width > 1000 }
        XCTAssertTrue(count.exists)
        let route = app.cells["demo.counter.title"]
        waitFor(app) { route.isHittable }
        // .automatic 下 UIKit 可能不提供边栏按钮，此时通过旋转折叠和展开目录。
        let hide = app.buttons["Hide Sidebar"]
        let useButton = hide.exists && hide.isHittable
        if useButton { hide.tap() }
        else { XCUIDevice.shared.orientation = .portrait }
        waitFor(app) { !route.exists || !route.isHittable }
        XCTAssertTrue(count.exists)
        if useButton { app.buttons["Show Sidebar"].tap() }
        else { XCUIDevice.shared.orientation = .landscapeLeft }
        waitFor(app) { route.exists && route.isHittable }
        XCTAssertTrue(route.isSelected)
        XCTAssertTrue(app.buttons["app.tab.examples"].firstMatch.isHittable)
        XCTAssertEqual(search.value as? String, "Counter")
        XCTAssertTrue(count.exists)
        capture(app, "system-tiling-restored")
    }

    @MainActor func testSearchClearKeepsTypingFocusAcrossRotation() {
        let app = launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            waitFor(app) { orientation == .portrait ? app.frame.height > app.frame.width : app.frame.width > app.frame.height }
            for query in ["Frame", "Counter"] {
                search.typeText(query)
                XCTAssertEqual(search.value as? String, query)
                let clear = search.buttons["main.search.clear"]
                XCTAssertTrue(clear.waitForExistence(timeout: 5))
                clear.tap()
                XCTAssertTrue(clear.waitForNonExistence(timeout: 5))
                XCTAssertTrue(app.keyboards.firstMatch.exists)
                // 下一次 typeText 直接要求现有焦点，不再点击搜索框。
            }
        }
        search.typeText("Geometry")
        XCTAssertEqual(search.value as? String, "Geometry")
        capture(app, "search-clear-focus-preserved")
    }

    @MainActor func testSwiftUIBridgeScrollsAndPresentsSingleColumnSheet() {
        let app = launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { search.tap() }
        search.typeText("SwiftUI")
        let route = app.cells["demo.swiftUIBridge.title"]
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        route.tap()
        let show = app.buttons["localization.swiftUI.showSheet"]
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            waitFor(app) { orientation == .portrait ? app.frame.height > app.frame.width : app.frame.width > app.frame.height }
            for _ in 0..<3 where !show.isHittable { app.scrollViews.firstMatch.swipeUp() }
            XCTAssertTrue(show.isHittable)
            show.tap()
            let close = app.buttons["localization.swiftUI.closeSheet"]
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            XCTAssertTrue(close.isHittable)
            capture(app, "swiftui-bridge-sheet-\(orientation.rawValue)")
            close.tap()
            XCTAssertTrue(show.waitForExistence(timeout: 5))
        }
    }

    /// 检查原生项目边界，并留存各选中态截图以核对符号和文字基线。
    @MainActor func testTabSelectionKeepsItemsAligned() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Three root tabs require iOS 26") }
        let app = launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        let identifiers = ["examples", "chat", "voiceRoom"]
        let items = identifiers.map { app.buttons.matching(identifier: "app.tab.\($0)").firstMatch }
        for item in items { XCTAssertTrue(item.waitForExistence(timeout: 10)) }
        for index in [0, 1, 2, 0] {
            items[index].tap()
            waitFor(app) { items[index].isSelected }
            let frames = items.map(\.frame)
            for (item, frame) in zip(items, frames) {
                XCTAssertTrue(item.isHittable)
                // 原生 iPad 顶部 Tab 的 AX 边界是视觉按钮，不代表系统命中区域。
                // 验证实际点击、选中、同高和边界，不将 iPhone 的 44 点外观套给它。
                XCTAssertGreaterThan(frame.height, 0)
                XCTAssertEqual(frame.height, frames[0].height, accuracy: 1)
                XCTAssertGreaterThan(frame.width, 0)
                XCTAssertEqual(frame.midY, frames[0].midY, accuracy: 1)
                XCTAssertGreaterThanOrEqual(frame.minX, app.frame.minX)
                XCTAssertLessThanOrEqual(frame.maxX, app.frame.maxX)
            }
            capture(app, "tabs-portrait-\(identifiers[index])")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        waitFor(app) { app.frame.width > app.frame.height }
        for item in items {
            XCTAssertTrue(item.isHittable)
            XCTAssertEqual(item.frame.midY, items[0].frame.midY, accuracy: 1)
        }
        capture(app, "tabs-landscape")
    }

    @MainActor func testContentStaysInsideDetailColumn() {
        let app = launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        let pages = [
            ("UIKit", "demo.uikitLocalization.title"),
            ("Directional", "demo.directionalNavigation.title"),
            ("Semantic Gestures", "demo.semanticGesture.title"),
            ("Refresh Boundaries", "demo.localizationBoundary.title"),
            ("Keyboard Layout", "demo.keyboard.title"),
        ]
        for (query, identifier) in pages {
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 10))
            search.tap()
            if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { search.tap() }
            let clear = search.buttons["main.search.clear"]
            if clear.exists {
                clear.tap()
            }
            search.typeText(query)
            let route = app.cells[identifier]
            XCTAssertTrue(route.waitForExistence(timeout: 5))
            route.tap()
            let content = identifier == "demo.keyboard.title"
                ? app.textFields["keyboard.input"] : app.staticTexts["localization.demo.body"]
            XCTAssertTrue(content.waitForExistence(timeout: 5))
            let minimumX = route.isHittable ? route.frame.maxX : app.frame.minX
            XCTAssertGreaterThanOrEqual(content.frame.minX, minimumX)
            XCTAssertLessThanOrEqual(content.frame.maxX, app.frame.maxX)
            XCTAssertTrue(content.isHittable)
            capture(app, identifier + "-portrait")
            if identifier == "demo.keyboard.title" {
                content.tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
                content.typeText("Adaptive layout")
                let submit = app.buttons["keyboard.submit"]
                XCTAssertLessThanOrEqual(submit.frame.maxY, app.keyboards.firstMatch.frame.minY)
                submit.tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
                XCUIDevice.shared.orientation = .landscapeLeft
                waitFor(app) { app.frame.width > app.frame.height }
                let landscapeMinimumX = route.isHittable ? route.frame.maxX : app.frame.minX
                XCTAssertGreaterThanOrEqual(content.frame.minX, landscapeMinimumX)
                XCTAssertLessThanOrEqual(content.frame.maxX, app.frame.maxX)
                capture(app, "keyboard-layout-landscape")
            } else if !route.isHittable {
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(route.waitForExistence(timeout: 5))
            }
        }
    }

    @MainActor func testExampleNavigationAndRotation() {
        let app = launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        waitFor(app) { search.isHittable }
        search.tap()
        // 首次显示的大标题搜索栏可能仍在完成容器布局，确认焦点后再输入。
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) {
            search.tap()
        }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        search.typeText("Counter")
        let route = app.cells["demo.counter.title"]
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        route.tap()
        let increment = app.buttons["counter.increment"]
        XCTAssertTrue(increment.waitForExistence(timeout: 5))
        XCTAssertTrue(increment.isHittable)
        increment.tap()
        XCTAssertFalse(route.exists && route.isHittable, "竖向单栏应显示所选详情")
        let examples = app.buttons["app.tab.examples"].firstMatch
        XCTAssertFalse(examples.exists && examples.isHittable)
        capture(app, "navigation-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        app.maximizeDemoWindowIfNeeded()
        waitFor(app) { app.frame.width > app.frame.height && app.navigationBars["Counter"].exists }
        if route.exists && route.isHittable {
            XCTAssertTrue(examples.isHittable)
            app.buttons["app.tab.voiceRoom"].firstMatch.tap()
            XCTAssertTrue(app.buttons["liveRoom.lobby.join.9527"].waitForExistence(timeout: 5))
            examples.tap()
            XCTAssertTrue(increment.waitForExistence(timeout: 5))
        } else {
            XCTAssertFalse(examples.exists && examples.isHittable)
        }
        // 矮窗口中详情按设计滚动；验证按钮可滚动到达，而非要求所有内容同时可见。
        for _ in 0..<3 where !increment.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(increment.isHittable)
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertTrue(route.isHittable)
            XCTAssertLessThan(route.frame.maxX, increment.frame.minX)
        }
        capture(app, "navigation-landscape")
        XCUIDevice.shared.orientation = .portrait
        if UIDevice.current.userInterfaceIdiom == .phone {
            waitFor(app) { app.frame.height > app.frame.width && increment.isHittable }
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(route.waitForExistence(timeout: 5))
            XCTAssertTrue(route.isHittable)
            XCTAssertTrue(examples.isHittable)
            XCTAssertEqual(search.value as? String, "Counter")
            route.tap()
            XCTAssertTrue(increment.waitForExistence(timeout: 5))
            XCTAssertTrue(increment.isHittable)
            XCTAssertFalse(examples.exists && examples.isHittable)
            capture(app, "navigation-return-and-reopen")
        }
    }

    @MainActor func testRootChatPreservesDraftAcrossTabs() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        let app = launch()
        let chat = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        chat.tap()
        app.openAlexFromInbox()
        let editor = app.textViews["imessage.composer.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("Navigation draft")
        let timeline = app.collectionViews["imessage.timeline"]
        // interactive 收起需要手指越过键盘边缘；普通 swipeDown 在空列表内结束会回弹。
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        let examples = app.buttons.matching(identifier: "app.tab.examples").firstMatch
        app.returnToInboxIfCollapsed()
        waitFor(app) { examples.isHittable }
        XCTAssertTrue(examples.isHittable)
        examples.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))
        chat.tap()
        if !editor.isHittable { app.openAlexFromInbox() }
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, "Navigation draft")
        capture(app, "navigation-chat-draft-preserved")
    }

    @MainActor private func launch() -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en-US",
                                "-imessage-basic-history"]
        app.launch()
        app.maximizeDemoWindowIfNeeded()
        return app
    }

    @MainActor private func waitFor(_ app: XCUIApplication, condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        // 捕获完整屏幕，避免旋转后的应用元素截图被裁切。
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

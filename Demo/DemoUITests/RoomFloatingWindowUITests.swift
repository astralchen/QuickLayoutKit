import XCTest

@MainActor
final class RoomFloatingWindowUITests: XCTestCase {
    private func enterRoom(arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"] + arguments
        app.launch()
        app.buttons.matching(identifier: "app.tab.voiceRoom").element(boundBy: 0).tap()
        app.buttons["liveRoom.lobby.join.9527"].tap()
        return app
    }

    private func collapseToFloatingWindow(_ app: XCUIApplication) {
        app.buttons["liveRoom.exit.menu"].tap()
        app.buttons["收起为浮窗"].tap()
        XCTAssertTrue(app.buttons["floatingWindow.restore"].waitForExistence(timeout: 5))
    }

    private func openFloatingExample() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let sidebar = app.buttons["Show Sidebar"]
        if sidebar.exists, sidebar.isHittable { sidebar.tap() }
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Floating Window Transitions")
        app.cells["demo.floatingWindow.title"].tap()
        return app
    }

    func testCompareSystemAndFloatingWindowTransitions() {
        let app = openFloatingExample()
        let modes = app.segmentedControls["floatingExample.mode"]
        let open = app.buttons["floatingExample.open"]
        let detailAction = app.buttons["floatingExample.detailAction"]
        let restore = app.buttons["floatingWindow.restore"]
        let radius = app.sliders["floatingExample.cornerRadius"]
        XCTAssertEqual(radius.value as? String, "14 pt")
        radius.adjust(toNormalizedSliderPosition: 0.8)
        let selectedRadius = radius.value as? String
        XCTAssertNotNil(selectedRadius)
        XCTAssertNotEqual(selectedRadius, "14 pt")
        var names = ["Push", "Floating window"]
        if #available(iOS 18.0, *) { names.insert("Zoom", at: 1) }
        for mode in names {
            modes.buttons[mode].tap()
            XCTAssertEqual(radius.value as? String, selectedRadius)
            open.tap()
            XCTAssertTrue(detailAction.waitForExistence(timeout: 5))
            XCTAssertEqual(detailAction.label, mode == "Floating window" ? "Collapse to Floating Window" : "Back")
            detailAction.tap()
            if mode == "Floating window" {
                XCTAssertTrue(restore.waitForExistence(timeout: 5))
                let docked = restore.frame
                radius.adjust(toNormalizedSliderPosition: 0.25)
                XCTAssertNotEqual(radius.value as? String, selectedRadius)
                XCTAssertEqual(restore.frame, docked)
                verifyEdgeGestures(in: app)
                restore.tap()
                XCTAssertTrue(detailAction.waitForExistence(timeout: 5))
                detailAction.tap()
                app.buttons["floatingWindow.close"].tap()
            }
            XCTAssertTrue(open.waitForExistence(timeout: 5))
        }
        XCTAssertTrue(modes.buttons["Floating window"].isSelected)
    }

    func testDragAcrossTabsRestoreAndClose() {
        let app = enterRoom()
        let follow = app.buttons["liveRoom.follow.button"]
        follow.tap()
        let followed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '已关注'"), object: follow)
        XCTAssertEqual(XCTWaiter.wait(for: [followed], timeout: 5), .completed)
        collapseToFloatingWindow(app)
        XCTAssertEqual(app.buttons["floatingWindow.close"].label, "离开房间")
        XCTAssertTrue(app.buttons["floatingWindow.restore"].label.hasPrefix("返回房间"))
        verifyEdgeGestures(in: app)
        let restore = app.buttons["floatingWindow.restore"]
        let frame = app.windows.firstMatch.frame
        let start = restore.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        let end = start.withOffset(CGVector(dx: frame.minX + 65 - restore.frame.midX,
                                            dy: frame.midY + 40 - restore.frame.midY))
        start.press(forDuration: 0.12, thenDragTo: end)
        XCTAssertLessThan(restore.frame.midX, frame.midX)
        let lastFrame = restore.frame
        app.buttons.matching(identifier: "app.tab.video").element(boundBy: 0).tap()
        XCTAssertEqual(restore.frame.minX, lastFrame.minX, accuracy: 2)
        XCTAssertEqual(restore.frame.minY, lastFrame.minY, accuracy: 2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Room floating window after dragging and switching tabs"
        attachment.lifetime = .keepAlways
        add(attachment)
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
        XCTAssertEqual(follow.label, "已关注")
        collapseToFloatingWindow(app)
        XCTAssertTrue(app.collectionViews["video.shelf.featured"].waitForExistence(timeout: 5))
        app.buttons["floatingWindow.close"].tap()
        XCTAssertFalse(restore.exists)
        XCTAssertTrue(app.buttons.matching(identifier: "app.tab.video").element(boundBy: 0).isSelected)
    }

    private func verifyEdgeGestures(in app: XCUIApplication) {
        let card = app.buttons["floatingWindow.restore"]
        let handle = app.buttons["floatingWindow.reveal"]
        let bounds = app.frame
        for left in [true, false] {
            let start = card.coordinate(withNormalizedOffset: .init(dx: left ? 0.8 : 0.2, dy: 0.65))
            let edgeX = left ? bounds.minX + 1 : bounds.maxX - 1
            let end = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(.init(dx: edgeX - bounds.minX, dy: start.screenPoint.y - bounds.minY))
            start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertTrue(handle.waitForExistence(timeout: 5))
            XCTAssertEqual(left ? handle.frame.minX : handle.frame.maxX,
                           left ? bounds.minX : bounds.maxX, accuracy: 2)
            XCTAssertFalse(card.exists)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = left ? "浮窗左侧贴边" : "浮窗右侧贴边"
            attachment.lifetime = .keepAlways
            add(attachment)
            if left {
                let grip = handle.coordinate(withNormalizedOffset: .init(dx: 0.55, dy: 0.5))
                grip.press(forDuration: 0.15, thenDragTo: grip.withOffset(.init(dx: 22, dy: 0)),
                           withVelocity: .slow, thenHoldForDuration: 0.25)
                XCTAssertTrue(handle.waitForExistence(timeout: 5))
                grip.press(forDuration: 0.15, thenDragTo: grip.withOffset(.init(dx: bounds.width * 0.65, dy: 0)),
                           withVelocity: .slow, thenHoldForDuration: 0.2)
            } else {
                handle.tap()
            }
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertFalse(handle.exists)
        }
    }

    func testRecordingAndPlayingVoiceManageTheRoomHandle() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        let app = enterRoom(arguments: ["-imessage-basic-history", "-chat-database-samples", "-chat-database-session", UUID().uuidString])
        collapseToFloatingWindow(app)
        app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
        app.openAlexFromInbox()
        app.buttons["imessage.composer.attachment"].tap()
        app.buttons["音频"].tap()
        let handle = app.buttons["floatingWindow.reveal"]
        let card = app.buttons["floatingWindow.restore"]
        XCTAssertTrue(handle.waitForExistence(timeout: 10))
        // 留出足够的录音时长，使预览和消息播放期间都可命中把手。
        let stop = app.buttons["imessage.composer.recording.stop"]
        stop.press(forDuration: 4)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let preview = app.buttons["imessage.composer.audio.play"]
        preview.tap()
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        app.buttons["imessage.composer.audio.send"].tap()
        app.buttons.matching(identifier: "imessage.audio.play").firstMatch.tap()
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertTrue(card.waitForExistence(timeout: 10))
    }

    func testRestoredRoomMinimizesAndExitsBackToChatList() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        let app = enterRoom()
        let avatar = app.buttons["liveRoom.room.avatar.button"]
        let originalHeaderY = avatar.frame.midY
        let microphone = app.buttons["liveRoom.microphone.button"]
        let originalActionBarY = microphone.frame.midY
        captureDisplays("从大厅进入的语音房")
        collapseToFloatingWindow(app)
        let chatTab = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        chatTab.tap()
        let alex = app.cells["chats.row.demo.chat"]
        XCTAssertTrue(alex.waitForExistence(timeout: 5))

        app.buttons["floatingWindow.restore"].tap()
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        captureDisplays("从聊天列表全屏恢复语音房")
        XCTAssertFalse(chatTab.isHittable)
        let roomWindow = app.windows.containing(.button, identifier: "liveRoom.room.avatar.button").firstMatch
        let title = app.navigationBars.staticTexts["语音房"].firstMatch
        XCTAssertEqual(title.frame.midX, roomWindow.frame.midX, accuracy: 2)
        // iPad 的 Tab 位于顶部，大厅导航栈与独立全屏容器的顶部起点可以不同。
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertEqual(avatar.frame.midY, originalHeaderY, accuracy: 2)
        }
        XCTAssertEqual(microphone.frame.midY, originalActionBarY, accuracy: 2)
        collapseToFloatingWindow(app)
        XCTAssertTrue(chatTab.isSelected)
        XCTAssertTrue(alex.isHittable)

        app.buttons["floatingWindow.restore"].tap()
        app.buttons["liveRoom.exit.menu"].tap()
        app.buttons["离开房间"].tap()
        XCTAssertTrue(chatTab.isSelected)
        XCTAssertTrue(alex.isHittable)
        XCTAssertFalse(app.buttons["floatingWindow.restore"].exists)
    }

    func testRestoredRoomMinimizesAndExitsBackToChatDraft() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Chat requires iOS 26") }
        let app = enterRoom(arguments: ["-imessage-basic-history", "-chat-database-samples", "-chat-database-session", UUID().uuidString])
        collapseToFloatingWindow(app)
        app.buttons.matching(identifier: "app.tab.chat").firstMatch.tap()
        app.openAlexFromInbox()
        let editor = app.textViews["imessage.composer.text"]
        let draft = "Return to Alex"
        editor.tap()
        editor.typeText(draft)
        let restore = app.buttons["floatingWindow.restore"]
        restore.tap()
        collapseToFloatingWindow(app)
        XCTAssertTrue(editor.isHittable)
        XCTAssertEqual(editor.value as? String, draft)

        restore.tap()
        app.buttons["liveRoom.exit.menu"].tap()
        app.buttons["离开房间"].tap()
        XCTAssertTrue(editor.isHittable)
        XCTAssertEqual(editor.value as? String, draft)
        XCTAssertFalse(restore.exists)
    }

    func testLeavingRestoredRoomReturnsToCurrentVideoDetail() {
        let app = enterRoom()
        collapseToFloatingWindow(app)
        app.buttons.matching(identifier: "app.tab.video").firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let sections = app.segmentedControls["video.sections"].firstMatch
        XCTAssertTrue(sections.waitForExistence(timeout: 5))
        let handle = app.buttons["floatingWindow.reveal"]
        XCTAssertTrue(handle.waitForExistence(timeout: 10))
        XCTAssertEqual(handle.frame.width, 44, accuracy: 1)
        let toggle = app.buttons["playback.play"].firstMatch
        if !toggle.isHittable {
            app.otherElements["video.player"].firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        }
        toggle.tap()
        XCTAssertTrue(app.buttons["floatingWindow.restore"].waitForExistence(timeout: 5))
        toggle.tap()
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        handle.tap()
        let restore = app.buttons["floatingWindow.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.tap()
        let exit = app.buttons["liveRoom.exit.menu"]
        XCTAssertTrue(exit.waitForExistence(timeout: 5))
        exit.tap()
        app.buttons["离开房间"].tap()
        XCTAssertTrue(sections.waitForExistence(timeout: 5))
        XCTAssertTrue(sections.isHittable)
    }

    func testRestoringFromExamplesSplitKeepsSelectedTab() {
        let app = enterRoom()
        collapseToFloatingWindow(app)
        let examples = app.buttons.matching(identifier: "app.tab.examples").firstMatch
        examples.tap()
        app.buttons["floatingWindow.restore"].tap()
        XCTAssertTrue(app.buttons["liveRoom.exit.menu"].waitForExistence(timeout: 5))
        collapseToFloatingWindow(app)
        XCTAssertTrue(examples.isSelected)
    }

    func testRestoreAbovePresentedCommentEditorAndMinimizeBackToDraft() {
        let app = enterRoom()
        collapseToFloatingWindow(app)
        let restore = app.buttons["floatingWindow.restore"]
        // 从远离视频标签的一侧底部开始，保留键盘避让场景并避免浮窗拦截标签点击。
        let window = app.windows.containing(.button, identifier: "floatingWindow.restore").firstMatch
        let video = app.buttons.matching(identifier: "app.tab.video").firstMatch
        let dockX: CGFloat = video.frame.midX > window.frame.midX ? 0.2 : 0.8
        restore.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.65))
            .press(forDuration: 0.15, thenDragTo: window.coordinate(withNormalizedOffset: .init(dx: dockX, dy: 0.98)))
        let dockedFrame = restore.frame
        video.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let handle = app.buttons["floatingWindow.reveal"]
        XCTAssertTrue(handle.waitForExistence(timeout: 10))
        handle.tap()
        app.buttons["video.action.comment"].tap()
        let editor = app.textViews["video.comment.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let draft = "Video comment draft"
        editor.tap()
        editor.typeText(draft)
        XCTAssertEqual(editor.value as? String, draft)
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, keyboard.frame.intersects(dockedFrame) {
            XCTAssertFalse(keyboard.frame.intersects(restore.frame),
                           "浮窗 \(restore.frame) 应避开键盘 \(keyboard.frame)，初始位置 \(dockedFrame)")
        }
        XCTAssertTrue(restore.isHittable)
        captureDisplays("评论弹层和已输入的草稿上方的浮窗")
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.exit.menu"].waitForExistence(timeout: 5))
        captureDisplays("从评论弹层恢复的房间")
        collapseToFloatingWindow(app)
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, draft)
        XCTAssertTrue(restore.isHittable)
        editor.tap()
        editor.typeText(" saved")
        XCTAssertEqual(editor.value as? String, draft + " saved")
        captureDisplays("再次收起为浮窗后在原评论弹层继续编辑")
    }

    func testDraggingFloatingKeyboardAvoidsRoomCardAndHidingRestoresDock() throws {
        try verifyFloatingKeyboardAvoidance(.card)
    }

    func testDraggingFloatingKeyboardAvoidsEdgeHandleAndHidingRestoresDock() throws {
        try verifyFloatingKeyboardAvoidance(.handle)
    }

    func testAvoidingEdgeHandleExpandsWhileFloatingKeyboardIsVisibleAndReturnsToDock() throws {
        try verifyFloatingKeyboardAvoidance(.expandHandle)
    }

    func testLeftEdgeHandleAvoidsFloatingKeyboardAndReturnsToDock() throws {
        try verifyFloatingKeyboardAvoidance(.handle, onLeft: true)
    }

    func testLeftEdgeHandleExpandsBesideFloatingKeyboardAndReturnsToDock() throws {
        try verifyFloatingKeyboardAvoidance(.expandHandle, onLeft: true)
    }

    private enum FloatingKeyboardScenario { case card, handle, expandHandle }

    private func dragToEdge(_ card: XCUIElement, in window: XCUIElement, onLeft: Bool) {
        let bounds = window.frame
        let start = card.coordinate(withNormalizedOffset: .init(dx: onLeft ? 0.8 : 0.2, dy: 0.65))
        // Duo 的内外屏可能有不同的物理坐标方向。用同一窗口的归一化坐标指定落点。
        let y = card.frame.minY + card.frame.height * 0.65
        let end = window.coordinate(withNormalizedOffset: .init(
            dx: onLeft ? 1 / bounds.width : 1 - 1 / bounds.width,
            dy: (y - bounds.minY) / bounds.height
        ))
        start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func verifyFloatingKeyboardAvoidance(_ scenario: FloatingKeyboardScenario, onLeft: Bool = false) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Requires the iPad floating keyboard")
        let app = enterRoom()
        let hostBounds = app.windows.firstMatch.frame
        collapseToFloatingWindow(app)
        let card = app.buttons["floatingWindow.restore"]
        let window = app.windows.containing(.button, identifier: "floatingWindow.restore").firstMatch
        // 收起房间的动画会缩放浮窗，过早取值会把动画中途的宽度当作屏幕边缘。
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            window.frame.size == hostBounds.size && card.isHittable
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        let windowBounds = window.frame
        // 左侧起点略高，键盘覆盖把手后仍能点击评论弹层左侧的取消按钮。
        let dock = window.coordinate(withNormalizedOffset: onLeft ? .init(dx: 0.15, dy: 0.18) : .init(dx: 0.85, dy: 0.33))
        card.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.65))
            .press(forDuration: 0.2, thenDragTo: dock)
        app.buttons.matching(identifier: "app.tab.video").firstMatch.tap()
        let originalCard = card.frame
        let handle = app.buttons["floatingWindow.reveal"]
        // 主动贴边，避免视频续播到片尾时自动展开临时把手。
        dragToEdge(card, in: window, onLeft: onLeft)
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        app.cells["video.card.sintel"].firstMatch.tap()
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        if scenario == .card { handle.tap() }
        let target = scenario == .card ? card : handle
        let original = target.frame
        if scenario != .card {
            XCTAssertFalse(card.exists)
            XCTAssertEqual(onLeft ? original.minX : original.maxX, onLeft ? windowBounds.minX : windowBounds.maxX, accuracy: 1)
        }
        captureDisplays("浮动键盘出现前的停靠位置")
        app.buttons["video.action.comment"].tap()
        let editor = app.textViews["video.comment.editor"]
        editor.tap()
        editor.typeText("Floating keyboard")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        if keyboard.frame.width > windowBounds.width * 0.7 {
            keyboard.pinch(withScale: 0.3, velocity: -1)
        }
        let tutorial = app.buttons.matching(NSPredicate(format: "label IN %@", ["Continue", "继续"])).firstMatch
        if tutorial.exists, tutorial.isHittable { tutorial.tap() }
        func moveKeyboard(to center: CGPoint) {
            let frame = keyboard.frame
            // 键盘的辅助功能边界止于最后一排按键，系统拖动把手在边界下方。
            let start = keyboard.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 1)).withOffset(.init(dx: 0, dy: 13))
            let end = start.withOffset(.init(dx: center.x - frame.midX, dy: center.y - frame.midY))
            start.press(forDuration: 0.3, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        if keyboard.frame.intersects(original) {
            moveKeyboard(to: .init(x: windowBounds.minX + windowBounds.width * (onLeft ? 0.75 : 0.25), y: original.midY))
        }
        print("PAD_KEYBOARD before drag", scenario, original, originalCard, keyboard.frame)
        captureDisplays("拖动前的系统浮动键盘")
        XCTAssertLessThan(keyboard.frame.width, windowBounds.width * 0.7)
        XCTAssertFalse(keyboard.frame.intersects(original))
        XCTAssertEqual(target.frame, original)
        moveKeyboard(to: .init(x: original.midX, y: original.midY))
        // 键盘与浮窗来自不同窗口，等待两个窗口都发布本次拖动后的几何信息。
        let avoided = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = keyboard.frame
            return frame.contains(CGPoint(x: original.midX, y: original.midY)) && !frame.intersects(target.frame)
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [avoided], timeout: 5), .completed)
        print("PAD_KEYBOARD after drag", scenario, target.frame, keyboard.frame)
        captureDisplays("浮动键盘覆盖原停靠位置")
        XCTAssertTrue(keyboard.frame.contains(.init(x: original.midX, y: original.midY)))
        XCTAssertFalse(keyboard.frame.intersects(target.frame))
        XCTAssertTrue(target.isHittable)
        if scenario != .card {
            XCTAssertFalse(card.exists)
            XCTAssertEqual(onLeft ? handle.frame.minX : handle.frame.maxX, onLeft ? original.minX : original.maxX, accuracy: 1)
        }
        if scenario == .expandHandle {
            handle.tap()
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertFalse(handle.exists)
            XCTAssertTrue(keyboard.exists)
            XCTAssertFalse(keyboard.frame.intersects(card.frame))
            XCTAssertTrue(card.isHittable)
            print("PAD_KEYBOARD expanded", card.frame, keyboard.frame)
            captureDisplays("键盘仍可见时点开把手后的浮窗")
        }
        let cancel = app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        let finalTarget = scenario == .expandHandle ? card : target
        let expectedFrame = scenario == .expandHandle ? originalCard : original
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in finalTarget.frame == expectedFrame }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 5), .completed,
                       "停靠位置应从 \(finalTarget.frame) 回到 \(expectedFrame)")
        XCTAssertTrue(finalTarget.isHittable)
        print("PAD_KEYBOARD after dismiss", scenario, finalTarget.frame)
        captureDisplays("收起浮动键盘后回到原停靠位置")
    }

    private func captureDisplays(_ name: String) {
        var screens: [XCUIScreen] = [.main]
        #if targetEnvironment(simulator)
        if #available(iOS 27.1, *) { screens = XCUIScreen.screens }
        #endif
        for (index, screen) in screens.enumerated() {
            let attachment = XCTAttachment(screenshot: screen.screenshot())
            attachment.name = "\(name)-display\(index)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testReleaseNearTopAndBottomReturnsCardToSafeEdges() {
        let app = enterRoom()
        collapseToFloatingWindow(app)
        let window = app.windows.firstMatch
        let restore = app.buttons["floatingWindow.restore"]
        let initial = restore.frame

        let top = window.coordinate(withNormalizedOffset: .init(dx: 0.15, dy: 0.002))
        restore.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.12, thenDragTo: top)
        XCTAssertGreaterThan(restore.frame.minY, top.screenPoint.y)
        XCTAssertLessThan(restore.frame.minY, initial.minY)
        XCTAssertLessThan(restore.frame.midX, window.frame.midX)

        let bottom = window.coordinate(withNormalizedOffset: .init(dx: 0.85, dy: 0.998))
        restore.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.12, thenDragTo: bottom)
        XCTAssertLessThan(restore.frame.maxY, bottom.screenPoint.y)
        XCTAssertGreaterThan(restore.frame.minY, initial.minY)
        XCTAssertGreaterThan(restore.frame.midX, window.frame.midX)
        XCTAssertTrue(app.buttons["floatingWindow.close"].isHittable)
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
    }

    func testSameRoomRestoresAndDifferentRoomReplacesIt() {
        let app = enterRoom()
        collapseToFloatingWindow(app)
        app.buttons["liveRoom.lobby.join.9527"].tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
        collapseToFloatingWindow(app)
        app.buttons["liveRoom.lobby.join.1038"].tap()
        XCTAssertFalse(app.buttons["floatingWindow.restore"].exists)
        app.buttons["liveRoom.room.avatar.button"].tap()
        XCTAssertEqual(app.staticTexts["liveRoom.information.roomID"].label, "1038")
    }

    private enum FloatingEntry {
        case room, example
    }

    private func verifyCollapsedWindow(_ entry: FloatingEntry, onLeft: Bool,
                                       changeWindow: (XCUIElement) -> Void) {
        let app: XCUIApplication
        let window: XCUIElement
        let page: XCUIElement
        switch entry {
        case .room:
            app = enterRoom()
            collapseToFloatingWindow(app)
            window = app.windows.containing(.button, identifier: "liveRoom.lobby.join.9527").firstMatch
            page = app.buttons["liveRoom.room.avatar.button"]
        case .example:
            app = openFloatingExample()
            app.buttons["floatingExample.open"].tap()
            page = app.buttons["floatingExample.detailAction"]
            page.tap()
            window = app.windows.containing(.segmentedControl, identifier: "floatingExample.mode").firstMatch
        }
        let card = app.buttons["floatingWindow.restore"]
        let handle = app.buttons["floatingWindow.reveal"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let before = window.frame
        dragToEdge(card, in: window, onLeft: onLeft)
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)
        XCTAssertEqual(onLeft ? handle.frame.minX : handle.frame.maxX,
                       onLeft ? before.minX : before.maxX, accuracy: 2)
        changeWindow(window)
        let bounds = window.frame
        print("FLOATING_GEOMETRY", entry, before, bounds, handle.frame)
        XCTAssertTrue(bounds.contains(handle.frame))
        XCTAssertEqual(onLeft ? handle.frame.minX : handle.frame.maxX,
                       onLeft ? bounds.minX : bounds.maxX, accuracy: 2)
        XCTAssertTrue(handle.isHittable)
        XCTAssertFalse(card.exists)
        captureDisplays("\(entry)-调整后的贴边把手")
        handle.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(bounds.contains(card.frame))
        XCTAssertEqual(card.frame.midX < bounds.midX, onLeft)
        XCTAssertTrue(card.isHittable)
        XCTAssertFalse(handle.exists)
        captureDisplays("\(entry)-同侧展开的小窗")
        card.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)
        if entry == .room {
            page.tap()
            XCTAssertEqual(app.staticTexts["liveRoom.information.roomID"].label, "9527")
        }
        captureDisplays("\(entry)-返回原页面")
    }

    func testCollapsedHandlesAcrossPadWindowResize() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Requires an iPad window") }
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var original = CGRect.zero
        for entry in [FloatingEntry.room, .example] {
            verifyCollapsedWindow(entry, onLeft: entry == .room) { window in
                let before = window.frame
                let target: CGPoint
                if entry == .room {
                    original = before
                    target = CGPoint(x: before.maxX + (before.width < 650 ? 150 : -180),
                                     y: before.maxY + (before.height < 600 ? 100 : -145))
                } else {
                    target = CGPoint(x: original.maxX - 8, y: original.maxY - 8)
                }
                let origin = system.coordinate(withNormalizedOffset: .zero)
                origin.withOffset(.init(dx: before.maxX - 8, dy: before.maxY - 8))
                    .press(forDuration: 0.2, thenDragTo: origin.withOffset(.init(dx: target.x, dy: target.y)),
                           withVelocity: .slow, thenHoldForDuration: 0.2)
                let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    abs(window.frame.width - before.width) + abs(window.frame.height - before.height) > 40
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
            }
        }
    }

    func testCollapsedHandlesAcrossDuoDisplays() throws {
        guard ProcessInfo.processInfo.environment["VERIFY_FLOATING_WINDOW_DUO_FOLD"] == "1" else {
            throw XCTSkip("Requires Device Hub to change the Duo hinge angle while the handle is visible")
        }
        for entry in [FloatingEntry.room, .example] {
            verifyCollapsedWindow(entry, onLeft: entry == .room) { window in
                let before = window.frame
                let closing = min(before.width, before.height) > 550
                print("FLOATING_HANDLE_DUO_REQUEST", entry, closing ? "close" : "open")
                let target: CGFloat = closing ? 466 : 669
                let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    abs(min(window.frame.width, window.frame.height) - target) < 2
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 60), .completed)
            }
        }
    }

    func testResizePadWindowWhileMinimized() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Requires an iPad window") }
        let app = enterRoom()
        collapseToFloatingWindow(app)
        app.buttons.matching(identifier: "app.tab.video").firstMatch.tap()
        // 先由用户手势贴边，让把手在播放结束后的窗口缩放期间也保持可见。
        let restore = app.buttons["floatingWindow.restore"]
        let dock = app.windows.containing(.button, identifier: "floatingWindow.restore").firstMatch
        dragToEdge(restore, in: dock, onLeft: true)
        let handle = app.buttons["floatingWindow.reveal"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        app.cells["video.card.sintel"].firstMatch.tap()
        XCTAssertTrue(app.segmentedControls["video.sections"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(handle.isHittable)
        let window = app.windows.containing(.segmentedControl, identifier: "video.sections").firstMatch
        let original = window.frame
        XCTAssertFalse(original.isEmpty)
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let origin = system.coordinate(withNormalizedOffset: .zero)
        func resize(to target: CGPoint) {
            let frame = window.frame
            origin.withOffset(.init(dx: frame.maxX - 8, dy: frame.maxY - 8))
                .press(forDuration: 0.2, thenDragTo: origin.withOffset(.init(dx: target.x, dy: target.y)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        resize(to: CGPoint(x: original.maxX + (original.width < 650 ? 150 : -180),
                           y: original.maxY + (original.height < 600 ? 100 : -145)))
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(window.frame.width - original.width) + abs(window.frame.height - original.height) > 40
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        XCTAssertTrue(window.frame.contains(handle.frame))
        XCTAssertTrue(handle.isHittable)
        handle.tap()
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        XCTAssertTrue(window.frame.contains(restore.frame))
        resize(to: CGPoint(x: original.maxX - 8, y: original.maxY - 8))
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
    }

    func testDuoCrossDisplayRestore() throws {
        guard ProcessInfo.processInfo.environment["VERIFY_FLOATING_WINDOW_DUO_FOLD"] == "1" else {
            throw XCTSkip("Requires a Device Hub open/close action while the card is visible")
        }
        let app = enterRoom()
        collapseToFloatingWindow(app)
        let window = app.windows.firstMatch
        let before = window.frame
        let oldShortSide = min(before.width, before.height)
        print("FLOATING_WINDOW_DUO_READY", oldShortSide)
        // 切换显示屏时会短暂出现 155 × 226 点的过渡窗口，等待窗口到达目标屏幕的短边尺寸再验证。
        let destinationShortSide: CGFloat = oldShortSide > 550 ? 466 : 669
        let restore = app.buttons["floatingWindow.restore"]
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = window.frame
            return abs(min(frame.width, frame.height) - destinationShortSide) < 2
                && restore.isHittable && frame.contains(restore.frame)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 55), .completed)
        XCTAssertTrue(window.frame.contains(restore.frame))
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
    }

    func testWindowRotationKeepsCardReachable() {
        let device = XCUIDevice.shared
        let original = device.orientation
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = original }
        device.orientation = .portrait
        let app = enterRoom()
        collapseToFloatingWindow(app)
        let restore = app.buttons["floatingWindow.restore"]
        let window = app.windows.firstMatch
        let initialWidth = window.frame.width
        let wasOnLeft = restore.frame.midX < window.frame.midX
        device.orientation = .landscapeLeft
        // Duo 的窗口与浮窗可能在相邻布局周期更新，等待两者到达旋转后的最终位置。
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let bounds = window.frame
            let card = restore.frame
            return abs(bounds.width - initialWidth) > 5 && bounds.contains(card)
                && (card.midX < bounds.midX) == wasOnLeft && restore.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 8), .completed,
                       "Initial width \(initialWidth), window \(window.frame), restore button \(restore.frame)")
        restore.tap()
        XCTAssertTrue(app.buttons["liveRoom.room.avatar.button"].waitForExistence(timeout: 5))
    }
}

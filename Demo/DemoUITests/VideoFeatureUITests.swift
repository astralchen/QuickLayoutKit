import AVKit
import XCTest

@MainActor
final class VideoFeatureUITests: XCTestCase {
    /// 真机启用「自动开启画中画」时，从主屏幕的小窗恢复原播放页。
    func testPictureInPictureHomeRoundTrip() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("此用例验证真机上的系统画中画窗口。")
        #else
        try XCTSkipUnless(AVPictureInPictureController.isPictureInPictureSupported())
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let player = app.otherElements["video.player"].firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        // 等待内嵌影片开始播放，再触发系统的自动画中画转场。
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let pip = springboard.windows["PIP-SBInteractionPassThroughView"].firstMatch
        XCTAssertTrue(pip.waitForExistence(timeout: 10))
        let restore = pip.buttons.matching(NSPredicate(
            format: "label BEGINSWITH[c] 'Restore' OR label BEGINSWITH '恢复' OR label BEGINSWITH '恢復'"
        )).firstMatch
        if !restore.exists || !restore.isHittable {
            pip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        }
        restore.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        let back = app.buttons["video.action.back"].firstMatch
        if !back.exists { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(back.isHittable)
        #endif
    }

    /// 保留设备当前姿态，半折时片库也应占满窗口的上下两个区域。
    func testLibraryUsesWholeWindowInCurrentPosture() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        let shelf = app.collectionViews["video.shelf.featured"].firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 8))
        let window = app.windows.containing(.collectionView, identifier: "video.shelf.featured").firstMatch
        XCTAssertEqual(shelf.frame, window.frame)
        XCTAssertFalse(app.buttons["video.spotlight"].exists)
        capture("当前姿态的完整片库")
    }

    /// 保留当前折叠姿态，验证进入内嵌播放后可以直接访问详情与讨论。
    func testInlinePlaybackShowsDetailsInCurrentPosture() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        let card = app.cells["video.card.sintel"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        let sections = app.segmentedControls["video.sections"].firstMatch
        XCTAssertTrue(sections.waitForExistence(timeout: 8))
        // 检查用户实际点击的详情按钮；列表本身的命中点可能由卡片占据。
        let details = app.collectionViews["video.details.scroll"].buttons["video.details.expand"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(details.isHittable)
        XCTAssertFalse(app.buttons["video.remote.play"].exists)
        let language = app.buttons["demo.language.menu"].firstMatch
        let back = app.buttons["video.action.back"].firstMatch
        let player = app.otherElements["video.player"].firstMatch
        // 暂停后检查几何与语言切换，避免多次读取辅助功能树跨过自动隐藏期限。
        let play = app.buttons["playback.play"].firstMatch
        if !play.exists { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        play.tap()
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(language.isHittable)
        XCTAssertLessThan(back.frame.midX, language.frame.midX)
        XCTAssertTrue(player.frame.contains(back.frame) && player.frame.contains(language.frame))
        XCTAssertFalse(app.navigationBars.firstMatch.exists)
        capture("画面顶部的返回与语言菜单")
        let fullscreen = app.buttons["playback.fullscreen"].firstMatch
        XCTAssertTrue(fullscreen.isHittable)
        XCTAssertGreaterThanOrEqual(fullscreen.frame.minY - back.frame.maxY, 7.5)
        language.tap()
        let english = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "English")).firstMatch
        XCTAssertTrue(english.waitForExistence(timeout: 5))
        english.tap()
        XCTAssertTrue(sections.buttons["Discussion"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(fullscreen.label, "Enter fullscreen")
        capture("内嵌播放与影片详情")
        sections.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(sections.buttons.element(boundBy: 1).isSelected)
        language.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "简体中文")).firstMatch.tap()
        XCTAssertTrue(sections.buttons["讨论"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(fullscreen.label, "进入全屏")
        back.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 6))
    }

    /// 暂停时打开全屏，选择倍速并退出，验证操作停留在原详情页。
    func testFullscreenSpeedMenuRoundTrip() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        let card = app.cells["video.card.sintel"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.hasSuffix("00:52"))
        card.tap()
        let player = app.otherElements["video.player"].firstMatch
        let play = app.buttons["playback.play"].firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        if !play.exists { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        play.tap()
        let fullscreen = app.buttons["playback.fullscreen"].firstMatch
        fullscreen.tap()
        let speed = app.buttons["playback.speed"].firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout: 5))
        XCTAssertEqual(speed.label, "播放速度")
        XCTAssertEqual(speed.value as? String, "1倍")
        let slider = app.descendants(matching: .any)["playback.progress"].firstMatch
        XCTAssertEqual(play.frame.midY, slider.frame.midY, accuracy: 1)
        XCTAssertEqual(speed.frame.midY, slider.frame.midY, accuracy: 1)
        let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        let end = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.5))
        // 详情页可恢复上次进度，先点到确定的位置，再验证拖动后的时间。
        start.tap()
        let oldPosition = slider.value as? String
        XCTAssertNotNil(oldPosition)
        start.press(forDuration: 0.3, thenDragTo: end)
        let newPosition = slider.value as? String
        XCTAssertNotNil(newPosition)
        XCTAssertNotEqual(newPosition, oldPosition)
        capture("全屏单行控制栏")
        speed.tap()
        let halfSpeed = app.buttons["0.5倍"].firstMatch
        XCTAssertTrue(halfSpeed.waitForExistence(timeout: 4))
        halfSpeed.tap()
        XCTAssertEqual(speed.value as? String, "0.5倍")
        fullscreen.tap()
        XCTAssertTrue(app.segmentedControls["video.sections"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(play.isHittable)
        XCTAssertFalse(speed.exists)
    }

    /// 横屏进入详情也先显示内嵌视频，栏目始终位于画面下方。
    func testOpeningInLandscapeKeepsDetailsBelowThePlayer() {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { if original.isPortrait || original.isLandscape { device.orientation = original } }
        device.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let sections = app.segmentedControls["video.sections"].firstMatch
        XCTAssertTrue(sections.waitForExistence(timeout: 8))
        let player = app.otherElements["video.player"].firstMatch
        XCTAssertFalse(app.otherElements["playback.fullscreen.container"].exists)
        XCTAssertLessThanOrEqual(player.frame.maxY, sections.frame.minY + 1)
        XCTAssertTrue(sections.isHittable)
    }

    /// 验证方向变化驱动真实转场，返回详情后保留同一栏目与播放状态。
    func testPhoneRotationEntersAndLeavesFullscreen() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { if original.isPortrait || original.isLandscape { device.orientation = original } }
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let sections = app.segmentedControls["video.sections"].firstMatch
        XCTAssertTrue(sections.waitForExistence(timeout: 8))
        sections.buttons.element(boundBy: 1).tap()
        let player = app.otherElements["video.player"].firstMatch
        let play = app.buttons["playback.play"].firstMatch
        if !play.exists { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        play.tap()
        let label = play.label
        capture("01-竖屏内嵌播放")
        device.orientation = .landscapeLeft
        let full = app.otherElements["playback.fullscreen.container"].firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        XCTAssertFalse(sections.isHittable)
        XCTAssertTrue(app.buttons["playback.speed"].firstMatch.isHittable)
        capture("02-横屏全屏播放")
        device.orientation = .portrait
        XCTAssertTrue(sections.waitForExistence(timeout: 5))
        XCTAssertFalse(full.exists)
        XCTAssertTrue(sections.buttons.element(boundBy: 1).isSelected)
        XCTAssertEqual(play.label, label)
        capture("03-转回竖屏恢复栏目")
    }

    func testScrollLibraryBehindFixedNavigation() {
        let device = XCUIDevice.shared
        let orientation = device.orientation
        defer { if orientation.isPortrait || orientation.isLandscape { device.orientation = orientation } }
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        let list = app.collectionViews["video.shelf.featured"].firstMatch
        let search = app.descendants(matching: .any)["video.search"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 8))
        XCTAssertTrue(search.isHittable)
        // Duo 的应用级 AX frame 可使用显示器的自然方向，比较承载列表的实际窗口。
        let window = app.windows.containing(.collectionView, identifier: "video.shelf.featured").firstMatch.frame
        XCTAssertEqual(list.frame.minY, window.minY, accuracy: 1, "list \(list.frame), window \(window)")
        XCTAssertEqual(list.frame.maxY, window.maxY, accuracy: 1, "list \(list.frame), window \(window)")
        let startFrame = search.frame
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -130)),
                    withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertEqual(search.frame, startFrame)
        capture("片库滚动到导航栏后方")
        search.tap()
        search.typeText("sintel\n")
        XCTAssertTrue(app.cells["video.card.sintel"].firstMatch.waitForExistence(timeout: 4))
    }

    func testLandscapeLibraryAlignsFirstRow() {
        let device = XCUIDevice.shared
        let orientation = device.orientation
        defer { if orientation.isPortrait || orientation.isLandscape { device.orientation = orientation } }
        device.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        let ids = ["sintel", "bunny", "dream", "preview-video-01", "preview-video-02"]
        let first = app.descendants(matching: .any)["video.card.sintel"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        let brand = app.staticTexts["video.brand"]
        let search = app.descendants(matching: .any).matching(identifier: "video.search").firstMatch
        XCTAssertTrue(brand.exists && search.exists)
        XCTAssertEqual(brand.frame.midY, search.frame.midY, accuracy: 1)
        let origin = first.frame.origin
        var previousX = origin.x
        for id in ids.dropFirst() {
            let card = app.descendants(matching: .any)["video.card." + id].firstMatch
            XCTAssertTrue(card.exists)
            if card.frame.minX <= previousX { break }
            XCTAssertEqual(card.frame.minY, origin.y, accuracy: 0.5, id)
            previousX = card.frame.minX
        }
        capture("横屏片库封面对齐")
        // 在卡片区域横滑，应由频道分页器接管。往返后首张卡片仍停在同一个横向位置。
        app.collectionViews["video.shelf.featured"].firstMatch.swipeLeft()
        let cinema = app.collectionViews["video.shelf.cinema"].firstMatch
        XCTAssertTrue(cinema.waitForExistence(timeout: 4))
        cinema.swipeRight()
        let featured = app.collectionViews["video.shelf.featured"].firstMatch
        let restored = featured.descendants(matching: .any)["video.card.sintel"].firstMatch
        XCTAssertTrue(restored.waitForExistence(timeout: 4))
        XCTAssertEqual(restored.frame.minX, origin.x, accuracy: 1)
        search.tap()
        search.typeText("sintel\n")
        XCTAssertTrue(first.exists)
        XCTAssertFalse(app.descendants(matching: .any)["video.card.bunny"].firstMatch.exists)
    }

    func testDetailToolbarCentersActionsWithConsistentSpacing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()

        XCTAssertTrue(app.buttons["video.action.share"].firstMatch.waitForExistence(timeout: 8))
        capture("视频详情底部工具栏")
        let identifiers = ["comment", "save", "savedItem", "export", "share"].map { "video.action." + $0 }
        let frames = app.buttons.matching(NSPredicate(format: "identifier IN %@", identifiers))
            .allElementsBoundByIndex.map(\.frame).sorted { $0.minX < $1.minX }
        XCTAssertEqual(frames.count, 4)
        let window = app.windows.containing(.segmentedControl, identifier: "video.sections").firstMatch
        XCTAssertEqual(frames[0].union(frames[3]).midX, window.frame.midX, accuracy: 2)
        let outerMargin = frames[0].minX - window.frame.minX
        let firstGap = frames[1].minX - frames[0].maxX
        for (left, right) in zip(frames, frames.dropFirst()) {
            let gap = right.minX - left.maxX
            XCTAssertGreaterThan(gap, 0)
            XCTAssertLessThan(gap, outerMargin)
            XCTAssertEqual(gap, firstGap, accuracy: 2)
        }
    }

    func testOpenPlaySaveCommentAndRotate() async throws {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let orientation = device.orientation
        defer { if orientation.isPortrait || orientation.isLandscape { device.orientation = orientation } }
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        let tab = app.buttons["app.tab.video"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let card = app.descendants(matching: .any)["video.card.sintel"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        // 系统把 Tab 栏放在底部时，片库必须延伸到按钮后面。顶部或侧边栏由系统布局。
        if tab.frame.midY > app.frame.maxY - 90 {
            let shelf = app.collectionViews["video.shelf.featured"].firstMatch
            XCTAssertGreaterThan(shelf.frame.maxY, tab.frame.maxY)
        }
        capture("视频片库")
        card.tap()
        let save = app.buttons["video.action.save"].firstMatch
        let saved = app.buttons["video.action.savedItem"].firstMatch
        if saved.waitForExistence(timeout: 1) { saved.tap() }
        XCTAssertTrue(save.waitForExistence(timeout: 6))
        save.tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 4))
        let details = app.collectionViews["video.details.scroll"].firstMatch
        XCTAssertGreaterThan(details.frame.maxY, saved.frame.maxY)
        capture("播放详情")
        let related = details.descendants(matching: .any)["video.card.preview-video-01"].firstMatch
        let neighbor = details.descendants(matching: .any)["video.card.preview-video-02"].firstMatch
        // 让推荐行完整进入分段栏与系统工具栏之间，再记录真实滚动位置。
        let start = details.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        for _ in 0..<5 {
            if related.exists && related.frame.minY >= details.frame.minY && related.frame.maxY <= saved.frame.minY { break }
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -90)),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(related.isHittable && neighbor.exists)
        if neighbor.frame.minX > related.frame.minX {
            XCTAssertEqual(related.frame.minY, neighbor.frame.minY, accuracy: 0.5)
            XCTAssertEqual(related.frame.width, neighbor.frame.width, accuracy: 0.5)
        }
        capture("播放详情滚动后的推荐卡片")
        let readingFrame = related.frame
        let sections = app.segmentedControls["video.sections"].firstMatch
        sections.buttons.element(boundBy: 1).tap()
        sections.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(related.isHittable)
        XCTAssertEqual(related.frame.minY, readingFrame.minY, accuracy: 1)
        capture("切回视频后保留推荐卡片位置")
        device.orientation = .landscapeLeft
        if app.otherElements["playback.fullscreen.container"].firstMatch.waitForExistence(timeout: 3) {
            device.orientation = .portrait
            XCTAssertTrue(sections.waitForExistence(timeout: 5))
            XCTAssertEqual(related.frame.minY, readingFrame.minY, accuracy: 1)
        }
        // 系统方向已更新时，旧窗口的截图仍可能处在旋转动画里。等操作栏几何稳定后取证。
        var previous = CGRect.null
        var stableSamples = 0
        for _ in 0..<24 {
            let frame = saved.frame
            stableSamples = frame == previous && saved.isHittable ? stableSamples + 1 : 0
            if stableSamples >= 3 { break }
            previous = frame
            try await Task.sleep(for: .milliseconds(250))
        }
        XCTAssertGreaterThanOrEqual(stableSamples, 3)
        capture("旋转后的播放详情")
        app.buttons["video.action.comment"].tap()
        let editor = app.textViews["video.comment.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let note = "Film " + UUID().uuidString.prefix(5)
        editor.tap()
        editor.typeText(note)
        app.buttons["video.comment.post"].tap()
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5))
        saved.tap()
    }

    func testCommentEditorKeepsLongInputAboveKeyboard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        let card = app.cells["video.card.sintel"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        let comment = app.buttons["video.action.comment"]
        XCTAssertTrue(comment.waitForExistence(timeout: 8))
        comment.tap()

        let editor = app.textViews["video.comment.editor"]
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(editor.frame.maxY, keyboard.frame.minY)
        XCTAssertFalse(app.buttons["video.comment.post"].isEnabled)
        capture("短评占位文字")

        let note = String(repeating: "Line\n", count: 24) + "Last line"
        editor.typeText(note)
        XCTAssertEqual(editor.value as? String, note)
        XCTAssertLessThanOrEqual(editor.frame.maxY, keyboard.frame.minY)
        XCTAssertTrue(app.buttons["video.comment.post"].isEnabled)
        capture("长短评与键盘")
    }

    func testCommentEditorStaysUsableAfterCancelledPullDown() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let orientation = device.orientation
        defer { if orientation.isPortrait || orientation.isLandscape { device.orientation = orientation } }
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        let card = app.cells["video.card.sintel"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        let comment = app.buttons["video.action.comment"].firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 8))
        let playerBottom = app.otherElements["video.player"].firstMatch.frame.maxY
        comment.tap()

        let sheet = app.otherElements["video.comment.sheet"].firstMatch
        let editor = app.textViews["video.comment.editor"]
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(playerBottom, 0)
        XCTAssertEqual(sheet.frame.minY, playerBottom, accuracy: 1)
        // 点击软件键盘的按键，避免合成硬件输入影响键盘可见性。
        keyboard.keys.matching(NSPredicate(format: "label ==[c] 'n'")).firstMatch.tap()
        let draft = editor.value as? String
        XCTAssertEqual(draft?.lowercased(), "n")

        let header = app.navigationBars.firstMatch
        let dragStart = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        for _ in 0..<3 {
            dragStart.press(forDuration: 0.12, thenDragTo: dragStart.withOffset(CGVector(dx: 0, dy: 55)),
                            withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertTrue(editor.isHittable)
            XCTAssertTrue(keyboard.exists)
            XCTAssertEqual(sheet.frame.minY, playerBottom, accuracy: 1)
            XCTAssertGreaterThanOrEqual(editor.frame.height, 44)
            XCTAssertLessThanOrEqual(editor.frame.maxY, keyboard.frame.minY + 1)
            XCTAssertEqual(editor.value as? String, draft)
        }
        keyboard.keys.matching(NSPredicate(format: "label ==[c] 'o'")).firstMatch.tap()
        XCTAssertEqual((editor.value as? String)?.lowercased(), "no")

        let dismissTarget = dragStart.withOffset(CGVector(dx: 0, dy: sheet.frame.height * 0.55))
        dragStart.press(forDuration: 0.12, thenDragTo: dismissTarget, withVelocity: .fast, thenHoldForDuration: 0.2)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    private func capture(_ title: String) {
        // 真机取当前主屏，避免 XCTest 枚举出的离线显示器导致截图失败。
        let screens: [XCUIScreen]
        #if targetEnvironment(simulator)
        if #available(iOS 27.1, *) { screens = XCUIScreen.screens }
        else { screens = [.main] }
        #else
        screens = [.main]
        #endif
        for (index, screen) in screens.enumerated() {
            let attachment = XCTAttachment(screenshot: screen.screenshot())
            attachment.name = title + "-display" + String(index)
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

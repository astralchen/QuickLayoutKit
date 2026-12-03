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
        XCTAssertTrue(app.buttons["video.action.back"].firstMatch.isHittable)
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
        XCTAssertTrue(app.collectionViews["video.details.scroll"].firstMatch.isHittable)
        XCTAssertFalse(app.buttons["video.remote.play"].exists)
        let language = app.buttons["demo.language.menu"].firstMatch
        let back = app.buttons["video.action.back"].firstMatch
        let player = app.otherElements["video.player"].firstMatch
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(language.isHittable)
        XCTAssertLessThan(back.frame.midX, language.frame.midX)
        XCTAssertTrue(player.frame.contains(back.frame) && player.frame.contains(language.frame))
        XCTAssertFalse(app.navigationBars.firstMatch.exists)
        capture("画面顶部的返回与语言菜单")
        // 调出 AVKit 自带的控件，确认返回与全屏具有独立的点击区域。
        let fullscreen = app.buttons["Fullscreen Button"].firstMatch
        if !(fullscreen.exists && fullscreen.isHittable) {
            player.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.65)).tap()
        }
        let controlsVisible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: fullscreen)
        let visibility = XCTWaiter.wait(for: [controlsVisible], timeout: 3)
        if visibility != .completed {
            capture("播放控件点击区域")
            let tree = XCTAttachment(string: app.debugDescription)
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertEqual(visibility, .completed)
        XCTAssertGreaterThanOrEqual(fullscreen.frame.minY - back.frame.maxY, 7.5)
        language.tap()
        let english = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "English")).firstMatch
        XCTAssertTrue(english.waitForExistence(timeout: 5))
        english.tap()
        XCTAssertTrue(sections.buttons["Discussion"].firstMatch.waitForExistence(timeout: 5))
        capture("内嵌播放与影片详情")
        sections.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(sections.buttons.element(boundBy: 1).isSelected)
        language.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "简体中文")).firstMatch.tap()
        XCTAssertTrue(sections.buttons["讨论"].firstMatch.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 6))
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
        // 让推荐行完整进入分段栏与浮动工具栏之间，再记录真实滚动位置。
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

    private func capture(_ title: String) {
        // Duo 的内外屏分别取图；iOS 26 真机只采主屏，避免请求 XCTest 枚举出的离线显示器。
        let screens: [XCUIScreen]
        if #available(iOS 27.1, *) { screens = XCUIScreen.screens }
        else { screens = [.main] }
        for (index, screen) in screens.enumerated() {
            let attachment = XCTAttachment(screenshot: screen.screenshot())
            attachment.name = title + "-display" + String(index)
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

import AVKit
import XCTest

@MainActor
final class VideoFeatureUITests: XCTestCase {
    /// 真机从页面内手动开启画中画，恢复同一详情页。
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
        // 暂停将控件固定在画面上，避免真机抓取辅助功能快照时按钮恰好自动隐藏。
        let play = app.buttons["playback.play"].firstMatch
        if !play.exists { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        play.tap()
        let entry = app.buttons["playback.pip"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        let enabled = NSPredicate(format: "enabled == true")
        let ready = XCTNSPredicateExpectation(predicate: enabled, object: entry)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        entry.tap()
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

    func testBackgroundFromInlineAndFullscreenRequiresManualPiP() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("此用例检查真机系统小窗。")
        #else
        try XCTSkipUnless(AVPictureInPictureController.isPictureInPictureSupported())
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let player = app.otherElements["video.player"].firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        let pip = XCUIApplication(bundleIdentifier: "com.apple.springboard").windows["PIP-SBInteractionPassThroughView"].firstMatch
        for fullscreen in [false, true] {
            if fullscreen {
                let expand = app.buttons["playback.fullscreen"].firstMatch
                if !expand.exists { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
                expand.tap()
                XCTAssertTrue(app.otherElements["playback.fullscreen.container"].firstMatch.waitForExistence(timeout: 5))
            }
            XCUIDevice.shared.press(.home)
            XCTAssertFalse(pip.waitForExistence(timeout: 3))
            app.activate()
        }
        #endif
    }

    func testClosingSystemPiPLeavesInlinePlayerPaused() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("此用例需要系统画中画窗口。")
        #else
        try XCTSkipUnless(AVPictureInPictureController.isPictureInPictureSupported())
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let player = app.otherElements["video.player"].firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        let play = app.buttons["playback.play"].firstMatch
        if !play.exists { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        play.tap()
        let pausedLabel = play.label
        let pipButton = app.buttons["playback.pip"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: pipButton)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        // 先恢复播放，再直接关闭正在播放的小窗。
        play.tap()
        pipButton.tap()
        XCUIDevice.shared.press(.home)
        let pip = XCUIApplication(bundleIdentifier: "com.apple.springboard").windows["PIP-SBInteractionPassThroughView"].firstMatch
        XCTAssertTrue(pip.waitForExistence(timeout: 10))
        let close = pip.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Close' OR label BEGINSWITH '关闭' OR label BEGINSWITH '關閉'")).firstMatch
        if !close.exists || !close.isHittable { pip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap() }
        close.tap()
        app.activate()
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        XCTAssertEqual(play.label, pausedLabel)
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
        let play = app.buttons["playback.play"].firstMatch
        let center = player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // 等本轮自动隐藏结束再唤起控制栏，避免在读取按钮文案与点击之间消失。
        if play.waitForNonExistence(timeout: 6) {
            // 仅播放中会自动隐藏。唤起后立即暂停，避免下一轮自动隐藏抢先完成。
            center.tap()
            play.tap()
        } else if play.label == "暂停" {
            play.tap()
        }
        XCTAssertEqual(play.label, "播放")
        let timeline = app.descendants(matching: .any)["playback.progress"].firstMatch
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        play.tap()
        XCTAssertTrue(play.waitForNonExistence(timeout: 8))
        XCTAssertFalse(back.exists)
        XCTAssertFalse(language.exists)
        center.tap()
        // 先暂停，避免等待其他控件时播放器再次自动隐藏操作栏。
        play.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 3))
        XCTAssertTrue(language.exists)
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
        XCTAssertGreaterThan(slider.frame.width, slider.frame.height)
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
        XCTAssertFalse(app.scrollViews["playback.options"].exists)
        let selectedSpeed = app.buttons["1.5倍"].firstMatch
        XCTAssertTrue(selectedSpeed.waitForExistence(timeout: 4))
        selectedSpeed.tap()
        XCTAssertEqual(speed.value as? String, "1.5倍")
        speed.tap()
        XCTAssertTrue(selectedSpeed.waitForExistence(timeout: 4))
        XCTAssertTrue(selectedSpeed.isSelected, app.debugDescription)
        capture("倍速面板保留 1.5 倍选中状态")
        selectedSpeed.tap()
        fullscreen.tap()
        XCTAssertTrue(app.segmentedControls["video.sections"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(play.isHittable)
        XCTAssertFalse(speed.exists)
    }

    /// 在合上的 Duo 启动，设置 DUO_VIDEO_POSES=1 并在四个具名活动处按提示开合 Device Hub。
    func testDuoInlineAndFullscreenAcrossDisplays() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUO_VIDEO_POSES"] == "1",
                          "Requires the Duo Device Hub pose driver")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.bunny"].firstMatch.tap()
        let player = app.otherElements["video.player"].firstMatch
        let play = app.buttons["playback.play"].firstMatch
        let toggle = app.buttons["playback.fullscreen"].firstMatch
        let back = app.buttons["video.action.back"].firstMatch
        let full = app.otherElements["playback.fullscreen.container"].firstMatch
        let timeline = app.descendants(matching: .any)["playback.progress"].firstMatch
        let window = app.windows.containing(.other, identifier: "video.player").firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        if !play.exists { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(play.waitForExistence(timeout: 4))
        if play.label == "暂停" { play.tap() }
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap()
        let position = try XCTUnwrap(timeline.value as? String)

        func check(_ fullscreen: Bool, shortSide: CGFloat) {
            let surface = fullscreen ? full : player
            let ready = NSPredicate { _, _ in
                guard surface.exists else { return false }
                let frame = fullscreen ? surface.frame : window.frame
                guard abs(min(frame.width, frame.height) - shortSide) < 1, toggle.isHittable else { return false }
                // 短边相同的竖排播放器也能覆盖整窗，需检查外屏的横向限制和展开后的实际方向。
                if fullscreen {
                    return frame.width > frame.height && timeline.frame.width > timeline.frame.height
                        && timeline.frame.midY > frame.midY
                }
                return true
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)],
                                          timeout: 40), .completed, app.debugDescription)
            XCTAssertEqual(timeline.value as? String, position)
            XCTAssertEqual(play.label, "播放")
            XCTAssertEqual(toggle.label, fullscreen ? "退出全屏" : "进入全屏")
            XCTAssertEqual(back.exists, !fullscreen)
            if fullscreen { capture(shortSide == 669 ? "Duo 展开内屏横向全屏" : "Duo 外屏仅横向全屏") }
        }

        func roundTrip(shortSide: CGFloat) {
            toggle.tap()
            check(true, shortSide: shortSide)
            toggle.tap()
            check(false, shortSide: shortSide)
        }

        check(false, shortSide: 466)
        roundTrip(shortSide: 466)
        XCTContext.runActivity(named: "Duo Open inline") { _ in check(false, shortSide: 669) }
        roundTrip(shortSide: 669)
        XCTContext.runActivity(named: "Duo Closed inline") { _ in check(false, shortSide: 466) }
        toggle.tap()
        check(true, shortSide: 466)
        XCTContext.runActivity(named: "Duo Open fullscreen") { _ in check(true, shortSide: 669) }
        XCTContext.runActivity(named: "Duo Closed fullscreen") { _ in check(true, shortSide: 466) }
        toggle.tap()
        check(false, shortSide: 466)
    }

    /// 从合上的外屏开始。按具名活动用 Device Hub 将外屏和展开的内屏各右转一圈。
    func testOpenDuoFullscreenFollowsEveryQuarterTurn() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUO_VIDEO_ROTATION"] == "1",
                          "Requires the Duo Device Hub pose and rotation driver")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        let card = app.cells["video.card.preview-video-04"].firstMatch
        if !card.isHittable { app.swipeUp() }
        card.tap()
        let player = app.otherElements["video.player"].firstMatch
        let play = app.buttons["playback.play"].firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        if !play.isHittable { player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        if play.label == "暂停" { play.tap() }
        let toggle = app.buttons["playback.fullscreen"].firstMatch
        let full = app.otherElements["playback.fullscreen.container"].firstMatch
        toggle.tap()
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        let outerLandscape = NSPredicate { _, _ in
            let frame = full.frame
            return abs(frame.height - 466) < 1 && frame.width > frame.height
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: outerLandscape, object: nil)], timeout: 8), .completed)
        for turn in 1...4 {
            XCTContext.runActivity(named: "Duo 外屏右转 \(turn)") { _ in
                // 左右横屏之间的 UIKit 旋转动画会临时改变容器的 AX frame，检查动画落定后的几何。
                let start = ProcessInfo.processInfo.systemUptime
                var stableSince: TimeInterval?
                let settled = NSPredicate { _, _ in
                    let now = ProcessInfo.processInfo.systemUptime
                    guard now - start >= 2, outerLandscape.evaluate(with: nil) else {
                        stableSince = nil
                        return false
                    }
                    if stableSince == nil { stableSince = now }
                    return now - (stableSince ?? now) >= 1
                }
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 10), .completed)
            }
        }
        toggle.tap()
        XCTAssertTrue(full.waitForNonExistence(timeout: 5))
        XCTContext.runActivity(named: "Duo Open after inline round trip") { _ in
            let window = app.windows.containing(.other, identifier: "video.player").firstMatch
            let opened = NSPredicate { _, _ in
                let frame = window.frame
                return abs(min(frame.width, frame.height) - 669) < 1 && toggle.isHittable
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: opened, object: nil)],
                                          timeout: 30), .completed)
        }
        toggle.tap()
        let timeline = app.descendants(matching: .any)["playback.progress"].firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        if play.label != "重新播放" {
            timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            if play.label == "播放" { play.tap() }
        }
        let replay = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "重新播放"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [replay], timeout: 25), .completed)
        let position = try XCTUnwrap(timeline.value as? String)
        func check(wide: Bool) {
            let upright = NSPredicate { _, _ in
                let frame = full.frame
                let bar = timeline.frame
                return abs(min(frame.width, frame.height) - 669) < 1 && (frame.width > frame.height) == wide
                    && bar.width > bar.height && bar.midY > frame.midY && toggle.frame.midY < frame.midY
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: upright, object: nil)],
                                          timeout: 8), .completed, "全屏容器 \(full.frame)，进度条 \(timeline.frame)")
            XCTAssertEqual(timeline.value as? String, position)
        }
        check(wide: true)
        for turn in 1...4 {
            XCTContext.runActivity(named: "Duo Rotate Right \(turn)") { _ in
                check(wide: turn.isMultiple(of: 2))
                capture("Duo 游戏全屏右转 \(turn)")
            }
        }
        toggle.tap()
        XCTAssertTrue(app.segmentedControls["video.sections"].firstMatch.waitForExistence(timeout: 5))
    }

    /// 从展开的内屏直接进入全屏。Device Hub 驱动在具名活动开始时合上设备。
    func testFoldDuringFullscreenPlayback() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUO_VIDEO_FOLD"] == "1")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.bunny"].firstMatch.tap()
        let play = app.buttons["playback.play"].firstMatch
        let toggle = app.buttons["playback.fullscreen"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        if play.label == "暂停" { play.tap() }
        toggle.tap()
        let full = app.otherElements["playback.fullscreen.container"].firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        XCTAssertEqual(min(full.frame.width, full.frame.height), 669, accuracy: 1)
        let timeline = app.descendants(matching: .any)["playback.progress"].firstMatch
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        if play.label != "暂停" { play.tap() }
        let beforeFold = try XCTUnwrap(timeline.value as? String)
        XCTContext.runActivity(named: "Duo 合回外屏播放") { _ in
            let start = ProcessInfo.processInfo.systemUptime
            var size = full.frame.size
            while abs(size.width - 678) >= 1 || abs(size.height - 466) >= 1 {
                XCTAssertFalse(abs(size.width - 466) < 1 && abs(size.height - 678) < 1, "外屏先出现了竖排全屏视频")
                guard ProcessInfo.processInfo.systemUptime - start < 25 else {
                    return XCTFail("未进入横向外屏，最后的全屏尺寸为 \(size)")
                }
                size = full.frame.size
            }
            capture("合回外屏后横向播放")
        }
        if !toggle.isHittable { full.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertEqual(play.label, "暂停")
        let afterFold = try XCTUnwrap(timeline.value as? String)
        XCTAssertNotEqual(beforeFold, afterFold, "合屏期间播放进度应继续前进")
        toggle.tap()
        XCTAssertTrue(app.segmentedControls["video.sections"].firstMatch.waitForExistence(timeout: 6))
    }

    func testNativePlaybackMenusAlignedWithWindow() {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { if original.isPortrait || original.isLandscape { device.orientation = original } }
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()
        let fullscreen = app.buttons["playback.fullscreen"].firstMatch
        let slider = app.descendants(matching: .any)["playback.progress"].firstMatch
        let play = app.buttons["playback.play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        if play.label == "暂停" { play.tap() }
        XCTAssertTrue(fullscreen.waitForExistence(timeout: 5))
        fullscreen.tap()
        let more = app.buttons["playback.more"].firstMatch
        let container = app.otherElements["playback.fullscreen.container"].firstMatch
        XCTAssertTrue(container.waitForExistence(timeout: 5))
        let window = app.windows.containing(.other, identifier: "playback.fullscreen.container").firstMatch
        let landscapeOnly = expectsLandscapeOnly(in: window)
        if landscapeOnly {
            let landscape = NSPredicate { _, _ in window.frame.width > window.frame.height }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landscape, object: nil)], timeout: 6), .completed)
        }
        if !more.isHittable { container.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertGreaterThan(slider.frame.width, slider.frame.height)
        if play.label == "播放" { play.tap() }
        more.tap()
        let speed = app.buttons["playback.speed"].firstMatch
        let submenu = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND identifier != %@", "播放速度", "playback.speed")).firstMatch
        XCTAssertTrue(submenu.waitForExistence(timeout: 4))
        if landscapeOnly {
            XCTAssertFalse(app.buttons["竖向观看"].exists)
            XCTAssertFalse(app.buttons["横向观看"].exists)
        } else {
            XCTAssertTrue(app.buttons[window.frame.width > window.frame.height ? "横向观看" : "竖向观看"].firstMatch.isSelected)
        }
        capture("更多菜单与全屏时间轴同向")
        submenu.tap()
        let rate = app.buttons["1.5倍"].firstMatch
        XCTAssertTrue(rate.waitForExistence(timeout: 4))
        // 播放时停留超过自动隐藏时间，菜单和锚点都应继续可用。
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !rate.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 3.3), .timedOut)
        rate.tap()
        XCTAssertEqual(speed.value as? String, "1.5倍")
        speed.tap()
        XCTAssertTrue(rate.waitForExistence(timeout: 4))
        XCTAssertFalse(app.scrollViews["playback.options"].exists)
        capture("系统全屏与倍速菜单同向")
        rate.tap()
        if !landscapeOnly && UIDevice.current.userInterfaceIdiom == .phone {
            for (label, landscape) in [("竖向观看", false), ("横向观看", true)] {
                more.tap()
                app.buttons[label].firstMatch.tap()
                let settled = NSPredicate { _, _ in
                    (window.frame.width > window.frame.height) == landscape && fullscreen.isHittable
                }
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 6), .completed)
                XCTAssertGreaterThan(slider.frame.width, slider.frame.height)
            }
        }
        fullscreen.tap()
        XCTAssertTrue(app.segmentedControls["video.sections"].firstMatch.waitForExistence(timeout: 5))
        if landscapeOnly {
            let detailWindow = app.windows.containing(.segmentedControl, identifier: "video.sections").firstMatch
            let portrait = NSPredicate { _, _ in
                detailWindow.exists && detailWindow.frame.height > detailWindow.frame.width
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portrait, object: nil)], timeout: 6), .completed)
        }
    }

    /// 可在控制中心打开方向锁定后运行，完整保留测试开始时的系统设置和持机方向。
    func testFullscreenMenuWithCurrentDeviceRotationSettings() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        app.buttons["app.tab.video"].firstMatch.tap()
        app.cells["video.card.sintel"].firstMatch.tap()

        let play = app.buttons["playback.play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        if play.label == "暂停" { play.tap() }
        let fullscreen = app.buttons["playback.fullscreen"].firstMatch
        fullscreen.tap()
        let container = app.otherElements["playback.fullscreen.container"].firstMatch
        XCTAssertTrue(container.waitForExistence(timeout: 5))
        let window = app.windows.containing(.other, identifier: "playback.fullscreen.container").firstMatch
        let landscapeOnly = expectsLandscapeOnly(in: window)
        let landscape = container.frame.width > container.frame.height
        let more = app.buttons["playback.more"].firstMatch
        if !more.isHittable { container.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        more.tap()
        capture(landscape ? "当前系统设置下的横向全屏菜单" : "当前系统设置下的竖向全屏菜单")
        if landscapeOnly {
            XCTAssertTrue(landscape)
            let rate = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND identifier != %@", "播放速度", "playback.speed")).firstMatch
            XCTAssertTrue(rate.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["竖向观看"].exists)
            XCTAssertFalse(app.buttons["横向观看"].exists)
            rate.tap()
            app.buttons["1.5倍"].firstMatch.tap()
        } else {
            let checkedDirection = app.buttons[landscape ? "横向观看" : "竖向观看"].firstMatch
            XCTAssertTrue(checkedDirection.waitForExistence(timeout: 5))
            XCTAssertTrue(checkedDirection.isSelected)
            checkedDirection.tap()
        }
        fullscreen.tap()
        let details = app.windows.containing(.segmentedControl, identifier: "video.sections").firstMatch
        let restored = NSPredicate { _, _ in details.exists && (!landscapeOnly || details.frame.height > details.frame.width) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: nil)], timeout: 6), .completed)
    }

    private func expectsLandscapeOnly(in window: XCUIElement) -> Bool {
        UIDevice.current.userInterfaceIdiom == .phone &&
            (window.horizontalSizeClass == .compact || window.verticalSizeClass == .compact)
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

    /// 验证主动操作驱动全屏转场，返回详情后保留同一栏目与播放状态。
    func testPhoneRotationKeepsInlineUntilFullscreenIsRequested() throws {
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
        XCTAssertFalse(full.exists)
        app.buttons["playback.fullscreen"].firstMatch.tap()
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        XCTAssertFalse(sections.isHittable)
        XCTAssertTrue(app.buttons["playback.speed"].firstMatch.isHittable)
        capture("02-横屏全屏播放")
        device.orientation = .portrait
        XCTAssertTrue(full.exists)
        XCTAssertGreaterThan(full.frame.width, full.frame.height)
        app.buttons["playback.fullscreen"].firstMatch.tap()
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
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(editor.frame.height, 44)
        XCTAssertLessThanOrEqual(editor.frame.maxY, keyboard.frame.minY + 1)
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

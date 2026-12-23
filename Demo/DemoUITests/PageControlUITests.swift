import XCTest

final class PageControlUITests: XCTestCase {
    @MainActor private func openPageControl(motion: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        if motion { app.launchArguments.append("-pageControlMotion") }
        app.launch()
        app.openExample("demo.pageControl.title")
        return app
    }

    @MainActor func testBothControlsDriveTheSamePage() {
        let app = openPageControl()
        let counter = app.staticTexts["pageControl.counter"]
        XCTAssertTrue(counter.waitForExistence(timeout: 5))
        XCTAssertEqual(counter.label, "1 / 5")

        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.lifetime = .keepAlways
        add(preview)

        let custom = app.descendants(matching: .any)["pageControl.custom"]
        let reference = app.descendants(matching: .any)["pageControl.reference"]
        let center = CGVector(dx: 0.5, dy: 0.5)
        custom.coordinate(withNormalizedOffset: center).tap()
        XCTAssertEqual(counter.label, "2 / 5")
        reference.coordinate(withNormalizedOffset: center).tap()
        XCTAssertEqual(counter.label, "3 / 5")

        let start = custom.coordinate(withNormalizedOffset: center)
        start.press(forDuration: 0.35, thenDragTo: start.withOffset(CGVector(dx: 52, dy: 0)))
        XCTAssertEqual(counter.label, "5 / 5")
        app.buttons["30"].tap()
        app.buttons["Prominent"].tap()
        let manyPages = XCTAttachment(screenshot: app.screenshot())
        manyPages.lifetime = .keepAlways
        add(manyPages)
        app.buttons["1"].tap()
        XCTAssertEqual(counter.label, "1 / 1")
        app.buttons["5"].tap()
        app.switches["pageControl.autoplay"].tap()
        let progress = XCTAttachment(screenshot: app.screenshot())
        progress.lifetime = .keepAlways
        add(progress)
        let next = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "2 / 5"), object: counter)
        wait(for: [next], timeout: 8)
    }

    @MainActor func testIndependentGesturesAgainstUIKit() {
        let app = openPageControl()
        app.buttons["Independent"].tap()
        let custom = app.descendants(matching: .any)["pageControl.custom"]
        let system = app.descendants(matching: .any)["pageControl.reference"]
        let customLog = app.staticTexts["pageControl.customLog"]
        let systemLog = app.staticTexts["pageControl.referenceLog"]
        let reset = app.buttons["pageControl.reset"]

        func point(_ view: XCUIElement, _ dx: CGFloat, _ dy: CGFloat = 0) -> XCUICoordinate {
            view.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .withOffset(CGVector(dx: dx, dy: dy))
        }
        func compare(_ name: String, gesture: (XCUIElement) -> Void) {
            XCTContext.runActivity(named: name) { activity in
                gesture(custom)
                gesture(system)
                let lhs = customLog.label
                let rhs = systemLog.label
                // 连续手势的采样频率可能不同，保留完整事件计数供排查。
                let details = XCTAttachment(string: "QuickLayout \(lhs)\nUIKit \(rhs)")
                details.name = name
                details.lifetime = .keepAlways
                activity.add(details)
                XCTAssertEqual(lhs.components(separatedBy: "×").first,
                               rhs.components(separatedBy: "×").first, name)
                if !rhs.contains("continuous") { XCTAssertEqual(lhs, rhs, name) }
            }
        }
        compare("First page, tap current indicator") { point($0, -35).tap() }
        compare("Tap past the current page") { point($0, 35).tap() }
        compare("Tap previous page") { point($0, -35).tap() }
        compare("Press and hold") { point($0, 0).press(forDuration: 0.65) }
        reset.tap()
        compare("Scrub to last page") {
            point($0, -35).press(forDuration: 0.4, thenDragTo: point($0, 65), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        compare("Reverse scrub") {
            point($0, 35).press(forDuration: 0.4, thenDragTo: point($0, -65), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        reset.tap()
        app.buttons["←"].tap()
        compare("Right to left") { point($0, -35).tap() }
        if #available(iOS 16, *) {
            reset.tap()
            app.buttons["↓"].tap()
            compare("Vertical tap") { point($0, 0, 35).tap() }
        }
    }

    private struct ProgressFrame: Decodable {
        let value, width: Double
        let running, visible, released: Bool
    }

    private struct Motion: Decodable {
        let samples: [ProgressFrame]
        // 每项为中心偏移、显示宽高、图片原始宽高。
        let before, after: [[CGFloat]]
        let peak, final, travel: CGFloat
        let fade, discrete: TimeInterval
        let background, reduceMotion: Bool
        let pages: [Int]
    }

    @MainActor private func measure(_ app: XCUIApplication, _ id: String,
                                    gesture: (XCUIElement) -> Void) throws -> Motion {
        let element = app.descendants(matching: .any)["pageControl." + id]
        let output = app.staticTexts["pageControl." + id + "Log"]
        gesture(element)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '{'"), object: output)
        wait(for: [ready], timeout: 4)
        let json = try XCTUnwrap(output.value as? String)
        let attachment = XCTAttachment(string: json)
        attachment.name = id
        attachment.lifetime = .keepAlways
        add(attachment)
        return try JSONDecoder().decode(Motion.self, from: Data(json.utf8))
    }

    @MainActor func testTapFadeAndDiscreteStateAgainstUIKit() throws {
        let app = openPageControl(motion: true)
        app.buttons["Independent"].tap()
        let system = try measure(app, "reference") { $0.tap() }
        let custom = try measure(app, "custom") { $0.tap() }
        XCTAssertEqual(system.pages, [1])
        XCTAssertEqual(custom.pages, system.pages)
        XCTAssertGreaterThan(custom.discrete, 0.15)
        XCTAssertLessThan(custom.discrete, 0.4)
        XCTAssertEqual(custom.discrete, system.discrete, accuracy: 0.08)
        if !system.reduceMotion {
            XCTAssertGreaterThan(system.fade, 0.09)
            XCTAssertEqual(custom.fade, system.fade, accuracy: 0.02)
        }
    }

    @MainActor func testLongPressScaleAndReleaseAgainstUIKit() throws {
        let app = openPageControl(motion: true)
        app.buttons["Independent"].tap()
        for style in ["Automatic", "Prominent", "Minimal"] {
            app.buttons[style].tap()
            let system = try measure(app, "reference") { $0.press(forDuration: 0.75) }
            let custom = try measure(app, "custom") { $0.press(forDuration: 0.75) }
            XCTAssertTrue(system.pages.isEmpty && custom.pages.isEmpty, style)
            XCTAssertEqual(custom.background, system.background, style)
            XCTAssertEqual(custom.final, 1, accuracy: 0.015, style)
            if !system.reduceMotion {
                XCTAssertEqual(custom.peak, system.peak, accuracy: 0.018, style)
                // 单帧变色可能恰好落在两次采样之间。
                XCTAssertEqual(custom.fade, system.fade, accuracy: 0.025, style)
                if style != "Automatic" { XCTAssertGreaterThan(custom.peak, 1.025, style) }
            }
        }
    }

    @MainActor func testThirtyPageScrubbingAndAnimatedWindowAgainstUIKit() throws {
        let app = openPageControl(motion: true)
        app.buttons["Independent"].tap()
        app.buttons["30"].tap()
        func drag(_ id: String, from: CGFloat, to: CGFloat, hold: TimeInterval) throws -> Motion {
            try measure(app, id) { control in
                let center = control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                center.withOffset(CGVector(dx: from, dy: 0)).press(
                    forDuration: 0.4, thenDragTo: center.withOffset(CGVector(dx: to, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: hold)
            }
        }
        let middle = try drag("reference", from: -79, to: -4, hold: 0.4)
        XCTAssertEqual(try drag("custom", from: -79, to: -4, hold: 0.4).pages, middle.pages)
        XCTAssertEqual(middle.pages, [1, 2, 3, 4])
        let edge = try drag("reference", from: 0, to: 100, hold: 1.15)
        let custom = try drag("custom", from: 0, to: 100, hold: 1.15)
        for sample in [edge, custom] {
            XCTAssertGreaterThan(sample.pages.count, 4)
            XCTAssertEqual(sample.pages, Array(5..<(5 + sample.pages.count)))
            XCTAssertLessThan(sample.pages.count, 12)
        }
        // 手指越过边缘的实际时刻受模拟器帧率影响，允许相差一次定时翻页。
        XCTAssertEqual(Double(custom.pages.count), Double(edge.pages.count), accuracy: 1)
        if !edge.reduceMotion {
            XCTAssertGreaterThan(edge.fade, 0.2)
            XCTAssertEqual(custom.fade, edge.fade, accuracy: 0.02)
        }
        for id in ["reference", "custom"] {
            let tap = try measure(app, id) { control in
                control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .withOffset(CGVector(dx: 85, dy: 0)).tap()
            }
            XCTAssertEqual(tap.pages.count, 1)
            if !tap.reduceMotion { XCTAssertGreaterThan(tap.travel, 2, id) }
            let back = try drag(id, from: 45, to: -150, hold: 1.4)
            XCTAssertEqual(back.pages.last, 0, id)
            XCTAssertEqual(back.pages, Array((0..<back.pages.count).reversed()), id)
        }
    }

    @MainActor func testIndicatorImagesAndSelectionAnimationAgainstUIKit() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Image metrics were measured on iOS 26") }
        let app = openPageControl(motion: true)
        app.buttons["Independent"].tap()
        let styles = app.segmentedControls["pageControl.symbols"]
        for style in ["Stars", "Selected", "Mixed"] {
            app.buttons["pageControl.reset"].tap()
            styles.buttons[style].tap()
            func tap(_ id: String) throws -> Motion {
                try measure(app, id) { control in
                    control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                        .withOffset(CGVector(dx: 72, dy: 0)).tap()
                }
            }
            let reference = try tap("reference")
            let custom = try tap("custom")
            XCTAssertEqual(reference.pages, [1], style)
            XCTAssertEqual(custom.pages, reference.pages, style)
            for (actual, expected) in [(custom.before, reference.before), (custom.after, reference.after)] {
                XCTAssertEqual(actual.count, 5, style)
                XCTAssertEqual(expected.count, 5, style)
                for (a, b) in zip(actual, expected) {
                    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 0.6, style) }
                }
            }
            if style == "Mixed" {
                XCTAssertNotEqual(custom.before, custom.after)
                XCTAssertEqual(custom.after.map { Array($0.prefix(3)) }, custom.before.map { Array($0.prefix(3)) })
            }
            if !reference.reduceMotion {
                XCTAssertLessThan(custom.travel, 1, style)
                XCTAssertGreaterThan(reference.fade, 0.09, style)
                XCTAssertEqual(custom.fade, reference.fade, accuracy: 0.02, style)
            }
        }
    }

    @MainActor func testMixedImageScrubbingAndSlidingAgainstUIKit() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Image metrics were measured on iOS 26") }
        let app = openPageControl(motion: true)
        app.buttons["Independent"].tap()
        app.buttons["30"].tap()
        app.segmentedControls["pageControl.symbols"].buttons["Mixed"].tap()
        func scrub(_ id: String) throws -> Motion {
            try measure(app, id) { control in
                let center = control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                center.withOffset(CGVector(dx: -104, dy: 0)).press(
                    forDuration: 0.4, thenDragTo: center.withOffset(CGVector(dx: 60, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
            }
        }
        let reference = try scrub("reference")
        let custom = try scrub("custom")
        XCTAssertEqual(reference.pages, Array(1...7))
        XCTAssertEqual(custom.pages, reference.pages)
        if !reference.reduceMotion {
            XCTAssertEqual(custom.fade, reference.fade, accuracy: 0.02)
        }
        func slide(_ id: String) throws -> Motion {
            try measure(app, id) { control in
                control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .withOffset(CGVector(dx: 104, dy: 0)).tap()
            }
        }
        let systemSlide = try slide("reference")
        let customSlide = try slide("custom")
        XCTAssertEqual(systemSlide.pages, [8])
        XCTAssertEqual(customSlide.pages, systemSlide.pages)
        if !systemSlide.reduceMotion {
            XCTAssertGreaterThan(systemSlide.travel, 3)
            XCTAssertGreaterThan(customSlide.travel, 3)
        }
        XCTAssertEqual(customSlide.after.count, 10)
        XCTAssertEqual(customSlide.after.count, systemSlide.after.count)
        for (a, b) in zip(customSlide.after, systemSlide.after) {
            for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 0.6) }
        }
    }

    @MainActor func testProgressGesturesAgainstUIKit() throws {
        guard #available(iOS 17, *) else { throw XCTSkip("UIPageControlProgress requires iOS 17") }
        let app = openPageControl(motion: true)
        app.buttons["Independent"].tap()
        app.buttons["50%"].tap()
        let reset = app.buttons["pageControl.reset"]

        func hold(_ id: String, running: Bool, drag: Bool = false) throws -> Motion {
            let motion = try measure(app, id) { control in
                let center = control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                if drag {
                    center.withOffset(CGVector(dx: -40, dy: 0)).press(
                        forDuration: 0.4, thenDragTo: center.withOffset(CGVector(dx: 42, dy: 0)),
                        withVelocity: .slow, thenHoldForDuration: 0.35)
                } else {
                    center.press(forDuration: 0.88)
                }
            }
            let first = try XCTUnwrap(motion.samples.first)
            let hidden = motion.samples.filter { !$0.visible }
            let before = try XCTUnwrap(hidden.first)
            let after = try XCTUnwrap(hidden.last)
            let last = try XCTUnwrap(motion.samples.last)
            XCTAssertTrue(first.visible && last.visible, id)
            XCTAssertEqual(first.running, running, id)
            XCTAssertTrue(hidden.allSatisfy { !$0.running }, id)
            XCTAssertEqual(last.running, running, id)
            XCTAssertEqual(last.width, first.width, accuracy: 1, id)
            XCTAssertGreaterThan(last.width, 23, id)
            XCTAssertLessThan(after.width, 11, id)
            if !motion.reduceMotion {
                XCTAssertTrue(motion.samples.contains { $0.released && (12...23).contains($0.width) }, id)
            }
            if drag {
                XCTAssertEqual(motion.pages, [1, 2, 3, 4], id)
                XCTAssertEqual(after.value, 0, accuracy: 0.005, id)
            } else {
                XCTAssertTrue(motion.pages.isEmpty, id)
                XCTAssertEqual(before.value, after.value, accuracy: 0.005, id)
            }
            // 松手后采样 0.8 秒，每页 4 秒，按住的时间不应计入进度。
            XCTAssertEqual(last.value - after.value, running ? 0.2 : 0, accuracy: running ? 0.05 : 0.005, id)
            return motion
        }

        let ids = ["reference", "custom"]
        for id in ids {
            let manual = try hold(id, running: false)
            XCTAssertEqual(try XCTUnwrap(manual.samples.last).value, 0.5, accuracy: 0.005)
            let drag = try hold(id, running: false, drag: true)
            XCTAssertEqual(try XCTUnwrap(drag.samples.last).value, 0)
        }
        reset.tap()
        app.switches["pageControl.autoplay"].tap()
        for id in ids {
            reset.tap()
            _ = try hold(id, running: true)
            reset.tap()
            _ = try hold(id, running: true, drag: true)
        }
        app.buttons["pageControl.playback"].tap()
        for id in ids { _ = try hold(id, running: false) }
    }

    @MainActor func testIndependentAutomaticAdvanceAndTapAgainstUIKit() throws {
        guard #available(iOS 17, *) else { throw XCTSkip("UIPageControlTimerProgress requires iOS 17") }
        let app = openPageControl(motion: true)
        app.buttons["Independent"].tap()
        app.switches["pageControl.autoplay"].tap()
        let ids = ["reference", "custom"]
        let advances = ids.map { id in
            XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                              "2 / 5", "discrete"),
                                     object: app.staticTexts["pageControl." + id + "Log"])
        }
        wait(for: advances, timeout: 9)
        app.buttons["pageControl.playback"].tap()
        for id in ids {
            let tap = try measure(app, id) { control in
                control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .withOffset(CGVector(dx: 65, dy: 0)).tap()
            }
            XCTAssertEqual(tap.pages.count, 1, id)
            XCTAssertTrue(tap.samples.allSatisfy { $0.visible && !$0.running }, id)
            XCTAssertEqual(try XCTUnwrap(tap.samples.last).value, 0, id)
            XCTAssertEqual(tap.discrete, 0.6, accuracy: 0.1, id)
            if !tap.reduceMotion {
                XCTAssertTrue(tap.samples.contains { $0.released && (12...22).contains($0.width) }, id)
            }
        }
        app.buttons["pageControl.reset"].tap()
        app.buttons["pageControl.playback"].tap()
        for id in ids {
            let log = app.staticTexts["pageControl." + id + "Log"]
            let resumed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "2 / 5"), object: log)
            wait(for: [resumed], timeout: 8)
        }
    }
}

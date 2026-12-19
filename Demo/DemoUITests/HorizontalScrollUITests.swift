import XCTest

final class HorizontalScrollUITests: XCTestCase {
    @MainActor func testCompactCarousel() throws {
        try verifyRotation(locale: "zh-Hans", rtl: false, rotates: false)
    }

    @MainActor func testIPadCarouselAdaptsToRotation() throws {
        try verifyRotation(locale: "zh-Hans", rtl: false)
    }

    @MainActor func testIPadRTLCarouselAdaptsToRotation() throws {
        try verifyRotation(locale: "ar", rtl: true)
    }

    @MainActor private func verifyRotation(locale: String, rtl: Bool, rotates: Bool = true) throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(locale))",
                               "-quicklayoutkit.demo.locale.identifier", locale]
        app.launch()
        app.openExample("demo.horizontalScroll.title")
        let first = app.buttons["horizontal.destination.lakeside"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        verifyCards(in: app, rtl: rtl)
        capture(app, "carousel-\(locale)-portrait")

        if rotates {
            let portraitSize = app.windows.firstMatch.frame.size
            XCUIDevice.shared.orientation = .landscapeLeft
            let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                app.windows.firstMatch.frame.size != portraitSize
            }, object: app)
            XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 8), .completed)
            verifyCards(in: app, rtl: rtl)
            capture(app, "carousel-\(locale)-landscape")
        }

        // 从卡片内部拖动，验证后面的目的地仍然可达。
        let last = app.buttons["horizontal.destination.coast"]
        let viewport = carouselViewport(in: app, rtl: rtl)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let y = first.frame.intersection(viewport).midY - app.frame.minY
        func point(_ fraction: CGFloat) -> XCUICoordinate {
            origin.withOffset(CGVector(dx: viewport.minX - app.frame.minX + viewport.width * fraction, dy: y))
        }
        let start = point(rtl ? 0.2 : 0.8)
        let end = point(rtl ? 0.8 : 0.2)
        // 横屏下卡片可能高于页面，由外层纵向滚动负责。这里验证横向滚动范围。
        func fullyVisibleHorizontally() -> Bool {
            let frame = last.frame
            return frame.minX >= viewport.minX - 1 && frame.maxX <= viewport.maxX + 1
        }
        // 紧凑视口的一次拖动不足一张卡片宽度，不能依赖松手后的惯性补足距离。
        for _ in 0..<8 where !fullyVisibleHorizontally() {
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(fullyVisibleHorizontally(), "last=\(last.frame), visible=\(viewport)")
        XCTAssertTrue(last.isHittable)
        last.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
    }

    @MainActor private func carouselViewport(in app: XCUIApplication, rtl: Bool) -> CGRect {
        // 标题和页码分别贴靠安全区的前后缘，边距为 20 pt，卡片边距为 16 pt。
        let header = app.staticTexts["horizontal.eyebrow"].frame
        let page = app.staticTexts["horizontal.page"].frame
        let left = (rtl ? page.minX : header.minX) - 4
        let right = (rtl ? header.maxX : page.maxX) + 4
        return CGRect(x: left, y: app.frame.minY, width: right - left, height: app.frame.height)
    }

    @MainActor private func verifyCards(in app: XCUIApplication, rtl: Bool) {
        let first = app.buttons["horizontal.destination.lakeside"]
        let second = app.buttons["horizontal.destination.bamboo"]
        let viewport = carouselViewport(in: app, rtl: rtl)
        let width = viewport.width
        XCTAssertEqual(rtl ? first.frame.maxX : first.frame.minX, rtl ? viewport.maxX : viewport.minX, accuracy: 1)
        // 根据实际可见卡片验证最小宽度和最大宽度，覆盖不同尺寸的 iPad。
        let identifiers = ["lakeside", "bamboo", "city", "garden", "coast"]
        let frames = identifiers.map { app.buttons["horizontal.destination.\($0)"].frame }
        let count = frames.filter { $0.minX >= viewport.minX - 1 && $0.maxX <= viewport.maxX + 1 }.count
        print("CAROUSEL window=\(app.windows.firstMatch.frame) cards=\(frames) visibleCount=\(count)")
        XCTAssertGreaterThanOrEqual(count, 1)
        XCTAssertLessThan(count, frames.count)
        // 再放入一张完整卡片将低于最小宽度；当前排列已充分利用可用宽度。
        XCTAssertGreaterThan(CGFloat(count + 1) * (280 + 16) + 32, width)
        XCTAssertGreaterThanOrEqual(first.frame.width, 280)
        XCTAssertLessThanOrEqual(first.frame.width, 360)
        let preview = rtl ? frames[count].maxX - viewport.minX : viewport.maxX - frames[count].minX
        XCTAssertGreaterThanOrEqual(preview, 31)
        if first.frame.width < 359 {
            XCTAssertEqual(preview, 32, accuracy: 1)
        }
        let spacing = rtl ? first.frame.minX - second.frame.maxX : second.frame.minX - first.frame.maxX
        XCTAssertEqual(spacing, 16, accuracy: 1)
        XCTAssertEqual(first.frame.height, second.frame.height, accuracy: 1)
        XCTAssertGreaterThan(first.frame.height, 146)
        XCTAssertTrue(second.isHittable)
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

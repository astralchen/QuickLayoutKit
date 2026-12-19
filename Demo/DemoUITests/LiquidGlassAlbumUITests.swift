import XCTest

final class LiquidGlassAlbumUITests: XCTestCase {
    @MainActor func testPaletteSplitsAndMergesWhileKeepingPhotoEdits() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Liquid Glass requires iOS 26") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let route = app.cells["demo.liquidGlassAlbum.title"]
        let sidebar = app.buttons.matching(NSPredicate(format: "label IN %@", ["Show Sidebar", "显示边栏", "显示侧边栏"])).firstMatch
        let search = app.searchFields.firstMatch
        if !search.isHittable && sidebar.isHittable { sidebar.tap() }
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Landscape Album")
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        route.tap()

        let toggle = app.buttons["glassAlbum.toggle"]
        let warm = app.buttons["glassAlbum.warm"]
        let mono = app.buttons["glassAlbum.mono"]
        let favorite = app.buttons["glassAlbum.favorite"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertFalse(warm.isHittable)
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.contains(favorite.frame))
        let firstTile = app.buttons["glassAlbum.photo.ridge"]
        XCTAssertTrue(window.contains(firstTile.frame), "window \(window), thumbnail \(firstTile.frame)")
        favorite.tap()
        XCTAssertEqual(favorite.label, "Remove from favorites")
        toggle.tap()
        XCTAssertGreaterThan(toggle.frame.minX - warm.frame.maxX, 18)
        XCTAssertGreaterThan(mono.frame.minX - toggle.frame.maxX, 18)
        warm.tap()
        XCTAssertTrue(app.staticTexts["Ridgelines · Warm"].exists)
        attachScreenshot(name: "分开的滤镜")
        mono.tap()
        XCTAssertTrue(app.staticTexts["Ridgelines · Monochrome"].exists)
        toggle.tap()
        XCTAssertFalse(warm.isHittable)
        XCTAssertFalse(mono.isHittable)
        attachScreenshot(name: "融合的滤镜")

        app.buttons["glassAlbum.photo.lake"].tap()
        XCTAssertEqual(favorite.label, "Add to favorites")
        XCTAssertTrue(app.staticTexts["By the water · Original"].exists)
        app.buttons["glassAlbum.photo.ridge"].tap()
        XCTAssertTrue(app.staticTexts["Ridgelines · Monochrome"].exists)
        XCTAssertEqual(favorite.label, "Remove from favorites")
        toggle.tap()
        mono.tap()
        XCTAssertTrue(app.staticTexts["Ridgelines · Original"].exists)
        let last = app.buttons["glassAlbum.photo.forest"]
        let strip = app.scrollViews["glassAlbum.filmstrip"]
        if strip.exists, !strip.frame.contains(last.frame) { strip.swipeLeft() }
        let gallery = app.scrollViews["glassAlbum.gallery"]
        if gallery.exists, !last.isHittable { gallery.swipeUp() }
        last.tap()
        XCTAssertTrue(app.staticTexts["Into the green"].exists)
        let photo = app.images["glassAlbum.preview"]
        func checkControls() {
            // 分栏切换时预览和叠加按钮的辅助功能坐标会分帧更新。
            let aligned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                MainActor.assumeIsolated { photo.frame.contains(favorite.frame) }
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [aligned], timeout: 5), .completed,
                           "photo \(photo.frame), favorite \(favorite.frame)")
            for control in [warm, toggle, mono] {
                XCTAssertTrue(control.isHittable)
                XCTAssertTrue(photo.frame.contains(control.frame))
                XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            }
            XCTAssertEqual(photo.label, "Into the green")
        }
        checkControls()
        if #available(iOS 27.1, *), XCUIScreen.screens.count > 1 {
            for (index, screen) in XCUIScreen.screens.enumerated() {
                let attachment = XCTAttachment(screenshot: screen.screenshot())
                attachment.name = "Duo-display-" + String(index)
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        } else {
            defer { XCUIDevice.shared.orientation = .portrait }
            XCUIDevice.shared.orientation = .landscapeLeft
            checkControls()
            XCTAssertTrue(gallery.exists || strip.isHittable)
            attachScreenshot(name: "横向影集")
            let hide = app.buttons["Hide Sidebar"].firstMatch
            if hide.exists && hide.isHittable {
                hide.tap()
                checkControls()
                attachScreenshot(name: "收起目录")
                let show = app.buttons["Show Sidebar"].firstMatch
                XCTAssertTrue(show.isHittable)
                show.tap()
                checkControls()
            }
        }
    }

    @MainActor private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

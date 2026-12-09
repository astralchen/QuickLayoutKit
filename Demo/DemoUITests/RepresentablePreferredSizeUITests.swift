import XCTest

final class RepresentablePreferredSizeUITests: XCTestCase {
    @MainActor func testChildReportsExpandedAndCollapsedPreferredSizes() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()

        let route = app.cells["demo.representable.title"]
        let sidebar = app.buttons["Show Sidebar"]
        if sidebar.exists && sidebar.isHittable { sidebar.tap() }
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Representable")
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        route.tap()
        let hideSidebar = app.buttons["Hide Sidebar"]
        if hideSidebar.exists && hideSidebar.isHittable { hideSidebar.tap() }
        app.buttons["显示 Lazy A"].tap()

        let state = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "LazyView isLoaded=")).firstMatch
        let log = app.textViews.firstMatch
        let toggle = app.buttons["切换 preferredContentSize"]
        XCTAssertTrue(state.label.contains("name: A, preferred: 320x220"))
        var previousLog = try XCTUnwrap(log.value as? String)
        for size in ["320x320", "320x220"] {
            toggle.tap()
            XCTAssertTrue(state.label.contains("name: A, preferred: " + size), state.label)
            let currentLog = try XCTUnwrap(log.value as? String)
            XCTAssertTrue(currentLog.hasPrefix(previousLog))
            let added = currentLog.dropFirst(previousLog.count)
            let events = added.components(separatedBy: "\n").filter {
                $0.contains("Child[A] preferredContentSize changed to")
            }
            XCTAssertEqual(events.count, 1)
            XCTAssertTrue(events.first?.hasSuffix("changed to " + size) == true, String(added))
            let evidence = XCTAttachment(string: state.label + "\n" + added)
            evidence.name = "Preferred size " + size
            evidence.lifetime = .keepAlways
            add(evidence)
            previousLog = currentLog
        }
    }
}

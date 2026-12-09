import XCTest

@MainActor
final class InvalidatingExampleUITests: XCTestCase {
    private func openPass(locale: String = "zh-Hans", largeText: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", locale]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let sidebar = app.buttons["Show Sidebar"]
        if sidebar.exists && sidebar.isHittable { sidebar.tap() }
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Invalidating")
        app.cells["demo.invalidating.title"].tap()
        let hide = app.buttons["Hide Sidebar"]
        if hide.exists && hide.isHittable { hide.tap() }
        return app
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        let match = element.identifier.isEmpty
            ? NSPredicate(format: "label == %@", element.label)
            : NSPredicate(format: "identifier == %@", element.identifier)
        let scroll = app.scrollViews.containing(match).firstMatch
        if scroll.exists {
            for _ in 0..<12 {
                let viewport = scroll.frame.intersection(app.frame).insetBy(dx: 4, dy: 12)
                let frame = element.frame
                let visible = viewport.intersection(frame)
                if visible.height >= min(22, frame.height), visible.width >= min(22, frame.width), !visible.isEmpty, element.isHittable {
                    element.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: visible.midX - frame.minX, dy: visible.midY - frame.minY)).tap()
                    return
                }
                let down = frame.midY < viewport.midY
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: down ? 0.28 : 0.72))
                let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: down ? 0.72 : 0.28))
                start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
            }
        }
        element.tap()
    }

    func testTicketGeometryInkAndGate() {
        let app = openPass()
        let line = app.images["boarding.perforation"]
        let itinerary = app.staticTexts["boarding.itinerary"]
        XCTAssertFalse(app.segmentedControls["boarding.density"].exists)
        tap(app.buttons["boarding.settings"], in: app)
        let density = app.segmentedControls["boarding.density"]
        let stroke = app.segmentedControls["boarding.stroke"]
        let gate = app.staticTexts["boarding.gate"]
        XCTAssertEqual(line.frame.minY - itinerary.frame.maxY, 12, accuracy: 1)
        for (index, spacing) in [(1, 28), (0, 12)] {
            tap(density.buttons.element(boundBy: index), in: app)
            XCTAssertEqual(line.frame.minY - itinerary.frame.maxY, CGFloat(spacing), accuracy: 1)
        }
        let gateFrame = gate.frame
        tap(stroke.buttons.element(boundBy: 1), in: app)
        XCTAssertEqual(line.value as? String, "实线")
        XCTAssertEqual(gate.frame, gateFrame)
        tap(stroke.buttons.element(boundBy: 0), in: app)
        XCTAssertEqual(line.value as? String, "虚线")
        XCTAssertEqual(gate.value as? String, "A12")
        tap(app.buttons["boarding.changeGate"], in: app)
        XCTAssertEqual(gate.value as? String, "B07")
        XCTAssertTrue(app.staticTexts["boarding.notice"].label.contains("B07"))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Boarding pass with gate change"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        tap(app.buttons["boarding.changeGate"], in: app)
        XCTAssertEqual(gate.value as? String, "A12")
    }

    func testBaggageExpandsAndResetsOnReopen() {
        let app = openPass()
        let open = app.buttons["boarding.baggage"]
        tap(open, in: app)
        let panel = app.otherElements["boarding.baggagePanel"]
        let toggle = app.buttons["boarding.toggleRules"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let collapsed = panel.frame.size
        let rules = app.staticTexts["boarding.rules"]
        XCTAssertFalse(rules.exists)
        tap(toggle, in: app)
        XCTAssertTrue(rules.exists)
        let expanded = panel.frame.size
        XCTAssertGreaterThan(expanded.height, collapsed.height + 20)
        XCTAssertEqual(expanded.width, collapsed.width, accuracy: 1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Expanded baggage popover"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        tap(toggle, in: app)
        XCTAssertFalse(rules.exists)
        XCTAssertEqual(panel.frame.height, collapsed.height, accuracy: 1)
        print("Baggage popover sizes: \(collapsed) → \(expanded) → \(panel.frame.size)")
        tap(toggle, in: app)
        tap(app.buttons["boarding.close"], in: app)
        tap(open, in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertFalse(rules.exists)
    }

    func testArabicAccessibilitySizeAndEnglishControls() {
        for locale in ["ar", "en"] {
            let app = openPass(locale: locale, largeText: true)
            tap(app.buttons["boarding.changeGate"], in: app)
            let gate = app.staticTexts["boarding.gate"]
            let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "B07"), object: gate)
            XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed)
            tap(app.buttons["boarding.baggage"], in: app)
            tap(app.buttons["boarding.toggleRules"], in: app)
            XCTAssertTrue(app.staticTexts["boarding.rules"].exists)
            tap(app.buttons["boarding.close"], in: app)
            tap(app.buttons["boarding.settings"], in: app)
            let spacious = app.segmentedControls["boarding.density"].buttons.element(boundBy: 1)
            tap(spacious, in: app)
            XCTAssertTrue(spacious.isSelected)
            let solid = app.segmentedControls["boarding.stroke"].buttons.element(boundBy: 1)
            tap(solid, in: app)
            XCTAssertTrue(solid.isSelected)
        }
    }
}

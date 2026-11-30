import XCTest

final class PresentationKeyboardUITests: XCTestCase {
    @MainActor func testPopoverKeyboard() {
        checkEditing(example: "popover", title: "Popover Presentation", opener: "popover.canvas")
    }

    @MainActor func testMediumSheetKeyboard() {
        checkEditing(example: "sheet", title: "Sheet Presentation", opener: "sheet.open")
    }

    @MainActor private func checkEditing(example: String, title: String, opener: String) {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { device.orientation = original }
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let sidebar = app.buttons["Show Sidebar"]
        if sidebar.exists && sidebar.isHittable { sidebar.tap() }
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText(title)
        app.cells["demo.\(example)Presentation.title"].tap()
        let hide = app.buttons["Hide Sidebar"]
        if hide.exists && hide.isHittable { hide.tap() }

        let input = app.textFields["\(example).input"]
        let close = app.buttons["\(example).close"]
        let keyboard = app.keyboards.firstMatch
        var nativeEditingFrame: CGRect?
        for engine in ["UIKit", "QuickLayoutKit"] {
            XCTContext.runActivity(named: "\(title) · \(engine)") { _ in
                app.segmentedControls["\(example).engine"].buttons[engine].tap()
                app.buttons[opener].tap()
                XCTAssertTrue(input.waitForExistence(timeout: 5))
                let before = input.frame
                input.tap()
                let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    MainActor.assumeIsolated {
                        keyboard.exists && keyboard.frame.intersection(app.frame).height > 100
                    }
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 5), .completed)
                let key = keyboard.keys.matching(NSPredicate(format: "label ==[c] %@", "x")).firstMatch
                key.tap()
                key.tap()
                let entered = input.value as? String
                XCTAssertEqual(entered?.lowercased(), "xx")
                let editing = input.frame
                XCTAssertGreaterThan(keyboard.frame.intersection(app.frame).height, 100)
                XCTAssertLessThanOrEqual(editing.maxY, keyboard.frame.minY + 1)
                if example == "sheet", UIDevice.current.userInterfaceIdiom == .phone, app.frame.width < 500 {
                    XCTAssertLessThan(editing.minY, before.minY - 80)
                    XCTAssertTrue(app.buttons["sheet.medium"].isSelected)
                    if let nativeEditingFrame {
                        XCTAssertEqual(editing.minY, nativeEditingFrame.minY, accuracy: 1)
                        XCTAssertEqual(editing.width, nativeEditingFrame.width, accuracy: 1)
                    } else {
                        nativeEditingFrame = editing
                    }
                }
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "\(example)-\(engine)-editing"
                shot.lifetime = .keepAlways
                add(shot)
                input.typeText("\n")
                XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
                XCTAssertTrue(input.isHittable)
                XCTAssertEqual(input.value as? String, entered)
                XCTAssertEqual(input.frame.minY, before.minY, accuracy: 1)
                XCTAssertEqual(input.frame.width, before.width, accuracy: 1)
                print("PRESENTATION_INPUT", example, engine, before, editing, input.frame)
                close.tap()
                XCTAssertTrue(input.waitForNonExistence(timeout: 5))
            }
        }
    }
}

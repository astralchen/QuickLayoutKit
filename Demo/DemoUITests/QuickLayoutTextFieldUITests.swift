import XCTest

final class QuickLayoutTextFieldUITests: XCTestCase {
    @MainActor func testKeyboardAnchoredGrowthAndSend() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { search.tap() }
        search.typeText("QuickLayout Text Field")
        app.cells["demo.quickLayoutTextField.title"].tap()

        let editor = app.textViews["quickLayoutTextField.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("One")
        let original = editor.frame
        editor.typeText("\nTwo\nThree")
        XCTAssertGreaterThan(editor.frame.height, original.height + 20)
        XCTAssertEqual(editor.frame.maxY, original.maxY, accuracy: 1)
        let threeLines = editor.frame.height
        editor.typeText("\nFour\nFive")
        let fiveLines = editor.frame.height
        XCTAssertGreaterThan(fiveLines, threeLines)
        editor.typeText("\nSix")
        XCTAssertEqual(editor.frame.height, fiveLines, accuracy: 1)
        XCTAssertEqual(editor.frame.maxY, original.maxY, accuracy: 1)
        app.buttons["quickLayoutTextField.send"].tap()
        XCTAssertEqual(app.textViews["quickLayoutTextField.sent"].value as? String, "One\nTwo\nThree\nFour\nFive\nSix")
        XCTAssertEqual(editor.frame.height, original.height, accuracy: 1)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        editor.typeText("Again")
        XCTAssertEqual(editor.value as? String, "Again")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "QuickLayout Text Field composer"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

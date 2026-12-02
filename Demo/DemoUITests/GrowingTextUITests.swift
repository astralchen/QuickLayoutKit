import XCTest

final class GrowingTextUITests: XCTestCase {
    @MainActor func testKeyboardAnchoredGrowthAndSend() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { search.tap() }
        search.typeText("Growing Text")
        app.cells["demo.growingText.title"].tap()

        let editor = app.textViews["growing.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("One")
        let original = editor.frame
        editor.typeText("\nTwo\nThree")
        XCTAssertGreaterThan(editor.frame.height, original.height + 20)
        XCTAssertEqual(editor.frame.maxY, original.maxY, accuracy: 1)
        app.buttons["growing.send"].tap()
        XCTAssertEqual(app.textViews["growing.sent"].value as? String, "One\nTwo\nThree")
        XCTAssertEqual(editor.frame.height, original.height, accuracy: 1)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        editor.typeText("Again")
        XCTAssertEqual(editor.value as? String, "Again")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Growing text composer"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

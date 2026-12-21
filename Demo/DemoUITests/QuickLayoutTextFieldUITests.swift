import XCTest

final class QuickLayoutTextFieldUITests: XCTestCase {
    @MainActor private func openTextFieldExample() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "en"]
        app.launch()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { search.tap() }
        search.typeText("QuickLayout Text Field")
        app.cells["demo.quickLayoutTextField.title"].tap()

        return app
    }

    @MainActor func testSwitchingLineLimitsUpdatesBothMeasuredFields() {
        guard #available(iOS 16.0, *) else { return }
        let app = openTextFieldExample()
        app.buttons["QuickLayout / SwiftUI"].tap()
        let menu = app.buttons["textFieldSizing.lineLimit"]
        let editor = app.textViews["textFieldSizing.editor"]
        let quickSize = app.staticTexts["QuickLayoutTextField.size"]
        let nativeSize = app.staticTexts["SwiftUI.TextField.size"]

        // 标签只显示一位小数。保留宽度比较，按显示屏像素检查高度。
        let scale = XCUIScreen.main.screenshot().image.scale
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        func assertSizeMatches(_ measured: String, line: UInt = #line) {
            let native = nativeSize.label
            let sizes = [measured, native].map { $0.components(separatedBy: " × ") }
            guard sizes.allSatisfy({ $0.count == 2 && $0[1].hasSuffix(" pt") }),
                  let actual = formatter.number(from: String(sizes[0][1].dropLast(3))),
                  let expected = formatter.number(from: String(sizes[1][1].dropLast(3))) else {
                return XCTFail("无法读取尺寸 \(measured), \(native)", line: line)
            }
            XCTAssertEqual(sizes[0][0], sizes[1][0], line: line)
            XCTAssertEqual((CGFloat(truncating: actual) * scale).rounded(),
                           (CGFloat(truncating: expected) * scale).rounded(), "\(measured), \(native)", line: line)
        }

        func select(_ signature: String) {
            menu.tap()
            app.buttons[signature].tap()
        }

        XCTAssertTrue(quickSize.waitForExistence(timeout: 5))
        let single = quickSize.label
        select("lineLimit(2...)")
        let two = quickSize.label
        XCTAssertNotEqual(two, single)
        assertSizeMatches(two)
        select("lineLimit(2...5)")
        XCTAssertEqual(quickSize.label, two)
        select("lineLimit(3, reservesSpace: true)")
        let three = quickSize.label
        XCTAssertNotEqual(three, two)
        assertSizeMatches(three)

        let draft = "1\n2\n3\n4\n5\n6"
        editor.tap()
        editor.typeText(draft)
        for signature in ["lineLimit(3)", "lineLimit(...3)"] {
            select(signature)
            XCTAssertEqual(quickSize.label, three)
            assertSizeMatches(quickSize.label)
        }
        select("lineLimit(2...5)")
        let five = quickSize.label
        XCTAssertNotEqual(five, three)
        assertSizeMatches(five)
        select("lineLimit(nil)")
        XCTAssertNotEqual(quickSize.label, five)
        assertSizeMatches(quickSize.label)
        XCTAssertEqual(editor.value as? String, draft)
    }

    @MainActor func testKeyboardAnchoredGrowthAndSend() throws {
        let app = openTextFieldExample()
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

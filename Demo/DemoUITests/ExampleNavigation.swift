import XCTest

extension XCUIElement {
    /// 宽滑轨上 adjust(toNormalizedSliderPosition: 0) 可能提前松手，直接把滑块拖到轨道起点。
    @MainActor func dragSliderToMinimum(file: StaticString = #filePath, line: UInt = #line) {
        let thumb = coordinate(withNormalizedOffset: CGVector(dx: normalizedSliderPosition, dy: 0.5))
        thumb.press(forDuration: 0.1, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)))
        XCTAssertEqual(normalizedSliderPosition, 0, accuracy: 0.001, file: file, line: line)
    }
}

extension XCUIApplication {
    /// 首页只为临近可见范围的示例创建单元格。
    @MainActor func openExample(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let catalog = collectionViews.firstMatch
        XCTAssertTrue(catalog.waitForExistence(timeout: 10), file: file, line: line)
        let route = catalog.cells[identifier]
        for _ in 0..<16 {
            if route.isHittable { break }
            catalog.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(route.isHittable, identifier, file: file, line: line)
        route.tap()
    }
}

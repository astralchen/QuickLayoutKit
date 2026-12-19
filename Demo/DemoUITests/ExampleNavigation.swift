import XCTest

extension XCUIElement {
    /// 宽滑轨上 adjust(toNormalizedSliderPosition: 0) 可能提前松手，直接把滑块拖到轨道起点。
    @MainActor func dragSliderToMinimum(file: StaticString = #filePath, line: UInt = #line) {
        // 两端的滑块中心在轨道内侧。触点落在控件边界时 UIKit 可能收不到按下事件。
        let track = frame
        let inset = min(track.height / 2, track.width / 2)
        let leading = coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        let end = leading.withOffset(CGVector(dx: -min(inset, max(0, track.minX - 1)), dy: 0))
        // 连续更新预览时，首轮长拖可能提前结束。按滑块实际停留位置补完剩下的距离。
        for _ in 0..<3 {
            let position = normalizedSliderPosition
            if position <= 0.001 { break }
            let x = inset + position * (track.width - 2 * inset)
            let thumb = leading.withOffset(CGVector(dx: x, dy: 0))
            thumb.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertEqual(normalizedSliderPosition, 0, accuracy: 0.001, file: file, line: line)
    }
}

extension XCUIApplication {
    @MainActor func firstPhotoCoordinate(grabber: XCUIElement) -> XCUICoordinate? {
        let photo = self.images.matching(identifier: "PXGGridLayout-Info")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "照片")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        let frame = photo.frame
        let sheet = self.otherElements.allElementsBoundByIndex.first {
            let f = $0.frame
            return f.minY > grabber.frame.minY && f.minY < grabber.frame.maxY
                && f.width < self.frame.width && f.width > self.frame.width * 0.8 && f.height > 200
        }
        XCTAssertNotNil(sheet)
        guard let sheet else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let scale = sheet.frame.width / self.frame.width
        let point = sheet.frame.contains(center) ? center : CGPoint(
            x: sheet.frame.minX + frame.midX * scale, y: sheet.frame.minY + frame.midY * scale)
        return self.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x, dy: point.y))
    }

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

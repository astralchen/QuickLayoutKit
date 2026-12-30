import XCTest

final class ChatStandaloneUITests: XCTestCase {
    /// 用唯一正文找到本轮消息，按标识核对进程重启前后的同一对收发记录。
    @MainActor func testRestart() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let input = app.textFields["composer"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        // 首帧完成再取历史标识，避免将重启前已有的回复误认成本轮新回复。
        let ready = app.staticTexts.matching(NSPredicate(
            format: "label IN %@", ["发一条消息，体验本机模拟回复", "仅在本机模拟收发"]
        )).firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 10))
        let send = app.buttons["send"]
        XCTAssertGreaterThan(input.frame.width, send.frame.width)
        XCTAssertGreaterThanOrEqual(input.frame.height, 44)
        let token = "trial" + UUID().uuidString.prefix(8).lowercased()
        let incoming = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH 'in.'"))
        let previous = incoming.allElementsBoundByIndex.map(\.identifier)
        input.tap()
        input.typeText(token)
        send.tap()
        let outgoing = app.cells.matching(NSPredicate(format: "label CONTAINS %@", token))
        XCTAssertTrue(outgoing.firstMatch.waitForExistence(timeout: 6))
        let sent = outgoing.firstMatch.identifier
        XCTAssertTrue(sent.hasPrefix("out."))
        let reply = incoming.matching(NSPredicate(format: "NOT (identifier IN %@)", previous))
        XCTAssertTrue(reply.firstMatch.waitForExistence(timeout: 8))
        let received = reply.firstMatch.identifier
        app.terminate()
        app.launch()
        XCTAssertTrue(app.cells[received].waitForExistence(timeout: 8))
        XCTAssertEqual(outgoing.count, 1)
        XCTAssertEqual(outgoing.firstMatch.identifier, sent)
        XCTAssertEqual(app.cells.matching(identifier: received).count, 1)
    }
}

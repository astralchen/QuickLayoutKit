#if targetEnvironment(simulator)
import XCTest

final class ChatLaunchBenchmarkUITests: XCTestCase {
    /// 进程每轮终止重启，复用同一份已准备好的数据库，不假定系统文件缓存已清空。
    @MainActor func testLaunchToEditableChat() throws {
        guard let id = ProcessInfo.processInfo.environment["QLK_CHAT_LAUNCH_FIXTURE"],
              UUID(uuidString: id) != nil else { throw XCTSkip("请通过性能脚本准备测试库") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["QLK_CHAT_LAUNCH_ACCOUNT"] = id
        let prefix = "chat.benchmark."
        for round in 1...3 {
            let start = ProcessInfo.processInfo.systemUptime
            app.launch()
            let editor = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 30))
            let marks = editor.identifier.dropFirst(prefix.count).split(separator: ",").compactMap { Double($0) }
            XCTAssertEqual(marks.count, 4)
            let points = [start] + marks
            let durations = zip(points, marks).map { ($1 - $0) * 1_000 }
            XCTAssertTrue(durations.allSatisfy { $0 >= 0 })
            XCTAssertTrue(editor.isHittable)
            editor.tap()
            editor.typeText("x")
            XCTAssertEqual(editor.value as? String, "x")
            editor.typeText(XCUIKeyboardKey.delete.rawValue)
            XCTAssertEqual(editor.value as? String ?? "", "")
            print("P1-E 冷启动第\(round)轮毫秒（启动至场景、目录、详情数据、呈现可编辑、合计）", durations + [durations.reduce(0,+)])
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
        }
    }
}
#endif

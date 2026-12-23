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
            guard marks.count == 8, marks.allSatisfy({ $0.isFinite }) else {
                XCTFail("启动计时标记缺失或无效")
                return
            }
            let points = [start] + marks.dropLast()
            let intervals = zip(points, points.dropFirst()).map { ($1 - $0) * 1_000 }
            XCTAssertTrue(intervals.allSatisfy { $0 >= 0 })
            let durations = [intervals.prefix(3).reduce(0, +), intervals[3],
                             intervals[4] + intervals[5], intervals[6]]
            print("H6 启动分段毫秒（至应用回调、至连接场景、建窗、目录、选择、等消息、呈现）", intervals)
            print("H6 账号就绪相对建窗完成毫秒", (marks[7] - marks[2]) * 1_000)
            // 以首次应用回调为界。账号准备与建窗重叠，不能再次计入总时长。
            let afterLaunch = (marks[6] - marks[0]) * 1_000
            let total = (marks[6] - start) * 1_000
            XCTAssertEqual(intervals[0] + afterLaunch, total, accuracy: 0.01)
            print("P3-J4 启动第\(round)轮毫秒（首个回调前、回调至可编辑、合计）", [intervals[0], afterLaunch, total])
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

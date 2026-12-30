@testable import ChatCore
@testable import ChatMock
@testable import ChatRuntime
@testable import ChatStorage
#if targetEnvironment(simulator)
import GRDB
import Testing
import UIKit
@testable import Demo

/// 性能脚本显式启用，所有账号和文件均在临时目录。各轮共用进程，观察热缓存与释放后的占用。
extension ChatScaleTests {
    @MainActor private func waitFor(_ description: String, _ ready: () -> Bool) async throws {
        let deadline = CACurrentMediaTime() + 5
        while !ready() && CACurrentMediaTime() < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        let completed = ready()
        try #require(completed, "\(description)")
    }

    private func p95(_ samples: [Double]) -> Double {
        samples.sorted()[Int(ceil(Double(samples.count) * 0.95)) - 1]
    }

    /// 输入只计同步编辑，发送等到输入栏清空并且消息在真实窗口中可见，不把后台确认当成显示时刻。
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_PERFORMANCE"] == "1"))
    func repeatedConversation() async throws {
        guard #available(iOS 26, *) else { Issue.record("需要 iOS 26"); return }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let transport = try MockIMProvider(autoReply: false, delay: { _ in })
        let environment = ChatSession(fixture: "editor", root: root, transport: transport)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKeyAndVisible()
            await environment.close(after: [])
            try? FileManager.default.removeItem(at: root)
        }
        let service = try await environment.service.value
        _ = try await service.send((0..<40).map { .text("初始消息\($0)") }, to: ChatContact.alex.rawValue)
        try await service.drain()
        var edits: [Double] = [], sends: [Double] = [], opens: [Double] = []
        var memory = [try chatFootprintMiB()]
        for round in 1...20 {
            weak var released: ChatViewController?
            weak var observation: ChatTimelineBinding?
            do {
                let start = CACurrentMediaTime()
                let page = ChatViewController(contact: .alex, environment: environment)
                released = page
                observation = page.databaseTimeline
                window.rootViewController = page
                window.makeKeyAndVisible()
                try await waitFor("会话首屏与草稿恢复") {
                    !page.isRestoringDraft && page.viewModel.messages.count == 38 &&
                        page.conversationView.initialPresentation.isPresented
                }
                opens.append((CACurrentMediaTime() - start) * 1_000)
                let pieces = ["连续输入", "abc", " مرحبا", "\u{1F642}", "第\(round)轮"]
                for text in pieces {
                    let began = CACurrentMediaTime()
                    page.composerView.insertContents([.text(text)])
                    edits.append((CACurrentMediaTime() - began) * 1_000)
                }
                let body = pieces.joined()
                try #require(page.composerView.textView.text == body)
                let began = CACurrentMediaTime()
                page.composerView.sendButtonDidTap()
                try await waitFor("发送后文本清空且末条可见") {
                    guard let last = page.viewModel.messages.last, last.content == .userText(body) else { return false }
                    return !page.submittingToDatabase && page.composerView.textView.text.isEmpty &&
                        page.conversationView.isMessageVisible(last.id)
                }
                sends.append((CACurrentMediaTime() - began) * 1_000)
                try await service.drain()
                page.endConversation()
                await page.draftCoordinator?.operation?.value
                window.rootViewController = nil
            }
            try await waitFor("离开后释放控制器和时间线订阅") { released == nil && observation == nil }
            if round.isMultiple(of: 5) { memory.append(try chatFootprintMiB()) }
        }
        try await service.repository.database.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE send_status=2") == 60)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM draft") == 0)
        }
        print("H5 交互 P95 毫秒（进入 20 次、输入 100 次、发送 20 次）", [p95(opens), p95(edits), p95(sends)])
        print("H5 会话物理占用 MiB（起点、每五轮）", memory)
    }

    /// 复用同一预览页，逐轮检查原图释放与缩略图缓存。
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_PERFORMANCE"] == "1"))
    func previewResources() async throws {
        guard #available(iOS 26, *) else { Issue.record("需要 iOS 26"); return }
        let bundle = try #require(Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
        let original = bundle.appendingPathComponent("benchmark-large.jpg")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let thumb = root.appendingPathComponent("thumb.jpg")
        _ = try await MediaImportProcessor.makeMetadata(originalURL: original, thumbnailURL: thumb, isVideo: false)
        let loader = MediaImageLoader()
        let view = AttachmentPreviewPage(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        var memory = [try chatFootprintMiB()]
        var thumbTimes: [Double] = [], originalTimes: [Double] = []
        for round in 1...20 {
            let start = CACurrentMediaTime()
            view.configure(.init(id: UUID(), url: original, thumbnailURL: thumb, title: "", kind: .image), imageLoader: loader)
            view.layoutIfNeeded()
            try await waitFor("加载缩略图") { view.imageView.image != nil }
            let ready = CACurrentMediaTime()
            thumbTimes.append((ready - start) * 1_000)
            #expect(!view.hasOriginalImage)
            view.setOriginalActive(true)
            try await waitFor("解码原图") { view.hasOriginalImage }
            originalTimes.append((CACurrentMediaTime() - ready) * 1_000)
            try #require(view.imageView.image != nil)
            let released = { [weak image = view.imageView.image] in image == nil }
            view.suspendImages()
            #expect(!view.hasOriginalImage && view.imageView.image == nil)
            view.reset()
            try await waitFor("离屏后释放原图", released)
            if round.isMultiple(of: 5) { memory.append(try chatFootprintMiB()) }
        }
        let cost = loader.cachedCost
        loader.invalidate(url: thumb)
        #expect(loader.cachedCost == 0)
        print("H5 预览 20 次 P95 毫秒（缩略图、原图）", [p95(thumbTimes), p95(originalTimes)])
        print("H5 预览物理占用 MiB（起点、每五轮）", memory, "缩略图失效前后字节", cost, loader.cachedCost)
    }

    /// 每轮切换账号并重新打开主库。交替在线发送和断网入队，模拟端日志跨登录保留。
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_PERFORMANCE"] == "1"))
    func accountEndurance() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let session = FixtureAccountSession(root: root)
        defer {
            await session.logout()
            try? FileManager.default.removeItem(at: root)
        }
        let started = CACurrentMediaTime()
        let id = ChatContact.alex.rawValue
        var memory = [try chatFootprintMiB()]
        let sustained = ProcessInfo.processInfo.environment["QLK_CHAT_SOAK"] == "1"
        let accounts = ["甲", "乙"]
        for round in 0..<40 {
            weak var oldService: ChatService?
            weak var oldPool: DatabasePool?
            do {
                let account = accounts[round % 2]
                let log = root.appendingPathComponent(account + ".db")
                let server = try MockIMProvider(logURL: log, autoReply: false, delay: { _ in })
                let environment = try await session.login(account: account, transport: server)
                let service = try await environment.service.value
                oldService = service
                oldPool = service.repository.database.pool
                let offline = (round / 2).isMultiple(of: 2)
                if offline { await service.disconnect() }
                let prefix = "\(account)-\(round)-"
                let outgoing = (0..<25).map { IMBody.text(prefix + "发送\($0)") }
                _ = try await service.send(outgoing, to: id)
                if offline { try await service.reconnect() }
                try await service.drain()
                for index in 0..<25 {
                    // 持续验证按间隔接收并逐条同步，快速验证则在本批到齐后统一拉取。
                    if sustained { try await Task.sleep(for: .milliseconds(600)) }
                    let client = prefix + "收到\(index)"
                    _ = try await server.send(.init(conversation: id, sender: id, clientID: client,
                                                   body: .text(client), time: Int64(round * 25 + index)))
                    if sustained { try await service.synchronize() }
                }
                try await service.synchronize()
                try await service.synchronize()
                let expected = (round / 2 + 1) * 50
                try await service.repository.database.pool.read { db throws in
                    #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message") == expected)
                    #expect(try Int.fetchOne(db, sql: "SELECT count(DISTINCT server_msg_id) FROM message") == expected)
                    #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_text WHERE text LIKE ?",
                                             arguments: [account + "-%"]) == expected)
                    #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
                }
                await session.logout()
            }
            try await waitFor("注销后释放服务和数据库连接池") { oldService == nil && oldPool == nil }
            if (round + 1).isMultiple(of: 10) {
                memory.append(try chatFootprintMiB())
                print("H5 完成账号轮数、持续模式", round + 1, sustained)
            }
        }
        for account in accounts {
            let database = try ChatDatabase(account: account, root: root)
            try await database.pool.read { db throws in
                #expect(try String.fetchAll(db, sql: "PRAGMA integrity_check") == ["ok"])
                try db.checkForeignKeys()
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message") == 1000)
            }
            try database.pool.close()
        }
        print("H5 账号 40 轮收发 2000 条总秒数", CACurrentMediaTime() - started)
        print("H5 账号物理占用 MiB（起点、每十轮）", memory)
    }
}
#endif

@testable import ChatCore
@testable import ChatMock
@testable import ChatRuntime
@testable import ChatStorage
#if targetEnvironment(simulator)
import GRDB
import Testing
import UIKit
@testable import Demo

// 采样宿主进程的物理占用，包括 SQLite 页缓存、UIKit 与测试框架，不能当作气泡对象的净占用。
func chatFootprintMiB() throws -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    try #require(result == KERN_SUCCESS)
    return info.phys_footprint / 1_048_576
}

/// 独立十万行样本。先逐页核对每个序号，再用同一数据库实际渲染三个位置。
@Suite(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_SCALE"] == "1"), .serialized)
struct ChatDeepPagingTests {
    @MainActor @Test func traverseAndKeepReadingPosition() async throws {
        guard #available(iOS 26, *) else { Issue.record("需要 iOS 26"); return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ChatDatabase(account: "deep", root: root)
        let repo = ChatMessageRepository(database: database)
        try await database.pool.write { db in
            try ChatMessageRepository.ensureConversation(db, account: "deep", id: "a", time: 1)
            try db.execute(sql: """
                WITH RECURSIVE series(n) AS (VALUES(1) UNION ALL SELECT n+1 FROM series WHERE n<100000)
                INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,
                                    local_time,seq,sort_bucket,sort_seq)
                SELECT 'item-'||n,'a','a',1,2,2,n,n,0,n FROM series;
                INSERT INTO message_text(message_id,text)
                SELECT message_id, CASE WHEN seq%3=0 THEN '换行'||char(10)||seq ELSE '文本'||seq END FROM message;
                """)
            try ChatMessageRepository.refresh(db, conversation: "a")
        }
        var memory = [try chatFootprintMiB()]
        let start = CACurrentMediaTime()
        var row = 100_000
        var cursor: ChatTimeline.Cursor?
        var times: [Double] = []
        repeat {
            let begin = CACurrentMediaTime()
            let page = try await repo.page("a", before: cursor, limit: 20)
            times.append((CACurrentMediaTime() - begin) * 1_000)
            let expected = Array((row - 19)...row)
            guard page.messages.map(\.id) == expected else { Issue.record("游标分页发生漏行或重叠，期望末条 \(row)"); return }
            if times.count.isMultiple(of: 1000) { memory.append(try chatFootprintMiB()) }
            row -= 20
            cursor = page.older
        } while cursor != nil && row > 0
        try #require(row == 0 && cursor == nil && times.count == 5_000)
        print("P1-E 深分页 5000 页总秒数、20 条 P95 毫秒", CACurrentMediaTime() - start, times.sorted()[4749])
        #expect(times.sorted()[4749] <= 30)

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for end in [100_000, 50_000, 250] {
            let before: ChatTimeline.Cursor? = end == 100_000 ? nil : .init(bucket: 0, sequence: Int64(end + 1), row: Int64(end + 1))
            var stream = repo.timeline("a", limit: ChatTimeline.capacity, before: before).makeAsyncIterator()
            let currentValue = try await stream.next()
            let current = try #require(currentValue)
            try #require(current.messages.map(\.id) == Array((end - 237)...end))
            let boundary = try #require(current.earlierBound)
            var next = repo.timeline("a", limit: ChatTimeline.capacity, before: boundary).makeAsyncIterator()
            let earlierValue = try await next.next()
            let earlier = try #require(earlierValue)
            try #require(earlier.messages.map(\.id) == Array(max(1, end - 257)...(end - 20)))
            #expect((earlier.older == nil) == (end == 250))
            #expect(earlier.laterBound == before)
            var back = repo.timeline("a", limit: ChatTimeline.capacity, before: earlier.laterBound).makeAsyncIterator()
            let restored = try await back.next()
            #expect(restored?.messages == current.messages)
            try await verifyAnchor(scene, current, earlier)
            memory.append(try chatFootprintMiB())
        }
        print("P1-E 深分页进程物理占用 MiB（起点、每千页、三处渲染后）", memory)
    }


    /// 详情订阅超过容量后必须能返回最新一页，期间到达的消息只更新提醒。
    @MainActor @Test func moveBackWhileReceivingAndSend() async throws {
        guard #available(iOS 26, *) else { Issue.record("需要 iOS 26"); return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = try MockIMProvider(autoReply: false, sequenceFloor: [ChatContact.alex.rawValue: 301])
        let environment = ChatSession(fixture: "deep", root: root, transport: transport)
        let service = try await environment.service.value
        let repo = service.repository
        // 观察任务取消后仍可能短暂持有连接，先关闭独立测试池再移除临时目录。
        defer { try? repo.database.pool.close() }
        let id = ChatContact.alex.rawValue
        func received(_ n: Int) -> IMEnvelope {
            let request = IMSendRequest(conversation: id, sender: id, clientID: "c-\(n)", body: .text("消息 \(n)"), time: Int64(n))
            return .init(request: request, serverID: "s-\(n)", sequence: Int64(n), time: request.time)
        }
        try await repo.merge((1...300).map(received))
        let model = ChatViewModel()
        let binding = ChatTimelineBinding(model: model, environment: environment, conversation: id)
        defer { binding.stopObserving() }
        var notifications = 0
        binding.activityOutsideWindow = { notifications += 1 }
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<200 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            let satisfied = condition()
            try #require(satisfied)
        }
        binding.observe()
        try await wait { model.messages.count == 38 }
        for step in 1...12 {
            binding.observe(loadingEarlier: true)
            try await wait { model.historyState == .idle }
            let low = 300 - 38 - step * 20 + 1
            let high = min(low + ChatTimeline.capacity - 1, 300)
            try #require(model.messages.map(\.id) == Array(low...high))
        }
        try #require(binding.hasLaterMessages)
        let history = model.messages
        try await repo.merge([received(301)])
        try await wait { notifications == 1 }
        #expect(model.messages == history)
        binding.loadLater()
        try await wait { model.messages.last?.id == 280 }
        binding.loadLater(jumpToLatest: true)
        try await wait { model.messages.last?.id == 301 && !binding.hasLaterMessages }
        binding.observe(loadingEarlier: true)
        try await wait { binding.hasLaterMessages }
        try await binding.submit([.userText("主动跳转")]).value
        try await wait { !binding.hasLaterMessages && model.messages.contains { $0.content == .userText("主动跳转") } }
        #expect(model.messages.count == ChatTimeline.capacity)
        binding.stopObserving()
        await service.stop()
    }

    @available(iOS 26, *)
    @MainActor private func verifyAnchor(_ scene: UIWindowScene, _ page: ChatTimeline, _ earlier: ChatTimeline) async throws {
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        let view = ConversationView(frame: window.bounds)
        host.view = view
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        let model = ChatViewModel()
        model.messages = page.messages
        model.historyState = .idle
        model.state = model.makeState()
        let list = view.collectionView
        model.bind { state, reason in view.render(state, reason: reason) }
        for _ in 0..<200 where !view.initialPresentation.isPresented { try await Task.sleep(for: .milliseconds(20)) }
        try #require(view.initialPresentation.isPresented)
        view.scrollViewWillBeginDragging(list)
        list.scrollToItem(at: IndexPath(item: 12, section: 0), at: .top, animated: false)
        list.layoutIfNeeded()
        let id = try #require(view.readingMessageID)
        func position() throws -> CGFloat {
            let index = try #require(model.state.timeline.firstIndex { $0.id == .message(id) })
            let attributes = try #require(list.layoutAttributesForItem(at: IndexPath(item: index, section: 0)))
            return attributes.frame.minY - list.contentOffset.y
        }
        let original = try position()
        for target in [earlier, page] {
            let begin = CACurrentMediaTime()
            model.messages = target.messages
            model.historyState = target.older == nil ? .exhausted : .idle
            model.publish(reason: .olderHistoryLoaded)
            var offsets: [CGFloat] = []
            let probe = ChatInitialFrameProbe {
                if let y = try? position() { offsets.append(abs(y - original)) }
            }
            probe.start()
            defer { probe.stop() }
            for _ in 0..<100 where offsets.count < 5 { try await Task.sleep(for: .milliseconds(10)) }
            try #require(offsets.count >= 5)
            let drift = try #require(offsets.max())
            print("P1-E 页面末条、五帧观察毫秒、最大偏移点", target.messages.last?.id ?? 0, (CACurrentMediaTime() - begin) * 1_000, drift)
            #expect(drift < 2)
            #expect(view.isMessageVisible(id))
        }
    }
}
#endif

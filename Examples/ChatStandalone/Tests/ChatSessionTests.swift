import ChatCore
import ChatMock
import ChatRuntime
import Foundation
import Testing

/// 普通宿主测试。只导入可选产品，无权访问数据库、模拟端实现或包内服务。
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ChatSessionTests {
    private let backend = LocalChatMock.backend(autoReply: false)

    @Test func accountLeaseAndObservers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = ChatSession(account: "alice", root: root, backend: backend)
        try await session.ready()
        await #expect(throws: ChatClientError.accountInUse) {
            try await ChatClient.open(account: "alice", root: root, backend: backend)
        }
        await #expect(throws: ChatClientError.invalidInput) {
            try await session.observeTimeline("alice")
        }
        let source = try await session.observeInbox(conversations: ["bob"])
        var first = source.makeAsyncIterator()
        let initial = try await first.next()
        #expect(initial == [])
        // 两路都已收到首帧，避免在第二路注册前取消而漏掉共享观察被误停的问题。
        let (registered, signal) = AsyncStream<Void>.makeStream()
        let second = Task {
            defer { signal.finish() }
            var iterator = source.makeAsyncIterator()
            #expect(try await iterator.next() == [])
            signal.yield(())
            return try await iterator.next()
        }
        var registration = registered.makeAsyncIterator()
        try #require(await registration.next() != nil)
        second.cancel()
        _ = await second.result
        let editor = ChatDraftEditor(environment: session)
        try await editor.save(.init(conversationID: "bob", segments: [.text("待发送")])).value
        let update = try await first.next()
        #expect(update?.first?.draft?.segments == [.text("待发送")])
        await session.close()
        #expect(try await first.next() == nil)
        var deferred = source.makeAsyncIterator()
        #expect(try await deferred.next() == nil)
        await #expect(throws: ChatClientError.closed) {
            try await session.search("待发送", in: "bob")
        }
        let reopened = try await ChatClient.open(account: "alice", root: root, backend: backend)
        await reopened.close()
    }

    @Test func timelineAndSearch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        // 非法首批联系人不能占用初始化标记。关闭后应能在原目录正确初始化。
        for (contacts, visible) in [([" "], [" "]), (["é"], ["e\u{301}"]), (["bob"], ["bob", "bob"])] {
            let invalid = ChatSession(account: "alice", root: root, backend: backend, contacts: contacts, visible: visible)
            await #expect(throws: ChatClientError.invalidInput) { try await invalid.ready() }
            await invalid.close()
        }
        let session = ChatSession(account: "alice", root: root, backend: backend, contacts: ["bob"], visible: ["bob"]) { _ in
            let entries = (1...5).map { MessageHistoryEntry(direction: .incoming, content: .userText("样本\($0)")) }
            return ChatSeed(history: entries, times: [1000, 2000, 3000, 4000, 5000], markRead: false)
        }
        defer { await session.close() }
        let row = try #require(try await session.inboxRow("bob"))
        #expect(row.unread == 5)
        var latest = try await session.observeTimeline("bob", limit: 2).makeAsyncIterator()
        let page = try #require(try await latest.next())
        #expect(page.messages.map(\.content) == [.userText("样本4"), .userText("样本5")])
        let cursor = try #require(page.older)
        var previous = try await session.observeTimeline("bob", limit: 2, before: cursor).makeAsyncIterator()
        let earlier = try #require(try await previous.next())
        #expect(earlier.messages.map(\.content) == [.userText("样本2"), .userText("样本3")])
        #expect(Set(earlier.messageIDs + page.messageIDs).count == 4)
        let anchor = try #require(earlier.messages.first?.id)
        let restored = try await session.page("bob", keeping: anchor, limit: 3, expectedDeletionRevision: row.deletionRevision)
        #expect(restored.messages.contains { $0.id == anchor })
        let hits = try await session.search("样本2", in: "bob")
        #expect(hits == [Int64(anchor)])
        let context = try await session.context(Int64(anchor), in: "bob")
        #expect(context.contains { $0.id == anchor })
        try await session.markRead("bob", through: try #require(page.messages.last?.id))
        #expect(try await session.inboxRow("bob")?.unread == 0)
        try await session.delete(in: "bob", localID: anchor, expectedDeletionRevision: row.deletionRevision)
        #expect(try await session.search("样本2", in: "bob").isEmpty)
        #expect(try await session.context(Int64(anchor), in: "bob").isEmpty)
    }

    @Test func draftConflictAndMedia() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = ChatSession(account: "alice", root: root, backend: backend)
        try await session.ready()
        let a = ChatDraftEditor(environment: session)
        let b = ChatDraftEditor(environment: session)
        let file = root.appendingPathComponent("录音.m4a")
        try Data([1, 2, 3]).write(to: file)
        let value = ChatDraftSnapshot(conversationID: "bob", audio: .init(fileURL: file, duration: 1, waveform: []))
        try await a.save(value).value
        try FileManager.default.removeItem(at: file)
        await #expect(throws: ChatClientError.identityConflict) {
            try await b.remove(conversationID: "bob").value
        }
        #expect(b.conflictingRevision == 1)
        let loaded = try await b.load(conversationID: "bob", into: root.appendingPathComponent("恢复")).value
        let audio = try #require(loaded.snapshot?.audio)
        #expect(try Data(contentsOf: audio.fileURL) == Data([1, 2, 3]))
        await #expect(throws: ChatClientError.invalidInput) { try await b.remove(conversationID: "other").value }
        try await b.submit([.attachment(.audio(audio))], to: "bob").value
        let row = try #require(try await session.inboxRow("bob"))
        #expect(row.draft == nil)
        guard case let .attachment(.audio(stored)) = row.last?.content else {
            Issue.record("附件没有进入摘要")
            return
        }
        #expect(try Data(contentsOf: stored.fileURL) == Data([1, 2, 3]))
        let final = a.load(conversationID: "bob", into: root.appendingPathComponent("重新读取"))
        await session.close()
        #expect(try await final.value.snapshot == nil)
        await #expect(throws: ChatClientError.closed) { try await a.save(value).value }
    }

    @Test func settingsAndRecreation() async throws {
        guard #available(iOS 16, *) else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = ChatSession(account: "alice", root: root, backend: backend, contacts: ["bob"], visible: ["bob"])
        defer { await session.close() }
        let original = try #require(try await session.inboxRow("bob"))
        let store = ChatWallpapers(session: session)
        let photo = try store.storePhoto(Data([7]))
        let image = try #require(store.photoURL(photo))
        let change = session.enqueueSettings(for: "bob", after: nil, deletionRevision: original.deletionRevision,
            preferences: .init(alias: "小白", pinned: true, wallpaper: photo), unread: nil, createdPhoto: true) { _, failed in
                #expect(!failed)
            }
        await change.task.value
        let saved = try #require(try await session.inboxRow("bob"))
        #expect(saved.preferences.pinned && saved.preferences.alias == "小白")
        try await session.delete(in: "bob", localID: nil, expectedDeletionRevision: original.deletionRevision)
        #expect(FileManager.default.fileExists(atPath: image.path))
        await session.enqueueDeletion(in: "bob", after: nil, deletionRevision: original.deletionRevision) {
            Issue.record("删除会话失败")
        }.value
        #expect(!FileManager.default.fileExists(atPath: image.path))
        let newEditor = ChatDraftEditor(environment: session)
        _ = try await newEditor.load(conversationID: "bob", into: root.appendingPathComponent("重建")).value
        try await newEditor.save(.init(conversationID: "bob", segments: [.text("新会话")])).value
        let replacement = try #require(try await session.inboxRow("bob"))
        #expect(replacement.deletionRevision != original.deletionRevision)
        let stale = session.enqueueSettings(for: "bob", after: nil, deletionRevision: original.deletionRevision,
            preferences: .init(alias: "过期"), unread: nil, createdPhoto: false) { _, failed in
                #expect(failed)
            }
        await stale.task.value
        let after = try #require(try await session.inboxRow("bob"))
        #expect(after.preferences.alias != "过期")
        #expect(after.draft?.segments == [.text("新会话")])
    }
}

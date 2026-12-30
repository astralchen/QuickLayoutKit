import ChatRuntime
import ChatMock
import Foundation
import GRDB
import Testing

// 本目标中未限定模块的数据库和仓储均来自 Demo 原件。新版仅经过公开客户端进入。
@Suite(.serialized)
struct RollbackTests {
    let account = "old-user"

    @available(iOS 16, *) @MainActor private func seed(_ root: URL) async throws -> [String] {
        let store = try ChatDatabase(account: account, root: root)
        defer { try? store.pool.close() }
        let repo = ChatMessageRepository(database: store)
        let mock = try MockIMProvider(logURL: store.directory.appendingPathComponent("mock.db"), autoReply: false, delay: { _ in })
        await mock.connect()
        let incoming = try await mock.send(.init(conversation: "peer", sender: "peer", clientID: "in", body: .text("旧未读"), time: 1000))
        let outgoing = try await mock.send(.init(conversation: "peer", sender: account, clientID: "out", body: .text("旧回执"), time: 2000))
        try await repo.merge([incoming, outgoing], cursor: "2")
        try await repo.receipt(conversation: "peer", clientID: "out", read: true)
        await mock.disconnect()
        let drafts = ChatDraftRepository(database: store)
        let src = root.appendingPathComponent("voice.m4a")
        try Data([1, 2, 3]).write(to: src)
        let audio = AudioAttachment(fileURL: src, duration: 1, waveform: [])
        // 已发送的媒体与草稿各自持有文件引用，删除导入源后只能靠库内相对路径恢复。
        try await ChatMediaStorage(database: store).prepare([.attachment(.audio(audio))]) { bodies in
            let body = try #require(bodies.first)
            try await repo.insertSamples([.init(direction: .incoming, body: body, time: 3000)], in: "media", markRead: true)
        }
        let rev = try await drafts.save(.init(conversationID: "peer", audio: audio), expected: 0)
        try #require(rev == 1)
        try FileManager.default.removeItem(at: src)
        let wallpaper = ChatWallpaperStore(photoDirectory: store.directory.appendingPathComponent("Wallpapers"))
        let photo = try wallpaper.storePhoto(Data([7, 8, 9]))
        try await repo.update("peer", preferences: .init(wallpaper: photo), manualUnread: nil)
        try await repo.enqueue([.text("旧待发")], to: "peer", lastClientID: "queued")
        return try await store.pool.read { db in
            try #require(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 1)
            return try String.fetchAll(db, sql: "SELECT message_id FROM message WHERE conversation_id='peer' ORDER BY local_id")
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["Local", "Sessions", "Providers"])
    func rollback(path: String) async throws {
        guard #available(iOS 16, *) else { Issue.record("演练需要 iOS 16 及以上版本"); return }
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: base) }
        let sessions = base.appendingPathComponent("Chat/Sessions")
        let root = path == "Providers" ? ChatDatabase.directory(for: "mock-scope", root: sessions.appendingPathComponent("Providers")) : base.appendingPathComponent("Chat/" + path)
        let folder = ChatDatabase.directory(for: account, root: root)
        let ids = try await seed(root)
        try #require(ids.count == 3)
        try fm.copyItem(at: folder, to: base.appendingPathComponent("backup"))
        let backend = LocalChatMock.backend(autoReply: false)
        let client = try await ChatClient.open(account: account, root: root, backend: backend)
        defer { await client.close() }
        let next = try await client.send(text: "新版新增", to: "peer")
        var done = false
        for try await page in try await client.messages(in: "peer") {
            guard page.count == 4, page.allSatisfy({ $0.delivery != .sending }) else { continue }
            #expect(page.map(\.id) == ids + [next])
            #expect(page.map(\.content) == [.text("旧未读"), .text("旧回执"), .text("旧待发"), .text("新版新增")])
            #expect(page[1].delivery == .read)
            done = true
            break
        }
        try #require(done)
        await client.close()
        // 再开一次让模拟日志补齐离线期间的确认和增量水位。
        let reopened = try await ChatClient.open(account: account, root: root, backend: backend)
        await reopened.close()
        // 旧版回读会连续借用 GRDB 读连接。让整个校验任务与读池的默认优先级一致，
        // 避免默认优先级的任务归还连接时，下一次用户发起的读取等待它释放。
        try await Task(priority: .userInitiated) {
            try await verify(root, expected: ids + [next])
        }.value
    }

    @available(iOS 16, *) @MainActor private func verify(_ root: URL, expected: [String]) async throws {
        let store = try ChatDatabase(account: account, root: root)
        defer { try? store.pool.close() }
        let repo = ChatMessageRepository(database: store)
        let page = try await repo.page("peer")
        try #require(page.messages.count == 4)
        #expect(page.messages.map(\.content) == [.userText("旧未读"), .userText("旧回执"), .userText("旧待发"), .userText("新版新增")])
        #expect(page.messages[1].deliveryState == .read)
        let row = try #require(try await repo.inboxRow("peer"))
        #expect(row.unread == 1)
        let wallpaper = ChatWallpaperStore(photoDirectory: store.directory.appendingPathComponent("Wallpapers"))
        let photo = try #require(wallpaper.photoURL(row.preferences.wallpaper))
        #expect(try Data(contentsOf: photo) == Data([7, 8, 9]))
        let drafts = ChatDraftRepository(database: store)
        let (draft, revision) = try await drafts.load("peer", into: root.appendingPathComponent("restore"))
        let audio = try #require(draft.snapshot?.audio)
        #expect(revision == 1 && !draft.hasMissingAttachments)
        #expect(try Data(contentsOf: audio.fileURL) == Data([1, 2, 3]))
        try await store.pool.read { db in
            #expect(try String.fetchAll(db, sql: "SELECT message_id FROM message WHERE conversation_id='peer' ORDER BY local_id") == expected)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE conversation_id='peer' AND send_status=2") == 4)
            #expect(try Int.fetchOne(db, sql: "PRAGMA user_version") == 5)
            #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
            try db.checkForeignKeys()
        }
        #expect(try await repo.messageCursor() == "4")
        #expect(try await repo.receiptCursor() == "3")
        let mock = try MockIMProvider(logURL: store.directory.appendingPathComponent("mock.db"), autoReply: false)
        await mock.connect()
        let batch = try await mock.changes(after: nil, limit: 20)
        #expect(batch.messages.count == 4)
        #expect(batch.messages.filter { $0.request.clientID == "queued" }.count == 1)
        #expect(batch.messages.last?.request.body == .text("新版新增"))
        await mock.disconnect()
        let index = ChatSearchIndex(database: store)
        defer { await index.close() }
        let mediaPage = try await repo.page("media")
        guard case let .attachment(.audio(saved)) = mediaPage.messages.first?.content else {
            Issue.record("媒体消息丢失")
            return
        }
        #expect(try Data(contentsOf: saved.fileURL) == Data([1, 2, 3]))
        let name = saved.fileURL.lastPathComponent
        #expect(try await index.resources(at: name) == [name])
        let hits = try await index.matching("新版新增", conversation: "peer")
        #expect(hits.count == 1)
    }

    // 拒绝异常主库时核实旧业务表、版本、账号和模拟日志，不能只断言抛错。
    @Test(arguments: [0, 99, 5])
    func preserveRejected(version: Int) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let old = try ChatDatabase(account: account, root: root)
        try await old.pool.write { db in
            try db.execute(sql: "CREATE TABLE sentinel(value TEXT); INSERT INTO sentinel VALUES('保留')")
            if version == 5 { try db.execute(sql: "UPDATE user SET user_id='other'") }
            try db.execute(sql: "PRAGMA user_version=\(version)")
        }
        try old.pool.close()
        await #expect(throws: ChatClientError.storage) {
            let unexpected = try await ChatClient.open(account: account, root: root, backend: LocalChatMock.backend())
            await unexpected.close()
        }
        var config = Configuration()
        config.readonly = true
        let queue = try DatabaseQueue(path: old.directory.appendingPathComponent("Database/main.db").path, configuration: config)
        defer { try? queue.close() }
        try await queue.read { db throws in
            #expect(try Int.fetchOne(db, sql: "PRAGMA user_version") == version)
            #expect(try String.fetchOne(db, sql: "SELECT value FROM sentinel") == "保留")
            #expect(try String.fetchOne(db, sql: "SELECT user_id FROM user") == (version == 5 ? "other" : account))
        }
        #expect(!fm.fileExists(atPath: old.directory.appendingPathComponent("mock.db").path))
    }
}

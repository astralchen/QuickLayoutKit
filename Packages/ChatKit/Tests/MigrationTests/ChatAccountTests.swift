@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


/// 故意保留事件出口和未完成请求，模拟 SDK 在断开之后才交付结果。
private actor AccountProvider: IMProvider, IMAuthentication {
    nonisolated let capabilities: IMCapabilities = [.idempotentSend]
    nonisolated let events: AsyncStream<IMEvent>
    nonisolated let output: AsyncStream<IMEvent>.Continuation
    private(set) var connections = 0
    private(set) var disconnects = 0
    private(set) var logins: [String] = []
    private(set) var logouts = 0
    private var pending: CheckedContinuation<Void, Never>?
    private(set) var requests: [IMSendRequest] = []
    private(set) var sendCancelled = false

    private let delayConnection: Bool
    private(set) var connected = false

    init(delayConnection: Bool = false) {
        self.delayConnection = delayConnection
        (events, output) = AsyncStream.makeStream(of: IMEvent.self)
    }

    func login(account: String, credential: Data) throws {
        guard !credential.isEmpty else { throw IMFailure.rejected }
        logins.append(account)
    }
    private(set) var refreshes = 0
    private var holdRefresh = false
    private var failure: IMFailure?
    func configureRefresh(wait: Bool = false, error: IMFailure? = nil) {
        holdRefresh = wait
        failure = error
    }
    func refreshCredential() async throws {
        refreshes += 1
        if holdRefresh {
            holdRefresh = false
            await withCheckedContinuation { pending = $0 }
        }
        if let failure { throw failure }
    }
    func logout() { logouts += 1 }
    func connect() async {
        connections += 1
        if delayConnection { await withCheckedContinuation { pending = $0 } }
        connected = true
    }

    func disconnect() {
        disconnects += 1
        connected = false
    }
    func lookup(clientID: String) -> IMEnvelope? { nil }
    func changes(after cursor: String?, limit: Int) -> IMBatch { .init(messages: [], cursor: cursor) }

    func send(_ request: IMSendRequest) async -> IMEnvelope {
        requests.append(request)
        await withCheckedContinuation { pending = $0 }
        // 即使适配器忽略取消并返回成功，也要验证旧账号已经发出取消信号。
        sendCancelled = Task.isCancelled
        return IMEnvelope(request: request, serverID: "late", sequence: 1, time: request.time)
    }

    func release() {
        pending?.resume()
        pending = nil
    }
}

struct ChatAccountTests {
    /// 不经过 Demo 联系人预填，任意合法会话均能首发，重开后仍从同一份独立日志核对。
    @MainActor @Test func firstSendWithoutBootstrap() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession { account, _, _ in
            ChatSession(account: account, root: root, backend: .localMock(autoReply: false))
        }
        let environment = try await session.login(account: "empty")
        let service = try await environment.service.value
        let db = service.repository.database
        let contacts = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM contact") }
        #expect(contacts == 0)
        let ids = try await service.send([.text("空库首发")], to: "new-peer", lastClientID: "first")
        try await service.drain()
        #expect(ids.count == 1)
        #expect(FileManager.default.fileExists(atPath: db.directory.appendingPathComponent("mock.db").path))
        await session.logout()
        let next = try await session.login(account: "empty")
        let reopened = try await next.service.value
        let item = try await reopened.provider.lookup(clientID: "first")
        #expect(item?.sequence == 1)
        #expect(item?.request.conversation == "new-peer")
        let count = try await reopened.repository.database.pool.read {
            try Int.fetchOne($0, sql: "SELECT count(*) FROM message WHERE server_msg_id IS NOT NULL")
        }
        #expect(count == 1)
        await session.logout()
    }

    /// 用普通文件占住根路径，验证开库失败不会连接后台或占用下一次登录。
    @MainActor @Test func failedOpenAllowsNextLogin() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data([1]).write(to: root)
        let session = FixtureAccountSession(root: root)
        let provider = AccountProvider()
        await #expect(throws: (any Error).self) {
            try await session.login(account: "a", transport: provider, credential: Data([1]))
        }
        #expect(session.current == nil)
        #expect(await provider.logins.isEmpty)
        #expect(await provider.connections == 0)
        try FileManager.default.removeItem(at: root)
        let next = try await session.login(account: "a")
        #expect(session.current === next)
        await session.logout()
    }

    /// 第一位关闭者等窗口保存时，后来的关闭者不能抢先关闭连接池或提前返回。
    @MainActor @Test func concurrentCloseWaitsForAcceptedWrites() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = AccountProvider()
        let environment = ChatSession(fixture: "a", root: root, transport: provider, credential: Data([1]))
        let service = try await environment.service.value
        let (gate, release) = AsyncStream.makeStream(of: Void.self)
        var saved = false
        let save = Task {
            for await _ in gate {}
            let value = try? await service.repository.database.pool.read { try Int.fetchOne($0, sql: "SELECT 1") }
            #expect(value == 1)
            saved = true
        }
        let updates = await service.connectionUpdates()
        let first = Task { await environment.close(after: [save]) }
        for await state in updates where state == .stopped { break }
        let second = Task { await environment.close(after: []) }
        release.finish()
        await second.value
        #expect(saved)
        #expect(await provider.logouts == 1)
        #expect(await provider.disconnects == 1)
        await first.value
    }

    /// 同一账号并发续期只调用一次适配器。临时断网后仍可续期，明确拒绝才关闭账号。
    @MainActor @Test func refreshCoalescesAndDistinguishesRejection() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession(root: root)
        let adapter = AccountProvider()
        let environment = try await session.login(account: "a", transport: adapter, credential: Data([1]))
        let service = try await environment.service.value
        await adapter.configureRefresh(wait: true)
        let first = Task { try await session.refreshCredential() }
        for _ in 0..<500 where await adapter.refreshes == 0 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(await adapter.refreshes == 1)
        let second = Task { try await service.refreshCredential() }
        try await Task.sleep(for: .milliseconds(50))
        await adapter.release()
        try await first.value
        try await second.value
        #expect(await adapter.refreshes == 1)
        await adapter.configureRefresh(error: .offline)
        await #expect(throws: IMFailure.offline) { try await service.refreshCredential() }
        #expect(session.current === environment)
        await adapter.configureRefresh()
        try await session.refreshCredential()
        #expect(await adapter.connections == 1)
        await adapter.configureRefresh(error: .rejected)
        await #expect(throws: IMFailure.rejected) { try await service.refreshCredential() }
        for _ in 0..<500 where session.current != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(session.current == nil)
        await session.logout()
        #expect(await adapter.logouts == 1)
        #expect(await service.connection == .expired)
    }

    /// 模拟不响应取消的 SDK，切换账号后旧刷新成功或失败都不能影响新窗口。
    @MainActor @Test(arguments: [false, true]) func staleRefreshCannotAffectNewLogin(rejected: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession(root: root)
        let adapter = AccountProvider()
        await adapter.configureRefresh(wait: true, error: rejected ? .rejected : nil)
        try await session.login(account: "a", transport: adapter, credential: Data([1]))
        let refresh = Task { try await session.refreshCredential() }
        for _ in 0..<500 where await adapter.refreshes == 0 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(await adapter.refreshes == 1)
        let next = try await session.login(account: "b")
        await adapter.release()
        await #expect(throws: CancellationError.self) { try await refresh.value }
        #expect(session.current === next)
        #expect(await adapter.logouts == 1)
        let service = try await next.service.value
        await #expect(throws: IMFailure.unsupported) { try await service.refreshCredential() }
        await session.logout()
    }

    /// 在第一次登录仍等待网络时切到另一账号。旧连接迟到后不能接管当前窗口。
    @MainActor @Test func delayedConnectCannotRestorePreviousAccount() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession(root: root)
        let delayed = AccountProvider(delayConnection: true)
        let login = Task { try await session.login(account: "a", transport: delayed, credential: Data([1])) }
        for _ in 0..<500 where await delayed.connections == 0 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(await delayed.connections == 1)
        let b = try await session.login(account: "b")
        await delayed.release()
        do {
            _ = try await login.value
            Issue.record("旧登录不应成功")
        } catch is CancellationError {}
        #expect(session.current === b)
        #expect(await delayed.connected == false)
        #expect(await delayed.logouts == 1)
        await session.logout()
    }

    /// 过期和主动退出都撤销本次登录，重复登录同账号只建立一份事件流。
    @MainActor @Test func expirationAndRelogin() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession(root: root)
        let provider = AccountProvider()
        let a = try await session.login(account: "a", transport: provider, credential: Data([1]))
        let same = try await session.login(account: "a")
        #expect(a === same)
        #expect(await provider.connections == 1)
        #expect(await provider.logins == ["a"])
        let service = try await a.service.value
        // 鉴权由实际协议推导，适配器只显式声明了幂等发送。
        #expect(service.capabilities == [.idempotentSend, .authentication])
        let previousInbox = try await service.observeInbox(conversations: ["alex"])
        var typing = await service.typingUpdates().makeAsyncIterator()
        #expect(await typing.next() == [])
        provider.output.yield(.typing(conversation: "alex", active: true))
        #expect(await typing.next() == ["alex"])
        provider.output.yield(.authorizationExpired)
        for _ in 0..<500 where session.current != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(session.current == nil)
        await session.logout()
        #expect(await provider.logouts == 1)
        #expect(await provider.disconnects == 1)
        #expect(await typing.next() == [])
        #expect(await typing.next() == nil)
        do {
            try await session.login(account: "a", transport: AccountProvider(), credential: Data())
            Issue.record("无效凭证不能恢复登录")
        } catch IMFailure.rejected {}
        #expect(session.current == nil)
        let fresh = try await session.login(account: "a")
        #expect(a !== fresh)
        let newService = try await fresh.service.value
        provider.output.yield(.authorizationExpired)
        provider.output.yield(.typing(conversation: "alex", active: true))
        #expect(session.current === fresh)
        #expect(await newService.typing.isEmpty)
        // 同一账号重新登录后，旧序列不能重新打开已关闭的连接池。
        var old = previousInbox.makeAsyncIterator()
        #expect(try await old.next() == nil)
        var current = try await newService.observeInbox(conversations: ["alex"]).makeAsyncIterator()
        #expect(try await current.next() != nil)
        await session.logout()
    }

    /// 两个账号使用相同会话标识。保留旧服务引用，验证迟到的媒体、回执和搜索不能污染新会话。
    @MainActor @Test func switchAccountsKeepsDataAndJobsSeparate() async throws {
        try await Task(priority: .userInitiated) { @MainActor in try await verifySwitch() }.value
    }

    @MainActor private func verifySwitch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = FixtureAccountSession(root: root)
        let provider = AccountProvider()
        let a = try await session.login(account: "a", transport: provider, credential: Data([1]))
        let first = try await a.service.value
        let repo = first.repository
        let id = "demo.chat"
        let request = IMSendRequest(conversation: id, sender: id, clientID: "inbound", body: .text("苹果消息"), time: 100)
        try await repo.merge([.init(request: request, serverID: "inbox", sequence: 1, time: 100)])
        let wallpaper = UUID()
        let image = a.wallpapers.appendingPathComponent(wallpaper.uuidString + ".jpg")
        try FileManager.default.createDirectory(at: a.wallpapers, withIntermediateDirectories: true)
        try Data([7]).write(to: image)
        try await repo.update(id, preferences: .init(alias: "甲", wallpaper: .photo(wallpaper)), manualUnread: true)
        let file = root.appendingPathComponent("sample.m4a")
        try Data([1, 2, 3]).write(to: file)
        let audio = AudioAttachment(fileURL: file, duration: 2, waveform: [0.5])
        let draft = ChatDraftSnapshot(conversationID: id, segments: [.text("草稿甲")], audio: audio)
        _ = try await ChatDraftRepository(database: repo.database).save(draft, expected: 0)
        #expect(try await first.index.matching("苹果", conversation: id).count == 1)
        try await repo.enqueue([.text("等待发送")], to: id)
        let drain = Task { try await first.drain() }
        for _ in 0..<500 where await provider.requests.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let pending = try #require(await provider.requests.first)
        let b = try await session.login(account: "b")
        let second = try await b.service.value
        #expect(!FileManager.default.fileExists(atPath: b.wallpapers.appendingPathComponent(image.lastPathComponent).path))
        #expect(try await second.index.matching("苹果", conversation: id).isEmpty)
        var inbox = second.repository.inbox().makeAsyncIterator()
        let row = try await inbox.next()?.first { $0.conversation == id }
        #expect(row?.preferences == ChatPreferences())
        #expect(row?.unread == 0)
        #expect(row?.draft == nil)
        #expect(row?.last == nil)
        let jobs = try await second.repository.database.pool.read {
            try Int.fetchOne($0, sql: "SELECT count(*) FROM pending_job WHERE job_type=1")
        }
        #expect(jobs == 0)
        do {
            _ = try await first.index.matching("苹果", conversation: id)
            Issue.record("旧索引不应继续提供搜索")
        } catch is CancellationError {}
        let media = ChatMediaStorage(database: repo.database)
        let before = try FileManager.default.contentsOfDirectory(atPath: media.root.path).sorted()
        do {
            try await media.prepare([.attachment(.audio(audio))]) { bodies in
                try await first.send(bodies, to: id)
            }
            Issue.record("迟到的附件不能提交")
        } catch is CancellationError {}
        #expect(try FileManager.default.contentsOfDirectory(atPath: media.root.path).sorted() == before)
        try await second.repository.enqueue([.text("乙的消息")], to: id)
        let next = try await session.login(account: "a", transport: MockIMProvider(autoReply: false, sequenceFloor: [id: 1], delay: { _ in }))
        let restored = try await next.service.value
        provider.output.yield(.read(conversation: id, clientID: pending.clientID))
        await provider.release()
        try await drain.value
        #expect(try Data(contentsOf: image) == Data([7]))
        var reopened = restored.repository.inbox().makeAsyncIterator()
        let saved = try await reopened.next()?.first { $0.conversation == id }
        #expect(saved?.preferences.wallpaper == .photo(wallpaper))
        #expect(saved?.unread == 1)
        #expect(saved?.manualUnread == true)
        let (loaded, _) = try await ChatDraftRepository(database: restored.repository.database).load(id, into: root)
        #expect(loaded.snapshot?.segments == draft.segments)
        let recovered = try #require(loaded.snapshot?.audio)
        #expect(try Data(contentsOf: recovered.fileURL) == Data([1, 2, 3]))
        #expect(try await restored.index.matching("苹果", conversation: id).count == 1)
        #expect(try await restored.index.matching("乙的消息", conversation: id).isEmpty)
        try await restored.repository.database.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message") == 2)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE server_msg_id='late'") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt WHERE receipt_type=2") == 0)
        }
        await session.logout()
    }

    /// 确认返回前结束登录。旧任务保留原尝试标识，交给下一次登录按适配器能力恢复。
    @Test func delayedConfirmationCannotFinishAfterStop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = AccountProvider()
        let db = try ChatDatabase(account: "a", root: root)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        try await service.repository.enqueue([.text("等待确认")], to: "alex")
        let drain = Task { try await service.drain() }
        for _ in 0..<500 where await provider.requests.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await provider.requests.count == 1)
        await service.stop()
        await provider.release()
        try await drain.value
        #expect(await provider.sendCancelled)
        let queued = try await db.pool.read {
            try Int.fetchOne($0, sql: "SELECT count(*) FROM pending_job WHERE job_type=1 AND status=1")
        }
        #expect(queued == 1)
        var updates = await service.typingUpdates().makeAsyncIterator()
        #expect(await updates.next() == nil)
    }

    /// 已退出的引用即使仍被旧页面持有，也不能重新启动服务或修改发件队列。
    @Test func stoppedServiceRejectsWork() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = AccountProvider()
        let db = try ChatDatabase(account: "a", root: root)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        try await service.start()
        await service.stop()
        await service.stop()
        await #expect(throws: CancellationError.self) { try await service.reconnect() }
        await #expect(throws: CancellationError.self) { try await service.start() }
        await #expect(throws: CancellationError.self) { try await service.synchronize() }
        await #expect(throws: CancellationError.self) { try await service.retry("old") }
        await #expect(throws: CancellationError.self) { try await service.send([.text("迟到")], to: "alex") }
        await #expect(throws: CancellationError.self) {
            try await service.submit([.userText("迟到")], to: "alex", draftRevision: 0, lastClientID: "old")
        }
        await provider.release()
        #expect(await provider.connections == 1)
        #expect(await provider.disconnects == 1)
        let count = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM message") }
        #expect(count == 0)
    }
}

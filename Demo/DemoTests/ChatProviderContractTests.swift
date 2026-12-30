@testable import ChatCore
@testable import ChatMock
@testable import ChatRuntime
@testable import ChatStorage
import Foundation
import GRDB
import Testing
import UIKit
@testable import Demo

/// 仅有发送和补拉能力的替代实现，用于检查业务层是否隐式依赖模拟服务的专有能力。
private actor LimitedProvider: IMProvider {
    nonisolated let capabilities: IMCapabilities
    private let sendError: any Error
    private var confirmation: IMEnvelope?
    private var pauseSend = false
    private var pauseLookup = false
    private var waiting: CheckedContinuation<Void, Never>?

    func pauseNextSend() { pauseSend = true }
    func pauseNextLookup() { pauseLookup = true }
    var hasPaused: Bool { waiting != nil }
    func resume() { waiting?.resume(); waiting = nil }

    private var lookupFails = false
    private var lookupValue: IMEnvelope?

    func configureLookup(fails: Bool = false, value: IMEnvelope? = nil) {
        lookupFails = fails
        lookupValue = value
    }

    func respond(with value: IMEnvelope) { confirmation = value }
    private(set) var lookups = 0
    nonisolated let events: AsyncStream<IMEvent>
    nonisolated let output: AsyncStream<IMEvent>.Continuation
    private(set) var requests: [IMSendRequest] = []
    private var available = false

    init(capabilities: IMCapabilities = [], sendError: any Error = IMFailure.unknownResult) {
        self.capabilities = capabilities
        self.sendError = sendError
        (events, output) = AsyncStream.makeStream(of: IMEvent.self)
    }

    func connect() {}
    func disconnect() { output.finish() }
    func send(_ request: IMSendRequest) async throws -> IMEnvelope {
        requests.append(request)
        if pauseSend {
            pauseSend = false
            await withCheckedContinuation { waiting = $0 }
        }
        if let confirmation { return confirmation }
        throw sendError
    }

    func lookup(clientID: String) async throws -> IMEnvelope? {
        lookups += 1
        if capabilities.contains(.lookup) {
            if pauseLookup {
                pauseLookup = false
                await withCheckedContinuation { waiting = $0 }
            }
            if lookupFails { throw URLError(.timedOut) }
            return lookupValue
        }
        Issue.record("未声明查询能力时不应发起单条查询")
        throw IMFailure.unsupported
    }

    func publishConfirmation() { available = true }

    func changes(after cursor: String?, limit: Int) -> IMBatch {
        guard available, cursor == nil, let request = requests.first else { return .init(messages: [], cursor: cursor) }
        return .init(messages: [.init(request: request, serverID: "remote", sequence: nil, time: request.time)], cursor: "first")
    }
}

/// 用不透明游标制造重叠页、会话缺口和断线后的增量。历史游标不能写入全局进度。
private actor PagedProvider: IMProvider, IMHistoryTransport {
    nonisolated let capabilities: IMCapabilities
    nonisolated let events: AsyncStream<IMEvent>
    nonisolated let output: AsyncStream<IMEvent>.Continuation
    private(set) var historyCalls = 0
    private var ready = false
    private var resumed = false
    private var looping = false

    init(sequenced: Bool) {
        capabilities = sequenced ? [.continuousSequence] : []
        (events, output) = AsyncStream.makeStream(of: IMEvent.self)
    }
    func connect() {}
    func disconnect() { output.finish() }
    func send(_ request: IMSendRequest) throws -> IMEnvelope { throw IMFailure.unsupported }
    func lookup(clientID: String) throws -> IMEnvelope? { throw IMFailure.unsupported }
    func setReady() { ready = true }
    func resume() {
        output.yield(.connection(false))
        resumed = true
        output.yield(.connection(true))
    }
    func breakCursor() { looping = true }

    private func item(_ n: Int64) -> IMEnvelope {
        let request = IMSendRequest(conversation: "a", sender: "a", clientID: "c\(n)", body: .text("第\(n)条"), time: n)
        return .init(request: request, serverID: "s\(n)", sequence: capabilities.isEmpty ? nil : n, time: n)
    }

    func changes(after cursor: String?, limit: Int) -> IMBatch {
        guard ready else { return .init(messages: [], cursor: cursor) }
        switch cursor {
        case nil: return .init(messages: [item(3), item(1)], cursor: "first")
        case "first": return .init(messages: [item(3), item(4)], cursor: "second")
        case "second" where resumed: return .init(messages: [item(4), item(5)], cursor: "resumed")
        case "resumed" where looping: return .init(messages: [item(6)], cursor: "resumed")
        default: return .init(messages: [], cursor: cursor)
        }
    }

    func history(conversation: String, before cursor: String?, limit: Int) throws -> IMBatch {
        guard !capabilities.isEmpty, conversation == "a" else { throw IMFailure.unsupported }
        historyCalls += 1
        if cursor == nil { return .init(messages: [item(4), item(3)], cursor: "older") }
        return .init(messages: [item(3), item(2), item(1)], cursor: nil)
    }
}

/// 附件传输故障替身。提交消息仍通过真实的模拟日志，便于检查是否重复发送。
private actor UploadProvider: IMProvider, IMMediaTransport {
    nonisolated let capabilities: IMCapabilities = []
    nonisolated let events: AsyncStream<IMEvent>
    private let mock: MockIMProvider
    private var waiting: CheckedContinuation<Bool, Never>?
    private let pause: Bool
    private(set) var uploaded: [String] = []
    private(set) var sent: [IMSendRequest] = []

    init(mock: MockIMProvider, pause: Bool) {
        self.mock = mock
        self.pause = pause
        events = mock.events
    }
    func connect() async { await mock.connect() }
    func disconnect() async { await mock.disconnect() }
    func changes(after cursor: String?, limit: Int) async throws -> IMBatch {
        try await mock.changes(after: cursor, limit: limit)
    }
    func upload(file: URL, resourceID: String) async throws -> String {
        guard file.lastPathComponent == resourceID, try !Data(contentsOf: file).isEmpty else {
            throw IMFailure.invalidContent
        }
        uploaded.append(resourceID)
        if uploaded.count == 2 {
            guard pause else { throw IMFailure.offline }
            let offline = await withCheckedContinuation { waiting = $0 }
            if offline { throw IMFailure.offline }
        }
        return "remote-" + resourceID
    }
    func resume(offline: Bool = false) {
        waiting?.resume(returning: offline)
        waiting = nil
    }
    func download(remoteID: String, to destination: URL) throws { throw IMFailure.unsupported }
    func lookup(clientID: String) throws -> IMEnvelope? { throw IMFailure.unsupported }
    func send(_ request: IMSendRequest) async throws -> IMEnvelope {
        sent.append(request)
        return try await mock.send(request)
    }
}

struct ChatProviderContractTests {
    /// 默认装配与显式注入都通过账号环境创建服务，不能根据是否传入参数来判定本机权限。
    @MainActor @Test func accountMediaAccessFollowsProvider() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let providers: [(String, (any IMProvider)?, Bool)] = [
            ("default", nil, true),
            ("injected", try MockIMProvider(autoReply: false), true),
            ("external", LimitedProvider(capabilities: [.localMedia]), false)
        ]
        for (account, transport, expected) in providers {
            let environment = ChatSession(fixture: account, root: root, transport: transport)
            defer { await environment.close(after: []) }
            let service = try await environment.service.value
            #expect(service.capabilities.contains(.localMedia) == expected)
        }
    }

    /// 在真实窗口重试失败消息，提示文案必须对应消息状态，不能清空正在输入的下一条草稿。
    @MainActor @Test(arguments: [IMFailure.unknownResult, .identityConflict, .rejected])
    func retryNoticePreservesDraft(failure: IMFailure) async throws {
        guard #available(iOS 26, *) else { return }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let provider = LimitedProvider(sendError: failure)
        let environment = ChatSession(fixture: "me", root: root, transport: provider)
        defer {
            // 与实际账号退出顺序一致，先停止订阅，等待最后一份草稿落库后再关库。
            let chat = window.rootViewController as? ChatViewController
            chat?.endConversation()
            let saves = [chat?.draftCoordinator?.operation].compactMap { $0 }
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKeyAndVisible()
            await environment.close(after: saves)
            try? FileManager.default.removeItem(at: root)
        }
        let service = try await environment.service.value
        try await service.repository.enqueue([.text("重试消息")], to: ChatContact.alex.rawValue)
        try await service.drain()
        let page = ChatViewController(contact: .alex, environment: environment)
        window.rootViewController = page
        window.makeKeyAndVisible()
        for _ in 0..<300 where page.isRestoringDraft || page.viewModel.messages.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        let message = try #require(page.viewModel.messages.first)
        page.composerView.insertContents([.text("保留输入")])
        page.retrySend(message.id)
        for _ in 0..<300 where page.presentedViewController == nil { try await Task.sleep(for: .milliseconds(10)) }
        let alert = try #require(page.presentedViewController as? UIAlertController)
        let key = failure == .unknownResult ? "unknown" : (failure == .identityConflict ? "conflict" : "failed")
        #expect(alert.message == Localization.text("imessage.status.retry." + key))
        #expect(alert.message != Localization.text("imessage.draft.saveFailed"))
        #expect(page.composerView.textView.text == "保留输入")
        #expect(page.viewModel.messages.map(\.id) == [message.id])
        #expect(await provider.requests.count == (failure == .rejected ? 2 : 1))
        page.dismiss(animated: false)
    }

    /// 同时支持查询和幂等也不能在查询失败时重发。随后冷启动依次查空、查到原确认。
    @Test func restartAfterLookupFailureReconcilesWithoutReplay() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let initial = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: initial)
        try await repo.enqueue([.text("进程中断")], to: "a")
        let attempt = try #require(try await repo.claimNextSend(requiresUpload: false))
        try initial.pool.close()
        for step in 0...2 {
            let db = try ChatDatabase(account: "me", root: root)
            let provider = LimitedProvider(capabilities: [.lookup, .idempotentSend])
            let ack = IMEnvelope(request: attempt.request, serverID: "accepted", sequence: nil, time: 1)
            await provider.configureLookup(fails: step == 0, value: step == 2 ? ack : nil)
            let service = ChatService(database: db, provider: provider)
            try await service.start()
            #expect(await provider.lookups == 1)
            #expect(await provider.requests.isEmpty)
            let waiting = try await service.repository.uncertainSend(attempt.id)
            #expect(waiting?.token == (step < 2 ? attempt.token : nil))
            let page = try await service.repository.page("a")
            #expect(page.messages.count == 1)
            #expect(page.messages.first?.deliveryState == (step < 2 ? .failed : nil))
            try await db.verifyRecoveryIntegrity()
            await service.stop()
            try db.pool.close()
        }
    }

    /// 第一轮重试仍在等待后台时，另一个窗口重复触发不应再次排队。
    @Test func overlappingRetriesShareOneAttempt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = LimitedProvider(capabilities: [.idempotentSend])
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        let ids = try await service.repository.enqueue([.text("双窗口")], to: "a")
        let id = try #require(ids.first)
        try await service.drain()
        await provider.pauseNextSend()
        let retry = Task { try await service.retry(id) }
        for _ in 0..<200 where await !provider.hasPaused { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await provider.hasPaused)
        // 并发保护若失效，定时释放后台，避免回归测试永久等待。
        let timeout = Task {
            try await Task.sleep(for: .seconds(5))
            Issue.record("重叠重试没有及时返回")
            await provider.resume()
        }
        defer { timeout.cancel() }
        try await service.retry(id)
        await provider.resume()
        try await retry.value
        let sent = await provider.requests
        #expect(sent.count == 2)
        #expect(sent.first == sent.last)
        await service.stop()
    }

    /// 手动重试等待查询时，另一条路径已确认或删除该消息。旧查询超时不能触发失败提示。
    @Test(arguments: [false, true]) func retryIgnoresObsoleteLookup(deleted: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = LimitedProvider(capabilities: [.lookup, .idempotentSend])
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        let repo = service.repository
        try await repo.enqueue([.text("核对中")], to: "a")
        try await service.drain()
        let message = try #require(try await repo.page("a").messages.first)
        #expect(message.deliveryState == .failed)
        await provider.configureLookup(fails: true)
        await provider.pauseNextLookup()
        let retry = Task { try await service.retry(message.id, in: "a") }
        defer { await provider.resume() }
        for _ in 0..<200 where await !provider.hasPaused { try await Task.sleep(for: .milliseconds(10)) }
        try #require(await provider.hasPaused)
        if deleted {
            try await repo.delete(in: "a", localID: message.id)
        } else {
            await provider.publishConfirmation()
            try await service.synchronize()
        }
        await provider.resume()
        try await retry.value
        #expect(await provider.requests.count == 1)
        let messages = try await repo.page("a").messages
        #expect(messages.map(\.id) == (deleted ? [] : [message.id]))
        #expect(messages.first?.deliveryState == nil)
        try await db.verifyRecoveryIntegrity()
        await service.stop()
    }

    /// 查询失败不允许重放。只有查询明确为空且服务保证幂等，才按原请求继续手动重试。
    @Test(arguments: [true, false])
    func retryReconcilesBeforeReplay(idempotent: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = LimitedProvider(capabilities: idempotent ? [.lookup, .idempotentSend] : [.lookup])
        await provider.configureLookup(fails: true)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        let ids = try await service.repository.enqueue([.text("只投递一次")], to: "a")
        let id = try #require(ids.first)
        try await service.drain()
        let original = try #require(await provider.requests.first)
        await #expect(throws: IMFailure.unknownResult) { try await service.retry(id) }
        #expect(await provider.requests.count == 1)
        let failed = try await db.pool.read { try String.fetchOne($0, sql: """
            SELECT json_extract(payload_json,'$.lookup') FROM pending_job WHERE job_type=1
            """) }
        #expect(failed == "failed")
        await provider.configureLookup()
        if idempotent {
            try await service.retry(id)
        } else {
            await #expect(throws: IMFailure.unknownResult) { try await service.retry(id) }
        }
        let requests = await provider.requests
        #expect(requests == (idempotent ? [original, original] : [original]))
        let missing = try await db.pool.read { try String.fetchOne($0, sql: """
            SELECT json_extract(payload_json,'$.lookup') FROM pending_job WHERE job_type=1
            """) }
        #expect(missing == "missing")
        // 查询返回他人的请求后，即使再查为空也不能覆盖冲突。原确认仍可收敛。
        let wrong = IMSendRequest(conversation: "a", sender: "me", clientID: "other", body: .text("其他"), time: 1)
        await provider.configureLookup(value: .init(request: wrong, serverID: "s", sequence: nil, time: 1))
        await #expect(throws: IMFailure.identityConflict) { try await service.retry(id) }
        await provider.configureLookup()
        await #expect(throws: IMFailure.identityConflict) { try await service.retry(id) }
        #expect(await provider.requests == requests)
        let ack = IMEnvelope(request: original, serverID: "s", sequence: nil, time: 1)
        await provider.configureLookup(value: ack)
        try await service.retry(id)
        #expect(await provider.requests == requests)
        #expect(try await service.repository.sendIssue(id) == nil)
        let page = try await service.repository.page("a")
        #expect(page.messages.count == 1)
        #expect(page.messages.first?.deliveryState == nil)
        try await db.verifyRecoveryIntegrity()
        await service.stop()
    }

    /// 错误确认只影响对应任务，不能凭相同的客户端编号覆盖正文或提前结束任务。
    @Test(arguments: [true, false])
    func rejectsInvalidConfirmation(changedBody: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = LimitedProvider()
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        let repo = service.repository
        let ids = try await repo.enqueue([.text("原文")], to: "a", lastClientID: "one")
        let first = try #require(try await repo.claimNextSend(requiresUpload: false))
        try await repo.finishSend(first, as: .requeue)
        let request = IMSendRequest(conversation: "a", sender: "me", clientID: "one",
                                    body: changedBody ? .text("其他正文") : first.request.body, time: first.request.time)
        await provider.respond(with: .init(request: request, serverID: changedBody ? "s" : "", sequence: nil, time: 1))
        try await service.drain()
        #expect(try await repo.sendIssue(ids[0]) == (changedBody ? .identityConflict : .invalidContent))
        let page = try await repo.page("a")
        #expect(page.messages.map(\.content) == [.userText("原文")])
        #expect(page.messages.first?.deliveryState == .failed)
        #expect(try await repo.interruptedSends().isEmpty)
        await service.stop()
    }

    /// 仅考察消息提交阶段。查询返回空时，无法判断是否已提交的错误必须保留尝试令牌。
    /// 空参数代表适配器未归类的超时，不能据此假定后台未收到请求。
    @Test(arguments: [.offline, .rejected, .unknownResult, .identityConflict,
                      .unsupported, .invalidContent, nil] as [IMFailure?])
    func sendFailureDisposition(failure: IMFailure?) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let error: any Error = if let failure { failure } else { URLError(.timedOut) }
        let provider = LimitedProvider(capabilities: [.lookup], sendError: error)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        let ids = try await service.repository.enqueue([.text("核对发送结果")], to: "a", lastClientID: "one")
        let id = try #require(ids.first)
        try await service.drain()
        let issue = try await service.repository.sendIssue(id)
        #expect(issue?.rawValue == (failure.map { String(describing: $0) } ?? "transport"))
        let uncertain = failure != .offline && failure != .rejected
        #expect(await provider.lookups == (uncertain ? 1 : 0))
        let page = try await service.repository.page("a")
        #expect(page.messages.count == 1)
        #expect(page.messages.first?.deliveryState == (failure == .offline ? .sending : .failed))
        try await db.pool.read { db throws in
            let row = try Row.fetchOne(db, sql: """
                SELECT j.status, j.attempt_id, m.send_status FROM pending_job j
                JOIN message m ON m.message_id=j.ref_id WHERE j.job_type=1 AND j.ref_id=?
                """, arguments: [id])
            let job = try #require(row)
            let token: String? = job["attempt_id"]
            #expect((token != nil) == uncertain)
            let expected = failure == .offline ? 0 : 3
            #expect(job["status"] as Int == expected)
            #expect(job["send_status"] as Int == expected)
        }
        if uncertain {
            // 只有查询能力、没有幂等保证，补拉也未找到确认，手动重试不能生成第二份请求。
            let blocked: IMFailure = failure == .identityConflict ? .identityConflict : .unknownResult
            await #expect(throws: blocked) { try await service.retry(id) }
        }
        let requests = await provider.requests
        #expect(requests.map(\.clientID) == ["one"])
        await service.stop()
    }

    /// 只有声明位、没有可调用协议时，不允许发送本地文件。无本地资源的链接仍可继续提交。
    @Test func optionalCapabilitiesRequireTransport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        // 外部适配器即使同时声明本机和传输能力，也不能借用当前账号的文件。
        let provider = LimitedProvider(capabilities: [.mediaTransfer, .history, .authentication, .receipts, .localMedia])
        let service = ChatService(database: db, provider: provider)
        #expect(service.capabilities == [.receipts])
        try await service.start()
        let file = root.appendingPathComponent("sample.pdf")
        try Data([1]).write(to: file)
        let attachment = FileAttachment(id: UUID(), fileURL: file, displayName: "示例.pdf",
                                        typeIdentifier: "com.adobe.pdf", byteCount: 1, thumbnailURL: nil)
        let link = LinkAttachment(url: try #require(URL(string: "https://example.invalid")), title: "示例")
        let contents: [MessageContent] = [.attachment(.file(attachment)), .attachment(.link(link))]
        try await ChatMediaStorage(database: db).prepare(contents) { bodies in
            try await service.repository.enqueue(bodies, to: "a", lastClientID: "link")
        }
        try await service.drain()
        let requests = await provider.requests
        #expect(requests.map(\.clientID) == ["link"])
        let sent = try #require(requests.first)
        let expected = try IMAttachmentCodec.encode(.link(link))
        #expect(sent.body == expected)
        #expect(sent.remoteResources == nil)
        let failure = await service.lastError as? IMFailure
        #expect(failure == .unsupported)
        let page = try await service.repository.page("a")
        #expect(page.messages.first?.deliveryState == .failed)
        await service.stop()
    }

    /// 两个会话交错发送。重连后仍能用原游标续拉，重复提交和冲突请求都不应新增日志。
    @Test func mockResumesAcrossConversations() async throws {
        let provider = try MockIMProvider(autoReply: false, delay: { _ in })
        #expect(provider.availableCapabilities == [.idempotentSend, .continuousSequence, .receipts,
                                                    .lookup, .localMedia, .history])
        await provider.connect()
        let first = IMSendRequest(conversation: "a", sender: "me", clientID: "one", body: .text("甲"), time: 1)
        let accepted = try await provider.send(first)
        let other = try await provider.send(.init(conversation: "b", sender: "me", clientID: "two",
                                                  body: .text("乙"), time: 2))
        let page = try await provider.changes(after: nil, limit: 2)
        #expect(page.messages == [accepted, other])
        #expect(accepted.sequence == 1)
        #expect(other.sequence == 1)
        let checkpoint = try #require(page.cursor)
        await provider.disconnect()
        await #expect(throws: IMFailure.offline) { try await provider.lookup(clientID: first.clientID) }
        await provider.connect()
        #expect(try await provider.lookup(clientID: first.clientID) == accepted)
        #expect(try await provider.send(first) == accepted)
        let conflict = IMSendRequest(conversation: "b", sender: "me", clientID: first.clientID,
                                     body: first.body, time: first.time)
        await #expect(throws: IMFailure.identityConflict) { try await provider.send(conflict) }

        let last = try await provider.send(.init(conversation: "a", sender: "me", clientID: "three",
                                                 body: .text("丙"), time: 3))
        #expect(last.sequence == 2)
        let delta = try await provider.changes(after: checkpoint, limit: 2)
        #expect(delta.messages == [last])
        let latest = try await provider.history(conversation: "a", before: nil, limit: 1)
        #expect(latest.messages == [last])
        let before = try #require(latest.cursor)
        let older = try await provider.history(conversation: "a", before: before, limit: 2)
        #expect(older.messages == [accepted])
        #expect(older.cursor == nil)
        await provider.disconnect()
    }

    /// 原件已上传、缩略图未完成时分别重连、删除和重开。恢复只补缺失资源，旧回调不能提交。
    @Test(arguments: ["reconnect", "overlap", "delete", "restart", "cancel"])
    func interruptedAttachment(action: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let mock = try MockIMProvider(autoReply: false, delay: { _ in })
        let provider = UploadProvider(mock: mock, pause: action != "reconnect")
        let service = ChatService(database: db, provider: provider)
        #expect(service.capabilities == [.mediaTransfer])
        try await service.start()
        let file = root.appendingPathComponent("file.pdf")
        let thumb = root.appendingPathComponent("thumb.jpg")
        try Data([1, 2, 3]).write(to: file)
        try Data([4]).write(to: thumb)
        let attachment = FileAttachment(id: UUID(), fileURL: file, displayName: "示例.pdf",
                                        typeIdentifier: "com.adobe.pdf", byteCount: 3, thumbnailURL: thumb)
        try await ChatMediaStorage(database: db).prepare([.attachment(.file(attachment))]) { bodies in
            try await service.repository.enqueue(bodies, to: "a", lastClientID: "file")
        }
        let updates = await service.transfers.updates()
        let drain = Task { try await service.drain() }
        for _ in 0..<300 where await provider.uploaded.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        let initial = await provider.uploaded
        try #require(initial.count == 2)
        #expect(await provider.sent.isEmpty)
        let sender: UploadProvider
        switch action {
        case "overlap":
            // 重连已补拉，上一代上传才返回离线。只重试未完成的资源。
            await service.disconnect()
            let recovery = Task { try await service.reconnect() }
            for _ in 0..<500 where await service.recoveryGeneration == 0 {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(await service.recoveryGeneration == 1)
            await provider.resume(offline: true)
            try await recovery.value
            try await drain.value
            sender = provider
            #expect(await sender.uploaded == initial + [initial[1]])
        case "cancel":
            // 模拟 SDK 不响应取消并迟到返回，此时不能提交消息。手动重试只上传剩余缩略图。
            await service.transfers.cancel(.init(direction: .upload, clientID: "file"))
            await provider.resume()
            try await drain.value
            #expect(await provider.sent.isEmpty)
            let failed = try await db.pool.read { db in
                try String.fetchOne(db, sql: "SELECT message_id FROM message WHERE client_msg_id='file' AND send_status=3")
            }
            let id = try #require(failed)
            try await service.retry(id)
            sender = provider
            #expect(await sender.uploaded == initial + [initial[1]])
        case "delete":
            try await service.repository.delete(in: "a")
            await provider.resume()
            try await drain.value
            sender = provider
        case "restart":
            await service.stop()
            let reopened = try ChatDatabase(account: "me", root: root)
            sender = UploadProvider(mock: try MockIMProvider(autoReply: false, delay: { _ in }), pause: false)
            let resumed = ChatService(database: reopened, provider: sender)
            try await resumed.start()
            await provider.resume()
            try await drain.value
            #expect(await provider.sent.isEmpty)
            #expect(await sender.uploaded == [initial[1]])
            await resumed.stop()
            try reopened.pool.close()
        default:
            try await drain.value
            try await service.reconnect()
            sender = provider
            #expect(await sender.uploaded == initial + [initial[1]])
        }
        let sent = await sender.sent
        if action == "delete" {
            #expect(sent.isEmpty)
        } else {
            #expect(sent.count == 1)
            #expect(sent.first?.clientID == "file")
            #expect(sent.first?.remoteResources == Dictionary(uniqueKeysWithValues: initial.map { ($0, "remote-" + $0) }))
        }
        try await db.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message WHERE is_deleted=0 AND send_status=2") == (action == "delete" ? 0 : 1))
        }
        await service.stop()
        if action == "cancel" {
            var events: [ChatMediaTransfers.Update] = []
            for await event in updates { events.append(event) }
            #expect(events.first?.completed == 0)
            #expect(events.contains { $0.state == .cancelled && $0.completed == 1 })
            #expect(events.last?.state == .completed && events.last?.completed == 2)
        }
    }

    /// 已读可以早于确认，送达也可能重放。仅当确认入库后才向页面显示回执。
    @Test(arguments: [true, false]) func receiptsOnlyAdvance(useMock: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let limited = LimitedProvider()
        let provider: any IMProvider
        if useMock {
            provider = try MockIMProvider(autoReply: false, fault: .loseConfirmation, delay: { _ in })
        } else { provider = limited }
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        let repo = service.repository
        try await repo.enqueue([.text("回执")], to: "a", lastClientID: "client")
        if !useMock { try await service.drain() }
        try await repo.receipt(conversation: "a", clientID: "client", read: true)
        try await repo.receipt(conversation: "a", clientID: "client", read: false)
        let pending = try await repo.page("a")
        #expect(pending.messages.first?.deliveryState == (useMock ? .sending : .failed))
        if useMock {
            try await service.drain()
        } else {
            await limited.publishConfirmation()
        }
        try await service.synchronize()
        try await repo.receipt(conversation: "a", clientID: "client", read: false)
        let page = try await repo.page("a")
        #expect(page.messages.count == 1)
        #expect(page.messages.first?.deliveryState == .read)
        try await db.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message_receipt") == 2)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
        }
        await service.stop()
    }

    /// 只有幂等能力或只有查询能力都不足以自动重发。先保留不确定状态，等后台确认。
    @Test(arguments: [IMCapabilities.idempotentSend, .lookup, []])
    func interruptedWithoutFullCapabilities(capabilities: IMCapabilities) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = LimitedProvider(capabilities: capabilities)
        let service = ChatService(database: db, provider: provider)
        try await service.repository.enqueue([.text("待核对")], to: "a")
        try await db.pool.write { db in
            try db.execute(sql: "UPDATE message SET send_status=1")
            try db.execute(sql: "UPDATE pending_job SET status=1,attempt_id='original' WHERE job_type=1")
        }
        try await service.start()
        try await service.reconnect()
        #expect(await provider.requests.isEmpty)
        #expect(await provider.lookups == (capabilities.contains(.lookup) ? 1 : 0))
        try await db.pool.read { db throws in
            #expect(try String.fetchOne(db, sql: "SELECT attempt_id FROM pending_job WHERE status=3") == "original")
            #expect(try Int.fetchOne(db, sql: "SELECT send_status FROM message") == 3)
        }
        await service.stop()
    }

    /// 有连续序号时可用历史修补缺口。受限服务依赖实际增量，不能按时间差猜测缺失消息。
    @Test(arguments: [true, false]) func gapsReplayAndReconnect(sequenced: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = PagedProvider(sequenced: sequenced)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        await provider.setReady()
        try await service.synchronize()
        try await service.synchronize()
        let page = try await service.repository.page("a")
        let expected = sequenced ? [1, 2, 3, 4] : [1, 3, 4]
        #expect(page.messages.map(\.content) == expected.map { .userText("第\($0)条") })
        #expect(await provider.historyCalls == (sequenced ? 2 : 0))
        try await db.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation") == expected.count)
            #expect(try String.fetchOne(db, sql: "SELECT cursor FROM sync_checkpoint") == "second")
            #expect(try Int.fetchOne(db, sql: "SELECT last_contiguous_seq FROM conversation_sync_state") == (sequenced ? 4 : nil))
        }
        await provider.resume()
        for _ in 0..<100 {
            if try await service.repository.page("a").messages.count == expected.count + 1 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let recovered = try await service.repository.page("a")
        #expect(recovered.messages.last?.content == .userText("第5条"))
        await provider.breakCursor()
        await #expect(throws: IMFailure.invalidContent) { try await service.synchronize() }
        try await db.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation") == expected.count + 1)
            #expect(try String.fetchOne(db, sql: "SELECT cursor FROM sync_checkpoint") == "resumed")
        }
        await service.stop()
    }

    /// 无序号服务按服务端时间展示，同毫秒由稳定行号决定顺序。分页、定位、摘要和已读共用边界。
    @Test func unorderedOverlappingPagesWithoutSequence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        func incoming(_ key: String, _ time: Int64) -> IMEnvelope {
            let request = IMSendRequest(conversation: "a", sender: "a", clientID: key, body: .text(key), time: 99)
            return .init(request: request, serverID: key, sequence: nil, time: time)
        }
        let latest = incoming("末条", 30)
        let middle = incoming("同刻一", 20)
        try await repo.merge([latest, middle], cursor: "first")
        try await repo.merge([middle, incoming("同刻二", 20), incoming("首条", 10)], cursor: "second")
        let tail = try await repo.page("a", limit: 2)
        let cursor = try #require(tail.older)
        let head = try await repo.page("a", before: cursor, limit: 2)
        let messages = head.messages + tail.messages
        #expect(messages.map(\.content) == ["首条", "同刻一", "同刻二", "末条"].map(MessageContent.userText))
        #expect(Set(messages.map(\.id)).count == 4)
        #expect(head.older == nil)
        let around = try await repo.context(2, in: "a", radius: 1)
        #expect(around.map(\.id) == [4, 2, 3])
        try await repo.markRead("a", through: 4)
        try await db.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT unread_count FROM conversation") == 4)
            #expect(try String.fetchOne(db, sql: "SELECT last_message_digest FROM conversation") == "末条")
        }
        try await repo.markRead("a", through: 1)
        let unread = try await db.pool.read { try Int.fetchOne($0, sql: "SELECT unread_count FROM conversation") }
        #expect(unread == 0)
    }

    /// 未声明幂等和查询能力时，等待同步结果。即使点了重试也不向后台发送第二份。
    @MainActor @Test func reconcileUnknownResultWithoutSequence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = LimitedProvider()
        let environment = ChatSession(fixture: "me", root: root, transport: provider)
        let service = try await environment.service.value
        let repo = service.repository
        let ids = try await repo.enqueue([.text("仅发一次")], to: "a")
        try await service.drain()
        do {
            try await service.retry(ids[0])
            Issue.record("应等待补拉")
        } catch IMFailure.unknownResult {}
        await provider.publishConfirmation()
        try await service.synchronize()
        try await service.retry(ids[0])
        let requests = await provider.requests
        #expect(requests.count == 1)
        let page = try await repo.page("a")
        #expect(page.messages.count == 1)
        #expect(page.messages.first?.deliveryState == nil)
        try await repo.database.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
            #expect(try String.fetchOne(db, sql: "SELECT server_msg_id FROM message") == "remote")
        }
        await service.stop()
    }

    /// 多窗口共享输入事件，断线立即清掉临时状态，不写入主库。
    @Test func typingIsSharedAndClearedOnDisconnect() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = LimitedProvider()
        let db = try ChatDatabase(account: "me", root: root)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        var first = await service.typingUpdates().makeAsyncIterator()
        let initial = await first.next()
        #expect(initial == [])
        provider.output.yield(.typing(conversation: "a", active: true))
        let active = await first.next()
        #expect(active == ["a"])
        var second = await service.typingUpdates().makeAsyncIterator()
        let secondActive = await second.next()
        #expect(secondActive == active)
        // 额外的窗口取消订阅，原有窗口仍能接收断线快照。
        let cancelled = await service.typingUpdates()
        let observer = Task { for await _ in cancelled {} }
        observer.cancel()
        await observer.value
        provider.output.yield(.connection(false))
        let cleared = await second.next()
        #expect(cleared == [])
        await service.stop()
    }
}

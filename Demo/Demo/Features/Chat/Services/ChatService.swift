import Foundation
import GRDB

/// 账号级收发服务。消息一旦提交，即使页面释放也由发件队列负责确认或恢复。
actor ChatService {
    nonisolated let repository: ChatMessageRepository
    nonisolated let index: ChatSearchIndex
    let provider: any IMProvider
    private var listener: Task<Void, Never>?
    private var epoch = UUID()
    private var shutdown: Task<Void, Never>?
    private let expiration: @Sendable () -> Void

    /// 一个服务只服务于一次登录。旧引用不能重新连接或创建新的发件任务。
    private func requireSession() throws {
        guard shutdown == nil else { throw CancellationError() }
    }
    private var draining = false
    private var needsDrain = false
    private var syncing = false
    private(set) var lastError: (any Error)?
    private var subscribers: [UUID: AsyncStream<Set<String>>.Continuation] = [:]
    private(set) var typing: Set<String> = [] {
        didSet {
            guard typing != oldValue else { return }
            for subscriber in subscribers.values { subscriber.yield(typing) }
        }
    }

    /// 每个窗口单独订阅临时输入状态，后加入的窗口先收到当前快照。
    func typingUpdates() -> AsyncStream<Set<String>> {
        guard shutdown == nil else { return AsyncStream { $0.finish() } }
        let id = UUID()
        let (stream, output) = AsyncStream.makeStream(of: Set<String>.self, bufferingPolicy: .bufferingNewest(1))
        output.onTermination = { [weak self] _ in Task { await self?.removeSubscriber(id) } }
        subscribers[id] = output
        output.yield(typing)
        return stream
    }

    private func removeSubscriber(_ id: UUID) { subscribers[id] = nil }

    init(database: ChatDatabase, provider: any IMProvider, expiration: @escaping @Sendable () -> Void = {}) {
        self.expiration = expiration
        repository = ChatMessageRepository(database: database)
        index = ChatSearchIndex(database: database)
        self.provider = provider
    }

    deinit { listener?.cancel() }

    /// 适配器可能忽略任务取消，在登出后才完成建连。旧连接必须立即断开。
    private func connect() async throws {
        try requireSession()
        try await provider.connect()
        if shutdown != nil {
            await provider.disconnect()
            throw CancellationError()
        }
    }

    func start(reclaimMedia: Bool = false) async throws {
        try requireSession()
        guard listener == nil else { return }
        let current = epoch
        let stream = provider.events
        listener = Task { [weak self] in
            for await event in stream {
                guard !Task.isCancelled, let self else { break }
                await self.handle(event, epoch: current)
            }
        }
        do {
            try await connect()
            try await synchronize()
            try requireSession()
            // 模拟端可能已提交合成语音，但客户端进程在收到事件前结束。先补拉再清理，最后才恢复发送。
            if reclaimMedia {
                let db = repository.database
                try await ChatMediaStorage(database: db).sweepBeforeOpening(db)
            }
            try requireSession()
            try await recover()
            try await drain()
            try requireSession()
        } catch {
            if current == epoch { await stop() }
            throw error
        }
    }

    func stop() async {
        if let shutdown { await shutdown.value; return }
        epoch = UUID()
        listener?.cancel()
        listener = nil
        typing.removeAll()
        for subscriber in subscribers.values { subscriber.finish() }
        subscribers.removeAll()
        let task = Task { [provider] in
            await provider.disconnect()
            await (provider as? any IMAuthentication)?.logout()
        }
        shutdown = task
        await task.value
    }

    private func handle(_ event: IMEvent, epoch current: UUID) async {
        guard current == epoch else { return }
        do {
            switch event {
            case .message(let item): try await repository.merge([item])
            case .delivered(let conversation, let client):
                try await repository.receipt(conversation: conversation, clientID: client, read: false)
            case .read(let conversation, let client):
                try await repository.receipt(conversation: conversation, clientID: client, read: true)
            case .typing(let conversation, let active):
                if active { typing.insert(conversation) } else { typing.remove(conversation) }
            case .connection(false): typing.removeAll()
            case .connection(true): break
            case .syncRequired: try await synchronize()
            case .authorizationExpired:
                expiration()
                await stop()
            }
        } catch { lastError = error }
    }

    /// 先写入消息和发件任务。只有后台返回的数据与本次请求匹配时，才能结束发送。
    @discardableResult
    func send(_ bodies: [IMBody], to conversation: String, draftRevision: Int64? = nil,
              lastClientID: String = UUID().uuidString) async throws -> [String] {
        try requireSession()
        let ids = try await repository.enqueue(bodies, to: conversation, draftRevision: draftRevision, lastClientID: lastClientID)
        // 已提交的附件仍归事务所有，退出期间不能让调用方按失败路径删除文件。
        if shutdown == nil { Task { [weak self] in await self?.resumeQueue() } }
        return ids
    }

    private func resumeQueue() async {
        do { try await drain() } catch { lastError = error }
    }

    /// 显式处理从断线到重连的状态，先同步已确认的消息，再重放仍在等待的任务。
    func reconnect() async throws {
        try await connect()
        try await synchronize()
        try await drain()
    }

    /// 每批消息和游标一起提交，事务失败时仍从上次成功的位置继续。
    func synchronize() async throws {
        try requireSession()
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        let current = epoch
        var cursor = try await repository.database.pool.read {
            try String.fetchOne($0, sql: "SELECT cursor FROM sync_checkpoint WHERE biz_key='message'")
        }
        while current == epoch {
            let batch = try await provider.changes(after: cursor, limit: 100)
            guard current == epoch, !batch.messages.isEmpty else { return }
            guard let next = batch.cursor, next != cursor else { throw IMFailure.invalidContent }
            try await repository.merge(batch.messages, cursor: next)
            cursor = next
        }
    }

    /// 崩溃时正在发送的请求可能已被后台接受。只让支持幂等提交的服务自动重放。
    private func recover() async throws {
        let safe = provider.capabilities.contains(.idempotentSend)
        try await repository.database.pool.write { db in
            try db.execute(sql: """
                UPDATE message SET send_status=? WHERE message_id IN
                (SELECT ref_id FROM pending_job WHERE job_type=1 AND status=1) AND send_status=1
                """, arguments: [safe ? 0 : 3])
            try db.execute(sql: """
                UPDATE pending_job SET status=?,attempt_id=CASE WHEN ? THEN NULL ELSE coalesce(attempt_id,job_id) END
                WHERE job_type=1 AND status=1
                """, arguments: [safe ? 0 : 3, safe])
        }
    }

    func retry(_ messageID: String) async throws {
        let safe = provider.capabilities.contains(.idempotentSend)
        if !safe { try await synchronize() }
        try requireSession()
        try await repository.database.pool.write { db in
            // 缺少幂等能力且上次结果未知时，手动重试也要等待补拉确认。
            if !safe, try Int.fetchOne(db, sql: """
                SELECT 1 FROM pending_job WHERE job_type=1 AND ref_id=? AND status=3 AND attempt_id IS NOT NULL
                """, arguments: [messageID]) != nil { throw IMFailure.unknownResult }
            try db.execute(sql: """
                UPDATE message SET send_status=0 WHERE message_id=? AND direction=1 AND send_status=3 AND is_deleted=0
                """, arguments: [messageID])
            guard db.changesCount == 1 else { return }
            try db.execute(sql: """
                UPDATE pending_job SET status=0,retry_count=retry_count+1,attempt_id=NULL
                WHERE job_type=1 AND ref_id=? AND status=3
                """, arguments: [messageID])
            guard db.changesCount == 1 else { throw IMFailure.invalidContent }
        }
        try await drain()
    }

    private struct Attempt: Sendable {
        let token: String
        let id: String
        let request: IMSendRequest
    }

    private func claim() async throws -> Attempt? {
        try await repository.database.pool.write { db -> Attempt? in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT m.*,t.text,t.rich_text_json,t.localization_key,p.payload_json,j.job_id FROM pending_job j
                JOIN message m ON m.message_id=j.ref_id LEFT JOIN message_text t ON m.message_id=t.message_id
                LEFT JOIN message_payload p ON p.message_id=m.message_id AND p.schema_version=2
                WHERE j.job_type=1 AND j.status=0 AND m.is_deleted=0 AND m.send_status=0
                AND (j.next_retry_at IS NULL OR j.next_retry_at<=?) ORDER BY m.local_id LIMIT 1
                """, arguments: [ChatMessageRepository.now]) else { return nil }
            let token = UUID().uuidString
            let id: String = row["message_id"]
            let job: String = row["job_id"]
            let request = try ChatMessageRepository.request(row)
            try db.execute(sql: "UPDATE pending_job SET status=1,attempt_id=? WHERE job_id=?", arguments: [token, job])
            try db.execute(sql: "UPDATE message SET send_status=1 WHERE message_id=?", arguments: [id])
            return Attempt(token: token, id: id, request: request)
        }
    }

    private func finish(_ attempt: Attempt, deferred: Bool, uncertain: Bool = false) async throws {
        try await repository.database.pool.write { db in
            let state = deferred ? 0 : 3
            try db.execute(sql: """
                UPDATE pending_job SET status=?,attempt_id=? WHERE job_type=1 AND ref_id=? AND attempt_id=?
                """, arguments: [state, uncertain ? attempt.token : nil, attempt.id, attempt.token])
            guard db.changesCount == 1 else { return }
            try db.execute(sql: "UPDATE message SET send_status=? WHERE message_id=? AND send_status=1",
                           arguments: [state, attempt.id])
        }
    }

    /// actor 在 await 期间允许重入。记录新请求，防止在最后一次空查询和退出之间漏掉新消息。
    func drain() async throws {
        try requireSession()
        guard !draining else { needsDrain = true; return }
        draining = true
        defer { draining = false }
        let current = epoch
        repeat {
            needsDrain = false
            while current == epoch, let attempt = try await claim() {
                guard current == epoch else { return }
                let confirmation: IMEnvelope
                do {
                    confirmation = try await provider.send(attempt.request)
                } catch {
                    guard current == epoch else { return }
                    if error as? IMFailure == .offline {
                        try await finish(attempt, deferred: true)
                        return
                    }
                    if error as? IMFailure != .rejected, provider.capabilities.contains(.lookup),
                       let known = try? await provider.lookup(clientID: attempt.request.clientID) {
                        confirmation = known
                    } else {
                        guard current == epoch else { return }
                        try await finish(attempt, deferred: false, uncertain: error as? IMFailure != .rejected)
                        continue
                    }
                }
                guard current == epoch else { return }
                guard confirmation.request == attempt.request else {
                    try await finish(attempt, deferred: false, uncertain: true)
                    throw IMFailure.identityConflict
                }
                try await repository.merge([confirmation])
            }
        } while needsDrain && current == epoch
    }
}

import Foundation
import GRDB

/// 账号级收发服务。消息一旦提交，即使页面释放也由发件队列负责确认或恢复。
actor ChatService {
    nonisolated let repository: ChatMessageRepository
    nonisolated let index: ChatSearchIndex
    let provider: any IMProvider
    private var listener: Task<Void, Never>?
    private var eventWorker: Task<Void, Never>?
    private var epoch = UUID()
    private var shutdown: Task<Void, Never>?
    private let expiration: @Sendable () -> Void

    /// 一个服务只服务于一次登录。旧引用不能重新连接或创建新的发件任务。
    private func requireSession() throws {
        guard shutdown == nil else { throw CancellationError() }
    }
    private var draining: Task<Void, Error>?
    private var needsDrain = false
    private var syncing: Task<Void, Error>?
    private var syncAgain = false
    nonisolated let transfers = ChatMediaTransfers()
    nonisolated var capabilities: IMCapabilities { provider.availableCapabilities }
    enum Connection: Sendable { case offline, connecting, online, expired, stopped }
    private var connections: [UUID: AsyncStream<Connection>.Continuation] = [:]
    private(set) var connection: Connection = .offline {
        didSet {
            guard oldValue != connection else { return }
            for output in connections.values { output.yield(connection) }
        }
    }

    /// 每个窗口收到独立的连接快照。授权过期与主动退出是终态，旧服务不能重新登录。
    func connectionUpdates() -> AsyncStream<Connection> {
        let (stream, output) = AsyncStream.makeStream(of: Connection.self, bufferingPolicy: .bufferingNewest(16))
        output.yield(connection)
        guard shutdown == nil else { output.finish(); return stream }
        let token = UUID()
        connections[token] = output
        output.onTermination = { [weak self] _ in Task { await self?.removeConnection(token) } }
        return stream
    }

    private func removeConnection(_ token: UUID) { connections[token] = nil }
    private var continuous: Bool { provider.capabilities.contains(.continuousSequence) }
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

    deinit {
        listener?.cancel()
        eventWorker?.cancel()
    }

    /// 适配器可能忽略任务取消，在登出后才完成建连。旧连接必须立即断开。
    private func connect() async throws {
        try requireSession()
        connection = .connecting
        do {
            try await provider.connect()
        } catch {
            if shutdown == nil {
                connection = .offline
                lastError = error
            }
            throw error
        }
        if shutdown != nil {
            await provider.disconnect()
            throw CancellationError()
        }
        connection = .online
    }

    func start(reclaimMedia: Bool = false) async throws {
        try requireSession()
        guard listener == nil else { return }
        let current = epoch
        let stream = provider.events
        // 普通事件保持到达顺序。授权过期不能排在慢下载或历史补拉之后，否则旧账号仍可能提交。
        let (events, input) = AsyncStream.makeStream(of: IMEvent.self)
        eventWorker = Task { [weak self] in
            for await event in events {
                guard !Task.isCancelled, let self else { break }
                await self.handle(event, epoch: current)
            }
        }
        listener = Task { [weak self] in
            defer { input.finish() }
            for await event in stream {
                guard !Task.isCancelled else { break }
                if case .authorizationExpired = event {
                    await self?.handle(event, epoch: current)
                    break
                }
                input.yield(event)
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
        eventWorker?.cancel()
        eventWorker = nil
        syncing?.cancel()
        // 注销时通知适配器取消在途发送。忽略取消的旧回调仍由会话标识拦截，待确认任务留给下次登录核对。
        draining?.cancel()
        typing.removeAll()
        for subscriber in subscribers.values { subscriber.finish() }
        subscribers.removeAll()
        if connection != .expired { connection = .stopped }
        for output in connections.values { output.finish() }
        connections.removeAll()
        let task = Task { [provider, transfers] in
            await transfers.close()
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
            case .message(let item): try await accept(item)
            case .delivered(let conversation, let client):
                try await repository.receipt(conversation: conversation, clientID: client, read: false)
            case .read(let conversation, let client):
                try await repository.receipt(conversation: conversation, clientID: client, read: true)
            case .typing(let conversation, let active):
                if active { typing.insert(conversation) } else { typing.remove(conversation) }
            case .connection(false):
                connection = .offline
                typing.removeAll()
            case .connection(true):
                let needsRecovery = connection == .offline
                connection = .online
                guard needsRecovery else { return }
                try await synchronize()
                try await drain()
            case .syncRequired: try await synchronize()
            case .authorizationExpired:
                connection = .expired
                expiration()
                await stop()
            }
        } catch { lastError = error }
    }

    /// 将页面附件转为当前账号的持久资源。入队前再次检查会话，失败时由存储层回收本批新文件。
    func submit(_ contents: [MessageContent], to conversation: String,
                draftRevision: Int64, lastClientID: String) async throws {
        try requireSession()
        let storage = ChatMediaStorage(database: repository.database)
        try await storage.prepare(contents) { bodies in
            try await self.send(bodies, to: conversation, draftRevision: draftRevision, lastClientID: lastClientID)
        }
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

    /// 临时断开保留订阅、凭证和待发队列。退出账号时由 stop 关闭本次服务。
    func disconnect() async {
        guard shutdown == nil else { return }
        connection = .offline
        typing.removeAll()
        await provider.disconnect()
    }

    /// 显式处理从断线到重连的状态，先同步已确认的消息，再重放仍在等待的任务。
    func reconnect() async throws {
        try await connect()
        try await synchronize()
        try await drain()
    }

    /// 同一账号只运行一条增量拉取链。并发触发时再查一次尾页，重连方等待补拉结束才恢复发送。
    func synchronize() async throws {
        try requireSession()
        if let syncing {
            syncAgain = true
            return try await syncing.value
        }
        let task = Task {
            defer { syncing = nil }
            repeat {
                syncAgain = false
                try await pullChanges()
            } while syncAgain
        }
        syncing = task
        try await task.value
    }

    private func pullChanges() async throws {
        var cursor = try await repository.database.pool.read {
            try String.fetchOne($0, sql: "SELECT cursor FROM sync_checkpoint WHERE biz_key='message'")
        }
        var seen = Set<String>()
        if let cursor { seen.insert(cursor) }
        while true {
            try requireSession()
            let batch = try await provider.changes(after: cursor, limit: 100)
            try requireSession()
            guard !batch.messages.isEmpty else { break }
            guard let next = batch.cursor, seen.insert(next).inserted else { throw IMFailure.invalidContent }
            _ = try await commitReceived(batch.messages, cursor: next)
            cursor = next
        }
        guard continuous, let history = provider as? any IMHistoryTransport else { return }
        for id in try await repository.incompleteSequences() {
            try await repair(id, using: history)
        }
    }

    /// 历史页允许与增量重叠。缺口未补齐就保留水位，下一次同步继续检查。
    private func repair(_ conversation: String, using history: any IMHistoryTransport) async throws {
        var cursor: String?
        var seen = Set<String>()
        repeat {
            try requireSession()
            let page = try await history.history(conversation: conversation, before: cursor, limit: 100)
            try requireSession()
            guard !page.messages.isEmpty else { return }
            guard page.messages.allSatisfy({ $0.request.conversation == conversation }) else {
                throw IMFailure.identityConflict
            }
            if let next = page.cursor, !seen.insert(next).inserted { throw IMFailure.invalidContent }
            guard try await commitReceived(page.messages) else { return }
            cursor = page.cursor
        } while cursor != nil
    }

    private func commitReceived(_ messages: [IMEnvelope], cursor: String? = nil) async throws -> Bool {
        var local: [IMEnvelope] = []
        var resolved: [String: (IMEnvelope, IMEnvelope)] = [:]
        for item in messages {
            try requireSession()
            guard case .custom = item.request.body else { local.append(item); continue }
            if let (original, value) = resolved[item.request.clientID], original == item {
                local.append(value)
            } else {
                let value = try await localEnvelope(item)
                resolved[item.request.clientID] = (item, value)
                local.append(value)
            }
        }
        try requireSession()
        return try await repository.commit(local, cursor: cursor, continuous: continuous)
    }

    private func accept(_ item: IMEnvelope) async throws {
        if try await commitReceived([item]) {
            try await synchronize()
        }
    }

    /// 先补拉，再逐条核对进程中断时的发送。只有可查询且幂等的服务允许自动重放。
    private func recover() async throws {
        let interrupted = try await repository.database.pool.write { db in
            try db.execute(sql: """
                UPDATE pending_job SET attempt_id=coalesce(attempt_id,job_id)
                WHERE job_type=1 AND status=1
                """)
            return try Row.fetchAll(db, sql: """
                SELECT m.*,t.text,t.rich_text_json,t.localization_key,p.payload_json,j.attempt_id,j.payload_json AS upload_json
                FROM pending_job j JOIN message m ON m.message_id=j.ref_id
                LEFT JOIN message_text t ON t.message_id=m.message_id
                LEFT JOIN message_payload p ON p.message_id=m.message_id AND p.schema_version=2
                WHERE j.job_type=1 AND j.status=1 AND m.is_deleted=0 ORDER BY m.local_id
                """).map { row in
                    try Attempt(row: row, token: row["attempt_id"])
                }
        }
        for attempt in interrupted {
            try requireSession()
            // 只完成了部分上传，消息尚未提交。受限服务也可以从已完成资源继续。
            if attempt.upload?.submitted == false {
                try await finish(attempt, deferred: true)
                continue
            }
            var replay = false
            if provider.capabilities.contains(.lookup) {
                do {
                    let confirmation = try await provider.lookup(clientID: attempt.request.clientID)
                    try requireSession()
                    if let confirmation {
                        guard confirmation.request == attempt.request else { throw IMFailure.identityConflict }
                        try await accept(confirmation)
                        continue
                    }
                    replay = provider.capabilities.contains(.idempotentSend)
                } catch {
                    try requireSession()
                    lastError = error
                }
            }
            try await finish(attempt, deferred: replay, uncertain: !replay)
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
        var request: IMSendRequest
        let upload: ChatUploadProgress?

        init(row: Row, token: String, requiresUpload: Bool = false) throws {
            self.token = token
            id = row["message_id"]
            request = try ChatMessageRepository.request(row)
            if let stored = try ChatUploadProgress.decode(row["upload_json"]) {
                upload = stored
                if stored.submitted { request.remoteResources = stored.resources }
            } else if requiresUpload, case .custom = request.body {
                upload = ChatUploadProgress()
            } else { upload = nil }
        }
    }

    private func claim() async throws -> Attempt? {
        let requiresUpload = provider is any IMMediaTransport
        return try await repository.database.pool.write { db -> Attempt? in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT m.*,t.text,t.rich_text_json,t.localization_key,p.payload_json,j.job_id,j.payload_json AS upload_json FROM pending_job j
                JOIN message m ON m.message_id=j.ref_id LEFT JOIN message_text t ON m.message_id=t.message_id
                LEFT JOIN message_payload p ON p.message_id=m.message_id AND p.schema_version=2
                WHERE j.job_type=1 AND j.status=0 AND m.is_deleted=0 AND m.send_status=0
                AND (j.next_retry_at IS NULL OR j.next_retry_at<=?) ORDER BY m.local_id LIMIT 1
                """, arguments: [ChatMessageRepository.now]) else { return nil }
            let token = UUID().uuidString
            let job: String = row["job_id"]
            let attempt = try Attempt(row: row, token: token, requiresUpload: requiresUpload)
            let json = try attempt.upload.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
            try db.execute(sql: "UPDATE pending_job SET status=1,attempt_id=?,payload_json=? WHERE job_id=?",
                           arguments: [token, json, job])
            try db.execute(sql: "UPDATE message SET send_status=1 WHERE message_id=?", arguments: [attempt.id])
            return attempt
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
        if let draining {
            needsDrain = true
            return try await draining.value
        }
        let task = Task {
            defer { draining = nil }
            try await sendPending()
        }
        draining = task
        try await task.value
    }

    /// 同一条消息的原件、缩略图和配对视频都完成后，才允许进入可能产生未知结果的提交阶段。
    private func upload(_ attempt: Attempt, progress: ChatUploadProgress) async throws -> [String: String] {
        guard let transport = provider as? any IMMediaTransport else { throw IMFailure.unsupported }
        let database = repository.database
        let storage = ChatMediaStorage(database: database)
        let attachment = try ChatMediaStorage.decode(attempt.request.body)
        let total = Set(attachment.localFileURLs).count
        return try await transfers.perform(.upload, request: attempt.request, completed: progress.resources.count,
                                           total: total) { report in
            var state = progress
            for token in attachment.localFileURLs {
                let name = token.lastPathComponent
                guard state.resources[name] == nil else { continue }
                try Task.checkCancellation()
                let file = try storage.resolve(token)
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw IMFailure.invalidContent
                }
                let remote = try await transport.upload(file: file, resourceID: name)
                try Task.checkCancellation()
                guard ChatMediaStorage.validRemoteID(remote) else {
                    throw IMFailure.invalidContent
                }
                state.resources[name] = remote
                try await state.save(in: database, id: attempt.id, token: attempt.token, resource: name)
                await report(state.resources.count)
            }
            return state.resources
        }
    }

    private func sendPending() async throws {
        let current = epoch
        try requireSession()
        repeat {
            needsDrain = false
            while current == epoch, var attempt = try await claim() {
                guard current == epoch else { return }
                // 不支持媒体的适配器仍可发送纯网页链接，不能把本机文件标识当成已上传的资源。
                if !capabilities.contains(.localMedia), attempt.upload == nil, case .custom = attempt.request.body,
                   try !ChatMediaStorage.decode(attempt.request.body).localFileURLs.isEmpty {
                    try await finish(attempt, deferred: false)
                    lastError = IMFailure.unsupported
                    continue
                }
                if let progress = attempt.upload {
                    do {
                        var state = progress
                        state.resources = try await upload(attempt, progress: progress)
                        try requireSession()
                        // 取消只在传输阶段有效，持久化提交标识后必须按未知结果恢复。
                        state.submitted = true
                        try await state.save(in: repository.database, id: attempt.id, token: attempt.token)
                        attempt.request.remoteResources = state.resources
                    } catch {
                        guard current == epoch else { return }
                        lastError = error
                        let offline = error as? IMFailure == .offline
                        try await finish(attempt, deferred: offline)
                        if offline { return }
                        continue
                    }
                }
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
                try await accept(confirmation)
            }
        } while needsDrain && current == epoch
    }
}

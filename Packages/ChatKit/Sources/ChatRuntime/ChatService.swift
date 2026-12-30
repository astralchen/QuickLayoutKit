import ChatCore
import ChatStorage
import Foundation

/// 账号级收发服务。消息一旦提交，即使页面释放也由发件队列负责确认或恢复。
actor ChatService {
    nonisolated let repository: ChatMessageRepository
    nonisolated let index: ChatSearchIndex
    let provider: any IMProvider
    private var subscription: ChatEventSubscription?
    // 生命周期跟随本次登录，普通离线和重连不会中断本机观察。
    private let snapshotSession = ChatSnapshotSession()
    private var epoch = UUID()
    private var shutdown: Task<Void, Never>?
    private let expiration: @Sendable () -> Void

    /// 一个服务只服务于一次登录。旧引用不能重新连接或创建新的发件任务。
    private func requireSession() throws {
        guard shutdown == nil else { throw CancellationError() }
    }
    private var draining: Task<Void, Error>?
    private var needsDrain = false
    /// 每次重连完成补拉后递增。普通入队不会增加代次，持续离线时不能反复重试。
    private(set) var recoveryGeneration: UInt64 = 0
    private var syncing: Task<Void, Error>?
    private var syncAgain = false
    /// 连接可用时补拉仍可能失败，不能用在线状态推断本机已经追平。
    enum SyncState: Sendable { case idle, syncing, failed, stopped }
    private(set) var syncState: SyncState = .idle
    private var started = false
    private var reportingReads: Task<Void, Never>?
    private var reportAgain = false
    private(set) var lastReadReportError: (any Error)?
    // 断线使当前恢复失效。只有新的重连请求才会安排下一轮，持续离线不自动循环。
    private var disconnectGeneration: UInt64 = 0
    private var recoveryRequest: (generation: UInt64, connectProvider: Bool)?
    private var reconnecting: Task<Void, Error>?
    nonisolated let transfers = ChatMediaTransfers()
    nonisolated var capabilities: IMCapabilities { provider.availableCapabilities }
    enum Connection: Sendable { case offline, connecting, online, expired, stopped }
    private var connections: [UUID: AsyncStream<Connection>.Continuation] = [:]
    private(set) var connection: Connection = .offline {
        didSet {
            guard oldValue != connection else { return }
            if connection == .offline { disconnectGeneration &+= 1 }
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
    private(set) var lastReceiptError: (any Error)?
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
        if subscription != nil { connection = .online }
    }

    /// 只在旧流已经结束时重新取流，保留模拟端跨断线存活的订阅。
    private func subscribeIfNeeded() {
        guard subscription == nil else { return }
        let current = epoch
        subscription = ChatEventSubscription(provider.events) { [weak self] event in
            await self?.handle(event, epoch: current)
        } ended: { [weak self] in
            await self?.streamEnded(epoch: current)
        }
    }

    func start(reclaimMedia: Bool = false) async throws {
        try requireSession()
        guard !started else { return }
        started = true
        let current = epoch
        do {
            subscribeIfNeeded()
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

    /// 自然结束时先处理完已入队事件，再释放订阅。断流不代表凭证过期。
    private func streamEnded(epoch current: UUID) {
        guard current == epoch else { return }
        subscription = nil
        connection = .offline
        typing.removeAll()
    }

    func stop() async {
        if let shutdown { await shutdown.value; return }
        epoch = UUID()
        snapshotSession.stop()
        subscription = nil
        syncState = .stopped
        reportingReads?.cancel()
        reconnecting?.cancel()
        syncing?.cancel()
        // 注销时通知适配器取消在途发送。忽略取消的旧回调仍由会话标识拦截，待确认任务留给下次登录核对。
        draining?.cancel()
        credentialRefresh?.cancel()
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
                try await restoreConnection(connectProvider: false)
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

    private var credentialRefresh: Task<Void, Error>?

    /// 宿主在凭证到期前主动续期。并发请求共享一次刷新，单个窗口取消不影响其他窗口。
    func refreshCredential() async throws {
        try requireSession()
        try Task.checkCancellation()
        guard let auth = provider as? any IMAuthentication else { throw IMFailure.unsupported }
        let refresh: Task<Void, Error>
        if let credentialRefresh {
            refresh = credentialRefresh
        } else {
            let current = epoch
            refresh = Task {
                defer { credentialRefresh = nil }
                try requireSession()
                do {
                    try await auth.refreshCredential()
                } catch {
                    try requireSession()
                    // 明确拒绝代表不能继续使用原登录。临时断网交由宿主稍后重试。
                    if error as? IMFailure == .rejected {
                        await handle(.authorizationExpired, epoch: current)
                    }
                    throw error
                }
                try requireSession()
            }
            credentialRefresh = refresh
        }
        try await refresh.value
        try requireSession()
        try Task.checkCancellation()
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
        try await restoreConnection(connectProvider: true)
    }

    /// 同一次断线的自动恢复和手动重连共用任务。新断线的请求等旧发送归还后再补拉、排空。
    private func restoreConnection(connectProvider: Bool) async throws {
        try requireSession()
        if recoveryRequest?.generation != disconnectGeneration {
            recoveryRequest = (disconnectGeneration, connectProvider)
        }
        if let reconnecting { return try await reconnecting.value }
        let task = Task {
            defer {
                recoveryRequest = nil
                reconnecting = nil
            }
            try requireSession()
            while let request = recoveryRequest, request.generation == disconnectGeneration {
                try requireSession()
                do {
                    if request.connectProvider {
                        subscribeIfNeeded()
                        try await connect()
                    }
                    guard recoveryRequest?.generation == request.generation else { continue }
                    try await synchronize()
                    try requireSession()
                    guard recoveryRequest?.generation == request.generation else { continue }
                    recoveryGeneration &+= 1
                    try await drain()
                    try requireSession()
                } catch {
                    // 已被新请求替代时，旧连接的失败不能吞掉下一轮恢复。退出始终是终态。
                    try requireSession()
                    if recoveryRequest?.generation == request.generation { throw error }
                }
                if recoveryRequest?.generation == request.generation { return }
            }
        }
        reconnecting = task
        try await task.value
    }

    /// 同一账号只运行一条增量拉取链。并发触发时再查一次尾页，重连方等待补拉结束才恢复发送。
    func synchronize() async throws {
        try requireSession()
        if let syncing {
            syncAgain = true
            return try await syncing.value
        }
        syncState = .syncing
        let task = Task {
            defer { syncing = nil }
            do {
                repeat {
                    syncAgain = false
                    try await pullChanges()
                    try requireSession()
                    do {
                        try await pullReceipts()
                        lastReceiptError = nil
                    } catch {
                        try requireSession()
                        lastReceiptError = error
                    }
                    try requireSession()
                } while syncAgain
                syncState = .idle
                scheduleReads()
            } catch {
                if shutdown == nil {
                    syncState = .failed
                    lastError = error
                }
                throw error
            }
        }
        syncing = task
        try await task.value
    }

    /// 回执同步失败不应阻止离线消息入库或发件恢复。保留错误和原游标，下次同步重试。
    private func pullReceipts() async throws {
        guard let transport = provider as? any IMReceiptHistoryTransport else { return }
        var cursor = try await repository.receiptCursor()
        var seen = Set<String>()
        if let cursor { seen.insert(cursor) }
        let limit = 100
        while true {
            try requireSession()
            let page = try await transport.receipts(after: cursor, limit: limit)
            try requireSession()
            if page.receipts.isEmpty {
                guard page.cursor == nil || page.cursor == cursor else { throw IMFailure.invalidContent }
                return
            }
            guard page.receipts.count <= limit, let next = page.cursor, !next.isEmpty,
                  seen.insert(next).inserted else { throw IMFailure.invalidContent }
            try await repository.applyReceipts(page.receipts, cursor: next)
            cursor = next
        }
    }

    private func pullChanges() async throws {
        var cursor = try await repository.messageCursor()
        var seen = Set<String>()
        if let cursor { seen.insert(cursor) }
        var expired: String?
        let limit = 100
        while true {
            try requireSession()
            let batch: IMBatch
            do {
                batch = try await provider.changes(after: cursor, limit: limit)
            } catch IMSyncFailure.cursorExpired {
                // 仅明确失效时从头重读一次。替代页提交前保留旧检查点，便于中断后重试。
                try requireSession()
                guard expired == nil, let invalid = cursor else { throw IMSyncFailure.cursorExpired }
                expired = invalid
                cursor = nil
                seen = [invalid]
                continue
            }
            try requireSession()
            if batch.messages.isEmpty {
                guard batch.cursor == nil || batch.cursor == cursor else { throw IMFailure.invalidContent }
                if cursor == nil, let expired { try await repository.clearExpiredCursor(expired) }
                break
            }
            guard batch.messages.count <= limit, let next = batch.cursor, !next.isEmpty,
                  seen.insert(next).inserted else { throw IMFailure.invalidContent }
            _ = try await commitReceived(batch.messages, cursor: next)
            cursor = next
        }
        guard continuous, let history = provider as? any IMHistoryTransport else { return }
        var firstFailure: (any Error)?
        for id in try await repository.incompleteSequences() {
            do {
                try await repair(id, using: history)
            } catch {
                // 单个会话的坏页不能阻塞其他会话。退出、取消或离线时则停止发起请求。
                try requireSession()
                if error is CancellationError || error as? IMFailure == .offline { throw error }
                if firstFailure == nil { firstFailure = error }
            }
        }
        if let firstFailure { throw firstFailure }
    }

    /// 历史页允许与增量重叠。缺口未补齐就保留水位，下一次同步继续检查。
    private func repair(_ conversation: String, using history: any IMHistoryTransport) async throws {
        var cursor: String?
        var seen = Set<String>()
        let limit = 100
        repeat {
            try requireSession()
            let page = try await history.history(conversation: conversation, before: cursor, limit: limit)
            try requireSession()
            guard page.messages.count <= limit else { throw IMFailure.invalidContent }
            if page.messages.isEmpty {
                guard page.cursor == nil else { throw IMFailure.invalidContent }
                return
            }
            guard page.messages.allSatisfy({ $0.request.conversation == conversation }) else {
                throw IMFailure.identityConflict
            }
            if let next = page.cursor, next.isEmpty || !seen.insert(next).inserted { throw IMFailure.invalidContent }
            guard try await commitReceived(page.messages) else { return }
            cursor = page.cursor
        } while cursor != nil
    }

    private func commitReceived(_ messages: [IMEnvelope], cursor: String? = nil) async throws -> Bool {
        var local: [ChatMessageRepository.Received] = []
        var resolved: [String: (IMEnvelope, IMEnvelope)] = [:]
        for item in messages {
            try requireSession()
            guard case .custom = item.request.body else { local.append(try .init(item)); continue }
            if let (original, value) = resolved[item.request.clientID], original == item {
                local.append(try .init(item, local: value))
            } else {
                let value = try await localEnvelope(item)
                resolved[item.request.clientID] = (item, value)
                local.append(try .init(item, local: value))
            }
        }
        try requireSession()
        return try await repository.commitPrepared(local, cursor: cursor, continuous: continuous)
    }

    private func accept(_ item: IMEnvelope) async throws {
        if try await commitReceived([item]) {
            try await synchronize()
        }
    }

    private enum Resolution {
        case confirmed(IMEnvelope)
        case unresolved(ChatMessageRepository.LookupState?)
    }

    /// 查询抛错不能作为服务端无记录的证明。无能力时不调用适配器。
    private func lookup(_ attempt: ChatMessageRepository.SendAttempt) async throws -> Resolution {
        try requireSession()
        guard capabilities.contains(.lookup) else { return .unresolved(nil) }
        let result: IMEnvelope?
        do {
            result = try await provider.lookup(clientID: attempt.request.clientID)
        } catch {
            try requireSession()
            lastError = error
            return .unresolved(.failed)
        }
        try requireSession()
        guard let result else { return .unresolved(.missing) }
        guard result.request == attempt.request, !result.serverID.isEmpty,
              (result.sequence ?? 1) > 0, !continuous || result.sequence != nil else {
            lastError = IMFailure.identityConflict
            return .unresolved(.conflict)
        }
        return .confirmed(result)
    }

    /// 先补拉，再逐条核对进程中断时的发送。只有可查询且幂等的服务允许自动重放。
    private func recover() async throws {
        let interrupted = try await repository.interruptedSends(includeUnknown: capabilities.contains(.lookup))
        for attempt in interrupted {
            try requireSession()
            // 上传尚未进入提交阶段，即使没有幂等能力也能从已保存的进度继续。
            if !attempt.awaitingConfirmation, attempt.upload?.submitted == false {
                try await repository.finishSend(attempt, as: .requeue)
                continue
            }
            let state: ChatMessageRepository.LookupState?
            switch try await lookup(attempt) {
            case .confirmed(let item):
                do {
                    try await accept(item)
                    continue
                } catch let error as IMFailure {
                    try requireSession()
                    lastError = error
                    state = .conflict
                }
            case .unresolved(let result):
                state = result
            }
            // 已向用户展示的未知结果只核对，不因重启反复自动重发。
            if attempt.awaitingConfirmation {
                if let state, !attempt.conflict {
                    try await repository.recordLookup(state, for: attempt)
                }
            } else if attempt.canReplayAutomatically(after: state, capabilities: capabilities) {
                try await repository.finishSend(attempt, as: .requeue)
            } else {
                try await repository.finishSend(attempt, as: .unknown, issue: .interrupted, lookup: state)
            }
        }
    }

    // MARK: - 窗口读取

    /// 每个窗口独立消费可取消的值快照，关闭一个窗口不会影响同账号的其他订阅。
    func observeInbox(conversations: [String]) throws -> ChatSnapshots<[ChatInboxRow]> {
        try requireSession()
        return repository.inbox(conversations: conversations, session: snapshotSession)
    }

    func inboxRow(_ conversation: String) async throws -> ChatInboxRow? {
        try requireSession()
        return try await repository.inboxRow(conversation)
    }

    /// 锚点定位和订阅分两步完成。窗口先发布定位页，再按同一上界处理交接期间的新消息。
    func page(_ conversation: String, keeping anchor: Int, limit: Int,
              expectedDeletionRevision: Int64?) async throws -> ChatTimeline {
        try requireSession()
        return try await repository.page(conversation, keeping: anchor, limit: limit,
                                         expectedDeletionRevision: expectedDeletionRevision)
    }

    func observeTimeline(_ conversation: String, limit: Int, before: ChatTimeline.Cursor?,
                         expectedDeletionRevision: Int64?, bindsInitialRevision: Bool) throws -> ChatSnapshots<ChatTimeline> {
        try requireSession()
        return repository.timeline(conversation, limit: limit, before: before,
                                   expectedDeletionRevision: expectedDeletionRevision, bindsInitialRevision: bindsInitialRevision,
                                   session: snapshotSession)
    }

    // MARK: - 详情页操作

    /// 详情回调只携带本地行号和会话标识。注销后拒绝新的写入，避免旧窗口把操作交给已关闭的连接池。
    func transcribe(_ localID: Int, conversation: String, attachmentID: UUID, text: String) async throws {
        try requireSession()
        try await repository.transcribe(localID, conversation: conversation, attachmentID: attachmentID, text: text)
    }

    func delete(in conversation: String, localID: Int?, expectedDeletionRevision: Int64? = nil) async throws {
        try requireSession()
        try await repository.delete(in: conversation, localID: localID, expectedDeletionRevision: expectedDeletionRevision)
    }

    func markRead(_ conversation: String, through latest: Int) async throws {
        try requireSession()
        try await repository.markRead(conversation, through: latest, report: provider is any IMReceiptTransport)
        scheduleReads()
    }

    /// 列表和详情页共用同一上报队列，远端故障不回滚已经完成的本机阅读。
    func update(_ id: String, preferences: ChatPreferenceChanges?, manualUnread: Bool?) async throws {
        try requireSession()
        try await persistSettings(id, preferences: preferences, manualUnread: manualUnread)
    }

    /// 目录已在退出前接收的编辑可以在停服后落库。已读补报仍由 scheduleReads 检查登录状态。
    func commitQueuedSettings(_ change: QueuedChatSettings) async throws {
        try await persistSettings(change.conversation, preferences: change.preferences,
                                  manualUnread: change.unread.map { $0 > 0 }, expectedDeletionRevision: change.deletionRevision)
    }

    private func persistSettings(_ id: String, preferences: ChatPreferenceChanges?, manualUnread: Bool?,
                                 expectedDeletionRevision: Int64? = nil) async throws {
        try await repository.update(id, preferences: preferences, manualUnread: manualUnread,
                                    report: provider is any IMReceiptTransport, expectedDeletionRevision: expectedDeletionRevision)
        if manualUnread == false { scheduleReads() }
    }

    /// 隔离验证和需要确认补报完成的调用方可以等待当前批次，页面无需等待网络。
    func waitForReadReports() async { await reportingReads?.value }

    /// 每次登录、重连或显式同步成功后重试。失败保留任务，不在离线期间循环请求。
    private func scheduleReads() {
        guard shutdown == nil, connection == .online, let transport = provider as? any IMReceiptTransport else { return }
        if reportingReads != nil { reportAgain = true; return }
        reportingReads = Task {
            defer { reportingReads = nil }
            repeat {
                reportAgain = false
                var failure: (any Error)?
                do {
                    try requireSession()
                    for report in try await repository.pendingReads() {
                        guard shutdown == nil, connection == .online else { return }
                        do {
                            try await transport.markRead(conversation: report.conversation, through: report.serverID)
                            try requireSession()
                            try await repository.finishRead(report)
                        } catch {
                            if failure == nil { failure = error }
                        }
                    }
                } catch {
                    failure = error
                }
                if shutdown == nil { lastReadReportError = failure }
            } while reportAgain && shutdown == nil && connection == .online
        }
    }

    /// 先在原会话内核对消息归属，查询期间若发生注销，下面的重试流程仍会检查会话。
    func retry(_ localID: Int, in conversation: String) async throws {
        try requireSession()
        guard let id = try await repository.retryIdentity(localID, in: conversation),
              !retrying.contains(id) else { return }
        try await retry(id)
        try requireSession()
        // 队列排空只表示这一轮处理完毕，详情页仍需区分该消息是已确认、离线排队还是失败。
        if let waiting = try await repository.uncertainSend(id) {
            throw waiting.conflict ? IMFailure.identityConflict : IMFailure.unknownResult
        }
        if let issue = try await repository.sendIssue(id), issue != .offline {
            throw IMFailure.rejected
        }
    }

    /// 等待查询期间允许 actor 重入，同一条消息只接受一次重试意图。
    private var retrying = Set<String>()

    func retry(_ messageID: String) async throws {
        try requireSession()
        guard retrying.insert(messageID).inserted else { return }
        defer { retrying.remove(messageID) }
        let safe = capabilities.contains(.idempotentSend)
        if let attempt = try await repository.uncertainSend(messageID) {
            try await synchronize()
            guard let current = try await repository.uncertainSend(messageID),
                  current.token == attempt.token else { return }
            try requireSession()
            switch try await lookup(current) {
            case .confirmed(let item):
                try await accept(item)
                return
            case .unresolved(let state):
                // 查询期间推送可能已经确认消息，其他窗口也可能已删除它。旧查询不能再提示失败或触发重发。
                guard try await repository.recordLookup(state, for: current) else { return }
                try current.validateManualRetry(after: state, capabilities: capabilities)
            }
        } else if !safe {
            try await synchronize()
        }
        try requireSession()
        try await repository.requeue(messageID, idempotent: safe)
        try await drain()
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
    private func upload(_ attempt: ChatMessageRepository.SendAttempt, progress: ChatUploadProgress) async throws -> [String: String] {
        guard let transport = provider as? any IMMediaTransport else { throw IMFailure.unsupported }
        let repository = self.repository
        let storage = ChatMediaStorage(database: repository.database)
        let attachment = try IMAttachmentCodec.decode(attempt.request.body)
        let tokens = Set(attachment.localFileURLs)
        let names = Set(tokens.map(\.lastPathComponent))
        guard Set(progress.resources.keys).isSubset(of: names),
              progress.resources.values.allSatisfy(IMAttachmentCodec.validRemoteID),
              !progress.submitted || progress.resources.count == names.count else {
            throw IMFailure.invalidContent
        }
        // 已提交的请求必须原样核对，不能用新资源替换结果未知的旧请求。
        if progress.submitted { return progress.resources }
        let verified = transport as? any IMVerifiedMediaTransport
        let total = names.count
        return try await transfers.perform(.upload, request: attempt.request, completed: progress.resources.count,
                                           total: total) { report in
            var state = progress
            for token in attachment.localFileURLs {
                let name = token.lastPathComponent
                try Task.checkCancellation()
                if let remote = state.resources[name] {
                    // 跨进程复用进度前重新核对内容，避免将被替换的文件配给已上传的旧标识。
                    if let verified {
                        let file = try storage.resolve(token)
                        do {
                            let expected = try await verified.fingerprint(remoteID: remote)
                            guard try IMMediaFingerprint.read(file) == expected else { throw IMFailure.identityConflict }
                        } catch IMMediaFailure.expired {
                            // 仅未提交的任务可恢复过期资源，要求适配器复核原始内容并返回原标识。
                            try Task.checkCancellation()
                            guard try await verified.upload(file: file, resourceID: name) == remote else {
                                throw IMFailure.identityConflict
                            }
                        }
                    }
                    continue
                }
                let file = try storage.resolve(token)
                let properties = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard properties.isRegularFile == true, properties.isSymbolicLink == false, let size = properties.fileSize else {
                    throw IMFailure.invalidContent
                }
                if case .file(let document) = attachment, document.fileURL == token {
                    guard document.byteCount == Int64(size) else { throw IMFailure.invalidContent }
                } else if size == 0 {
                    throw IMFailure.invalidContent
                }
                let remote = try await transport.upload(file: file, resourceID: name)
                try Task.checkCancellation()
                guard IMAttachmentCodec.validRemoteID(remote) else {
                    throw IMFailure.invalidContent
                }
                state.resources[name] = remote
                try await repository.saveUploadProgress(state, for: attempt, resource: name)
                await report(state.resources.count)
            }
            return state.resources
        }
    }

    /// 旧连接明确未提交时先归还任务。若新连接已经完成补拉并在等本轮发送，继续按原顺序领取。
    /// 同一代次只在任务确实归队时暂停。已确认或删除的旧任务不能截断在线队列。
    private func requeueOffline(_ attempt: ChatMessageRepository.SendAttempt, since generation: UInt64) async throws -> Bool {
        let requeued = try await repository.finishSend(attempt, as: .requeue, issue: .offline)
        return shutdown == nil && connection == .online && (!requeued || recoveryGeneration != generation)
    }

    private func sendPending() async throws {
        let current = epoch
        let requiresUpload = provider is any IMMediaTransport
        try requireSession()
        repeat {
            needsDrain = false
            while current == epoch, var attempt = try await repository.claimNextSend(requiresUpload: requiresUpload) {
                guard current == epoch else { return }
                // 上传路径会在读取资源前解码。直接发送也要重新校验，避免把入队后损坏的附件交给后台。
                if attempt.upload == nil, case .custom = attempt.request.body {
                    guard let attachment = try? IMAttachmentCodec.decode(attempt.request.body) else {
                        try await repository.finishSend(attempt, as: .failed, issue: .invalidContent)
                        lastError = IMFailure.invalidContent
                        continue
                    }
                    // 不支持媒体的适配器仍可发送纯网页链接，不能把本机文件标识当成已上传的资源。
                    if !capabilities.contains(.localMedia), !attachment.localFileURLs.isEmpty {
                        try await repository.finishSend(attempt, as: .failed, issue: .unsupported)
                        lastError = IMFailure.unsupported
                        continue
                    }
                }
                let generation = recoveryGeneration
                if let progress = attempt.upload {
                    do {
                        var state = progress
                        state.resources = try await upload(attempt, progress: progress)
                        try requireSession()
                        // 取消只在传输阶段有效，持久化提交标识后必须按未知结果恢复。
                        state.submitted = true
                        try await repository.saveUploadProgress(state, for: attempt)
                        attempt.request.remoteResources = state.resources
                    } catch {
                        guard current == epoch else { return }
                        lastError = error
                        if error as? IMFailure == .offline {
                            guard try await requeueOffline(attempt, since: generation) else { return }
                        } else {
                            try await repository.finishSend(attempt, as: .failed, issue: .upload)
                        }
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
                        guard try await requeueOffline(attempt, since: generation) else { return }
                        continue
                    }
                    if error as? IMFailure == .rejected {
                        try await repository.finishSend(attempt, as: .failed, issue: .rejected)
                        continue
                    }
                    switch try await lookup(attempt) {
                    case .confirmed(let item):
                        confirmation = item
                    case .unresolved(let state):
                        try await repository.finishSend(attempt, as: .unknown, issue: ChatSendIssue(error), lookup: state)
                        continue
                    }
                }
                guard current == epoch else { return }
                do {
                    guard confirmation.request == attempt.request else { throw IMFailure.identityConflict }
                    try await accept(confirmation)
                } catch let error as IMFailure {
                    // 无效确认不能把任务留在发送中，也不能阻塞同批后续消息。
                    guard current == epoch else { return }
                    lastError = error
                    try await repository.finishSend(attempt, as: .unknown, issue: ChatSendIssue(error))
                }
            }
        } while needsDrain && current == epoch
    }
}


/// 重发策略由服务按后台能力决定。仓库只保存尝试、查询结果和任务状态。
private extension ChatMessageRepository.SendAttempt {
    /// 重启恢复只重放已明确查无记录的幂等请求。用户已看到的未知结果仍需手动确认。
    func canReplayAutomatically(after state: ChatMessageRepository.LookupState?, capabilities: IMCapabilities) -> Bool {
        !awaitingConfirmation && !conflict && state == .missing && capabilities.contains(.idempotentSend)
    }

    /// 手动重试允许仅支持幂等的后台，但不能越过查询错误或身份冲突。
    func validateManualRetry(after state: ChatMessageRepository.LookupState?, capabilities: IMCapabilities) throws {
        guard !conflict, state != .conflict else { throw IMFailure.identityConflict }
        guard capabilities.contains(.idempotentSend), state != .failed else { throw IMFailure.unknownResult }
    }
}

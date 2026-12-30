import ChatCore
import Foundation
import GRDB

/// 模拟服务拥有独立日志。确认丢失时只能查询该日志，不能通过客户端主库猜测是否发送成功。
actor MockIMProvider: IMAccountMediaProvider, IMHistoryTransport, IMReceiptTransport, IMReceiptHistoryTransport {
    enum Fault {
        case reject, loseConfirmation
        #if DEBUG && targetEnvironment(simulator)
        case suspendBeforeCommit, skipReplyPush
        #endif
    }
    /// 合成器由本地演示环境提供。只接收已持久化的资源编号，不持有页面音频控制器。
    typealias AudioReply = @Sendable () async throws -> IMBody
    private let audioReply: AudioReply?
    typealias Delay = @Sendable (Int) async throws -> Void
    nonisolated let capabilities: IMCapabilities = [.idempotentSend, .continuousSequence, .receipts, .lookup, .localMedia]
    nonisolated let events: AsyncStream<IMEvent>
    private let output: AsyncStream<IMEvent>.Continuation
    private let server: DatabaseQueue
    private let delay: Delay
    private let sequenceFloor: [String: Int64]
    private let autoReply: Bool
    /// 同进程的模拟客户端只传递同步提示，具体水位仍从各自的回执游标补拉。
    private final class ReadNotifications {
        private let name: Notification.Name
        private let source = UUID()
        private let observer: any NSObjectProtocol

        init(url: URL, output: AsyncStream<IMEvent>.Continuation) {
            name = Notification.Name("MockIM.read." + url.standardizedFileURL.path)
            let sender = source
            observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                if note.object as? UUID != sender { output.yield(.syncRequired) }
            }
        }

        func publish() { NotificationCenter.default.post(name: name, object: source) }
        deinit { NotificationCenter.default.removeObserver(observer) }
    }

    private let logURL: URL?
    private var readNotifications: ReadNotifications?
    private var connected = false
    private var finished = false
    private var nextFault: Fault?
    private var replies: [String: Task<Void, Never>] = [:]
    private var epoch = UUID()

    init(logURL: URL? = nil, autoReply: Bool = true, fault: Fault? = nil,
         sequenceFloor: [String: Int64] = [:], audioReply: AudioReply? = nil,
         delay: @escaping Delay = { try await Task.sleep(nanoseconds: UInt64($0) * 1_000_000) }) throws {
        (events, output) = AsyncStream.makeStream(of: IMEvent.self)
        self.logURL = logURL
        self.sequenceFloor = sequenceFloor
        self.audioReply = audioReply
        self.delay = delay
        self.autoReply = autoReply
        self.nextFault = fault
        if let logURL {
            server = try DatabaseQueue(path: logURL.path)
        } else {
            server = try DatabaseQueue()
        }
        try server.write { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS event (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, conversation TEXT NOT NULL,
                    client TEXT NOT NULL UNIQUE, seq INTEGER NOT NULL, envelope BLOB NOT NULL,
                    UNIQUE(conversation, seq)
                );
                CREATE TABLE IF NOT EXISTS receipt_log (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, client TEXT NOT NULL REFERENCES event(client),
                    kind INTEGER NOT NULL, UNIQUE(client,kind)
                );
                CREATE TABLE IF NOT EXISTS read_position (
                    conversation TEXT PRIMARY KEY NOT NULL, seq INTEGER NOT NULL, server_id TEXT NOT NULL
                )
                """)
        }
    }

    func connect() {
        guard !finished else { return }
        if readNotifications == nil, let logURL {
            readNotifications = ReadNotifications(url: logURL, output: output)
        }
        connected = true
        output.yield(.connection(true))
    }

    func disconnect() {
        connected = false
        readNotifications = nil
        epoch = UUID()
        for task in replies.values { task.cancel() }
        replies.removeAll()
        output.yield(.connection(false))
    }

    /// 服务已停收。串行队列先处理已入队的日志操作，再关闭连接，不依赖宿主释放旧会话。
    func finishAccount() {
        guard !finished else { return }
        finished = true
        if connected { disconnect() }
        output.finish()
        try? server.close()
    }

    /// 只信任模拟日志中当前会话的入站消息。包内示例没有远端记录，保留本机已读即可。
    func markRead(conversation: String, through serverID: String) async throws {
        guard connected else { throw IMFailure.offline }
        if sequenceFloor[conversation] != nil, serverID.hasPrefix("sample.v1." + conversation + ".") { return }
        let advanced = try await server.write { db in
            guard let anchor = try Row.fetchOne(db, sql: """
                SELECT seq,client FROM event WHERE conversation=?
                AND json_extract(CAST(envelope AS TEXT),'$.serverID')=?
                AND json_extract(CAST(envelope AS TEXT),'$.request.sender')=conversation
                ORDER BY seq DESC LIMIT 1
                """, arguments: [conversation, serverID]) else { throw IMFailure.identityConflict }
            try db.execute(sql: """
                INSERT INTO read_position(conversation,seq,server_id) VALUES(?,?,?)
                ON CONFLICT(conversation) DO UPDATE SET seq=excluded.seq,server_id=excluded.server_id
                WHERE excluded.seq>read_position.seq
                """, arguments: [conversation, anchor["seq"] as Int64, serverID])
            if db.changesCount > 0 {
                try Self.record(db, clientID: anchor["client"], kind: .ownRead)
                return true
            }
            return false
        }
        if advanced { readNotifications?.publish() }
    }

    /// 模拟端把回执写入独立日志。即使当前没有订阅者，其他客户端也可以按自己的进度补拉。
    private static func record(_ db: Database, clientID: String, kind: IMReceipt.Kind) throws {
        try db.execute(sql: """
            INSERT OR IGNORE INTO receipt_log(client,kind) VALUES(?,?)
            """, arguments: [clientID, kind.rawValue])
    }

    private func notifyRead(_ request: IMSendRequest, epoch current: UUID) async throws {
        guard current == epoch else { return }
        try await server.write { db in try Self.record(db, clientID: request.clientID, kind: .read) }
        if current == epoch { output.yield(.read(conversation: request.conversation, clientID: request.clientID)) }
    }

    func receipts(after cursor: String?, limit: Int) async throws -> IMReceiptPage {
        guard connected else { throw IMFailure.offline }
        guard let after = Int64(cursor ?? "0"), after >= 0, limit > 0 else { throw IMFailure.invalidContent }
        return try await server.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT r.id,r.kind,e.envelope FROM receipt_log r JOIN event e ON e.client=r.client
                WHERE r.id>? ORDER BY r.id LIMIT ?
                """, arguments: [after, limit])
            let values = try rows.map { row -> IMReceipt in
                let message = try JSONDecoder().decode(IMEnvelope.self, from: row["envelope"])
                guard let kind = IMReceipt.Kind(rawValue: row["kind"]) else { throw IMFailure.invalidContent }
                return IMReceipt(conversation: message.request.conversation, clientID: message.request.clientID,
                                 serverID: message.serverID, kind: kind)
            }
            return IMReceiptPage(receipts: values, cursor: rows.last.map { String($0["id"] as Int64) } ?? cursor)
        }
    }

    func lookup(clientID: String) async throws -> IMEnvelope? {
        guard connected else { throw IMFailure.offline }
        return try await server.read { db in
            try Self.existing(db, clientID)
        }
    }

    private static func existing(_ db: Database, _ clientID: String) throws -> IMEnvelope? {
        try Data.fetchOne(db, sql: "SELECT envelope FROM event WHERE client=?", arguments: [clientID])
            .map { try JSONDecoder().decode(IMEnvelope.self, from: $0) }
    }

    /// 序号按会话分配，跨会话的同步游标则使用模拟服务自己的全局事件编号。
    private func append(_ request: IMSendRequest) async throws -> (IMEnvelope, Bool) {
        try await server.write { db in
            if let previous = try Self.existing(db, request.clientID) {
                guard previous.request == request else { throw IMFailure.identityConflict }
                return (previous, false)
            }
            let seq = try Int64.fetchOne(db, sql: "SELECT max(seq) FROM event WHERE conversation=?",
                                         arguments: [request.conversation]) ?? sequenceFloor[request.conversation, default: 0]
            let value = IMEnvelope(request: request, serverID: UUID().uuidString, sequence: seq + 1,
                                   time: Int64(Date().timeIntervalSince1970 * 1000))
            try db.execute(sql: "INSERT INTO event(conversation,client,seq,envelope) VALUES(?,?,?,?)",
                           arguments: [request.conversation, request.clientID, seq + 1, try JSONEncoder().encode(value)])
            if request.sender != request.conversation {
                try Self.record(db, clientID: request.clientID, kind: .delivered)
            }
            return (value, true)
        }
    }

    func send(_ request: IMSendRequest) async throws -> IMEnvelope {
        guard connected else { throw IMFailure.offline }
        let current = epoch
        let fault = nextFault
        nextFault = nil
        #if DEBUG && targetEnvironment(simulator)
        // 客户端已持久化请求，模拟端尚未落库。只暂停本实例的第一笔请求。
        if fault == .suspendBeforeCommit { try await Task.sleep(nanoseconds: 120_000_000_000) }
        #endif
        try await delay(250)
        try Task.checkCancellation()
        guard current == epoch else { throw IMFailure.offline }
        if fault == .reject { throw IMFailure.rejected }
        let (message, inserted) = try await append(request)
        guard current == epoch else { throw IMFailure.unknownResult }
        output.yield(.delivered(conversation: request.conversation, clientID: request.clientID))
        if autoReply && inserted {
            let previous = replies[request.conversation]
            replies[request.conversation] = Task { [weak self] in
                await previous?.value
                await self?.reply(to: request, epoch: current, fault: fault)
            }
        }
        if fault == .loseConfirmation { throw IMFailure.unknownResult }
        return message
    }

    private func reply(to request: IMSendRequest, epoch current: UUID, fault: Fault?) async {
        let id = request.conversation
        do {
            try await delay(300)
            guard current == epoch else { return }
            #if DEBUG && targetEnvironment(simulator)
            // 对应请求独享漏推故障。日志已提交，重启后只能从增量历史补回。
            if fault == .skipReplyPush {
                let reply = IMSendRequest(conversation: id, sender: id, clientID: "reply-" + request.clientID,
                                          body: .text("Recovered-" + request.body.summary),
                                          time: Int64(Date().timeIntervalSince1970 * 1000),
                                          automaticReplyTo: request.clientID)
                _ = try await append(reply)
                try await notifyRead(request, epoch: current)
                return
            }
            #endif
            try await notifyRead(request, epoch: current)
            guard current == epoch else { return }
            let attachment: Attachment?
            if case .custom = request.body { attachment = try IMAttachmentCodec.decode(request.body) }
            else { attachment = nil }
            if attachment == nil { output.yield(.typing(conversation: id, active: true)) }
            defer { if attachment == nil && current == epoch { output.yield(.typing(conversation: id, active: false)) } }
            // 合成与模拟阅读后的等待并行，回复队列仍按原发送顺序提交。
            async let wait: Void = delay(900)
            let body: IMBody
            if let attachment {
                if case .audio = attachment, let audioReply, let generated = try? await audioReply(),
                   let value = try? IMAttachmentCodec.decode(generated), case .audio = value {
                    body = generated
                } else {
                    body = try IMAttachmentCodec.encode(attachment.simulatedReply())
                }
            } else {
                body = .localized("imessage.reply.1")
            }
            try await wait
            guard current == epoch, !Task.isCancelled else { return }
            let reply = IMSendRequest(conversation: id, sender: id, clientID: "reply-" + request.clientID,
                                      body: body, time: Int64(Date().timeIntervalSince1970 * 1000),
                                      automaticReplyTo: request.clientID, remoteResources: request.remoteResources)
            let (message, _) = try await append(reply)
            if current == epoch { output.yield(.message(message)) }
        } catch {
            if current == epoch { output.yield(.syncRequired) }
        }
    }

    /// 历史分页按会话序号向前查询，与增量日志的全局行号分离。
    func history(conversation: String, before cursor: String?, limit: Int) async throws -> IMBatch {
        guard connected else { throw IMFailure.offline }
        guard limit > 0, cursor == nil || cursor.flatMap(Int64.init) != nil else { throw IMFailure.invalidContent }
        let boundary = cursor.flatMap(Int64.init)
        return try await server.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT seq,envelope FROM event WHERE conversation=? AND (? IS NULL OR seq<?)
                ORDER BY seq DESC LIMIT ?
                """, arguments: [conversation, boundary, boundary, limit])
            let messages = try rows.map { try JSONDecoder().decode(IMEnvelope.self, from: $0["envelope"]) }
            return IMBatch(messages: messages, cursor: messages.count == limit ? messages.last?.sequence.map(String.init) : nil)
        }
    }

    func changes(after cursor: String?, limit: Int) async throws -> IMBatch {
        guard connected else { throw IMFailure.offline }
        guard let last = Int64(cursor ?? "0"), last >= 0, limit > 0 else { throw IMFailure.invalidContent }
        return try await server.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT id,envelope FROM event WHERE id>? ORDER BY id LIMIT ?",
                                        arguments: [last, limit])
            return IMBatch(messages: try rows.map { try JSONDecoder().decode(IMEnvelope.self, from: $0["envelope"]) },
                           cursor: rows.last.map { String($0["id"] as Int64) } ?? cursor)
        }
    }
}

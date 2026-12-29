import Foundation
import GRDB

/// 每次登录对应一个观察作用域。锁只保护登记和停服状态，取消与唤醒都在锁外执行。
final class ChatSnapshotSession: @unchecked Sendable {
    private let lock = NSLock()
    private var observers: [UUID: AnyDatabaseCancellable]? = [:]

    fileprivate var isStopped: Bool { lock.withLock { observers == nil } }

    /// 只允许异步调度的观察在此启动。和停服串行，避免旧序列在关库后重新订阅。
    fileprivate func register(_ start: () -> AnyDatabaseCancellable) -> AnyDatabaseCancellable? {
        let id = UUID()
        let registered = lock.withLock {
            guard observers != nil else { return false }
            observers?[id] = start()
            return true
        }
        guard registered else { return nil }
        return AnyDatabaseCancellable { [weak self] in
            guard let self else { return }
            let observer = lock.withLock { observers?.removeValue(forKey: id) }
            observer?.cancel()
        }
    }

    func stop() {
        let active = lock.withLock {
            defer { observers = nil }
            return observers
        }
        active?.values.forEach { $0.cancel() }
    }
}

/// 每个迭代器直接持有一份 GRDB 观察，只缓冲最新一帧，避免多层转发丢掉分页交接首帧。
struct ChatSnapshots<Value: Sendable>: AsyncSequence, Sendable {
    fileprivate typealias Stream = AsyncThrowingStream<Value, Error>
    private let session: ChatSnapshotSession
    private let start: @Sendable (Stream.Continuation) -> AnyDatabaseCancellable

    fileprivate init(in pool: DatabasePool, session: ChatSnapshotSession,
                     fetch: @escaping @Sendable (Database) throws -> Value) where Value: Equatable {
        self.session = session
        let observation = ValueObservation.tracking(fetch).removeDuplicates()
        start = { output in
            observation.start(in: pool, scheduling: .task, onError: { output.finish(throwing: $0) },
                              onChange: { output.yield($0) })
        }
    }

    struct Iterator: AsyncIteratorProtocol {
        fileprivate var base: Stream.Iterator
        fileprivate let session: ChatSnapshotSession
        fileprivate let registration: AnyDatabaseCancellable?

        @concurrent mutating func next() async throws -> Value? {
            try Task.checkCancellation()
            guard registration != nil, !session.isStopped else { return nil }
            let snapshot = try await base.next()
            try Task.checkCancellation()
            // finish 仍会排出已经缓冲的值，停服后不能把它交给旧窗口。
            return session.isStopped ? nil : snapshot
        }
    }

    func makeAsyncIterator() -> Iterator {
        let (stream, output) = Stream.makeStream(bufferingPolicy: .bufferingNewest(1))
        let registration = session.register {
            let observer = start(output)
            return AnyDatabaseCancellable {
                output.finish()
                observer.cancel()
            }
        }
        // 释放迭代器、任务取消、查询失败都只撤销当前窗口的登记。
        output.onTermination = { [weak registration] _ in registration?.cancel() }
        return Iterator(base: stream.makeAsyncIterator(), session: session, registration: registration)
    }
}

/// 本地分页位置只在当前账号的会话中使用，不与远端同步游标互换。
struct ChatTimeline: Equatable, Sendable {
    struct Cursor: Equatable, Sendable {
        let bucket: Int
        /// 有序号时保存会话序号，无序号时保存时间排序值。
        let sequence: Int64
        let row: Int64
    }
    let messages: [Message]
    let older: Cursor?
    var newestClientID: String? = nil

    // 详情页最多保留首页和十页历史。跨过这个范围后移动查询边界，不再累加 LIMIT。
    static let step = 20
    static let capacity = 38 + 10 * step
    var upperBound: Cursor?
    var earlierBound: Cursor?
    var laterBound: Cursor?
    var latestID: Int?
    /// 仅目录尚无版本的多窗口详情需要随消息快照交付版本。
    var deletionRevision: Int64?
}

struct ChatInboxRow: Equatable, Sendable {
    let conversation: String
    let deletionRevision: Int64
    let invalidWallpaper: Bool
    let last: Message?
    let unread: Int
    let manualUnread: Bool
    let preferences: ChatPreferences
    let draft: ChatDraftSnapshot?
}

extension ChatMessageRepository {
    /// 查询整页所需的正文与回执，避免逐条读取内容表。外连接保留空会话。
    private static let fields = """
        m.local_id,m.sort_bucket,m.timeline_order,m.direction,m.local_time,m.send_status,m.delivery_status,
        m.msg_type,m.message_id,m.client_msg_id,p.payload_json,v.transcript,t.text,t.rich_text_json,t.localization_key,
        EXISTS(SELECT 1 FROM message_receipt r WHERE r.message_id=m.message_id AND r.receipt_type=2) AS peer_read
        """

    private func message(_ row: Row, in db: Database, summaryTime: Int64? = nil) throws -> Message {
        let outgoing = row["direction"] as Int == 1
        let state: MessageDeliveryState?
        if !outgoing { state = nil }
        else {
            switch row["send_status"] as Int {
            case 0, 1: state = .sending
            case 3: state = .failed
            default:
                if row["peer_read"] as Bool { state = .read }
                else if row["delivery_status"] as Int == 2 { state = .delivered }
                else { state = nil }
            }
        }
        let body: MessageContent
        if let payload: String = row["payload_json"] {
            if let stored = IMAttachmentCodec.storedAttachment(payload) {
                let media = ChatMediaStorage(database: database)
                var attachment = try stored.mappingDraftFiles(media.resolve)
                if case .audio(var audio) = attachment, let transcript: String = row["transcript"] {
                    audio.transcript = transcript
                    attachment = .audio(audio)
                }
                body = .attachment(attachment)
            } else {
                // 保留消息身份、顺序和回执，让目录摘要与详情页都能继续显示其余内容。
                body = .localized(key: "imessage.preview.unavailable")
            }
        } else if let key: String = row["localization_key"] { body = .localized(key: key) }
        else if let json: String = row["rich_text_json"] {
            body = .richText(try JSONDecoder().decode(MessageText.self, from: Data(json.utf8)))
        } else if let text: String = row["text"] { body = .userText(text) }
        else if let value = try ChatMediaStorage(database: database).legacyAttachment(
            db, messageID: row["message_id"], type: row["msg_type"]
        ) {
            body = .attachment(value)
        } else if (2...5).contains(row["msg_type"] as Int) {
            body = .localized(key: "imessage.preview.unavailable")
        } else { throw IMFailure.unsupported }
        // 目录沿用摘要事务确定的时间，防止发送端时钟偏差打乱排序。详情仍显示原消息时间。
        let time: Int64 = summaryTime ?? row["local_time"]
        return Message(id: row["local_id"], direction: outgoing ? .outgoing : .incoming,
                       content: body, sentAt: Date(timeIntervalSince1970: Double(time) / 1000),
                       deliveryState: state)
    }

    /// 降序多读一行判断是否还有更早的记录，按界面需要的时间正序返回。
    private func page(_ db: Database, conversation: String, before: ChatTimeline.Cursor?,
                      limit: Int, observing: Bool = false, excludingRevoked: Bool = false) throws -> ChatTimeline {
        guard (1...10000).contains(limit) else { throw IMFailure.invalidContent }
        var filter = excludingRevoked ? "AND m.revoke_status=0 " : ""
        var arguments: StatementArguments = [conversation]
        if let before {
            filter += "AND (m.sort_bucket,m.timeline_order,m.local_id)<(?,?,?)"
            arguments += [before.bucket, before.sequence, before.row]
        }
        arguments += [limit + 1]
        let rows = try Row.fetchAll(db, sql: """
            SELECT \(Self.fields) FROM message m LEFT JOIN message_text t ON t.message_id=m.message_id
            LEFT JOIN message_payload p ON p.message_id=m.message_id AND p.schema_version=2
            LEFT JOIN message_voice v ON v.message_id=m.message_id
            WHERE m.conversation_id=? AND m.is_deleted=0 \(filter)
            ORDER BY m.sort_bucket DESC,m.timeline_order DESC,m.local_id DESC LIMIT ?
            """, arguments: arguments)
        var cursor: ChatTimeline.Cursor?
        if rows.count > limit {
            cursor = Self.cursor(rows[limit - 1])
        }
        var page = ChatTimeline(messages: try rows.prefix(limit).reversed().map { try message($0, in: db) },
                                older: cursor, newestClientID: rows.first?["client_msg_id"])
        guard observing else { return page }
        page.latestID = page.messages.last?.id
        // 刚好满窗时也保留边界，下一次收信可能首次把阅读锚点挤出窗口。
        if rows.count >= ChatTimeline.capacity {
            // 下一窗口的上界不包含该行，恰好让出最新的 20 条。
            page.earlierBound = Self.cursor(rows[ChatTimeline.step - 1])
        }
        guard let before else { return page }
        // 与当前页使用同一读快照。只在边界以后的记录中前进一页，删除了边界行也能继续。
        let latest = try Row.fetchOne(db, sql: """
            SELECT local_id,client_msg_id FROM message WHERE conversation_id=? AND is_deleted=0
            ORDER BY sort_bucket DESC,timeline_order DESC,local_id DESC LIMIT 1
            """, arguments: [conversation])
        let latestID: Int? = latest?["local_id"]
        if page.messages.isEmpty || latestID == page.messages.last?.id {
            return try self.page(db, conversation: conversation, before: nil, limit: limit, observing: true)
        }
        page.upperBound = before
        page.latestID = latestID
        page.newestClientID = latest?["client_msg_id"]
        page.laterBound = try Self.boundary(db, in: conversation, from: before, offset: ChatTimeline.step)
        return page
    }

    /// 从起点开始数，返回窗口外第一条可见记录的排他上界。序号相同时按本地行号区分。
    private static func boundary(_ db: Database, in conversation: String, from start: ChatTimeline.Cursor,
                                 offset: Int) throws -> ChatTimeline.Cursor? {
        let next = try Row.fetchOne(db, sql: """
            SELECT sort_bucket,timeline_order,local_id FROM message WHERE conversation_id=? AND is_deleted=0
              AND (sort_bucket,timeline_order,local_id)>=(?,?,?)
            ORDER BY sort_bucket,timeline_order,local_id LIMIT 1 OFFSET ?
            """, arguments: [conversation, start.bucket, start.sequence, start.row, offset])
        return next.map(Self.cursor)
    }

    /// 在同一读快照中定位并取出扩容后的页面。锚点已删除或扩容后能容纳全部来信时返回尾页。
    func page(_ conversation: String, keeping anchor: Int, limit: Int,
              expectedDeletionRevision: Int64? = nil) async throws -> ChatTimeline {
        try await database.pool.read { db in
            try Self.checkDeletionRevision(expectedDeletionRevision, in: conversation, db: db)
            let row = try Row.fetchOne(db, sql: """
                SELECT sort_bucket,timeline_order,local_id FROM message
                WHERE conversation_id=? AND local_id=? AND is_deleted=0
                """, arguments: [conversation, anchor])
            let before = try row.flatMap { try Self.boundary(db, in: conversation, from: Self.cursor($0), offset: limit) }
            return try self.page(db, conversation: conversation, before: before, limit: limit, observing: true)
        }
    }

    private static func cursor(_ row: Row) -> ChatTimeline.Cursor {
        .init(bucket: row["sort_bucket"], sequence: row["timeline_order"], row: row["local_id"])
    }

    func page(_ conversation: String, before: ChatTimeline.Cursor? = nil, limit: Int = 38) async throws -> ChatTimeline {
        try await database.pool.read { try self.page($0, conversation: conversation, before: before, limit: limit) }
    }

    func timeline(_ conversation: String, limit: Int, before: ChatTimeline.Cursor? = nil,
                  expectedDeletionRevision: Int64? = nil, bindsInitialRevision: Bool = false,
                  session: ChatSnapshotSession = .init()) -> ChatSnapshots<ChatTimeline> {
        ChatSnapshots(in: database.pool, session: session) { db in
            // 目录和详情独立观察。详情先收到重建通知时，旧页也不能显示新消息或推进已读。
            let revision = try Self.checkDeletionRevision(expectedDeletionRevision, in: conversation, db: db,
                                                          bindsInitialRevision: bindsInitialRevision)
            var page = try self.page(db, conversation: conversation, before: before, limit: limit, observing: true)
            // 分页及锚点交接已有固定版本，在仓储内校验即可，保持两份页面的去重语义。
            if expectedDeletionRevision == nil { page.deletionRevision = revision }
            return page
        }
    }

    func inbox(conversations: [String]? = nil, session: ChatSnapshotSession = .init()) -> ChatSnapshots<[ChatInboxRow]> {
        ChatSnapshots(in: database.pool, session: session) { db in
            try self.loadInbox(db, conversations: conversations)
        }
    }

    /// 设置提交失败时从同一账号读取该联系人的已提交快照，不扩大目录的观察范围。
    func inboxRow(_ conversation: String) async throws -> ChatInboxRow? {
        try await database.pool.read { try self.loadInbox($0, conversations: [conversation]).first }
    }

    /// 逐行转换，避免在千条会话快照之外再保留整批 GRDB 行副本。
    /// 未指定范围时读取完整目录。指定联系人时先按主键过滤，再连接正文、草稿和资源表。
    func loadInbox(_ db: Database, conversations: [String]? = nil) throws -> [ChatInboxRow] {
        let filter: String
        if let conversations {
            guard !conversations.isEmpty else { return [] }
            let parameters = Array(repeating: "?", count: conversations.count).joined(separator: ",")
            filter = "AND c.conversation_id IN (\(parameters))"
        } else {
            filter = ""
        }
        let cursor = try Row.fetchCursor(db, sql: """
            SELECT c.conversation_id,c.unread_count,c.is_pinned,c.is_muted,c.last_message_time,
                   CASE WHEN json_valid(c.extra_json) THEN CAST(json_extract(c.extra_json,'$.deletionRevision') AS INTEGER) END AS deletion_revision,
                   coalesce(s.manual_unread,0) AS manual,s.cleared_at,cs.alias,b.color_value,d.content_json,\(Self.fields)
            FROM conversation c
            LEFT JOIN conversation_local_state s ON c.conversation_id=s.conversation_id
            LEFT JOIN conversation_setting cs ON cs.conversation_id=c.conversation_id
            LEFT JOIN chat_background b ON b.conversation_id=c.conversation_id AND b.scope_type=2
            LEFT JOIN draft d ON d.conversation_id=c.conversation_id
            LEFT JOIN message m ON c.last_message_id=m.message_id
            LEFT JOIN message_text t ON t.message_id=m.message_id
            LEFT JOIN message_payload p ON p.message_id=m.message_id AND p.schema_version=2
            LEFT JOIN message_voice v ON v.message_id=m.message_id
            WHERE c.is_hidden=0 \(filter)
            ORDER BY c.is_pinned DESC,c.sort_ts DESC,c.conversation_id
            """, arguments: StatementArguments(conversations ?? []))
        var items: [ChatInboxRow] = []
        while let row = try cursor.next() {
            let id: String = row["conversation_id"]
            let background: String? = row["color_value"]
            // 单条背景损坏时保留原始记录和提示，不能让其他会话的观察随解码错误一起终止。
            let wallpaper = background.flatMap { try? JSONDecoder().decode(ChatWallpaper.self, from: Data($0.utf8)) }
            // 列表只需要摘要。单条草稿损坏时保留原记录，进入详情仍由草稿仓储严格恢复并报告错误。
            let draftJSON: String? = row["content_json"]
            let draft = draftJSON.flatMap { try? ChatDraftRepository.decode($0, for: id) }
            let preferences = ChatPreferences(alias: row["alias"] ?? "", muted: row["is_muted"],
                                              pinned: row["is_pinned"], wallpaper: wallpaper ?? .system,
                                              historyCleared: (row["cleared_at"] as Int64?) != nil)
            items.append(ChatInboxRow(conversation: id,
                         deletionRevision: row["deletion_revision"] ?? 0, invalidWallpaper: background != nil && wallpaper == nil,
                         last: (row["local_id"] as Int64?) == nil ? nil : try message(row, in: db, summaryTime: row["last_message_time"]),
                         unread: row["unread_count"], manualUnread: row["manual"],
                         preferences: preferences, draft: draft))
        }
        return items
    }

    /// 从命中行的真实复合排序位置取前后邻居，避免按行号猜测乱序消息的位置。
    func context(_ localID: Int64, in conversation: String, radius: Int = 10) async throws -> [Message] {
        guard (1...100).contains(radius) else { throw IMFailure.invalidContent }
        return try await database.pool.read { db in
            guard let target = try Row.fetchOne(db, sql: """
                SELECT sort_bucket,timeline_order FROM message WHERE local_id=? AND conversation_id=? AND is_deleted=0 AND revoke_status=0
                """, arguments: [localID, conversation]) else { return [] }
            let cursor = ChatTimeline.Cursor(bucket: target["sort_bucket"], sequence: target["timeline_order"], row: localID)
            // 命中及两侧邻居使用相同的可见性条件，在限制条数前排除撤回项，避免泄露原文或占用半径。
            let earlier = try self.page(db, conversation: conversation, before: cursor, limit: radius,
                                        excludingRevoked: true).messages
            let newer = try Row.fetchAll(db, sql: """
                SELECT \(Self.fields) FROM message m LEFT JOIN message_text t ON t.message_id=m.message_id
                LEFT JOIN message_payload p ON p.message_id=m.message_id AND p.schema_version=2
                LEFT JOIN message_voice v ON v.message_id=m.message_id
                WHERE m.conversation_id=? AND m.is_deleted=0 AND m.revoke_status=0
                  AND (m.sort_bucket,m.timeline_order,m.local_id)>=(?,?,?)
                ORDER BY m.sort_bucket,m.timeline_order,m.local_id LIMIT ?
                """, arguments: [conversation, cursor.bucket, cursor.sequence, localID, radius + 1]).map { try self.message($0, in: db) }
            return earlier + newer
        }
    }

    func markRead(_ conversation: String, through latest: Int, report: Bool = false) async throws {
        try await database.pool.write { db in
            try Self.applyLocalRead(db, conversation: conversation, latest: latest, report: report)
        }
    }
}

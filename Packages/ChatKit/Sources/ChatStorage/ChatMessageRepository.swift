import ChatCore
import CryptoKit
import Foundation
import GRDB

/// 发送队列和消息记录共用主库。调用者只能在事务提交后请求传输。
package struct ChatMessageRepository: Sendable {
    package init(database: ChatDatabase) {
        self.database = database
    }

    package let database: ChatDatabase

    package static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    package static func ensureConversation(_ db: Database, account: String, id: String, time: Int64) throws {
        guard !id.isEmpty, id != account else { throw IMFailure.invalidContent }
        try db.execute(sql: """
            INSERT INTO contact(contact_id,user_id,wxid,type,created_at) VALUES(?,?,?,1,?)
            ON CONFLICT(contact_id) DO NOTHING
            """, arguments: [id, account, id, time])
        try db.execute(sql: """
            INSERT INTO conversation(conversation_id,user_id,biz_type,target_id,sort_ts,created_at)
            VALUES(?,?,1,?,?,?) ON CONFLICT(conversation_id) DO NOTHING
            """, arguments: [id, account, id, time, time])
        try db.execute(sql: "INSERT OR IGNORE INTO conversation_local_state(conversation_id) VALUES (?)", arguments: [id])
    }

    /// 只投影最后一条可见消息。未读根据实际新插入的入站消息递增，重放不会重复计数。
    package static func refresh(_ db: Database, conversation: String, unreadDelta: Int = 0) throws {
        let last = try Row.fetchOne(db, sql: """
            SELECT m.message_id, coalesce(m.server_time,m.local_time) AS sent, t.text
            FROM message m LEFT JOIN message_text t ON t.message_id=m.message_id
            WHERE m.conversation_id=? AND m.is_deleted=0
            ORDER BY m.sort_bucket DESC,m.timeline_order DESC,m.local_id DESC LIMIT 1
            """, arguments: [conversation])
        let id: String? = last?["message_id"]
        let time: Int64? = last?["sent"]
        let text: String? = last?["text"]
        try db.execute(sql: """
            UPDATE conversation SET last_message_id=?, last_message_time=?, last_message_digest=?,
                sort_ts=coalesce(?,created_at,0), unread_count=max(0,unread_count+?)
            WHERE conversation_id=?
            """, arguments: [id, time, text, time, unreadDelta, conversation])
    }

    /// 同一批次在同一事务里校验、插入并建立任务。文本内部空白及样式保持原样。
    @discardableResult
    package func enqueue(_ bodies: [IMBody], to conversation: String, draftRevision: Int64? = nil,
                 lastClientID: String = UUID().uuidString) async throws -> [String] {
        guard !bodies.isEmpty else { throw IMFailure.invalidContent }
        let time = Self.now
        return try await database.pool.write { db in
            try Self.ensureConversation(db, account: database.account, id: conversation, time: time)
            try db.execute(sql: "UPDATE conversation SET is_hidden=0 WHERE conversation_id=?", arguments: [conversation])
            var ids: [String] = []
            // 发起窗口在事务开始前持有批次末条消息的客户端标识，避免观察回调比发送返回更早。
            for (index, body) in bodies.enumerated() {
                let request = IMSendRequest(conversation: conversation, sender: database.account,
                                            clientID: index == bodies.count - 1 ? lastClientID : UUID().uuidString,
                                            body: body, time: time)
                let id = try Self.insert(db, request, incoming: false)
                try db.execute(sql: "INSERT INTO pending_job(job_id,job_type,ref_id,created_at) VALUES(?,1,?,?)",
                               arguments: [UUID().uuidString, id, time])
                ids.append(id)
            }
            if let draftRevision {
                try db.execute(sql: """
                    UPDATE conversation_local_state SET draft_revision=draft_revision+1
                    WHERE conversation_id=? AND draft_revision=?
                    """, arguments: [conversation, draftRevision])
                guard db.changesCount == 1 else { throw IMFailure.identityConflict }
                try db.execute(sql: "DELETE FROM draft WHERE conversation_id=? AND revision=?",
                               arguments: [conversation, draftRevision])
            }
            try Self.refresh(db, conversation: conversation)
            return ids
        }
    }

    private static func insert(_ db: Database, _ request: IMSendRequest, incoming: Bool) throws -> String {
        guard !request.clientID.isEmpty, !request.body.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw IMFailure.invalidContent }
        let id = UUID().uuidString
        let text = request.body.summary
        var rich: String?
        var key: String?
        var attachment: Attachment?
        switch request.body {
        case .text: break
        case .localized(let value): key = value
        case .rich(let value): rich = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        case .custom: attachment = try IMAttachmentCodec.decode(request.body)
        }
        try db.execute(sql: """
            INSERT INTO message(message_id,conversation_id,sender_id,client_msg_id,msg_type,direction,send_status,local_time)
            VALUES(?,?,?,?,?,?,?,?)
            """, arguments: [id, request.conversation, request.sender, request.clientID,
                             attachment?.databaseType ?? 1, incoming ? 2 : 1, incoming ? 2 : 0, request.time])
        if let attachment, case .custom(_, _, let payload) = request.body {
            try ChatMediaStorage.register(attachment, messageID: id, payload: payload, db: db)
            if let resources = request.remoteResources {
                // 已下载资源的映射与消息、未读和游标一起提交。缩略图原本只有路径，另存其远端身份。
                for token in Set(attachment.localFileURLs) {
                    let name = token.lastPathComponent
                    guard let remote = resources[name], IMAttachmentCodec.validRemoteID(remote) else {
                        throw IMFailure.invalidContent
                    }
                    try db.execute(sql: """
                        INSERT INTO media_resource(media_id,kind,local_path,format,remote_media_id,download_status)
                        VALUES(?,1,?,?,?,2)
                        ON CONFLICT(media_id) DO UPDATE SET remote_media_id=excluded.remote_media_id,download_status=2
                        WHERE local_path=excluded.local_path
                        """, arguments: [name, name, token.pathExtension, remote])
                }
            }
            return id
        }
        try db.execute(sql: "INSERT INTO message_text(message_id,text,rich_text_json,localization_key) VALUES (?,?,?,?)",
                       arguments: [id, text, rich, key])
        return id
    }

    /// 三个幂等键必须指向同一条记录。确认、推送与补拉共用此入口，身份冲突时整批回滚。
    package func merge(_ messages: [IMEnvelope], cursor: String? = nil) async throws {
        _ = try await commit(messages, cursor: cursor, continuous: false)
    }

    /// 连续序号只对声明该能力的服务生效。会话水位与增量游标必须和消息同事务提交。
    package func commit(_ messages: [IMEnvelope], cursor: String? = nil, continuous: Bool) async throws -> Bool {
        try await commitPrepared(messages.map { try Received($0) }, cursor: cursor, continuous: continuous)
    }

    /// 在写事务外计算原请求摘要，下载改写后的附件路径只用于本地展示。
    package struct Received: Sendable {
        package let item: IMEnvelope
        package let digest: String

        package init(_ original: IMEnvelope, local: IMEnvelope? = nil) throws {
            item = local ?? original
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            digest = Data(SHA256.hash(data: try encoder.encode(original.request))).base64EncodedString()
        }
    }

    package func commitPrepared(_ messages: [Received], cursor: String?, continuous: Bool) async throws -> Bool {
        try await database.pool.write { db in
            var conversations = Set<String>()
            for message in messages {
                let item = message.item
                if continuous {
                    guard item.sequence != nil else { throw IMFailure.invalidContent }
                    conversations.insert(item.request.conversation)
                }
                try merge(db, item, digest: message.digest)
            }
            if let cursor {
                try db.execute(sql: """
                    INSERT INTO sync_checkpoint(biz_key,cursor,updated_at) VALUES ('message',?,?)
                    ON CONFLICT(biz_key) DO UPDATE SET cursor=excluded.cursor,updated_at=excluded.updated_at
                    """, arguments: [cursor, Self.now])
            }
            var gap = false
            for id in conversations {
                if try Self.advanceSequence(db, conversation: id) { gap = true }
            }
            return gap
        }
    }

    /// 下载前和写事务内共用同一清空边界。无序号时按服务器时间判断。
    package static func localState(_ db: Database, conversation: String) throws -> Row? {
        try Row.fetchOne(db, sql: """
            SELECT s.cleared_through_seq,s.cleared_at,json_extract(c.extra_json,'$.readThroughSeq') AS read_through
            FROM conversation_local_state s JOIN conversation c USING(conversation_id) WHERE s.conversation_id=?
            """, arguments: [conversation])
    }

    package static func wasCleared(_ item: IMEnvelope, state: Row?) -> Bool {
        if let sequence = item.sequence, let boundary: Int64 = state?["cleared_through_seq"] {
            return sequence <= boundary
        }
        guard let cleared: Int64 = state?["cleared_at"] else { return false }
        return item.time <= cleared
    }

    /// 已清空的历史空洞和迟到的自动回复只保存核验回执所需的身份，不写入正文、附件或列表摘要。
    private static func insertDeletedIdentity(_ db: Database, item: IMEnvelope, incoming: Bool) throws {
        let request = item.request
        try db.execute(sql: """
            INSERT INTO message(message_id,conversation_id,sender_id,client_msg_id,server_msg_id,
                msg_type,direction,send_status,is_deleted,local_time,seq,sort_bucket,sort_seq)
            VALUES(?,?,?,?,?,1,?,2,1,?,?,?,?)
            """, arguments: [UUID().uuidString, request.conversation, request.sender, request.clientID, item.serverID,
                             incoming ? 2 : 1, request.time, item.sequence, item.sequence == nil ? 1 : 0, item.sequence ?? 0])
    }

    /// 对比下载改写前的原请求。已确认消息只保留摘要，删除时一并移除。示例导入不经过网络。
    package func merge(_ db: Database, _ item: IMEnvelope, digest: String? = nil) throws {
        let request = item.request
        let c = request.conversation
        let incoming = request.sender != database.account
        guard !item.serverID.isEmpty, !request.clientID.isEmpty,
              !incoming || request.sender == c, (item.sequence ?? 1) > 0 else { throw IMFailure.invalidContent }
        // 模拟回复与原消息有因果关联，已经删除的原消息不再触发旧回复。
        let ignoreReply: Bool
        if incoming, let original = request.automaticReplyTo {
            ignoreReply = try Int.fetchOne(db, sql: """
                SELECT is_deleted FROM message WHERE conversation_id=? AND client_msg_id=? AND direction=1
                """, arguments: [c, original]) == 1
        } else { ignoreReply = false }
        let rows = try Row.fetchAll(db, sql: """
            SELECT *,json_extract(extra_json,'$.requestV1') AS request_digest FROM message WHERE client_msg_id=?
            OR (conversation_id=? AND server_msg_id=?) OR (conversation_id=? AND seq=?)
            """, arguments: [request.clientID, c, item.serverID, c, item.sequence])
        let id: String
        var alreadyRead = false
        var unreadDelta = 0
        if let row = rows.first {
            let remote: String? = row["server_msg_id"]
            let client: String? = row["client_msg_id"]
            let seq: Int64? = row["seq"]
            guard rows.count == 1, row["conversation_id"] as String == c, row["sender_id"] as String == request.sender,
                  row["direction"] as Int == (incoming ? 2 : 1),
                  client == nil || client == request.clientID, remote == nil || remote == item.serverID,
                  seq == nil || item.sequence == nil || seq == item.sequence else { throw IMFailure.identityConflict }
            id = row["message_id"]
            if row["is_deleted"] as Bool {
                // 无序号的确认也有服务端身份。重复回放不能清除已经取得的序号。
                if remote == nil || (seq == nil && item.sequence != nil) {
                    let sequence = seq ?? item.sequence
                    try db.execute(sql: """
                        UPDATE message SET server_msg_id=?,seq=?,sort_bucket=?,sort_seq=? WHERE message_id=?
                        """, arguments: [item.serverID, sequence, sequence == nil ? 1 : 0, sequence ?? 0, id])
                }
                return
            }
            if !incoming, row["send_status"] as Int != 2 {
                try Self.validatePending(db, messageID: id, request: request)
            } else if let previous: String = row["request_digest"], let digest, previous != digest {
                throw IMFailure.identityConflict
            }
            if ignoreReply { return }
            // 先推送正文、后补序号时沿用原行号。已读行推进阅读位置，未读行只在落入已有水位时扣减一次。
            if incoming, seq == nil, let sequence = item.sequence {
                let through: Int64 = try Self.localState(db, conversation: c)?["read_through"] ?? 0
                if row["read_status"] as Bool {
                    if sequence > through { try Self.applyReadThrough(db, conversation: c, sequence: sequence) }
                } else if sequence <= through {
                    alreadyRead = true
                    unreadDelta = -1
                }
            }
        } else {
            let state = try Self.localState(db, conversation: c)
            if ignoreReply || Self.wasCleared(item, state: state) {
                try Self.insertDeletedIdentity(db, item: item, incoming: incoming)
                return
            }
            if incoming, let sequence = item.sequence, let through: Int64 = state?["read_through"] {
                alreadyRead = sequence <= through
            }
            try Self.ensureConversation(db, account: database.account, id: c, time: item.time)
            try db.execute(sql: "UPDATE conversation SET is_hidden=0 WHERE conversation_id=?", arguments: [c])
            id = try Self.insert(db, request, incoming: incoming)
            if incoming && !alreadyRead { unreadDelta = 1 }
        }
        // 同一序号同时决定排序和身份。具名参数防止与已读标记、服务端时间错位。
        try db.execute(sql: """
            UPDATE message SET server_msg_id=:server,client_msg_id=:client,seq=coalesce(:sequence,seq),
                extra_json=CASE WHEN :digest IS NULL THEN extra_json
                                ELSE json_set(coalesce(extra_json,'{}'),'$.requestV1',:digest) END,
                sort_bucket=CASE WHEN coalesce(:sequence,seq) IS NULL THEN 1 ELSE 0 END,
                sort_seq=coalesce(:sequence,seq,0),read_status=max(read_status,:alreadyRead),
                server_time=coalesce(server_time,:time),send_status=2,delivery_status=max(delivery_status,:delivery)
            WHERE message_id=:id
            """, arguments: ["server": item.serverID, "client": request.clientID, "sequence": item.sequence,
                             "digest": digest, "alreadyRead": alreadyRead, "time": item.time,
                             "delivery": incoming ? 0 : 1, "id": id])
        try db.execute(sql: "DELETE FROM pending_job WHERE job_type=1 AND ref_id=?", arguments: [id])
        try Self.refresh(db, conversation: c, unreadDelta: unreadDelta)
    }

    package func receipt(conversation: String, clientID: String, read: Bool) async throws {
        try await database.pool.write { db in
            // 回执可能先于服务端确认到达，保留证据，只有确认后才向页面展示。
            guard let id = try String.fetchOne(db, sql: """
                SELECT message_id FROM message WHERE client_msg_id=? AND conversation_id=?
                AND direction=1 AND is_deleted=0 AND (send_status<>3 OR EXISTS (
                    SELECT 1 FROM pending_job WHERE job_type=1 AND ref_id=message.message_id
                    AND status=3 AND attempt_id IS NOT NULL))
                """, arguments: [clientID, conversation]) else { return }
            try Self.applyPeerReceipt(db, id: id, conversation: conversation, read: read)
        }
    }

    package static func request(_ row: Row) throws -> IMSendRequest {
        let body: IMBody
        if let payload: String = row["payload_json"] {
            body = IMAttachmentCodec.storedBody(payload)
        } else if let key: String = row["localization_key"] {
            body = .localized(key)
        } else if let json: String = row["rich_text_json"] {
            body = .rich(try JSONDecoder().decode(MessageText.self, from: Data(json.utf8)))
        } else {
            guard let text: String = row["text"] else { throw IMFailure.invalidContent }
            body = .text(text)
        }
        guard let client: String = row["client_msg_id"] else { throw IMFailure.invalidContent }
        return IMSendRequest(conversation: row["conversation_id"], sender: row["sender_id"],
                             clientID: client, body: body, time: row["local_time"])
    }
}

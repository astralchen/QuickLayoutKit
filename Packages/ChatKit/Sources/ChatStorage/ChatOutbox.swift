import ChatCore
import Foundation
import GRDB

/// 只记录不透明的资源标识，不保存本机绝对路径。随发送任务一起删除。
package struct ChatUploadProgress: Codable, Sendable {
    package var resources: [String: String] = [:]
    package var submitted = false

    package static func decode(_ json: String?) throws -> Self? {
        guard let json else { return nil }
        return try JSONDecoder().decode(Self.self, from: Data(json.utf8))
    }
}

/// 任务只保存最近一次失败的分类，不写入厂商错误正文、凭证或文件路径。
package enum ChatSendIssue: String, Sendable {
    case offline, rejected, unknownResult, identityConflict, unsupported, invalidContent
    case transport, upload, interrupted

    package init(_ error: any Error) {
        switch error as? IMFailure {
        case .offline: self = .offline
        case .rejected: self = .rejected
        case .unknownResult: self = .unknownResult
        case .identityConflict: self = .identityConflict
        case .unsupported: self = .unsupported
        case .invalidContent: self = .invalidContent
        case nil: self = .transport
        }
    }
}

/// 发件任务和消息状态始终在同一个写事务中更新。网络调用、重连及重放策略由 ChatService 决定。
extension ChatMessageRepository {
    /// 领取新任务和恢复中断任务必须使用同一组正文、资源进度及令牌字段。
    private static let pendingSendSQL = """
        SELECT m.*,t.text,t.rich_text_json,t.localization_key,p.payload_json,
               j.job_id,j.attempt_id,json_extract(j.payload_json,'$.issue') AS send_issue,
               json_extract(j.payload_json,'$.lookup') AS lookup_state,
               CASE WHEN json_type(j.payload_json,'$.resources') IS NOT NULL THEN j.payload_json END AS upload_json
        FROM pending_job j JOIN message m ON m.message_id=j.ref_id
        LEFT JOIN message_text t ON t.message_id=m.message_id
        LEFT JOIN message_payload p ON p.message_id=m.message_id AND p.schema_version=2
        WHERE j.job_type=1 AND m.is_deleted=0
        """

    /// 诊断随任务确认或删除而消失，旧任务没有该字段时仍以状态和尝试令牌为准。
    package func sendIssue(_ messageID: String) async throws -> ChatSendIssue? {
        try await database.pool.read { db in
            try String.fetchOne(db, sql: """
                SELECT json_extract(payload_json,'$.issue') FROM pending_job WHERE job_type=1 AND ref_id=?
                """, arguments: [messageID]).flatMap(ChatSendIssue.init(rawValue:))
        }
    }

    /// 直接确认、推送与补拉都必须匹配原发件请求，包括已提交的远端资源映射。
    package static func validatePending(_ db: Database, messageID: String, request: IMSendRequest) throws {
        guard let row = try Row.fetchOne(db, sql: pendingSendSQL + " AND m.message_id=?", arguments: [messageID])
        else { throw IMFailure.identityConflict }
        let attempt = try SendAttempt(row: row, token: row["attempt_id"] ?? "")
        guard attempt.request == request, attempt.upload?.submitted != false else {
            throw IMFailure.identityConflict
        }
    }

    /// 查询只处理仍保留原尝试的未知结果。明确失败无需等待远端查重。
    package func uncertainSend(_ messageID: String) async throws -> SendAttempt? {
        try await database.pool.read { db in
            guard let row = try Row.fetchOne(db, sql: """
                \(Self.pendingSendSQL)
                AND j.ref_id=? AND j.status=3 AND m.send_status=3 AND j.attempt_id IS NOT NULL
                """, arguments: [messageID]) else { return nil }
            return try SendAttempt(row: row, token: row["attempt_id"])
        }
    }

    /// 返回查询结果是否仍属于当前尝试。没有查询能力或需要保留已有冲突时，只核对令牌。
    @discardableResult
    package func recordLookup(_ state: LookupState?, for attempt: SendAttempt) async throws -> Bool {
        guard let state, !attempt.conflict || state == .conflict else {
            return try await uncertainSend(attempt.id)?.token == attempt.token
        }
        return try await database.pool.write { db in
            try db.execute(sql: """
                UPDATE pending_job SET payload_json=json_set(coalesce(payload_json,'{}'),'$.lookup',?)
                WHERE job_type=1 AND ref_id=? AND status=3 AND attempt_id=?
                """, arguments: [state.rawValue, attempt.id, attempt.token])
            return db.changesCount == 1
        }
    }

    /// 恢复中断的发送时沿用原尝试标识，防止迟到的回调改写下一次重试。
    package func interruptedSends(includeUnknown: Bool = false) async throws -> [SendAttempt] {
        try await database.pool.write { db in
            try db.execute(sql: """
                UPDATE pending_job SET attempt_id=coalesce(attempt_id,job_id)
                WHERE job_type=1 AND status=1
                """)
            return try Row.fetchAll(db, sql: """
                \(Self.pendingSendSQL)
                AND (j.status=1 OR (? AND j.status=3 AND j.attempt_id IS NOT NULL))
                ORDER BY m.local_id
                """, arguments: [includeUnknown]).map { row in
                    try SendAttempt(row: row, token: row["attempt_id"])
                }
        }
    }

    /// 非幂等发送须先确认上次结果。只有已失败且仍可见的消息能重新排队。
    package func requeue(_ messageID: String, idempotent: Bool) async throws {
        try await database.pool.write { db in
            // 缺少幂等能力且上次结果未知时，手动重试也要等待补拉确认。
            if !idempotent, try Int.fetchOne(db, sql: """
                SELECT 1 FROM pending_job WHERE job_type=1 AND ref_id=? AND status=3 AND attempt_id IS NOT NULL
                """, arguments: [messageID]) != nil { throw IMFailure.unknownResult }
            try db.execute(sql: """
                UPDATE message SET send_status=0 WHERE message_id=? AND direction=1 AND send_status=3 AND is_deleted=0
                """, arguments: [messageID])
            guard db.changesCount == 1 else { return }
            try db.execute(sql: """
                UPDATE pending_job SET status=0,retry_count=retry_count+1,attempt_id=NULL,
                    payload_json=json_remove(payload_json,'$.issue','$.lookup')
                WHERE job_type=1 AND ref_id=? AND status=3
                """, arguments: [messageID])
            guard db.changesCount == 1 else { throw IMFailure.invalidContent }
        }
    }

    /// 区分查询失败和确实查不到，身份冲突必须等待有效确认。
    package enum LookupState: String, Sendable { case missing, failed, conflict }

    package struct SendAttempt: Sendable {
        package let conflict: Bool
        package let awaitingConfirmation: Bool
        package let token: String
        package let id: String
        package var request: IMSendRequest
        package let upload: ChatUploadProgress?

        fileprivate init(row: Row, token: String, requiresUpload: Bool = false) throws {
            awaitingConfirmation = row["send_status"] as Int == 3
            conflict = row["send_issue"] as String? == ChatSendIssue.identityConflict.rawValue
                || row["lookup_state"] as String? == LookupState.conflict.rawValue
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

    /// 原子领取最早的可发送任务，锁定本次发送和上传使用的标识。
    package func claimNextSend(requiresUpload: Bool) async throws -> SendAttempt? {
        return try await database.pool.write { db -> SendAttempt? in
            guard let row = try Row.fetchOne(db, sql: """
                \(Self.pendingSendSQL)
                AND j.status=0 AND m.send_status=0
                AND (j.next_retry_at IS NULL OR j.next_retry_at<=?) ORDER BY m.local_id LIMIT 1
                """, arguments: [ChatMessageRepository.now]) else { return nil }
            let token = UUID().uuidString
            let job: String = row["job_id"]
            let attempt = try SendAttempt(row: row, token: token, requiresUpload: requiresUpload)
            let json = try attempt.upload.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
            try db.execute(sql: "UPDATE pending_job SET status=1,attempt_id=?,payload_json=? WHERE job_id=?",
                           arguments: [token, json, job])
            try db.execute(sql: "UPDATE message SET send_status=1 WHERE message_id=?", arguments: [attempt.id])
            return attempt
        }
    }

    /// 只有结果未知时才保留尝试令牌，供缺少幂等能力的服务在重试前核对。
    package enum SendDisposition: Sendable {
        case requeue
        case failed
        case unknown
    }

    /// 返回本次状态转换是否生效。确认、删除或重试使旧令牌失效后，旧回调也不能控制后续发送。
    @discardableResult
    package func finishSend(_ attempt: SendAttempt, as disposition: SendDisposition, issue: ChatSendIssue? = nil,
                    lookup: LookupState? = nil) async throws -> Bool {
        try await database.pool.write { db in
            let state = disposition == .requeue ? 0 : 3
            try db.execute(sql: """
                UPDATE pending_job SET status=?,attempt_id=?,
                    payload_json=json_set(coalesce(payload_json,'{}'),'$.issue',?,'$.lookup',?)
                WHERE job_type=1 AND ref_id=? AND attempt_id=? AND status=1
                """, arguments: [state, disposition == .unknown ? attempt.token : nil, issue?.rawValue,
                                  lookup?.rawValue, attempt.id, attempt.token])
            guard db.changesCount == 1 else { return false }
            try db.execute(sql: "UPDATE message SET send_status=? WHERE message_id=? AND send_status=1",
                           arguments: [state, attempt.id])
            guard db.changesCount == 1 else { throw IMFailure.invalidContent }
            return true
        }
    }

    /// 每完成一个资源就提交进度。删除消息或替换尝试后，旧结果不得写入或继续提交消息。
    package func saveUploadProgress(_ progress: ChatUploadProgress, for attempt: SendAttempt, resource: String? = nil) async throws {
        let json = String(decoding: try JSONEncoder().encode(progress), as: UTF8.self)
        try await database.pool.write { db in
            try db.execute(sql: """
                UPDATE pending_job SET payload_json=?
                WHERE job_type=1 AND ref_id=? AND attempt_id=? AND status=1
                """, arguments: [json, attempt.id, attempt.token])
            guard db.changesCount == 1 else { throw CancellationError() }
            if let resource, let remote = progress.resources[resource] {
                try db.execute(sql: """
                    INSERT INTO media_resource(media_id,kind,local_path,remote_media_id,upload_status)
                    VALUES(?,1,?,?,2)
                    ON CONFLICT(media_id) DO UPDATE SET remote_media_id=excluded.remote_media_id,upload_status=2
                    WHERE local_path=excluded.local_path
                    """, arguments: [resource, resource, remote])
                // 缩略图可能只有原件记录中的附属路径，补建独立映射时不可覆盖其他文件。
                guard db.changesCount == 1 else { throw IMFailure.identityConflict }
            }
        }
    }
}

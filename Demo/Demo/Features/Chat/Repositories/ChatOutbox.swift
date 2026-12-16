import Foundation
import GRDB

/// 发件任务和消息状态始终在同一个写事务中更新。网络调用、重连及重放策略由 ChatService 决定。
extension ChatMessageRepository {
    /// 恢复中断的发送时沿用原尝试标识，防止迟到的回调改写下一次重试。
    func interruptedSends() async throws -> [SendAttempt] {
        try await database.pool.write { db in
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
                    try SendAttempt(row: row, token: row["attempt_id"])
                }
        }
    }

    /// 非幂等发送须先确认上次结果。只有已失败且仍可见的消息能重新排队。
    func requeue(_ messageID: String, idempotent: Bool) async throws {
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
                UPDATE pending_job SET status=0,retry_count=retry_count+1,attempt_id=NULL
                WHERE job_type=1 AND ref_id=? AND status=3
                """, arguments: [messageID])
            guard db.changesCount == 1 else { throw IMFailure.invalidContent }
        }
    }

    struct SendAttempt: Sendable {
        let token: String
        let id: String
        var request: IMSendRequest
        let upload: ChatUploadProgress?

        fileprivate init(row: Row, token: String, requiresUpload: Bool = false) throws {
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
    func claimNextSend(requiresUpload: Bool) async throws -> SendAttempt? {
        return try await database.pool.write { db -> SendAttempt? in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT m.*,t.text,t.rich_text_json,t.localization_key,p.payload_json,j.job_id,j.payload_json AS upload_json FROM pending_job j
                JOIN message m ON m.message_id=j.ref_id LEFT JOIN message_text t ON m.message_id=t.message_id
                LEFT JOIN message_payload p ON p.message_id=m.message_id AND p.schema_version=2
                WHERE j.job_type=1 AND j.status=0 AND m.is_deleted=0 AND m.send_status=0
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

    /// 删除或重试已经替换令牌时，旧结果不再改变消息状态。
    func finishSend(_ attempt: SendAttempt, deferred: Bool, uncertain: Bool = false) async throws {
        try await database.pool.write { db in
            let state = deferred ? 0 : 3
            try db.execute(sql: """
                UPDATE pending_job SET status=?,attempt_id=? WHERE job_type=1 AND ref_id=? AND attempt_id=?
                """, arguments: [state, uncertain ? attempt.token : nil, attempt.id, attempt.token])
            guard db.changesCount == 1 else { return }
            try db.execute(sql: "UPDATE message SET send_status=? WHERE message_id=? AND send_status=1",
                           arguments: [state, attempt.id])
        }
    }
}

extension ChatUploadProgress {
    /// 每完成一个资源就提交进度。删除消息或替换尝试后，旧结果不得写入或继续提交消息。
    func save(in database: ChatDatabase, id: String, token: String, resource: String? = nil) async throws {
        let json = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        try await database.pool.write { db in
            try db.execute(sql: """
                UPDATE pending_job SET payload_json=?
                WHERE job_type=1 AND ref_id=? AND attempt_id=? AND status=1
                """, arguments: [json, id, token])
            guard db.changesCount == 1 else { throw CancellationError() }
            if let resource, let remote = resources[resource] {
                try db.execute(sql: """
                    UPDATE media_resource SET remote_media_id=?,upload_status=2
                    WHERE media_id=? AND local_path=?
                    """, arguments: [remote, resource, resource])
            }
        }
    }
}

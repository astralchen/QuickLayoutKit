import ChatCore
import Foundation
import GRDB

extension ChatMessageRepository {
    /// 迟到的转写只更新当前会话中同一条未删除的语音，不重复启动发送或自动回复。
    package func transcribe(_ localID: Int, conversation: String, attachmentID: UUID, text: String) async throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        try await database.pool.write { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT message_id,payload_json FROM message LEFT JOIN message_payload USING(message_id)
                WHERE local_id=? AND conversation_id=? AND msg_type=3 AND is_deleted=0
                """, arguments: [localID, conversation]) else { return }
            if let payload: String = row["payload_json"] {
                let stored = try IMAttachmentCodec.decode(IMAttachmentCodec.storedBody(payload))
                guard stored.id == attachmentID else { return }
            } else {
                guard ChatMediaStorage.legacyID(row["message_id"]) == attachmentID else { return }
            }
            try db.execute(sql: "UPDATE message_voice SET transcript=?,transcript_status=1 WHERE message_id=? AND transcript IS NULL",
                           arguments: [text, row["message_id"] as String])
        }
    }

    package func retryIdentity(_ localID: Int, in conversation: String) async throws -> String? {
        try await database.pool.read { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT message_id,send_status FROM message WHERE local_id=? AND conversation_id=?
                AND is_deleted=0 AND direction=1
                """, arguments: [localID, conversation]) else { throw IMFailure.invalidContent }
            // 菜单展示后可能已收到确认，过期的点击不应再次发送或提示失败。
            guard row["send_status"] as Int == 3 else { return nil }
            return row["message_id"]
        }
    }

    /// 只在整会话删除时推进版本。清空历史也会改变 generation，不能用它拒绝仍有效的设置。
    /// 首次打开的详情可在读取消息的快照内取得版本。只有查明确无记录的读取才使用初始值。
    @discardableResult
    package static func checkDeletionRevision(_ expected: Int64?, in conversation: String, db: Database,
                                      bindsInitialRevision: Bool = false) throws -> Int64? {
        guard expected != nil || bindsInitialRevision else { return nil }
        let current = try Int64.fetchOne(db, sql: """
            SELECT coalesce(json_extract(extra_json,'$.deletionRevision'),0)
            FROM conversation WHERE conversation_id=?
            """, arguments: [conversation]) ?? (bindsInitialRevision ? 0 : nil)
        if let expected, current != expected { throw IMFailure.identityConflict }
        return current
    }

    /// 删除消息时保留去重身份，清理正文及任务。清空会话不会清除正在编辑的草稿。
    package func delete(in conversation: String, localID: Int? = nil, removeConversation: Bool = false,
                expectedDeletionRevision: Int64? = nil) async throws {
        try await writeReclaimingWallpaper(for: removeConversation ? conversation : nil) { db in
            try Self.checkDeletionRevision(expectedDeletionRevision, in: conversation, db: db)
            let filter = localID == nil ? "" : " AND local_id=?"
            var args: StatementArguments = [conversation]
            if let localID { args += [localID] }
            let targets = "SELECT message_id FROM message WHERE conversation_id=? AND is_deleted=0" + filter
            let unread = try Int.fetchOne(db, sql: """
                SELECT count(*) FROM message WHERE conversation_id=? AND is_deleted=0 AND direction=2 AND read_status=0
                """ + filter, arguments: args) ?? 0
            try db.execute(sql: "DELETE FROM pending_job WHERE job_type=1 AND ref_id IN (\(targets))", arguments: args)
            try db.execute(sql: """
                DELETE FROM pending_job WHERE job_type=7 AND job_id=? AND ref_id IN (\(targets))
                """, arguments: StatementArguments(["read." + conversation]) + args)
            for table in ["message_text", "message_payload", "message_media_item", "message_image", "message_video",
                          "message_voice", "message_file"] {
                try db.execute(sql: "DELETE FROM \(table) WHERE message_id IN (\(targets))", arguments: args)
            }
            try db.execute(sql: "UPDATE message SET is_deleted=1,extra_json=json_remove(extra_json,'$.requestV1') WHERE conversation_id=? AND is_deleted=0" + filter, arguments: args)
            try Self.refresh(db, conversation: conversation, unreadDelta: -unread)
            if localID == nil {
                try db.execute(sql: """
                    UPDATE conversation_local_state SET generation=generation+1,manual_unread=0,cleared_at=?,
                    cleared_through_seq=(SELECT max(seq) FROM message WHERE conversation_id=?) WHERE conversation_id=?
                    """, arguments: [Self.now, conversation, conversation])
            }
            if removeConversation {
                // 使其他窗口仍持有的旧版本全部失效，即使当时还没有草稿记录。
                try db.execute(sql: "UPDATE conversation_local_state SET draft_revision=draft_revision+1 WHERE conversation_id=?",
                               arguments: [conversation])
                try db.execute(sql: "DELETE FROM draft WHERE conversation_id=?", arguments: [conversation])
                try db.execute(sql: "DELETE FROM conversation_setting WHERE conversation_id=?", arguments: [conversation])
                try db.execute(sql: "DELETE FROM chat_background WHERE conversation_id=?", arguments: [conversation])
                try db.execute(sql: """
                    UPDATE conversation SET is_hidden=1,is_pinned=0,is_muted=0,
                        extra_json=json_set(coalesce(extra_json,'{}'),'$.deletionRevision',
                                            coalesce(json_extract(extra_json,'$.deletionRevision'),0)+1)
                    WHERE conversation_id=?
                    """, arguments: [conversation])
            }
        }
    }
}

import GRDB

extension ChatMessageRepository {
    func retryIdentity(_ localID: Int, in conversation: String) async throws -> String {
        try await database.pool.read { db in
            guard let id = try String.fetchOne(db, sql: """
                SELECT message_id FROM message WHERE local_id=? AND conversation_id=?
                AND is_deleted=0 AND direction=1 AND send_status=3
                """, arguments: [localID, conversation]) else { throw IMFailure.invalidContent }
            return id
        }
    }

    /// 删除消息时保留去重身份，清理正文及任务。清空会话不会清除正在编辑的草稿。
    func delete(in conversation: String, localID: Int? = nil, removeConversation: Bool = false) async throws {
        try await database.pool.write { db in
            let filter = localID == nil ? "" : " AND local_id=?"
            var args: StatementArguments = [conversation]
            if let localID { args += [localID] }
            let targets = "SELECT message_id FROM message WHERE conversation_id=? AND is_deleted=0" + filter
            let unread = try Int.fetchOne(db, sql: """
                SELECT count(*) FROM message WHERE conversation_id=? AND is_deleted=0 AND direction=2 AND read_status=0
                """ + filter, arguments: args) ?? 0
            try db.execute(sql: "DELETE FROM pending_job WHERE job_type=1 AND ref_id IN (\(targets))", arguments: args)
            try db.execute(sql: "DELETE FROM message_text WHERE message_id IN (\(targets))", arguments: args)
            try db.execute(sql: "UPDATE message SET is_deleted=1 WHERE conversation_id=? AND is_deleted=0" + filter, arguments: args)
            try Self.refresh(db, conversation: conversation, unreadDelta: -unread)
            if localID == nil {
                try db.execute(sql: """
                    UPDATE conversation_local_state SET generation=generation+1,manual_unread=0,cleared_at=?,
                    cleared_through_seq=(SELECT max(seq) FROM message WHERE conversation_id=?) WHERE conversation_id=?
                    """, arguments: [Self.now, conversation, conversation])
            }
            if removeConversation {
                try db.execute(sql: "DELETE FROM draft WHERE conversation_id=?", arguments: [conversation])
                try db.execute(sql: "DELETE FROM conversation_setting WHERE conversation_id=?", arguments: [conversation])
                try db.execute(sql: "DELETE FROM chat_background WHERE conversation_id=?", arguments: [conversation])
                try db.execute(sql: "UPDATE conversation SET is_hidden=1,is_pinned=0,is_muted=0 WHERE conversation_id=?",
                               arguments: [conversation])
            }
        }
    }
}

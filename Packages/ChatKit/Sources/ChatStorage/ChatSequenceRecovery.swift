import ChatCore
import Foundation
import GRDB

extension ChatMessageRepository {
    /// 全局游标只代表增量页已入库。会话水位只能越过已收到、已删除或已明确清空的序号。
    package static func advanceSequence(_ db: Database, conversation: String) throws -> Bool {
        let previous = try Int64.fetchOne(db, sql: """
            SELECT last_contiguous_seq FROM conversation_sync_state WHERE conversation_id=?
            """, arguments: [conversation]) ?? 0
        guard let state = try Row.fetchOne(db, sql: """
            SELECT cleared_through_seq FROM conversation_local_state WHERE conversation_id=?
            """, arguments: [conversation]) else { return false }
        var through = max(previous, state["cleared_through_seq"] as Int64? ?? 0)
        let values = try Int64.fetchCursor(db, sql: """
            SELECT seq FROM message WHERE conversation_id=? AND seq>? ORDER BY seq
            """, arguments: [conversation, through])
        var gap = false
        while let next = try values.next() {
            guard next == through + 1 else { gap = true; break }
            through = next
        }
        try db.execute(sql: """
            INSERT INTO conversation_sync_state(conversation_id,last_contiguous_seq,updated_at) VALUES(?,?,?)
            ON CONFLICT(conversation_id) DO UPDATE SET
                last_contiguous_seq=excluded.last_contiguous_seq,updated_at=excluded.updated_at
            WHERE last_contiguous_seq<excluded.last_contiguous_seq
            """, arguments: [conversation, through, now])
        return gap
    }

    /// 补页中断后即使增量为空也要检查缺口。清空可能晚于上次合并，与推进水位时使用同一边界。
    package func incompleteSequences() async throws -> [String] {
        try await database.pool.read { db in
            try String.fetchAll(db, sql: """
                SELECT s.conversation_id FROM conversation_sync_state s
                JOIN conversation_local_state l USING(conversation_id)
                WHERE EXISTS (SELECT 1 FROM message m
                              WHERE m.conversation_id=s.conversation_id
                              AND m.seq>max(s.last_contiguous_seq,coalesce(l.cleared_through_seq,0)))
                ORDER BY s.conversation_id
                """)
        }
    }
}

extension ChatMessageRepository {
    /// 与消息合并事务共用同一个增量检查点。
    package func messageCursor() async throws -> String? {
        try await database.pool.read {
            try String.fetchOne($0, sql: "SELECT cursor FROM sync_checkpoint WHERE biz_key='message'")
        }
    }

    /// 失效后从头查询为空才清除对应旧值，不动其他业务检查点、会话水位和本机消息。
    package func clearExpiredCursor(_ cursor: String) async throws {
        try await database.pool.write { db in
            try db.execute(sql: "DELETE FROM sync_checkpoint WHERE biz_key='message' AND cursor=?", arguments: [cursor])
        }
    }

    /// 已知消息和清空范围内的迟到消息无需重新下载。最终身份和边界仍在写入事务中核对。
    package func skipsMediaDownload(_ item: IMEnvelope) async throws -> Bool {
        try await database.pool.read { db in
            if try Int.fetchOne(db, sql: "SELECT 1 FROM message WHERE client_msg_id=?",
                                arguments: [item.request.clientID]) != nil { return true }
            let state = try Self.localState(db, conversation: item.request.conversation)
            return Self.wasCleared(item, state: state)
        }
    }
}

import ChatCore
import Foundation
import GRDB

extension ChatMessageRepository {
    /// 由宿主提供初始联系人和展示顺序。已有账号不会因重开而重新显示删除的会话。
    package func bootstrapContacts(_ contacts: [String], visible: [String]) async throws {
        try await database.pool.write { db in
            guard try Int.fetchOne(db, sql: "SELECT 1 FROM migration_meta WHERE key='contacts.v1'") == nil else { return }
            for id in contacts {
                try db.execute(sql: "INSERT OR IGNORE INTO contact(contact_id,user_id,wxid,type) VALUES(?,?,?,1)",
                               arguments: [id, database.account, id])
                if let index = visible.firstIndex(of: id) {
                    try Self.ensureConversation(db, account: database.account, id: id, time: Int64(visible.count - index))
                }
            }
            try db.execute(sql: "INSERT INTO migration_meta(key,value) VALUES ('contacts.v1','1')")
        }
    }

    package struct SampleEntry: Sendable {
        package init(direction: MessageDirection, body: IMBody, time: Int64) {
            self.direction = direction
            self.body = body
            self.time = time
        }

        package let direction: MessageDirection
        package let body: IMBody
        package let time: Int64
    }

    package enum SampleImportError: Error { case superseded }

    private static func needsSamples(_ db: Database, id: String) throws -> Bool {
        try Int.fetchOne(db, sql: """
            SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM migration_meta WHERE key=?)
            AND NOT EXISTS (SELECT 1 FROM message WHERE conversation_id=?)
            AND NOT EXISTS (SELECT 1 FROM conversation_local_state WHERE conversation_id=? AND cleared_at IS NOT NULL)
            """, arguments: ["sample.v1." + id, id, id]) != nil
    }

    package func conversationsNeedingSamples(_ ids: [String]) async throws -> Set<String> {
        try await database.pool.read { db in
            Set(try ids.filter { try Self.needsSamples(db, id: $0) })
        }
    }

    /// 预筛选与落库之间可能有资源准备。写事务内再次核对，避免覆盖新消息的未读状态。
    package func insertSamples(_ entries: [SampleEntry], in id: String, markRead: Bool) async throws {
        try await database.pool.write { db in
            guard try Self.needsSamples(db, id: id) else { throw SampleImportError.superseded }
            let key = "sample.v1." + id
            for (index, entry) in entries.enumerated() {
                let incoming = entry.direction == .incoming
                let client = "\(key).\(index)"
                let request = IMSendRequest(conversation: id, sender: incoming ? id : database.account,
                                            clientID: client, body: entry.body, time: entry.time)
                try merge(db, .init(request: request, serverID: client, sequence: Int64(index + 1), time: entry.time))
                if !incoming {
                    try db.execute(sql: """
                        INSERT INTO message_receipt(message_id,recipient_id,receipt_type,receipt_time)
                        SELECT message_id,?,2,? FROM message WHERE client_msg_id=?
                        """, arguments: [id, entry.time, client])
                }
            }
            if markRead {
                try db.execute(sql: "UPDATE message SET read_status=1 WHERE conversation_id=? AND direction=2", arguments: [id])
                try db.execute(sql: "UPDATE conversation SET unread_count=0 WHERE conversation_id=?", arguments: [id])
            }
            try db.execute(sql: "INSERT INTO migration_meta(key,value) VALUES(?, '1')", arguments: [key])
        }
    }

    /// 模拟服务只获得示例占用的序号范围，后续发送不会挤占历史身份。
    package func sampleSequenceFloor() async throws -> [String: Int64] {
        try await database.pool.read { db in
            // 普通消息也可能使用相同前缀，且序号允许为空。仅统计符合示例导入规则的记录，
            // 避免重开时把空的聚合结果读成整数，或用其他消息的序号抬高模拟端起点。
            let rows = try Row.fetchAll(db, sql: """
                SELECT conversation_id,max(seq) AS last FROM message
                WHERE client_msg_id GLOB 'sample.v1.*' AND seq IS NOT NULL
                  AND server_msg_id=client_msg_id
                  AND client_msg_id='sample.v1.' || conversation_id || '.' || (seq - 1)
                GROUP BY conversation_id
                """)
            return Dictionary(uniqueKeysWithValues: rows.map { ($0["conversation_id"] as String, $0["last"] as Int64) })
        }
    }
}

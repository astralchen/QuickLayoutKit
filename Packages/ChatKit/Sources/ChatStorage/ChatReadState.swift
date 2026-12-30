import ChatCore
import Foundation
import GRDB

extension ChatMessageRepository {
    /// 实时事件和回执重放共用幂等写入，晚到的送达不能覆盖对方已读。
    package static func applyPeerReceipt(_ db: Database, id: String, conversation: String, read: Bool) throws {
        try db.execute(sql: """
            INSERT OR IGNORE INTO message_receipt(message_id,recipient_id,receipt_type,receipt_time)
            VALUES (?,?,?,?)
            """, arguments: [id, conversation, read ? 2 : 1, Self.now])
        try db.execute(sql: "UPDATE message SET delivery_status=2 WHERE message_id=? AND delivery_status<2", arguments: [id])
    }

    package func receiptCursor() async throws -> String? {
        try await database.pool.read {
            try String.fetchOne($0, sql: "SELECT cursor FROM sync_checkpoint WHERE biz_key='receipt'")
        }
    }

    /// 保存当前账号的单聊阅读水位，供晚到的历史页判断未读。不能用本机行号比较不同设备。
    package static func rememberRead(_ db: Database, conversation: String, sequence: Int64) throws {
        try db.execute(sql: """
            UPDATE conversation SET extra_json=json_set(coalesce(extra_json,'{}'),'$.readThroughSeq',?)
            WHERE conversation_id=? AND coalesce(json_extract(extra_json,'$.readThroughSeq'),0)<?
            """, arguments: [sequence, conversation, sequence])
    }

    /// 只消费水位以内的可见未读。补齐本机已读消息的序号时，仍须保留待上报任务和手动提醒。
    package static func applyReadThrough(_ db: Database, conversation: String, sequence: Int64) throws {
        try rememberRead(db, conversation: conversation, sequence: sequence)
        try db.execute(sql: """
            UPDATE message SET read_status=1 WHERE conversation_id=? AND direction=2
            AND is_deleted=0 AND read_status=0 AND seq<=?
            """, arguments: [conversation, sequence])
        let changed = db.changesCount
        if changed > 0 {
            try db.execute(sql: "UPDATE conversation SET unread_count=max(0,unread_count-?) WHERE conversation_id=?",
                           arguments: [changed, conversation])
        }
    }

    /// 只有远端已确认的本人阅读位置才能抵消本机待上报任务。
    private static func applyOwnRead(_ db: Database, conversation: String, sequence: Int64) throws {
        try applyReadThrough(db, conversation: conversation, sequence: sequence)
        try db.execute(sql: """
            DELETE FROM pending_job WHERE job_type=7 AND job_id=? AND ref_id IN (
                SELECT message_id FROM message WHERE conversation_id=? AND direction=2 AND seq<=?)
            """, arguments: ["read." + conversation, conversation, sequence])
    }

    /// 消息可能晚于回执入库。无法匹配的页不提交检查点，保留给下一次消息同步后重试。
    package func applyReceipts(_ receipts: [IMReceipt], cursor: String) async throws {
        try await database.pool.write { db in
            for receipt in receipts {
                guard let row = try Row.fetchOne(db, sql: """
                    SELECT message_id,direction,is_deleted,seq FROM message
                    WHERE conversation_id=? AND client_msg_id=? AND server_msg_id=?
                    """, arguments: [receipt.conversation, receipt.clientID, receipt.serverID]) else {
                    throw IMFailure.identityConflict
                }
                if receipt.kind == .ownRead {
                    guard row["direction"] as Int == 2, let sequence: Int64 = row["seq"] else {
                        throw IMFailure.identityConflict
                    }
                    try Self.applyOwnRead(db, conversation: receipt.conversation, sequence: sequence)
                    continue
                }
                if row["is_deleted"] as Bool { continue }
                guard row["direction"] as Int == 1 else { throw IMFailure.identityConflict }
                try Self.applyPeerReceipt(db, id: row["message_id"], conversation: receipt.conversation,
                                          read: receipt.kind == .read)
            }
            try db.execute(sql: """
                INSERT INTO sync_checkpoint(biz_key,cursor,updated_at) VALUES('receipt',?,?)
                ON CONFLICT(biz_key) DO UPDATE SET cursor=excluded.cursor,updated_at=excluded.updated_at
                """, arguments: [cursor, Self.now])
        }
    }

    package struct ReadReport: Sendable {
        package let conversation: String
        package let messageID: String
        package let serverID: String
    }

    /// 详情页传入可见气泡的行号，列表操作读取事务开始时的最新入站消息。
    /// 本机已读与待补报记录同事务保存。手动未读只是提醒，不能反向推进服务端状态。
    package static func applyLocalRead(_ db: Database, conversation: String, latest: Int?, report: Bool) throws {
        let anchor = try Row.fetchOne(db, sql: """
            SELECT local_id,message_id,server_msg_id,seq FROM message
            WHERE conversation_id=? AND direction=2 AND is_deleted=0
            ORDER BY sort_bucket DESC,timeline_order DESC,local_id DESC LIMIT 1
            """, arguments: [conversation])
        if let latest, anchor?["local_id"] as Int? != latest { return }
        try db.execute(sql: "UPDATE conversation_local_state SET manual_unread=0 WHERE conversation_id=? AND manual_unread=1",
                       arguments: [conversation])
        try db.execute(sql: """
            UPDATE message SET read_status=1 WHERE conversation_id=? AND direction=2 AND read_status=0 AND is_deleted=0
            """, arguments: [conversation])
        let changed = db.changesCount > 0
        try db.execute(sql: "UPDATE conversation SET unread_count=0 WHERE conversation_id=? AND unread_count>0",
                       arguments: [conversation])
        // 本机阅读位置独立于上报能力，补拉较早的消息时不能再产生未读。
        guard let anchor else { return }
        // 尾条可能还没有序号。上报沿用尾条的服务端身份，本机只记住确实读过的最大入站序号。
        var sequence: Int64? = anchor["seq"]
        if sequence == nil {
            sequence = try Int64.fetchOne(db, sql: """
                SELECT max(seq) FROM message WHERE conversation_id=? AND direction=2 AND is_deleted=0 AND seq IS NOT NULL
                """, arguments: [conversation])
        }
        if let sequence {
            try rememberRead(db, conversation: conversation, sequence: sequence)
        }
        guard changed, report, let serverID: String = anchor["server_msg_id"], !serverID.isEmpty else { return }
        // 类型 7 用于补偿同步。每个会话最多保留最新的一条，正文和凭证不进入任务。
        try db.execute(sql: """
            INSERT INTO pending_job(job_id,job_type,ref_id,created_at,updated_at) VALUES(?,7,?,?,?)
            ON CONFLICT(job_id) DO UPDATE SET ref_id=excluded.ref_id,updated_at=excluded.updated_at
            """, arguments: ["read." + conversation, anchor["message_id"] as String, now, now])
    }

    package func pendingReads() async throws -> [ReadReport] {
        try await database.pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT m.conversation_id,m.message_id,m.server_msg_id FROM pending_job j
                JOIN message m ON m.message_id=j.ref_id
                WHERE j.job_type=7 AND j.job_id='read.' || m.conversation_id
                AND m.direction=2 AND m.is_deleted=0 AND m.server_msg_id IS NOT NULL
                ORDER BY j.job_id
                """).map { ReadReport(conversation: $0["conversation_id"], messageID: $0["message_id"], serverID: $0["server_msg_id"]) }
        }
    }

    /// 旧请求返回时不得清除同会话后续阅读产生的新任务。
    package func finishRead(_ report: ReadReport) async throws {
        try await database.pool.write { db in
            try db.execute(sql: "DELETE FROM pending_job WHERE job_type=7 AND job_id=? AND ref_id=?",
                           arguments: ["read." + report.conversation, report.messageID])
        }
    }
}

@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing
extension ChatDatabase {
    /// 仅对隔离样本执行全库检查，不增加日常启动或发送路径的开销。
    func verifyRecoveryIntegrity() async throws {
        let files = try await pool.read { db throws -> [String] in
            #expect(try String.fetchAll(db, sql: "PRAGMA integrity_check") == ["ok"])
            try db.checkForeignKeys()
            // 使用实际可见行独立核对会话末条与未读数。手动标未读不修改消息级计数。
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM conversation c
                WHERE c.last_message_id IS NOT (
                    SELECT message_id FROM message m WHERE m.conversation_id=c.conversation_id AND is_deleted=0
                    ORDER BY sort_bucket DESC,timeline_order DESC,local_id DESC LIMIT 1)
                OR c.unread_count != (
                    SELECT COUNT(*) FROM message m WHERE m.conversation_id=c.conversation_id
                    AND is_deleted=0 AND direction=2 AND read_status=0)
                """) == 0)
            // 从两个方向检查任务，防止出现孤立发件任务或丢失重试入口的消息。
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM pending_job j LEFT JOIN message m ON m.message_id=j.ref_id
                WHERE j.job_type=1 AND (m.message_id IS NULL OR m.direction!=1 OR m.is_deleted!=0
                    OR j.status!=m.send_status OR m.send_status=2)
                """) == 0)
            #expect(try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM message m WHERE direction=1 AND is_deleted=0 AND send_status!=2
                    AND (SELECT COUNT(*) FROM pending_job j WHERE j.job_type=1 AND j.ref_id=m.message_id)!=1
                """) == 0)
            return try String.fetchAll(db, sql: """
                WITH refs(id) AS (
                    SELECT media_id FROM draft_attachment UNION SELECT media_id FROM message_file
                    UNION SELECT media_id FROM message_voice UNION SELECT media_id FROM message_image
                    UNION SELECT media_id FROM message_video UNION SELECT media_id FROM message_media_item
                    UNION SELECT paired_video_media_id FROM message_media_item WHERE paired_video_media_id IS NOT NULL
                ), live AS (SELECT local_path,thumb_path FROM media_resource JOIN refs ON media_id=refs.id)
                SELECT local_path FROM live UNION SELECT thumb_path FROM live WHERE thumb_path IS NOT NULL
                """)
        }
        let storage = ChatMediaStorage(database: self)
        for name in files {
            let token = try #require(URL(string: name))
            let url = try storage.resolve(token)
            #expect(try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true)
        }
    }
}

@available(iOS 26.0, *)
extension ChatService {
    /// 在服务自身的执行器上立即进入重连，直到它挂起后才允许测试释放旧发送。
    func beginRecovery() -> Task<Void, Error> {
        Task.immediate { try await self.reconnect() }
    }
}

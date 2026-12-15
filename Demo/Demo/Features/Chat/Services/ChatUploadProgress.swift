import Foundation
import GRDB

/// 只记录不透明的资源标识，不保存本机绝对路径。随发送任务一起删除。
struct ChatUploadProgress: Codable, Sendable {
    var resources: [String: String] = [:]
    var submitted = false

    static func decode(_ json: String?) throws -> Self? {
        guard let json else { return nil }
        return try JSONDecoder().decode(Self.self, from: Data(json.utf8))
    }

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

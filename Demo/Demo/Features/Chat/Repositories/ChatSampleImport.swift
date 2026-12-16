import Foundation
import GRDB

extension ChatMessageRepository {
    /// 示例只写入全新会话。清空标记和删除留下的身份都优先于样例，不能在重启后重新填充。
    @available(iOS 16, *)
    func importSamples() async throws {
        // 一次后台读取筛出需要准备资源的联系人。正常重开时不切换主线程，也不创建页面资源。
        let contacts = try await database.pool.read { db in
            try [ChatContact.alex, .lin, .chen].filter { contact in
                let id = contact.rawValue
                return try Int.fetchOne(db, sql: """
                    SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM migration_meta WHERE key=?)
                    AND NOT EXISTS (SELECT 1 FROM message WHERE conversation_id=?)
                    AND NOT EXISTS (SELECT 1 FROM conversation_local_state WHERE conversation_id=? AND cleared_at IS NOT NULL)
                    """, arguments: ["sample.v1." + id, id, id]) != nil
            }
        }
        guard !contacts.isEmpty else { return }
        try await prepareSamples(for: contacts)
    }

    @available(iOS 16, *)
    @MainActor private func prepareSamples(for contacts: [ChatContact]) async throws {
        let time = Self.now
        for contact in contacts {
            let id = contact.rawValue
            let key = "sample.v1." + id
            let store = PageAttachmentStore()
            defer { store.removeAll() }
            let history: [MessageHistoryEntry]
            let age: Int64
            let earlier: [HistoryMessage]
            switch contact {
            case .alex:
                age = 0
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                let fixture = !SampleChatHistory.isEnabled(arguments: args) || args.contains("preview-video-file")
                if fixture {
                    history = try await AttachmentSavePreviewFixtures.committedHistory(store: store)
                    earlier = []
                    break
                }
                #endif
                let latest = try await SampleChatHistory.load(store: store)
                earlier = SampleHistoryLoader.earlier(0..<60, referenceDate: Date(timeIntervalSince1970: Double(time) / 1000))
                history = earlier.map { MessageHistoryEntry(direction: $0.direction, content: $0.content) } + latest
            case .lin:
                history = [.init(direction: .incoming, content: .localized(key: "chats.hello"))]
                earlier = []
                age = 240_000
            case .chen:
                history = ["chats.meet", "chats.arrived"].map { .init(direction: .incoming, content: .localized(key: $0)) }
                earlier = []
                age = 1_200_000
            default: continue
            }
            try await ChatMediaStorage(database: database).prepare(history.map(\.content)) { bodies in
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("preview-unavailable") {
                    for body in bodies {
                        guard case .custom = body, case .file(let file) = try ChatMediaStorage.decode(body) else { continue }
                        try FileManager.default.removeItem(at: ChatMediaStorage(database: database).resolve(file.fileURL))
                    }
                }
                #endif
                try await database.pool.write { db in
                    for (index, body) in bodies.enumerated() {
                        let incoming = history[index].direction == .incoming
                        let client = "\(key).\(index)"
                        let stamp = earlier.indices.contains(index)
                            ? Int64(earlier[index].sentAt.timeIntervalSince1970 * 1000)
                            : time - age - Int64(bodies.count - index - 1) * 1000
                        let request = IMSendRequest(conversation: id, sender: incoming ? id : database.account,
                                                    clientID: client, body: body, time: stamp)
                        try merge(db, .init(request: request, serverID: client, sequence: Int64(index + 1), time: stamp))
                        if !incoming {
                            try db.execute(sql: """
                                INSERT INTO message_receipt(message_id,recipient_id,receipt_type,receipt_time)
                                SELECT message_id,?,2,? FROM message WHERE client_msg_id=?
                                """, arguments: [id, stamp, client])
                        }
                    }
                    if contact != .chen {
                        try db.execute(sql: "UPDATE message SET read_status=1 WHERE conversation_id=? AND direction=2", arguments: [id])
                        try db.execute(sql: "UPDATE conversation SET unread_count=0 WHERE conversation_id=?", arguments: [id])
                    }
                    try db.execute(sql: "INSERT INTO migration_meta(key,value) VALUES(?, '1')", arguments: [key])
                }
            }
        }
    }

    /// 模拟服务只获得示例占用的序号范围，后续发送不会挤占历史身份。
    func sampleSequenceFloor() async throws -> [String: Int64] {
        try await database.pool.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT conversation_id,max(seq) AS last FROM message
                WHERE client_msg_id GLOB 'sample.v1.*' GROUP BY conversation_id
                """)
            return Dictionary(uniqueKeysWithValues: rows.map { ($0["conversation_id"] as String, $0["last"] as Int64) })
        }
    }
}

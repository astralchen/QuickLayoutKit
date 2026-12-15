import Foundation
import GRDB

/// 草稿表保存语义快照，附件与消息采用相同的账号内资源名。修订号在清空草稿后继续递增。
struct ChatDraftRepository: Sendable {
    let database: ChatDatabase

    static func decode(_ data: String, for id: String) throws -> ChatDraftSnapshot {
        let value = try JSONDecoder().decode(ChatDraftSnapshot.self, from: Data(data.utf8))
        guard value.version == 1, value.conversationID == id else { throw IMFailure.invalidContent }
        return value
    }

    func load(_ id: String, into destination: URL) async throws -> (ChatDraftLoadResult, Int64) {
        let (value, revision) = try await database.pool.read { db -> (ChatDraftSnapshot?, Int64) in
            let revision = try Int64.fetchOne(db, sql: "SELECT draft_revision FROM conversation_local_state WHERE conversation_id=?",
                                              arguments: [id]) ?? 0
            guard let row = try Row.fetchOne(db, sql: "SELECT text,content_json FROM draft WHERE conversation_id=?",
                                             arguments: [id]) else { return (nil, revision) }
            if let json: String = row["content_json"] { return (try Self.decode(json, for: id), revision) }
            // 独立 v3 数据库的草稿只有纯文本。
            guard let text: String = row["text"] else { return (nil, revision) }
            return (ChatDraftSnapshot(conversationID: id, segments: [.text(text)]), revision)
        }
        guard let value else { return (.init(), revision) }
        let media = ChatMediaStorage(database: database)
        let restored = try ChatDraftFiles.restore(value.mappingFiles(media.resolve), into: destination)
        return (restored, revision)
    }

    func save(_ snapshot: ChatDraftSnapshot, expected: Int64) async throws -> Int64 {
        try await persist(snapshot, expected: expected, reusing: [:]).revision
    }

    /// 同一编辑页内已就绪的附件文件不可变。只复用上一份成功提交的映射，失败时仅清理新增资源。
    func persist(_ snapshot: ChatDraftSnapshot, expected: Int64, reusing files: [URL: URL]) async throws
        -> (revision: Int64, files: [URL: URL]) {
        let id = snapshot.conversationID
        var batch = ChatMediaStorage.Batch(storage: .init(database: database))
        do {
            var retained: [URL: URL] = [:]
            let stored = try snapshot.mappingFiles { source in
                if let token = files[source], FileManager.default.fileExists(atPath: try batch.storage.resolve(token).path) {
                    retained[source] = token
                    return token
                }
                return try batch.stage(source)
            }
            let next = try await database.pool.write { db in
                try ChatMessageRepository.ensureConversation(db, account: database.account, id: id, time: ChatMessageRepository.now)
                try db.execute(sql: """
                    UPDATE conversation_local_state SET draft_revision=draft_revision+1
                    WHERE conversation_id=? AND draft_revision=?
                    """, arguments: [id, expected])
                guard db.changesCount == 1 else { throw IMFailure.identityConflict }
                try db.execute(sql: "DELETE FROM draft WHERE conversation_id=?", arguments: [id])
                if !stored.isEmpty { try Self.insert(stored, revision: expected + 1, db: db) }
                return expected + 1
            }
            return (next, retained.merging(batch.created) { _, new in new })
        } catch {
            batch.discard()
            throw error
        }
    }

    static func insert(_ value: ChatDraftSnapshot, revision: Int64, db: Database) throws {
        let id = value.conversationID
        var snapshot = value
        snapshot.revision = UInt64(revision)
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
        let text = snapshot.segments.map { segment in
            switch segment {
            case .text(let s): s
            case .richText(let s): s.text
            case .attachment: ""
            }
        }.joined()
        try db.execute(sql: """
            INSERT INTO draft(conversation_id,text,updated_at,content_json,revision) VALUES(?,?,?,?,?)
            """, arguments: [id, text, ChatMessageRepository.now, json, revision])
        var attachments = snapshot.documents
        if let media = snapshot.media { attachments.append(.mediaGroup(media)) }
        if let audio = snapshot.audio { attachments.append(.audio(audio)) }
        for attachment in attachments {
            for (index, token) in attachment.localFileURLs.enumerated() {
                let key = token.lastPathComponent
                try db.execute(sql: "INSERT OR IGNORE INTO media_resource(media_id,kind,local_path) VALUES(?,?,?)",
                               arguments: [key, attachment.audio != nil ? 2 : 4, key])
                try db.execute(sql: """
                    INSERT INTO draft_attachment(conversation_id,attachment_id,media_id,role,position)
                    VALUES(?,?,?,'asset',?)
                    """, arguments: [id, attachment.id.uuidString, key, index])
            }
        }
    }
}

/// 一个编辑页独占一条有序任务链。多窗口分别保存读取时的修订号，过期写入明确报错。
@available(iOS 26, *)
@MainActor
final class DatabaseDraftStore: ChatDraftStoring {
    let environment: ChatEnvironment
    private var tail: Task<Void, Never>?
    private var revision: Int64 = 0
    private var files: [URL: URL] = [:]
    /// 仅记录发生冲突时看到的版本。读取新版本不代表用户同意替换。
    private(set) var conflictingRevision: Int64?

    init(environment: ChatEnvironment) { self.environment = environment }

    private func enqueue<Value: Sendable>(for id: String,
                                         _ operation: @escaping @MainActor (ChatDraftRepository) async throws -> Value)
        -> Task<Value, Error> {
        let previous = tail
        let task = Task { [self] in
            await previous?.value
            let service = try await environment.service.value
            let database = service.repository.database
            do {
                let value = try await operation(ChatDraftRepository(database: database))
                conflictingRevision = nil
                return value
            } catch IMFailure.identityConflict {
                // 删除会话后不允许通过冲突提示把旧编辑重新写回。
                conflictingRevision = try await database.pool.read { db in
                    try Int64.fetchOne(db, sql: """
                        SELECT draft_revision FROM conversation_local_state JOIN conversation USING(conversation_id)
                        WHERE conversation_id=? AND is_hidden=0
                        """, arguments: [id])
                }
                throw IMFailure.identityConflict
            }
        }
        tail = Task { _ = await task.result }
        return task
    }

    func load(conversationID: String, into directory: URL) -> Task<ChatDraftLoadResult, Error> {
        enqueue(for: conversationID) { [self] repo in
            let result = try await repo.load(conversationID, into: directory)
            revision = result.1
            files.removeAll()
            return result.0
        }
    }

    func save(_ snapshot: ChatDraftSnapshot) -> Task<Void, Error> {
        enqueue(for: snapshot.conversationID) { [self] repo in
            let saved = try await repo.persist(snapshot, expected: revision, reusing: files)
            revision = saved.revision
            files = saved.files
        }
    }

    func remove(conversationID: String) -> Task<Void, Error> {
        save(.init(conversationID: conversationID))
    }

    /// 只接受弹窗明确确认的版本。提示出现后若另一窗口继续编辑，下一笔事务仍会拒绝过期写入。
    func confirmReplacement(of expected: Int64) -> Bool {
        guard conflictingRevision == expected else { return false }
        revision = expected
        conflictingRevision = nil
        return true
    }

    /// 将发送放入与保存相同的顺序链，阻止旧定时任务在发送后复活草稿。
    func submit(in id: String, _ action: @escaping @MainActor (Int64) async throws -> Void) -> Task<Void, Error> {
        enqueue(for: id) { [self] _ in
            try await action(revision)
            revision += 1
            files.removeAll()
        }
    }
}

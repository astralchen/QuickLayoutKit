import Foundation

/// 提交调用同步入队，磁盘工作异步执行；读、写、删除共享严格的提交顺序。
@MainActor
protocol ChatDraftStoring: AnyObject {
    /// 读取指定会话的草稿，并将可恢复资源复制到调用方拥有的目录。
    ///
    /// - Parameters:
    ///   - conversationID: 与保存时一致的稳定会话标识。
    ///   - directory: 页面附件目录，恢复后的文件由页面负责清理。
    /// - Returns: 读取任务；没有草稿时返回空结果，快照损坏、版本不支持或文件操作失败时以错误结束。
    func load(conversationID: String, into directory: URL) -> Task<ChatDraftLoadResult, Error>
    /// 保存完整快照及其独立资源副本，空快照等同于删除。
    ///
    /// - Parameter snapshot: 包含语义正文和已就绪附件的快照；调用方须在任务结束前保持源文件有效。
    /// - Returns: 保存任务；资源准备成功后才替换快照，失败时保留上一份完整版本并返回错误。
    func save(_ snapshot: ChatDraftSnapshot) -> Task<Void, Error>
    /// 删除指定会话的快照及其资源，不影响其他会话。
    ///
    /// - Parameter conversationID: 要清除的会话标识。
    /// - Returns: 删除任务；草稿不存在时成功完成，文件系统拒绝删除时返回错误。
    func remove(conversationID: String) -> Task<Void, Error>
}

/// 一个编辑页独占一条有序任务链。多窗口分别保存读取时的修订号，过期写入明确报错。
@available(iOS 26, *)
@MainActor
final class DatabaseDraftStore: ChatDraftStoring {
    let environment: ChatEnvironment
    private var tail: Task<Void, Never>?
    private var revision: Int64 = 0
    private var deletionRevision: Int64 = 0
    private var files: [URL: URL] = [:]
    /// 仅记录发生冲突时看到的版本。读取新版本不代表用户同意替换。
    private(set) var conflictingRevision: Int64?

    private(set) var expectedDeletionRevision: Int64?
    var bindsInitialRevision = false

    /// 草稿与时间线独立读取。第一个到达的快照确定详情所属版本，另一方只能接受同一版本。
    func acceptDeletionRevision(_ value: Int64) throws {
        guard bindsInitialRevision else { return }
        if let expectedDeletionRevision, expectedDeletionRevision != value { throw IMFailure.identityConflict }
        expectedDeletionRevision = value
    }

    init(environment: ChatEnvironment, expectedDeletionRevision: Int64? = nil) {
        self.environment = environment
        self.expectedDeletionRevision = expectedDeletionRevision
        deletionRevision = expectedDeletionRevision ?? 0
    }

    private func enqueue<Value: Sendable>(for id: String,
                                         _ operation: @escaping @MainActor (ChatDraftRepository) async throws -> Value)
        -> Task<Value, Error> {
        let previous = tail
        let task = Task { [self] in
            await previous?.value
            let service = try await environment.service.value
            let repository = ChatDraftRepository(database: service.repository.database)
            do {
                let value = try await operation(repository)
                conflictingRevision = nil
                return value
            } catch IMFailure.identityConflict {
                // 删除后即使同名会话已重新可见，旧编辑页也不能取得替换新草稿的权限。
                let deletion = deletionRevision
                conflictingRevision = nil
                conflictingRevision = try await repository.replacementRevision(for: id, deletion: deletion)
                throw IMFailure.identityConflict
            }
        }
        tail = Task { _ = await task.result }
        return task
    }

    func load(conversationID: String, into directory: URL) -> Task<ChatDraftLoadResult, Error> {
        enqueue(for: conversationID) { [self] repo in
            let loaded = try await repo.loadForEditing(conversationID, into: directory,
                                                       expectedDeletionRevision: expectedDeletionRevision)
            try acceptDeletionRevision(loaded.deletionRevision)
            revision = loaded.revision
            deletionRevision = loaded.deletionRevision
            files.removeAll()
            return loaded.result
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

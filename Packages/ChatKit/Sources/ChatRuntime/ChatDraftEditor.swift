import ChatCore
import ChatStorage
import Foundation

/// 一个编辑页独占一条有序任务链。多窗口分别保存读取时的修订号，过期写入明确报错。
@MainActor
public final class ChatDraftEditor {
    public let environment: ChatSession
    private var conversationID: String?
    private var tail: Task<Void, Never>?
    private var revision: Int64 = 0
    private var deletionRevision: Int64 = 0
    private var files: [URL: URL] = [:]
    /// 仅记录发生冲突时看到的版本。读取新版本不代表用户同意替换。
    public private(set) var conflictingRevision: Int64?

    public private(set) var expectedDeletionRevision: Int64?
    public var bindsInitialRevision = false

    /// 草稿与时间线独立读取。第一个到达的快照确定详情所属版本，另一方只能接受同一版本。
    public func acceptDeletionRevision(_ value: Int64) throws {
        guard bindsInitialRevision else { return }
        if let expectedDeletionRevision, expectedDeletionRevision != value { throw ChatClientError.identityConflict }
        expectedDeletionRevision = value
    }

    public init(environment: ChatSession, expectedDeletionRevision: Int64? = nil) {
        self.environment = environment
        self.expectedDeletionRevision = expectedDeletionRevision
        deletionRevision = expectedDeletionRevision ?? 0
    }

    // 模块内共用的顺序入口。隔离测试可在这里暂停写入，外部宿主只能提交具体的编辑命令。
    func enqueue<Value: Sendable>(for id: String,
                                         _ operation: @escaping @MainActor (ChatDraftRepository) async throws -> Value)
        -> Task<Value, Error> {
        guard environment.closing == nil else { return Task { throw ChatClientError.closed } }
        // 编辑器持有文件映射和修订号，不允许在两个会话之间借用。
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, id != environment.account,
              conversationID == nil || conversationID?.utf8.elementsEqual(id.utf8) == true else {
            return Task { throw ChatClientError.invalidInput }
        }
        conversationID = id
        let previous = tail
        let task = Task { [self] in
            await previous?.value
            let service: ChatService
            do { service = try await environment.service.value }
            catch { throw ChatSession.failure(error) }
            let repository = ChatDraftRepository(database: service.repository.database)
            do {
                let value = try await operation(repository)
                conflictingRevision = nil
                return value
            } catch {
                guard error as? IMFailure == .identityConflict || error as? ChatClientError == .identityConflict else {
                    throw ChatSession.failure(error)
                }
                // 删除后即使同名会话已重新可见，旧编辑页也不能取得替换新草稿的权限。
                let deletion = deletionRevision
                conflictingRevision = nil
                do { conflictingRevision = try await repository.replacementRevision(for: id, deletion: deletion) }
                catch { throw ChatSession.failure(error) }
                throw ChatClientError.identityConflict
            }
        }
        let completion = Task { _ = await task.result }
        tail = completion
        environment.trackDisconnectedWrites([completion])
        return task
    }

    public func load(conversationID: String, into directory: URL) -> Task<ChatDraftLoadResult, Error> {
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

    public func save(_ snapshot: ChatDraftSnapshot) -> Task<Void, Error> {
        enqueue(for: snapshot.conversationID) { [self] repo in
            let saved = try await repo.persist(snapshot, expected: revision, reusing: files)
            revision = saved.revision
            files = saved.files
        }
    }

    public func remove(conversationID: String) -> Task<Void, Error> {
        save(.init(conversationID: conversationID))
    }

    /// 只接受弹窗明确确认的版本。提示出现后若另一窗口继续编辑，下一笔事务仍会拒绝过期写入。
    public func confirmReplacement(of expected: Int64) -> Bool {
        guard conflictingRevision == expected else { return false }
        revision = expected
        conflictingRevision = nil
        return true
    }

    /// 将发送放入与保存相同的顺序链，阻止旧定时任务在发送后复活草稿。
    /// onPending 在真正提交前交付末条请求标识，失败时回传 nil 以撤销窗口内的等待状态。
    public func submit(_ contents: [MessageContent], to id: String,
                       onPending: @escaping @MainActor (String?) -> Void = { _ in }) -> Task<Void, Error> {
        enqueue(for: id) { [self] _ in
            let clientID = UUID().uuidString
            onPending(clientID)
            do {
                try await environment.submit(contents, to: id, draftRevision: revision, lastClientID: clientID)
            } catch {
                onPending(nil)
                throw error
            }
            revision += 1
            files.removeAll()
        }
    }
}

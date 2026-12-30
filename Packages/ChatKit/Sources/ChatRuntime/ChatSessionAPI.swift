import ChatCore
import ChatStorage
import Foundation

/// 一次订阅对应一个迭代器。取消当前任务只结束对应的观察，退出账号后不再排出旧快照。
public struct ChatUpdates<Value: Sendable>: AsyncSequence, Sendable {
    let source: ChatSnapshots<Value>

    public struct Iterator: AsyncIteratorProtocol {
        var base: ChatSnapshots<Value>.Iterator

        @concurrent public mutating func next() async throws -> Value? {
            do { return try await base.next() }
            catch { throw ChatSession.failure(error) }
        }
    }

    public func makeAsyncIterator() -> Iterator { Iterator(base: source.makeAsyncIterator()) }
}

extension ChatSession {
    /// 等待登录及本地恢复，多个窗口可同时等待。取消单个等待方不退出其他窗口。
    @discardableResult
    public func ready() async throws -> ChatSession {
        _ = try await active()
        return self
    }

    nonisolated static func failure(_ error: any Error) -> any Error {
        switch error as? IMFailure {
        case .identityConflict: ChatClientError.identityConflict
        case .offline: ChatClientError.offline
        case .unknownResult: ChatClientError.unknownResult
        case .invalidContent: ChatClientError.invalidInput
        default: ChatClient.failure(error)
        }
    }

    private func active() async throws -> ChatService {
        guard closing == nil else { throw ChatClientError.closed }
        try Task.checkCancellation()
        let instance: ChatService
        do { instance = try await service.value }
        catch { throw Self.failure(error) }
        guard closing == nil else { throw ChatClientError.closed }
        try Task.checkCancellation()
        isReady = true
        return instance
    }

    private func perform<Value: Sendable>(_ conversation: String? = nil,
        _ body: (ChatService) async throws -> Value) async throws -> Value {
        guard closing == nil else { throw ChatClientError.closed }
        if let conversation, !validPeer(conversation) { throw ChatClientError.invalidInput }
        do { return try await body(active()) }
        catch { throw Self.failure(error) }
    }

    private func validPeer(_ value: String) -> Bool {
        value != account && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 仅观察指定联系人，摘要与删除代次来自同一数据库快照。
    public func observeInbox(conversations: [String]) async throws -> ChatUpdates<[ChatInboxRow]> {
        guard conversations.allSatisfy({ validPeer($0) }) else { throw ChatClientError.invalidInput }
        return try await perform { ChatUpdates(source: try await $0.observeInbox(conversations: conversations)) }
    }

    public func inboxRow(_ conversation: String) async throws -> ChatInboxRow? {
        try await perform(conversation) { try await $0.inboxRow(conversation) }
    }

    /// 在会话原有阅读位置附近读取一页，超出窗口容量时拒绝请求。
    public func page(_ conversation: String, keeping anchor: Int, limit: Int,
                     expectedDeletionRevision: Int64?) async throws -> ChatHistoryPage {
        guard (1...ChatHistoryPage.capacity).contains(limit) else { throw ChatClientError.invalidInput }
        return try await perform(conversation) {
            try await $0.page(conversation, keeping: anchor, limit: limit, expectedDeletionRevision: expectedDeletionRevision)
        }
    }

    /// 游标只用于当前会话。详情页首次打开后应带回删除代次，防止旧窗口接管重建的会话。
    public func observeTimeline(_ conversation: String, limit: Int = 38, before: ChatHistoryPage.Cursor? = nil,
                                expectedDeletionRevision: Int64? = nil, bindsInitialRevision: Bool = false)
        async throws -> ChatUpdates<ChatHistoryPage> {
        guard (1...ChatHistoryPage.capacity).contains(limit) else { throw ChatClientError.invalidInput }
        return try await perform(conversation) {
            ChatUpdates(source: try await $0.observeTimeline(conversation, limit: limit, before: before,
                expectedDeletionRevision: expectedDeletionRevision, bindsInitialRevision: bindsInitialRevision))
        }
    }

    public func typingUpdates() async throws -> AsyncStream<Set<String>> {
        try await perform { await $0.typingUpdates() }
    }

    /// 附件复制、发件入队和草稿修订检查沿用同一提交路径。入队后由账号服务完成发送。
    func submit(_ contents: [MessageContent], to conversation: String,
                       draftRevision: Int64, lastClientID: String) async throws {
        guard !contents.isEmpty, !lastClientID.isEmpty, draftRevision >= 0 else { throw ChatClientError.invalidInput }
        try await perform(conversation) {
            try await $0.submit(contents, to: conversation, draftRevision: draftRevision, lastClientID: lastClientID)
        }
    }

    public func retry(_ localID: Int, in conversation: String) async throws {
        try await perform(conversation) { try await $0.retry(localID, in: conversation) }
    }

    public func transcribe(_ localID: Int, conversation: String, attachmentID: UUID, text: String) async throws {
        try await perform(conversation) {
            try await $0.transcribe(localID, conversation: conversation, attachmentID: attachmentID, text: text)
        }
    }

    public func markRead(_ conversation: String, through latest: Int) async throws {
        try await perform(conversation) { try await $0.markRead(conversation, through: latest) }
    }

    /// localID 为空时清空消息并保留会话。整个会话的删除走有序的 enqueueDeletion。
    public func delete(in conversation: String, localID: Int?, expectedDeletionRevision: Int64?) async throws {
        try await perform(conversation) {
            try await $0.delete(in: conversation, localID: localID, expectedDeletionRevision: expectedDeletionRevision)
        }
    }

    /// 返回会话内按相关性排序的本地行号。定位时从主库读取上下文，已删除内容不从索引恢复。
    public func search(_ query: String, in conversation: String, limit: Int = 50) async throws -> [Int64] {
        guard (1...200).contains(limit) else { throw ChatClientError.invalidInput }
        return try await perform(conversation) { try await $0.index.matching(query, conversation: conversation, limit: limit) }
    }

    public func context(_ localID: Int64, in conversation: String, radius: Int = 10) async throws -> [Message] {
        guard (1...100).contains(radius) else { throw ChatClientError.invalidInput }
        return try await perform(conversation) { try await $0.repository.context(localID, in: conversation, radius: radius) }
    }
}

extension ChatSession {
    /// 用于宿主区分不同登录下的临时提示，不向宿主返回数据库路径。
    public var noticeScope: String {
        ChatDatabase.directory(for: wallpapers.path, root: wallpapers).lastPathComponent
    }

    /// 宿主可在认证失效时撤销窗口。回调只作用于注册它的这次登录。
    public var onExpiration: (() async -> Void)? {
        get { expiration.handler }
        set { expiration.handler = newValue }
    }

    public func refreshCredential() async throws {
        try await perform { try await $0.refreshCredential() }
    }
}

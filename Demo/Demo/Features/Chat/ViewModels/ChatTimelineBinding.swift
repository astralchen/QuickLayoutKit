import Foundation
import GRDB

/// 把数据库查询结果转换为现有时间线的更新原因。订阅随详情释放，发送队列由账号持有。
@MainActor
@available(iOS 26.0, *)
final class ChatTimelineBinding {
    private weak var model: ChatViewModel?
    private let environment: ChatEnvironment
    let drafts: DatabaseDraftStore
    private let conversation: String
    private var task: Task<Void, Never>?
    private var typingTask: Task<Void, Never>?
    private var previous: ChatTimeline?
    private var limit = 38
    /// 仅多场景需要区分同账号下的发送窗口；普通聊天保留原滚动语义。
    var readingAnchor: (() -> Int?)?
    private var pendingClientID: String?
    #if DEBUG
    private var failNextPage = ProcessInfo.processInfo.arguments.contains("-imessage-history-fail-once")
    #endif

    init(model: ChatViewModel, environment: ChatEnvironment, conversation: String) {
        self.model = model
        self.environment = environment
        drafts = DatabaseDraftStore(environment: environment)
        self.conversation = conversation
    }

    deinit {
        task?.cancel()
        typingTask?.cancel()
    }

    /// UIKit 的转场可能继续持有已关闭的页面，不能等到析构才停止收取消息。
    func stopObserving() {
        task?.cancel()
        typingTask?.cancel()
        task = nil
        typingTask = nil
    }

    func observe(loadingEarlier: Bool = false) {
        guard let model else { return }
        if typingTask == nil {
            typingTask = Task { [weak model, environment, conversation] in
                guard let service = try? await environment.service.value else { return }
                for await active in await service.typingUpdates() {
                    guard let model, !Task.isCancelled else { return }
                    let typing = active.contains(conversation)
                    guard model.isTyping != typing else { continue }
                    model.isTyping = typing
                    model.publish(reason: .messageStatus)
                }
            }
        }
        // 失败重试沿用原窗口，只有成功收到更早一页才扩大已读取的范围。
        let expanding = loadingEarlier || (model.historyState == .failed && previous?.older != nil)
        if expanding {
            guard previous?.older != nil, model.historyState != .loading else { return }
        }
        let requestedLimit = expanding ? limit + 20 : limit
        task?.cancel()
        model.historyState = .loading
        model.publish(reason: .historyStatus)
        task = Task { [weak self, environment, conversation] in
            do {
                let service = try await environment.service.value
                #if DEBUG
                if expanding, self?.failNextPage == true {
                    self?.failNextPage = false
                    throw URLError(.networkConnectionLost)
                }
                #endif
                var older = expanding
                for try await snapshot in service.repository.timeline(conversation, limit: requestedLimit) {
                    guard !Task.isCancelled, let self, let model = self.model else { return }
                    let reason: ChatViewModel.UpdateReason
                    if self.previous == nil { reason = .historyLoaded }
                    else if let newest = snapshot.messages.last, !model.messages.contains(where: { $0.id == newest.id }) {
                        let local = self.pendingClientID != nil && self.pendingClientID == snapshot.newestClientID
                        if local { self.pendingClientID = nil }
                        if !local, let anchor = self.readingAnchor?() {
                            // 新消息可能把正在阅读的第一条挤出查询范围。沿用翻页的锚点恢复逻辑。
                            if !older, snapshot.older != nil, self.previous?.older != nil, requestedLimit <= 9980,
                               !snapshot.messages.contains(where: { $0.id == anchor }) {
                                self.observe(loadingEarlier: true)
                                return
                            }
                            // 远端更新仍需通知用户，滚动锚点由视图按消息身份恢复。
                            reason = .receivedMessage
                        } else if older && !local {
                            reason = .olderHistoryLoaded
                        } else {
                            reason = newest.direction == .incoming ? .receivedMessage : .sentMessage
                        }
                    } else if older { reason = .olderHistoryLoaded }
                    else if snapshot.messages.count < model.messages.count { reason = .messageDeleted }
                    else { reason = .messageStatus }
                    self.limit = requestedLimit
                    self.previous = snapshot
                    older = false
                    // 短会话和空会话沿用原排版，仅在真正翻过页后显示「没有更多历史记录」。
                    if snapshot.older != nil { model.historyState = .idle }
                    else { model.historyState = requestedLimit > 38 && !snapshot.messages.isEmpty ? .exhausted : .disabled }
                    model.messages = snapshot.messages
                    model.publish(reason: reason)
                }
            } catch {
                guard !Task.isCancelled, let model = self?.model else { return }
                model.historyState = .failed
                model.publish(reason: .historyStatus)
            }
        }
    }

    func submit(_ contents: [MessageContent]) -> Task<Void, Error> {
        let clientID = UUID().uuidString
        return drafts.submit(in: conversation) { [weak self, environment, conversation] revision in
            let service = try await environment.service.value
            let storage = ChatMediaStorage(database: service.repository.database)
            self?.pendingClientID = clientID
            do {
                try await storage.prepare(contents) { bodies in
                    try await service.send(bodies, to: conversation, draftRevision: revision, lastClientID: clientID)
                }
            } catch {
                self?.pendingClientID = nil
                throw error
            }
        }
    }

    func transcribe(_ localID: Int, attachmentID: UUID, text: String) async throws {
        let service = try await environment.service.value
        try await service.repository.transcribe(localID, conversation: conversation, attachmentID: attachmentID, text: text)
    }

    func retry(_ localID: Int) async throws {
        let service = try await environment.service.value
        let id = try await service.repository.retryIdentity(localID, in: conversation)
        try await service.retry(id)
    }

    func delete(_ localID: Int?) async throws {
        try await environment.service.value.repository.delete(in: conversation, localID: localID)
    }

    func markRead(_ latest: Int) async throws {
        try await environment.service.value.repository.markRead(conversation, through: latest)
    }
}

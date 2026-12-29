import Foundation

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
    // 自动保留锚点失败时，重试仍需按新快照允许扩展，不能退回旧窗口的手动翻页判断。
    private enum Move { case initial, earlier, preserveAnchor, later, latest }
    private var retry: Move = .initial
    var hasLaterMessages: Bool { previous?.upperBound != nil }
    var activityOutsideWindow: (() -> Void)?
    var conversationReplaced: (() -> Void)?
    /// 仅多场景需要区分同账号下的发送窗口；普通聊天保留原滚动语义。
    var readingAnchor: (() -> Int?)?
    private var pendingClientID: String?
    #if DEBUG
    var failNextPage = ProcessInfo.processInfo.arguments.contains("-imessage-history-fail-once")
    /// 仅供隔离测试在重建阅读窗口的订阅前提交第二批消息，避免依赖线程调度。
    var beforeAnchorObservation: (@MainActor () async throws -> Void)?
    #endif

    init(model: ChatViewModel, environment: ChatEnvironment, conversation: String, expectedDeletionRevision: Int64? = nil) {
        self.model = model
        self.environment = environment
        drafts = DatabaseDraftStore(environment: environment, expectedDeletionRevision: expectedDeletionRevision)
        self.conversation = conversation
    }

    deinit {
        task?.cancel()
        typingTask?.cancel()
    }

    /// UIKit 的转场可能继续持有已关闭的页面，不能等到析构才停止收取消息。
    func stopObserving() {
        task?.cancel()
        task = nil
        stopObservingTyping()
    }

    /// 输入提示只在详情可见时有用。每次订阅先取得当前快照，无需重放离屏期间的变化。
    func observeTyping() {
        guard typingTask == nil else { return }
        typingTask = Task { [weak model, environment, conversation] in
            guard let service = try? await environment.service.value, !Task.isCancelled else { return }
            for await active in await service.typingUpdates() {
                guard let model, !Task.isCancelled else { return }
                let typing = active.contains(conversation)
                guard model.isTyping != typing else { continue }
                model.isTyping = typing
                model.publish(reason: .messageStatus)
            }
        }
    }

    /// 保留数据库观察及分页位置，消息和回执继续由原时间线处理。
    func stopObservingTyping() {
        typingTask?.cancel()
        typingTask = nil
    }

    func observe(loadingEarlier: Bool = false) {
        move(loadingEarlier ? .earlier : (model?.historyState == .failed ? retry : .initial))
    }

    /// 仅在离开尾页后响应向下翻页或主动跳至最新消息。
    func loadLater(jumpToLatest: Bool = false) {
        guard hasLaterMessages else { return }
        move(jumpToLatest ? .latest : .later)
    }

    private func move(_ direction: Move, keepLimit: Bool = false) {
        guard let model else { return }
        let expanding = direction == .earlier || direction == .preserveAnchor
        let paging = expanding || direction == .later
        if paging && model.historyState == .loading { return }
        if direction == .earlier && previous?.older == nil { return }
        retry = direction
        let bound: ChatTimeline.Cursor?
        switch direction {
        // 保留锚点后可能尚未达到容量上限。向前翻页只扩容，不能因没有满窗游标而跳回尾页。
        case .earlier, .preserveAnchor: bound = previous?.earlierBound ?? previous?.upperBound
        case .later: bound = previous?.laterBound
        case .initial, .latest: bound = nil
        }
        let requestedLimit = expanding && !keepLimit ? min(limit + ChatTimeline.step, ChatTimeline.capacity) : limit
        // 未满窗时一批来信也可能超过一次扩容。重试时重新获取当前阅读位置，满窗沿用已有的翻页边界。
        let anchor = direction == .preserveAnchor && bound == nil ? readingAnchor?() : nil
        let revision = drafts.expectedDeletionRevision
        let bindsInitialRevision = drafts.bindsInitialRevision
        task?.cancel()
        model.historyState = .loading
        model.publish(reason: .historyStatus)
        task = Task { [weak self, environment, conversation] in
            do {
                let service = try await environment.service.value
                try Task.checkCancellation()
                #if DEBUG
                if expanding, self?.failNextPage == true {
                    self?.failNextPage = false
                    throw URLError(.networkConnectionLost)
                }
                #endif
                var restored: ChatTimeline?
                if let anchor {
                    restored = try await service.page(conversation, keeping: anchor, limit: requestedLimit,
                                                      expectedDeletionRevision: revision)
                    try Task.checkCancellation()
                    #if DEBUG
                    if let action = self?.beforeAnchorObservation {
                        self?.beforeAnchorObservation = nil
                        try await action()
                        try Task.checkCancellation()
                    }
                    #endif
                }
                // 先交付定位时的完整页面。订阅首帧可能已经包含下一批来信，必须按后续变更重新检查阅读位置。
                let snapshots = try await service.observeTimeline(
                    conversation, limit: requestedLimit, before: restored?.upperBound ?? bound,
                    expectedDeletionRevision: revision, bindsInitialRevision: bindsInitialRevision
                )
                try Task.checkCancellation()
                var updates = snapshots.makeAsyncIterator()
                var first = true
                var compareInitialValue = restored != nil
                while true {
                    let snapshot: ChatTimeline
                    let handingOff = !first && compareInitialValue
                    if let page = restored {
                        snapshot = page
                        restored = nil
                    } else if let update = try await updates.next() {
                        // 只对订阅初值去重。后续变化沿用仓储的 removeDuplicates。
                        if compareInitialValue {
                            compareInitialValue = false
                            if update == self?.previous { continue }
                        }
                        snapshot = update
                    } else { return }
                    guard !Task.isCancelled, let self, let model = self.model else { return }
                    // 在更新已读、处理本地发送和发布消息之前校验，覆盖同一订阅中的首次入库与后续重建。
                    if let current = snapshot.deletionRevision { try self.drafts.acceptDeletionRevision(current) }
                    let reason: ChatViewModel.UpdateReason
                    let local = self.pendingClientID != nil && self.pendingClientID == snapshot.newestClientID
                    if local { self.pendingClientID = nil }
                    if snapshot.upperBound != nil, local {
                        self.move(.latest)
                        return
                    }
                    // 深处收信不移动历史窗口，用户发送或点提醒后才跳回尾页。
                    if snapshot.upperBound != nil, let latest = snapshot.latestID,
                       latest != self.previous?.latestID {
                        self.activityOutsideWindow?()
                    }
                    if self.previous == nil { reason = .historyLoaded }
                    else if first && direction == .latest { reason = .sentMessage }
                    else if first && direction == .preserveAnchor && snapshot.upperBound == nil { reason = .receivedMessage }
                    else if first && paging { reason = .olderHistoryLoaded }
                    else if snapshot.upperBound != nil {
                        reason = snapshot.messages.map(\.id) == model.messages.map(\.id) ? .messageStatus : .messageDeleted
                    } else if let newest = snapshot.messages.last, !model.messages.contains(where: { $0.id == newest.id }) {
                        if !local, let anchor = self.readingAnchor?() {
                            // 原窗口恰好装满时，只有本次快照才有更早一页。先扩容或移动边界再发布，避免丢失阅读锚点。
                            if snapshot.older != nil, !snapshot.messages.contains(where: { $0.id == anchor }) {
                                // 订阅交接期间的来信只重新定位。再次扩容会把更早的消息插到原首行上方。
                                self.move(.preserveAnchor, keepLimit: handingOff)
                                return
                            }
                            // 远端更新仍需通知用户，滚动锚点由视图按消息身份恢复。
                            reason = .receivedMessage
                        } else {
                            reason = newest.direction == .incoming ? .receivedMessage : .sentMessage
                        }
                    } else if snapshot.messages.count < model.messages.count { reason = .messageDeleted }
                    else { reason = .messageStatus }
                    self.limit = requestedLimit
                    self.previous = snapshot
                    first = false
                    // 短会话和空会话沿用原排版，仅在真正翻过页后显示「没有更多历史记录」。
                    if snapshot.older != nil { model.historyState = .idle }
                    else { model.historyState = requestedLimit > 38 && !snapshot.messages.isEmpty ? .exhausted : .disabled }
                    model.messages = snapshot.messages
                    model.publish(reason: reason)
                }
            } catch IMFailure.identityConflict where revision != nil || bindsInitialRevision {
                if !Task.isCancelled { self?.conversationReplaced?() }
            } catch {
                guard !Task.isCancelled, let model = self?.model else { return }
                model.historyState = .failed
                model.publish(reason: .historyStatus)
            }
        }
    }

    /// 用批次末条消息的客户端标识识别本窗口发送。成功表示已在本地入队，送达状态由后续观察更新。
    func submit(_ contents: [MessageContent]) -> Task<Void, Error> {
        let clientID = UUID().uuidString
        return drafts.submit(in: conversation) { [weak self, environment, conversation] revision in
            let service = try await environment.service.value
            self?.pendingClientID = clientID
            do {
                try await service.submit(contents, to: conversation, draftRevision: revision, lastClientID: clientID)
            } catch {
                self?.pendingClientID = nil
                throw error
            }
        }
    }

    func transcribe(_ localID: Int, attachmentID: UUID, text: String) async throws {
        let service = try await environment.service.value
        try await service.transcribe(localID, conversation: conversation, attachmentID: attachmentID, text: text)
    }

    func retry(_ localID: Int) async throws {
        let service = try await environment.service.value
        try await service.retry(localID, in: conversation)
    }

    func delete(_ localID: Int?, expectedDeletionRevision: Int64? = nil) async throws {
        try await environment.service.value.delete(in: conversation, localID: localID,
                                                   expectedDeletionRevision: expectedDeletionRevision)
    }

    func markRead(_ latest: Int) async throws {
        try await environment.service.value.markRead(conversation, through: latest)
    }
}

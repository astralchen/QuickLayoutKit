import ChatCore
//
//  ChatViewModel.swift
//  Demo
//

import Foundation

/// 独立页面可注入同步操作，用于验证输入栏和时间线。正式会话的写操作由账号服务提交。
@available(iOS 16.0, *)
@MainActor
protocol ChatImmediateActions: AnyObject {
    var hasPendingReplies: Bool { get }
    func sendContents(_ contents: [MessageContent]) -> Bool
    func sendAttachment(_ attachment: Attachment) -> Bool
    @discardableResult func deleteMessage(id: Int) -> Bool
    @discardableResult func retryMessage(id: Int) -> Bool
    func cancelReplies(publishing reason: ChatViewModel.UpdateReason)
}

/// 在主线程维护时间线快照和分页状态，页面释放不取消账号的待发任务。
@available(iOS 16.0, *)
@MainActor
class ChatViewModel {

    /// 指明时间线更新来源，以便视图选择动画与滚动策略。
    enum UpdateReason: Equatable {
        /// 首次绑定时发布完整初始状态。
        case initial
        /// 首次历史准备完成，按用户是否已交互决定保持锚点或滚动到底部。
        case historyLoaded
        /// 更早的历史页插入，只保持阅读位置。
        case olderHistoryLoaded
        /// 顶部加载或错误提示变化。
        case historyStatus
        /// 当前用户追加了发出消息。
        case sentMessage
        /// 时间线追加了收到的消息。
        case receivedMessage
        /// 应用语言变化，需要重新解析展示文字。
        case localization
        /// 音频文件识别完成，需要回填气泡文字。
        case audioTranscript
        /// 附件保存反馈发生变化，需要刷新对应单元格。
        case attachmentSave
        /// 发送、送达、已读或处理状态发生变化。
        case messageStatus
        /// 删除后保留阅读位置并重新计算时间分组。
        case messageDeleted
    }

    /// 供会话视图一次性渲染的完整状态快照。
    struct State: Equatable {
        /// 按展示顺序排列的历史提示、时间、消息与输入状态项。
        let timeline: [TimelineItem]
        /// 指示是否显示对方正在输入的布尔值。
        let isTyping: Bool
        /// 指示发送、排队回复或活动回复是否仍在处理的布尔值。
        var isProcessingMessages: Bool = false
        /// 历史加载状态；默认关闭，避免无数据源的注入入口自动加载或显示状态项。
        var historyState: HistoryLoadingState = .disabled
    }

    /// 在主 Actor 上取得当前日期的闭包类型。
    typealias Clock = @MainActor () -> Date
    /// 携带完整状态及更新原因的渲染回调类型。
    typealias StateHandler = (State, UpdateReason) -> Void

    /// 插入时间分隔项所需的相邻消息最小间隔，单位为秒。
    static let timestampInterval: TimeInterval = 5 * 60

    /// 将消息资源键解析为当前语言文字的本地化服务。
    var contact: ChatContact = .alex
    var alias = ""
    var displayName: String { alias.isEmpty ? contact.name : alias }
    let localizer: Localizer
    /// 生成消息时间的可注入时钟。
    let clock: Clock
    /// 当前绑定的状态渲染回调。
    var render: StateHandler?
    /// 按进入会话顺序保存的原始消息数组。
    var messages: [Message]
    /// 下一条新增消息将使用的递增标识符。
    var nextMessageID: Int
    /// 防止首次历史加载重复完成时再次插入消息。
    private var hasInsertedInitialHistory = false
    /// 当前会话的可替换历史来源；未配置时不启用分页。
    var historySource: (any MessageHistoryLoading)?
    /// 唯一的活动历史请求，完成或取消后清空，用于拦截重复加载。
    var historyTask: Task<Void, Never>?
    /// 上次成功加载返回的下一页游标；是否已加载过首页由 `hasLoadedHistoryPage` 区分。
    var historyCursor: String?
    /// 历史请求的权威状态，生成快照时同步给顶部提示和滚动触发逻辑。
    var historyState: HistoryLoadingState = .disabled
    /// 来源身份到本地消息 ID 的映射；删除消息后仍保留映射以拒绝重复导入。
    var historySourceIDs: [String: Int] = [:]
    /// 当前请求的身份令牌；新请求或页面退出时更换，用于拒绝迟到结果。
    var historyGeneration = UUID()
    /// 是否成功接收过首页，用于选择请求大小、游标语义和首次展示策略。
    var hasLoadedHistoryPage = false
    /// 会话是否已退出；一旦失效，不再允许配置来源或接收历史结果。
    var historyInvalidated = false

    /// 当前是否需要在时间线显示对方输入状态。
    var isTyping = false
    /// 最近一次生成并向界面发布的完整状态快照。
    var state: State

    var immediateActions: (any ChatImmediateActions)? { self as? any ChatImmediateActions }

    init(localizer: Localizer = ChatPresentation.strings, clock: @escaping Clock = Date.init) {
        messages = []
        self.localizer = localizer
        self.clock = clock
        nextMessageID = 0
        state = State(timeline: [], isTyping: false)
        state = makeState()
    }

    deinit {
        historyTask?.cancel()
    }

    func cancelPendingReply() {
        immediateActions?.cancelReplies(publishing: .messageStatus)
    }

    func clearHistory() {
        cancelHistory()
        historySource = nil
        historyCursor = nil
        historySourceIDs.removeAll()
        historyState = .disabled
        hasInsertedInitialHistory = true
        messages.removeAll()
        if let immediateActions {
            immediateActions.cancelReplies(publishing: .messageDeleted)
        } else {
            publish(reason: .messageDeleted)
        }
    }

    /// 在会话开头批量插入首次加载的历史，保留期间新增的消息和发送任务。
    func insertInitialHistory(_ entries: [MessageHistoryEntry]) {
        guard !hasInsertedInitialHistory else { return }
        hasInsertedInitialHistory = true
        let date = messages.first?.sentAt ?? clock()
        let history = entries.enumerated().map { offset, entry in
            Message(id: nextMessageID + offset, direction: entry.direction, content: entry.content,
                    sentAt: date.addingTimeInterval(Double(offset - entries.count)),
                    deliveryState: entry.direction == .outgoing ? .read : nil)
        }
        nextMessageID += history.count
        messages.insert(contentsOf: history, at: 0)
        publish(reason: .historyLoaded)
    }

    #if DEBUG
    /// 仅用于真实系统保存流程的 UI 回归与预览启动参数。
    /// 默认追加收到的附件；发出方向用于检查蓝色语音气泡的菜单收起画面。
    ///
    /// - Parameters:
    ///   - attachment: 已准备好的本地测试附件。
    ///   - direction: 样例消息方向，默认为 `.incoming`；仅影响样例展示，不模拟发送流程。
    func appendSavePreviewAttachment(_ attachment: Attachment, direction: MessageDirection = .incoming) {
        messages.append(.init(id: nextMessageID, direction: direction, content: .attachment(attachment),
                              sentAt: clock(), deliveryState: nil))
        nextMessageID += 1
        publish(reason: .receivedMessage)
    }
    #endif

    /// 替换状态渲染回调，并立即以初始原因交付当前状态。
    func bind(_ render: @escaping StateHandler) {
        self.render = render
        render(state, .initial)
    }

    /// 仅更新身份仍匹配的音频，不改变消息生命周期或重新安排回复。
    @discardableResult
    func updateAudioTranscript(_ rawText: String, messageID: Int, attachmentID: UUID) -> Bool {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let index = messages.firstIndex(where: { $0.id == messageID }),
              case .attachment(.audio(var audio)) = messages[index].content,
              audio.id == attachmentID, audio.transcript == nil else { return false }
        audio.transcript = text
        messages[index].content = .attachment(.audio(audio))
        publish(reason: .audioTranscript)
        return true
    }

    /// 按当前语言重新生成并发布展示状态，保留消息原始载荷。
    func refreshLocalizedContent() {
        publish(reason: .localization)
    }
}

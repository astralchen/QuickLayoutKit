@testable import ChatCore
import AppLocalization
import Foundation
@testable import Demo

/// 供同步视图测试控制发送、回执和回复时序。仅编入测试包，不打开账号数据库。
@available(iOS 16.0, *)
@MainActor
final class ChatTestViewModel: ChatViewModel, ChatImmediateActions {
    /// 描述本次发出消息应产生的模拟回复载荷。
    enum ReplyKind {
        /// 使用现有本地化文本生成回复。
        case text

        /// 使用发送时解析的文本和区域设置生成本地音频附件。
        case synthesizedAudio(text: String, locale: Locale, fallback: Attachment)

        /// 保留原文件与元数据，以独立身份模拟对方发送同类型附件。
        case attachment(Attachment)
    }

    /// 在主 Actor 上取得当前区域设置的闭包类型。
    typealias LocaleProvider = @MainActor () -> Locale
    /// 可取消的异步延时操作类型，用于模拟回复时序。
    typealias Sleeper = @Sendable (Duration) async throws -> Void
    /// 在生成模拟回复时捕获当前语言的区域设置提供者。
    let localeProvider: LocaleProvider
    /// 控制模拟阅读与回复延时的可注入挂起操作。
    let sleeper: Sleeper
    /// 为音频消息生成同类型回复的可选合成器。
    let replyAudioSynthesizer: (any ReplyAudioSynthesizing)?
    /// 串行处理模拟回复队列的任务；空闲时为 `nil`。
    var pendingReplyTask: Task<Void, Never>?
    /// 按发送顺序保存的待回复消息身份与回复类型。
    var pendingReplies: [(messageID: Int, kind: ReplyKind)] = []
    /// 提供异步发送确认或失败结果的消息发送器。
    let messageSender: any MessageSending
    /// 指示是否接受并应用模拟阅读回执的布尔值。
    let readReceiptsEnabled: Bool
    /// 按消息身份索引的活动发送任务。
    var sendTasks: [Int: Task<Void, Never>] = [:]
    /// 每条消息当前发送尝试的令牌，用于拒绝旧尝试的异步结果。
    var sendAttempts: [Int: UUID] = [:]
    /// 回复队列当前代次的令牌，取消后更换以使旧结果失效。
    var replyGeneration = UUID()
    /// 当前正在生成回复的原发出消息标识符。
    var activeReplyID: Int?

    /// 使用实时本地化、系统时钟和默认模拟发送器创建视图模型。
    convenience init() {
        self.init(
            localizer: .live,
            clock: Date.init,
            localeProvider: {
                Localization.localizationController.currentLocale.locale
            },
            replyAudioSynthesizer: nil,
            sleeper: { duration in
                try await Task.sleep(for: duration)
            }
        )
    }

    /// 创建使用指定模拟回复音频合成器的视图模型。
    ///
    /// - Parameter replyAudioSynthesizer: 为发出的音频消息生成同类型回复的对象。
    convenience init(
        replyAudioSynthesizer: any ReplyAudioSynthesizing
    ) {
        self.init(
            localizer: .live,
            clock: Date.init,
            localeProvider: {
                Localization.localizationController.currentLocale.locale
            },
            replyAudioSynthesizer: replyAudioSynthesizer,
            sleeper: { duration in
                try await Task.sleep(for: duration)
            }
        )
    }

    /// 使用可注入依赖创建聊天视图模型，初始消息列表为空。
    ///
    /// - Parameters:
    ///   - localizer: 用于解析资源键的本地化服务。
    ///   - clock: 新消息时间来源。
    ///   - localeProvider: 发送时捕获的语言来源，默认使用当前应用区域设置。
    ///   - replyAudioSynthesizer: 可选的音频回复合成器。
    ///   - messageSender: 可选消息发送器；省略时使用本地模拟实现。
    ///   - readReceiptsEnabled: 是否处理阅读回执，默认值为 `true`。
    ///   - sleeper: 可取消的模拟时序延时操作。
    init(
        localizer: Localizer,
        clock: @escaping Clock,
        localeProvider: @escaping LocaleProvider = {
            Localization.localizationController.currentLocale.locale
        },
        replyAudioSynthesizer: (any ReplyAudioSynthesizing)? = nil,
        messageSender: (any MessageSending)? = nil,
        readReceiptsEnabled: Bool = true,
        sleeper: @escaping Sleeper
    ) {
        self.localeProvider = localeProvider
        self.replyAudioSynthesizer = replyAudioSynthesizer
        self.sleeper = sleeper
        self.messageSender = messageSender ?? SimulatedMessageSender()
        self.readReceiptsEnabled = readReceiptsEnabled

        super.init(localizer: localizer, clock: clock)
    }

    var hasPendingReplies: Bool { activeReplyID != nil || !pendingReplies.isEmpty }

    deinit {
        pendingReplyTask?.cancel()
        sendTasks.values.forEach { $0.cancel() }
    }
}

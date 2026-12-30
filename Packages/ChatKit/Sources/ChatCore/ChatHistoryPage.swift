import Foundation

/// 本地分页位置只在当前账号的会话中使用，不与远端同步游标互换。
public struct ChatHistoryPage: Equatable, Sendable {
    public struct Cursor: Equatable, Sendable {
        package init(bucket: Int, sequence: Int64, row: Int64) {
            self.bucket = bucket
            self.sequence = sequence
            self.row = row
        }

        package let bucket: Int
        /// 有序号时保存会话序号，无序号时保存时间排序值。
        package let sequence: Int64
        package let row: Int64
    }
    package init(messages: [Message], older: Cursor?, newestClientID: String?) {
        self.messages = messages
        self.older = older
        self.newestClientID = newestClientID
    }

    // 对外交付入队时生成的稳定标识，行号仅供内部锚点使用。
    public package(set) var messageIDs: [String] = []
    public let messages: [Message]
    public let older: Cursor?
    public package(set) var newestClientID: String? = nil

    // 详情页最多保留首页和十页历史。跨过这个范围后移动查询边界，不再累加 LIMIT。
    public static let step = 20
    public static let capacity = 38 + 10 * step
    public package(set) var upperBound: Cursor?
    public package(set) var earlierBound: Cursor?
    public package(set) var laterBound: Cursor?
    public package(set) var latestID: Int?
    /// 仅目录尚无版本的多窗口详情需要随消息快照交付版本。
    public package(set) var deletionRevision: Int64?
}

/// 单次目录观察中的会话摘要，删除代次与草稿、未读数来自同一快照。
public struct ChatInboxRow: Equatable, Sendable {
    package init(conversation: String, deletionRevision: Int64, invalidWallpaper: Bool, last: Message?,
                 unread: Int, manualUnread: Bool, preferences: ChatPreferences, draft: ChatDraftSnapshot?) {
        self.conversation = conversation
        self.deletionRevision = deletionRevision
        self.invalidWallpaper = invalidWallpaper
        self.last = last
        self.unread = unread
        self.manualUnread = manualUnread
        self.preferences = preferences
        self.draft = draft
    }

    public let conversation: String
    public let deletionRevision: Int64
    public let invalidWallpaper: Bool
    public let last: Message?
    public let unread: Int
    public let manualUnread: Bool
    public let preferences: ChatPreferences
    public let draft: ChatDraftSnapshot?
}

/// 只携带本次编辑的字段。未修改的字段为 nil，清除备注、关闭开关和恢复系统壁纸都有明确取值。
public struct ChatPreferenceChanges: Sendable {
    public init(alias: String? = nil, muted: Bool? = nil, pinned: Bool? = nil, wallpaper: ChatWallpaper? = nil) {
        self.alias = alias
        self.muted = muted
        self.pinned = pinned
        self.wallpaper = wallpaper
    }

    public var alias: String?
    public var muted: Bool?
    public var pinned: Bool?
    public var wallpaper: ChatWallpaper?
}

extension ChatPreferenceChanges {
    public init?(from previous: ChatPreferences, to next: ChatPreferences) {
        if previous.alias != next.alias { alias = next.alias }
        if previous.muted != next.muted { muted = next.muted }
        if previous.pinned != next.pinned { pinned = next.pinned }
        if previous.wallpaper != next.wallpaper { wallpaper = next.wallpaper }
        guard alias != nil || muted != nil || pinned != nil || wallpaper != nil else { return nil }
    }
}

/// 草稿读取结果，区分没有草稿、完整恢复和仅恢复有效附件的情况。
public nonisolated struct ChatDraftLoadResult: Sendable {
    public init(snapshot: ChatDraftSnapshot? = nil, hasMissingAttachments: Bool = false) {
        self.snapshot = snapshot
        self.hasMissingAttachments = hasMissingAttachments
    }

    /// 文件引用已转换为目标页面副本的快照；没有草稿记录时为 `nil`。
    public var snapshot: ChatDraftSnapshot?
    /// 是否跳过了原件缺失、Live Photo 配对不完整或无法重建预览的附件。
    public var hasMissingAttachments = false
}

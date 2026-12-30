import ChatCore
import Foundation

extension MediaItem {
    /// 草稿原有动态角标同时覆盖多帧图片和实况照片。
    var showsAnimatedBadge: Bool { isAnimatedImage || isLivePhoto }
}

/// 照片选择器中仍在导入或已经就绪的单项展示状态。
nonisolated enum MediaDraftItemContent: Equatable, Sendable {
    /// 原始文件或媒体元数据仍在导入。
    case importing
    /// 该槽位仍可移除或重试；整组在所有槽位就绪前都不可发送。
    case failed
    /// 媒体原件和元数据已经就绪，可参与发送。
    case ready(MediaItem)
}

/// 单个媒体草稿的稳定身份、照片资源引用与展示内容。
nonisolated struct MediaDraftItemPresentation:
    Equatable,
    Sendable,
    Identifiable {
    /// 草稿项目从导入占位到就绪状态保持不变的标识符。
    let id: UUID
    /// 关联照片库项目的资源标识符；不可用时为 `nil`。
    let assetIdentifier: String?
    /// 当前项目的导入占位或已就绪内容。
    let content: MediaDraftItemContent

    /// 选择时已知的展示比例；可来自 provider 的点尺寸，不要求是原件像素尺寸。
    let initialDisplaySize: CGSize?
    /// 媒体尺寸未知时，保留导入状态，等待正确比例后再插入卡片。
    let waitsForDisplaySize: Bool

    init(id: UUID, assetIdentifier: String?, content: MediaDraftItemContent,
         initialDisplaySize: CGSize? = nil, waitsForDisplaySize: Bool = false) {
        self.id = id
        self.assetIdentifier = assetIdentifier
        self.content = content
        self.initialDisplaySize = initialDisplaySize
        self.waitsForDisplaySize = waitsForDisplaySize
    }

    var isReadyForDisplay: Bool { content == .failed || !waitsForDisplaySize || displaySize != nil }
    var displaySize: CGSize? { mediaItem?.pixelSize ?? initialDisplaySize }

    /// 已经导入的媒体项目；仍在导入时为 `nil`。
    var mediaItem: MediaItem? {
        guard case .ready(let item) = content else { return nil }
        return item
    }
}

/// Composer 渲染的有序媒体草稿，不持有系统选择器或媒体框架对象。
nonisolated struct MediaDraftPresentation: Equatable, Sendable {
    /// 当前有序媒体草稿所属的附件组标识符。
    let groupID: UUID
    /// 按用户选择顺序排列的媒体草稿项目。
    let items: [MediaDraftItemPresentation]

    var visibleItems: [MediaDraftItemPresentation] { items.filter(\.isReadyForDisplay) }
    var hasVisibleItems: Bool { items.contains(where: \.isReadyForDisplay) }

    /// 指示草稿非空且全部项目已完成导入的布尔值。
    var canSend: Bool {
        !items.isEmpty && items.allSatisfy { $0.mediaItem != nil }
    }

    /// 可以发送的有序媒体组；任一项目未就绪或集合为空时为 `nil`。
    var attachment: MediaGroupAttachment? {
        guard canSend else { return nil }
        return MediaGroupAttachment(
            id: groupID,
            items: items.compactMap(\.mediaItem)
        )
    }
}

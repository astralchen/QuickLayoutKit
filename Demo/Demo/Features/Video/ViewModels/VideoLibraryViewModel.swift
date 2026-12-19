import Foundation

/// 一个窗口拥有一个片库筛选条件；多个窗口共用收藏、历史和评论。
@MainActor
final class VideoLibraryViewModel {
    let library: VideoLibraryStore
    private(set) var query = ""
    var didChange: (() -> Void)?
    init(library: VideoLibraryStore = .shared) { self.library = library }

    func search(_ value: String) {
        guard query != value else { return }
        query = value
        didChange?()
    }

    func videos(_ channel: VideoChannel) -> [VideoItem] {
        library.videos(in: channel, query: query)
    }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func emptyMessage(_ channel: VideoChannel) -> String {
        Localization.text(isSearching ? "video.empty.search" : "video.empty." + channel.rawValue)
    }
}

#if DEBUG
import UIKit

/// 各个 Canvas 使用独立的内存片库；预览中收藏、写短评和拖进度不会改动 App 的历史记录。
@MainActor
enum VideoPreviewData {
    static let film = VideoItem.titles[0]

    static func makeLibrary() -> VideoLibraryStore {
        let store = VideoLibraryStore(defaults: nil)
        store.toggle(film)
        store.didOpen(film)
        store.savePosition(24, for: film)
        store.comment("逆光下的龙翼很漂亮。", on: film)
        return store
    }

    static func makePlayerViewModel() -> VideoPlayerViewModel {
        VideoPlayerViewModel(video: film, library: makeLibrary())
    }
}
#endif

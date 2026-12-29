import UIKit

enum ChatArtwork: String, CaseIterable, Codable {
    case mountains, woodcut, dunes, bamboo, terrazzo, aurora, geometry, botanical, weave

    @MainActor var title: String { Localization.text("chats.artwork." + rawValue) }

    @MainActor func image(thumbnail: Bool = false) -> UIImage? {
        let folder = thumbnail ? "ChatWallpapers.bundle/Thumbnails" : "ChatWallpapers.bundle"
        return Bundle.main.url(forResource: rawValue, withExtension: "jpg", subdirectory: folder)
            .flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

enum ChatWallpaper: Codable, Equatable {
    case system, mist, sage, rose
    case artwork(ChatArtwork)
    case photo(UUID)

    @MainActor var title: String {
        switch self {
        case .system: Localization.text("chats.background.default")
        case .mist: Localization.text("chats.background.mist")
        case .sage: Localization.text("chats.background.sage")
        case .rose: Localization.text("chats.background.rose")
        case .artwork(let art): art.title
        case .photo: Localization.text("chats.background.photo")
        }
    }

    var color: UIColor {
        switch self {
        case .system, .photo, .artwork: .systemBackground
        case .mist: .systemBlue.withAlphaComponent(0.13)
        case .sage: .systemGreen.withAlphaComponent(0.13)
        case .rose: .systemPink.withAlphaComponent(0.12)
        }
    }
}

struct ChatPreferences: Codable, Equatable {
    var alias = ""
    var muted = false
    var pinned = false
    var wallpaper = ChatWallpaper.system
    var historyCleared = false
}

/// 偏好保存在账号数据库中，壁纸原图单独存放。退出账号时没有可写目录。
@MainActor
@available(iOS 16.0, *)
struct ChatWallpaperStore {
    let photoDirectory: URL?

    func photoURL(_ wallpaper: ChatWallpaper) -> URL? {
        guard case .photo(let id) = wallpaper else { return nil }
        return photoDirectory?.appending(path: id.uuidString + ".jpg")
    }

    /// 先标记本次导入，再原子写入原图。进程中断后只检查有标记的文件，不按扩展名清扫历史壁纸。
    func storePhoto(_ data: Data) throws -> ChatWallpaper {
        guard let photoDirectory else { throw IMFailure.invalidContent }
        let files = FileManager.default
        let id = UUID()
        let wallpaper = ChatWallpaper.photo(id)
        try files.createDirectory(at: photoDirectory, withIntermediateDirectories: true)
        guard try files.attributesOfItem(atPath: photoDirectory.path)[.type] as? FileAttributeType == .typeDirectory,
              let url = photoURL(wallpaper) else { throw IMFailure.invalidContent }
        let marker = url.appendingPathExtension("pending")
        try Data(id.uuidString.utf8).write(to: marker, options: .withoutOverwriting)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            try? files.removeItem(at: marker)
            throw error
        }
        return wallpaper
    }
}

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

/// Each contact has its own defaults record. Photo files are immutable so replacing one
/// cannot corrupt an applied background if an import fails partway.
@MainActor
@available(iOS 16.0, *)
struct ChatPreferencesStore {
    let defaults: UserDefaults?
    var photoDirectory = URL.applicationSupportDirectory.appending(path: "ChatWallpapers")

    func read(_ contact: ChatContact) -> ChatPreferences {
        guard let data = defaults?.data(forKey: "chat.preferences." + contact.draftID),
              let preferences = try? JSONDecoder().decode(ChatPreferences.self, from: data) else { return .init() }
        return preferences
    }

    func save(_ preferences: ChatPreferences, for contact: ChatContact) {
        defaults?.set(try? JSONEncoder().encode(preferences), forKey: "chat.preferences." + contact.draftID)
    }

    func photoURL(_ wallpaper: ChatWallpaper) -> URL? {
        guard case .photo(let id) = wallpaper else { return nil }
        return photoDirectory.appending(path: id.uuidString + ".jpg")
    }

    func storePhoto(_ data: Data) throws -> ChatWallpaper {
        let wallpaper = ChatWallpaper.photo(UUID())
        try FileManager.default.createDirectory(at: photoDirectory, withIntermediateDirectories: true)
        if let url = photoURL(wallpaper) { try data.write(to: url, options: .atomic) }
        return wallpaper
    }
}

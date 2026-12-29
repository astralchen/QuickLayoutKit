import Foundation

/// 保留原有编码名称，历史会话重开时沿用同一壁纸标识。
enum ChatArtwork: String, CaseIterable, Codable {
    case mountains, woodcut, dunes, bamboo, terrazzo, aurora, geometry, botanical, weave
}

enum ChatWallpaper: Codable, Equatable {
    case system, mist, sage, rose
    case artwork(ChatArtwork)
    case photo(UUID)
}

struct ChatPreferences: Codable, Equatable {
    var alias = ""
    var muted = false
    var pinned = false
    var wallpaper = ChatWallpaper.system
    var historyCleared = false
}

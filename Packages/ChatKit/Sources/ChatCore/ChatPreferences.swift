import Foundation

/// 保留原有编码名称，历史会话重开时沿用同一壁纸标识。
public enum ChatArtwork: String, CaseIterable, Codable, Sendable {
    case mountains, woodcut, dunes, bamboo, terrazzo, aurora, geometry, botanical, weave
}

public enum ChatWallpaper: Codable, Equatable, Sendable {
    case system, mist, sage, rose
    case artwork(ChatArtwork)
    case photo(UUID)
}

public struct ChatPreferences: Codable, Equatable, Sendable {
    public init(alias: String = "", muted: Bool = false, pinned: Bool = false, wallpaper: ChatWallpaper = .system, historyCleared: Bool = false) {
        self.alias = alias
        self.muted = muted
        self.pinned = pinned
        self.wallpaper = wallpaper
        self.historyCleared = historyCleared
    }

    public var alias = ""
    public var muted = false
    public var pinned = false
    public var wallpaper = ChatWallpaper.system
    public var historyCleared = false
}

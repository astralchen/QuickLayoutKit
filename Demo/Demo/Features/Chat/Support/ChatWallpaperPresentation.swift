import ChatCore
import UIKit

/// 壁纸资源、标题和动态颜色由宿主解释，数据库只持有枚举值与照片标识。
extension ChatArtwork {
    @MainActor var title: String { ChatPresentation.strings.text("chats.artwork." + rawValue) }

    @MainActor func image(thumbnail: Bool = false, resources: ChatResources = .host) -> UIImage? {
        resources.wallpaper(rawValue, thumbnail: thumbnail).flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

extension ChatWallpaper {
    @MainActor var title: String {
        switch self {
        case .system: ChatPresentation.strings.text("chats.background.default")
        case .mist: ChatPresentation.strings.text("chats.background.mist")
        case .sage: ChatPresentation.strings.text("chats.background.sage")
        case .rose: ChatPresentation.strings.text("chats.background.rose")
        case .artwork(let art): art.title
        case .photo: ChatPresentation.strings.text("chats.background.photo")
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

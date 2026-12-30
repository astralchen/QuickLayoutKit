import ChatRuntime
import AppLocalization
import UIKit

/// 宿主提供资源包。只查找随应用交付的素材，用户壁纸仍从当前账号目录读取。
struct ChatResources: Sendable {
    static let host = ChatResources(bundle: .main)
    let bundle: Bundle

    var attachmentDirectory: URL? {
        bundle.url(forResource: "AttachmentPreviewResources", withExtension: "bundle")
    }

    func wallpaper(_ name: String, thumbnail: Bool) -> URL? {
        let folder = thumbnail ? "ChatWallpapers.bundle/Thumbnails" : "ChatWallpapers.bundle"
        return bundle.url(forResource: name, withExtension: "jpg", subdirectory: folder)
    }
}

/// 聊天只持有解析器，文案、日期和布局方向均在使用时读取宿主当前语言，切换语言无需重建账号。
@MainActor
enum ChatPresentation {
    static let strings = Localizer.live
    static var locale: Locale { Localization.localizationController.currentLocale.locale }
    static var layoutDirection: UIUserInterfaceLayoutDirection { Localization.currentLayoutDirection }

    static func applyBoundary(_ semantic: UISemanticContentAttribute, to view: UIView) {
        Localization.applyBoundary(semantic, to: view)
    }
}

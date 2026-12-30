import ChatCore
import Foundation

/// 偏好保存在账号数据库中，壁纸原图单独存放。退出账号时没有可写目录。
@MainActor
@available(iOS 16.0, *)
package struct ChatWallpaperStore {
    package let photoDirectory: URL?
    package init(photoDirectory: URL?) { self.photoDirectory = photoDirectory }

    package func photoURL(_ wallpaper: ChatWallpaper) -> URL? {
        guard case .photo(let id) = wallpaper else { return nil }
        return photoDirectory?.appending(path: id.uuidString + ".jpg")
    }

    /// 先标记本次导入，再原子写入原图。进程中断后只检查有标记的文件，不按扩展名清扫历史壁纸。
    package func storePhoto(_ data: Data) throws -> ChatWallpaper {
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

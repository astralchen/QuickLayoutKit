import Foundation
import UIKit

enum VideoChannel: String, CaseIterable {
    case featured, cinema, games, saved, history
    @MainActor var title: String { Localization.text("video." + rawValue) }
}

/// id 同时关联影片、封面与本地记录，切换显示语言不改变身份。
struct VideoItem: Identifiable, Equatable {
    let id: String
    let seconds: Int
    let year: String?
    let credit: String

    static let titles = [
        Self(id: "sintel", seconds: 52, year: "2010", credit: "Blender Foundation"),
        Self(id: "bunny", seconds: 33, year: "2008", credit: "Blender Foundation"),
        Self(id: "dream", seconds: 75, year: "2006", credit: "Blender Foundation / Netherlands Media Art Institute")
    ] + [21, 21, 12, 20, 106, 72].enumerated().map { index, seconds in
        Self(id: String(format: "preview-video-%02d", index + 1), seconds: seconds, year: nil, credit: "")
    }

    @MainActor var title: String { Localization.text("video.title." + id) }
    @MainActor var summary: String { Localization.text("video.summary." + id) }
    @MainActor var category: String { Localization.text(year == nil ? "video.games" : "video.trailer") }
    var duration: String { Self.time(Double(seconds)) }
    static func time(_ seconds: Double) -> String {
        let s = seconds.isFinite ? Int(max(0, seconds)) : 0
        return String(format: "%02ld:%02ld", s / 60, s % 60)
    }

    private static let artwork = Bundle.main.url(forResource: "ScreeningRoom", withExtension: "bundle")
    @MainActor private static let covers = NSCache<NSString, UIImage>()
    @MainActor var cover: UIImage? {
        if let image = Self.covers.object(forKey: id as NSString) { return image }
        guard let url = Self.artwork?.appendingPathComponent(id + ".jpg"),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        Self.covers.setObject(image, forKey: id as NSString)
        return image
    }
    var url: URL? {
        Bundle.main.url(forResource: id, withExtension: "mp4", subdirectory:
                        year == nil ? "AttachmentPreviewResources.bundle" : "ScreeningRoom.bundle")
    }
}

struct VideoComment: Codable, Identifiable, Equatable {
    let id: UUID
    let text: String
    let date: Date
}

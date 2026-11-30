import Foundation

/// 在主线程串行更新观看记录，让多个窗口读取同一份已保存的数据。
@MainActor
final class VideoLibraryStore: NSObject {
    static let shared = VideoLibraryStore()
    static let didChange = Notification.Name("VideoLibraryStore.didChange")
    private struct Records: Codable {
        var saved: Set<String> = []
        var history: [String] = []
        var positions: [String: Double] = [:]
        var comments: [String: [VideoComment]] = [:]
    }

    private var records: Records
    private let defaults: UserDefaults?
    private let key = "quicklayoutkit.demo.screeningRoom.v1"

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        records = defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Records.self, from: $0) } ?? Records()
    }

    func videos(in channel: VideoChannel, query: String = "") -> [VideoItem] {
        let all = VideoItem.titles
        let entries: [VideoItem]
        switch channel {
        case .featured: entries = all
        case .cinema: entries = all.filter { $0.year != nil }
        case .games: entries = all.filter { $0.year == nil }
        case .saved: entries = all.filter(isSaved)
        case .history: entries = records.history.compactMap { id in all.first { $0.id == id } }
        }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return entries }
        return entries.filter { [$0.title, $0.summary, $0.category, $0.credit, $0.id].joined(separator: " ").localizedCaseInsensitiveContains(term) }
    }

    func isSaved(_ video: VideoItem) -> Bool { records.saved.contains(video.id) }
    func position(_ video: VideoItem) -> Double { records.positions[video.id] ?? 0 }
    func comments(_ video: VideoItem) -> [VideoComment] { records.comments[video.id] ?? [] }

    func toggle(_ video: VideoItem) {
        if isSaved(video) { records.saved.remove(video.id) } else { records.saved.insert(video.id) }
        persist()
    }

    func didOpen(_ video: VideoItem) {
        records.history.removeAll { $0 == video.id }
        records.history.insert(video.id, at: 0)
        persist()
    }

    func savePosition(_ time: Double, for video: VideoItem) {
        guard time.isFinite, time >= 0 else { return }
        records.positions[video.id] = time
        persist(notify: false)
    }

    func comment(_ text: String, on video: VideoItem) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        records.comments[video.id, default: []].insert(.init(id: UUID(), text: message, date: Date()), at: 0)
        persist()
    }

    private func persist(notify: Bool = true) {
        if let data = try? JSONEncoder().encode(records) { defaults?.set(data, forKey: key) }
        if notify { NotificationCenter.default.post(name: Self.didChange, object: self) }
    }
}

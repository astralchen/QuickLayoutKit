import AVFoundation
import QuickLayoutKit
import UIKit

extension VideoPlayerViewController {
    /// 内屏由系统随持机方向旋转。提前声明外屏的横屏限制，让 UIKit 在合屏时直接选定方向。
    var demoFullscreenInterfaceOrientations: UIInterfaceOrientationMask? {
        guard let mask = fullscreenInterfaceOrientations else { return nil }
        if viewIfLoaded?.traitCollection.userInterfaceIdiom == .phone,
           effectiveFullscreenOrientationPolicy == .automatic {
            return .landscape
        }
        return mask
    }
}

/// 详情页保存业务影片与观看记录，媒体状态由会话维护。
@MainActor
final class VideoPlayerViewModel: VideoEpisodeSource {
    enum Section: String, CaseIterable { case overview, discussion, info }

    let session = VideoPlayerSession()
    private let library: VideoLibraryStore
    private(set) var video: VideoItem
    private(set) var section = Section.overview
    var didChange: (() -> Void)?
    private var observer: Task<Void, Never>?
    private var lastCheckpoint: Double = 0

    init(video: VideoItem, library: VideoLibraryStore) {
        self.video = video
        self.library = library
        let progress = session.progressUpdates()
        observer = Task { [weak self] in
            for await _ in progress { self?.tick() }
        }
    }

    var saved: Bool { library.isSaved(video) }
    var comments: [VideoComment] { library.comments(video) }
    var recommendations: [VideoItem] { VideoItem.titles.filter { $0 != video } }
    var time: Double { session.state.progress.position.seconds }
    var duration: Double { session.state.progress.duration?.seconds ?? Double(video.seconds) }
    var playing: Bool { session.state.intent == .play }

    func makePlayer(in host: UIViewController) -> VideoPlayerViewController {
        VideoPlayerViewController(session: session) { [weak host] _, traits in
            guard traits.userInterfaceIdiom == .phone else { return .automatic }
            // 使用来源场景的屏幕特征，Duo 内屏分屏时窗口本身也可能是紧凑宽度。
            let display = host?.viewIfLoaded?.window?.windowScene?.screen.traitCollection ?? traits
            if display.horizontalSizeClass == .regular && display.verticalSizeClass == .regular {
                return .automatic
            }
            return .landscapeOnly
        }
    }

    func play(_ next: VideoItem) {
        checkpoint()
        video = next
        section = .overview
        guard let url = next.url else { session.stop(); didChange?(); return }
        let resume = library.position(next)
        library.didOpen(next)
        lastCheckpoint = resume
        session.load(.init(id: next.id, url: url), startAt: CMTime(seconds: resume, preferredTimescale: 600), autoplay: true)
        didChange?()
    }

    func episodes() -> [VideoEpisode] {
        VideoItem.titles.filter { $0.url != nil }.map { VideoEpisode(id: $0.id, title: $0.title) }
    }

    func resolve(_ episode: VideoEpisode) async throws -> QuickLayoutKit.VideoItem {
        guard let next = VideoItem.titles.first(where: { $0.id == episode.id }), let url = next.url else {
            throw URLError(.fileDoesNotExist)
        }
        return .init(id: next.id, url: url)
    }

    func adoptPlayingItem(_ id: String?) {
        guard let id, video.id != id, let next = VideoItem.titles.first(where: { $0.id == id }) else { return }
        video = next
        library.didOpen(next)
        lastCheckpoint = 0
        didChange?()
    }

    func select(_ section: Section) { self.section = section; didChange?() }
    func toggleSaved() { library.toggle(video); didChange?() }
    func post(_ text: String) { library.comment(text, on: video); select(.discussion) }
    func pause() { session.pause(); checkpoint() }
    func seek(_ seconds: Double) { session.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) }

    private func tick() {
        if abs(time - lastCheckpoint) >= 5 || (time > 0 && time >= duration - 0.2 && lastCheckpoint != time) { checkpoint() }
    }

    private func checkpoint() {
        guard session.state.item?.id == video.id else { return }
        if case .preparing = session.state.playbackState { return }
        lastCheckpoint = time
        library.savePosition(time >= duration - 0.3 ? 0 : time, for: video)
    }

    isolated deinit { observer?.cancel() }
}

import AVFoundation

/// 持有唯一的播放器。界面内容与时间轴分开通知，周期性回调无需刷新推荐网格。
@MainActor
final class VideoPlayerViewModel {
    enum Section: String, CaseIterable { case overview, discussion, info }

    let player = AVPlayer()
    private let library: VideoLibraryStore
    private(set) var video: VideoItem
    private(set) var section = Section.overview
    var didChange: (() -> Void)?
    var timeDidChange: (() -> Void)?
    private var observer: Any?
    private var lastCheckpoint: Double = 0
    private var pendingResume: Double?

    init(video: VideoItem, library: VideoLibraryStore) {
        self.video = video
        self.library = library
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 3), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    var saved: Bool { library.isSaved(video) }
    var comments: [VideoComment] { library.comments(video) }
    var recommendations: [VideoItem] { VideoItem.titles.filter { $0 != video } }
    var time: Double { player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0 }
    var duration: Double {
        let actual = player.currentItem?.duration.seconds ?? .nan
        return actual.isFinite && actual > 0 ? actual : Double(video.seconds)
    }
    var muted: Bool { player.isMuted }
    var playing: Bool { player.timeControlStatus != .paused }

    func play(_ next: VideoItem) {
        if player.currentItem != nil { checkpoint() }
        video = next
        section = .overview
        guard let url = next.url else { player.replaceCurrentItem(with: nil); didChange?(); return }
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        let resume = library.position(next)
        // 从其他影片切入时，异步定位完成前的零时刻不应覆盖续播点。
        pendingResume = resume > 0 ? resume : nil
        library.didOpen(next)
        lastCheckpoint = resume
        if resume > 0 {
            player.seek(to: CMTime(seconds: resume, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak item] _ in
                Task { @MainActor in
                    guard let self, self.player.currentItem === item else { return }
                    self.pendingResume = nil
                }
            }
        }
        player.play()
        didChange?()
    }

    func select(_ section: Section) { self.section = section; didChange?() }
    func toggleSaved() { library.toggle(video); didChange?() }
    func post(_ text: String) { library.comment(text, on: video); select(.discussion) }
    func pause() { player.pause(); checkpoint() }
    func togglePlayback() {
        if playing { pause() } else {
            if time >= duration - 0.2 { seek(0) }
            player.play()
        }
        timeDidChange?()
    }
    func toggleMute() { player.isMuted.toggle(); timeDidChange?() }
    func seek(_ seconds: Double) {
        player.seek(to: CMTime(seconds: min(duration, max(0, seconds)), preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func tick() {
        timeDidChange?()
        if abs(time - lastCheckpoint) >= 5 || (time > 0 && time >= duration - 0.2 && lastCheckpoint != time) { checkpoint() }
    }

    private func checkpoint() {
        guard player.currentItem != nil, pendingResume == nil else { return }
        lastCheckpoint = time
        library.savePosition(time >= duration - 0.3 ? 0 : time, for: video)
    }

    isolated deinit { if let observer { player.removeTimeObserver(observer) } }
}

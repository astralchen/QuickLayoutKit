import AVFoundation

/// 一个流对应一个观察者。界面重新订阅时立即取得最新值。
@MainActor
final class PlayerUpdates<Value: Sendable> {
    private var observers: [UUID: AsyncStream<Value>.Continuation] = [:]

    func stream(initial: Value) -> AsyncStream<Value> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Value>.makeStream(bufferingPolicy: .bufferingNewest(1))
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.observers.removeValue(forKey: id) }
        }
        continuation.yield(initial)
        return stream
    }

    func send(_ value: Value) {
        for observer in observers.values { observer.yield(value) }
    }

    isolated deinit {
        for observer in observers.values { observer.finish() }
    }
}

/// 一次观看的唯一媒体所有者。界面迁移只移动播放层，加载和定位通过会话提交。
@MainActor
public final class VideoPlayerSession {
    let player = AVPlayer()
    private var item: VideoItem?
    private var intent = VideoPlaybackIntent.pause
    private var phase = PlayerPlaybackState.idle
    private var rate: Float = 1
    private var startPosition: CMTime?
    private var pendingSeek: CMTime?
    private var seekID = 0
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failureObserver: NSObjectProtocol?
    private var transportObserver: NSKeyValueObservation?
    private var itemObservations: [NSKeyValueObservation] = []
    private let snapshots = PlayerUpdates<VideoPlaybackSnapshot>()
    private let progress = PlayerUpdates<VideoProgress>()
    private var temporaryRate: Float?
    var mediaChanged: (() -> Void)?
    var mediaEnded: (() -> Void)?
    var commandChanged: (() -> Void)?
    var acceptsSystemControls = false

    public init() {
        transportObserver = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor in self?.refreshTransport() }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.progress.send(self.currentProgress)
            }
        }
    }

    public var preferredRate: Float {
        get { rate }
        set {
            guard newValue.isFinite, newValue > 0, rate != newValue else { return }
            if let media = player.currentItem, media.status == .readyToPlay,
               newValue > 2 && !media.canPlayFastForward { return }
            rate = newValue
            applyIntent()
            publish()
        }
    }

    private var metadataTask: Task<Void, Never>?
    private var trackSize = CGSize.zero

    var displaySize: CGSize {
        let size = player.currentItem?.presentationSize ?? .zero
        return Self.valid(size) ? size : trackSize
    }

    private static func valid(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && min(size.width, size.height) > 0
    }

    static func trackDisplaySize(naturalSize: CGSize, format: CMFormatDescription?, transform: CGAffineTransform) -> CGSize {
        var size = naturalSize
        if let format {
            let adjusted = CMVideoFormatDescriptionGetPresentationDimensions(format, usePixelAspectRatio: true, useCleanAperture: true)
            if valid(adjusted) { size = adjusted }
        }
        guard valid(size) else { return .zero }
        let oriented = CGRect(origin: .zero, size: size).applying(transform).standardized.size
        return valid(oriented) ? oriented : .zero
    }

    private func readTrackSize(for media: AVPlayerItem) {
        metadataTask = Task { [weak self, weak media] in
            guard let media,
                  let tracks = try? await media.asset.loadTracks(withMediaType: .video),
                  let track = tracks.first,
                  let transform = try? await track.load(.preferredTransform) else { return }
            let size = (try? await track.load(.naturalSize)) ?? .zero
            let format = try? await track.load(.formatDescriptions).first
            guard !Task.isCancelled, let self, player.currentItem === media else { return }
            trackSize = Self.trackDisplaySize(naturalSize: size, format: format, transform: transform)
            publish()
        }
    }
    private var currentProgress: VideoProgress {
        let duration = player.currentItem?.duration
        let position = pendingSeek ?? startPosition ?? player.currentTime()
        return VideoProgress(position: position.isNumeric ? position : .zero,
                             duration: duration?.isNumeric == true ? duration : nil)
    }

    public var state: VideoPlaybackSnapshot {
        let size = displaySize
        let orientation: VideoOrientation
        if !size.width.isFinite || !size.height.isFinite || min(size.width, size.height) <= 0 { orientation = .unknown }
        else if size.width == size.height { orientation = .square }
        else { orientation = size.width > size.height ? .landscape : .portrait }
        return VideoPlaybackSnapshot(item: item, intent: intent, playbackState: phase, videoOrientation: orientation,
                                     progress: currentProgress, preferredRate: rate,
                                     effectiveRate: player.timeControlStatus == .playing ? player.rate : 0)
    }

    public func states() -> AsyncStream<VideoPlaybackSnapshot> { snapshots.stream(initial: state) }
    public func progressUpdates() -> AsyncStream<VideoProgress> { progress.stream(initial: currentProgress) }

    public func load(_ item: VideoItem, startAt: CMTime = .zero, autoplay: Bool) {
        commandChanged?()
        clearMedia()
        self.item = item
        intent = autoplay ? .play : .pause
        phase = .preparing
        startPosition = startAt.isNumeric ? max(startAt, .zero) : .zero
        let media = AVPlayerItem(url: item.url)
        player.replaceCurrentItem(with: media)
        mediaChanged?()
        readTrackSize(for: media)
        itemObservations = [
            media.observe(\.status, options: [.initial, .new]) { [weak self, weak media] _, _ in
                Task { @MainActor in
                    guard let self, let media, self.player.currentItem === media else { return }
                    self.mediaStatusChanged(media)
                }
            },
            media.observe(\.presentationSize) { [weak self, weak media] _, _ in
                Task { @MainActor in
                    guard let self, let media, self.player.currentItem === media else { return }
                    self.publish()
                }
            }
        ]
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: media, queue: .main) { [weak self, weak media] _ in
            MainActor.assumeIsolated {
                guard let self, let media, self.player.currentItem === media, self.pendingSeek == nil else { return }
                if case .ended = self.phase { return }
                self.phase = .ended
                self.publish()
                self.mediaEnded?()
            }
        }
        failureObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: media, queue: .main) { [weak self, weak media] note in
            let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            MainActor.assumeIsolated {
                guard let self, let media, self.player.currentItem === media else { return }
                self.phase = .failed(error ?? media.error ?? URLError(.cannotDecodeContentData))
                self.publish()
            }
        }
        publish()
    }

    public func play() {
        commandChanged?()
        guard item != nil else { return }
        if case .failed = phase { return }
        intent = .play
        if case .ended = phase {
            phase = .paused
            seek(to: .zero)
        } else {
            applyIntent()
            publish()
        }
    }

    public func pause() {
        commandChanged?()
        intent = .pause
        player.pause()
        refreshTransport()
        publish()
    }

    public func seek(to position: CMTime) {
        commandChanged?()
        guard let media = player.currentItem, position.isNumeric else { return }
        if case .failed = phase { return }
        var target = max(position, .zero)
        if media.duration.isNumeric { target = min(target, media.duration) }
        if media.status != .readyToPlay { startPosition = target; publish(); return }
        if case .ended = phase {
            intent = .pause
            phase = .paused
        }
        seekID += 1
        let id = seekID
        startPosition = nil
        pendingSeek = target
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak media] _ in
            Task { @MainActor in
                guard let self, let media, self.player.currentItem === media, id == self.seekID else { return }
                self.pendingSeek = nil
                if case .preparing = self.phase { self.phase = .paused }
                self.applyIntent()
                self.publish()
            }
        }
        publish()
    }

    public func stop() {
        commandChanged?()
        clearMedia()
        item = nil
        intent = .pause
        phase = .idle
        mediaChanged?()
        publish()
    }

    func setTemporarySpeed(_ active: Bool) {
        let next = active ? max(rate, 2) : nil
        guard next != temporaryRate else { return }
        temporaryRate = next
        applyIntent()
        publish()
    }

    private func mediaStatusChanged(_ media: AVPlayerItem) {
        if media.status == .failed {
            phase = .failed(media.error ?? URLError(.cannotDecodeContentData))
            // Preserve a requested resume point even when the first frame never arrived.
            startPosition = currentProgress.position
            pendingSeek = nil
        } else if media.status == .readyToPlay, let target = startPosition {
            startPosition = nil
            if target > .zero { seek(to: target); return }
            phase = .paused
            applyIntent()
        }
        publish()
    }

    private func applyIntent() {
        guard player.currentItem?.status == .readyToPlay, startPosition == nil, pendingSeek == nil else { return }
        switch phase {
        case .ended, .failed, .idle: return
        default: break
        }
        if intent == .play { player.playImmediately(atRate: temporaryRate ?? rate) }
        else { player.pause() }
        refreshTransport()
    }

    private func refreshTransport() {
        switch phase {
        case .idle, .ended, .failed, .preparing: return
        default: break
        }
        if acceptsSystemControls, pendingSeek == nil, let media = player.currentItem {
            if player.timeControlStatus == .playing { intent = .play }
            else if player.timeControlStatus == .paused && player.rate == 0,
                    media.duration.isNumeric && player.currentTime() < media.duration {
                intent = .pause
                commandChanged?()
            }
        }
        if intent == .pause { phase = .paused }
        else { phase = player.timeControlStatus == .playing ? .playing : .buffering }
        snapshots.send(state)
    }

    private func publish() {
        snapshots.send(state)
        progress.send(currentProgress)
    }

    private func clearMedia() {
        metadataTask?.cancel()
        metadataTask = nil
        trackSize = .zero
        seekID += 1
        itemObservations.removeAll()
        for observer in [endObserver, failureObserver].compactMap({ $0 }) { NotificationCenter.default.removeObserver(observer) }
        endObserver = nil
        failureObserver = nil
        startPosition = nil
        pendingSeek = nil
        temporaryRate = nil
        player.pause()
        player.currentItem?.cancelPendingSeeks()
        player.replaceCurrentItem(with: nil)
    }

    isolated deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        clearMedia()
    }
}

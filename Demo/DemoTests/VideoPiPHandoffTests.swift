import AVKit
import Testing
import UIKit
import struct Demo.VideoItem
@testable import Demo
@testable import QuickLayoutKitUIKit

@MainActor
private final class ControlledPiP: PlayerPiPDriver, VideoPlayerPictureInPictureDelegate {
    var possible = true
    var availabilityChanged: (() -> Void)?
    var event: ((PlayerPiPEvent) -> Void)?
    var starts = 0
    var stops = 0
    var onStop: (() -> Void)?
    var callbacks: [String] = []
    var restore: CheckedContinuation<Bool, Never>?

    func setSourceEnabled(_ enabled: Bool) { possible = enabled }
    func startPictureInPicture() { starts += 1 }
    func stopPictureInPicture() { stops += 1; onStop?() }
    func videoPlayerWillStartPictureInPicture(_ player: VideoPlayerViewController) { callbacks.append("willStart") }
    func videoPlayerDidStartPictureInPicture(_ player: VideoPlayerViewController) { callbacks.append("didStart") }
    func videoPlayer(_ player: VideoPlayerViewController, failedToStartPictureInPictureWithError error: any Error) { callbacks.append("failure") }
    func videoPlayerWillStopPictureInPicture(_ player: VideoPlayerViewController) { callbacks.append("willStop") }
    func videoPlayerDidStopPictureInPicture(_ player: VideoPlayerViewController) { callbacks.append("didStop") }
    func videoPlayer(_ player: VideoPlayerViewController, restoreHostForPictureInPictureStopIn scene: UIWindowScene) async -> Bool {
        await withCheckedContinuation { restore = $0 }
    }
}

@MainActor
private struct PlayerPiPFixture {
    let host = UIViewController()
    let player = VideoPlayerViewController(session: VideoPlayerSession())
    let driver = ControlledPiP()
    let window: UIWindow

    init() throws {
        window = try makeVisibleTestWindow(rootViewController: host)
        player.requestSceneOrientation = { window, mask, _ in
            let size = window.bounds.size
            // 当前方向已在允许范围内，此测试窗口没有模拟额外的持机方向变化。
            let current: UIInterfaceOrientationMask = size.width > size.height ? .landscape : .portrait
            guard !mask.isEmpty, mask.intersection(current).isEmpty else { return }
            let landscape = !mask.intersection(.landscape).isEmpty
            if landscape != (size.width > size.height) {
                window.frame.size = CGSize(width: size.height, height: size.width)
                window.layoutIfNeeded()
            }
        }
        player.makePiPDriver = { [driver] _ in driver }
        player.pictureInPictureDelegate = driver
        bind()
    }

    func bind() {
        player.setInlineContainer(host.view, in: host)
        window.layoutIfNeeded()
    }

    func start() async throws {
        let start = Task { try await player.startPictureInPicture() }
        try #require(await waitForCondition { player.pictureInPictureState == .starting })
        driver.event?(.willStart)
        driver.event?(.didStart)
        try await start.value
    }
}

@MainActor
struct VideoPiPHandoffTests {
    @Test func disabledConcurrentFailureAndRetry() async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true }
        f.player.allowsPictureInPicturePlayback = false
        await #expect(throws: VideoPresentationError.pictureInPictureUnavailable) { try await f.player.startPictureInPicture() }
        #expect(f.driver.starts == 0 && f.driver.callbacks.isEmpty)
        f.player.allowsPictureInPicturePlayback = true
        let first = Task { try await f.player.startPictureInPicture() }
        let second = Task { try await f.player.startPictureInPicture() }
        try #require(await waitForCondition { f.driver.starts == 1 })
        await Task.yield()
        let old = try #require(f.driver.event)
        old(.failed(URLError(.timedOut)))
        old(.failed(URLError(.badURL)))
        for call in [first, second] {
            await #expect(throws: URLError(.timedOut)) { try await call.value }
        }
        #expect(f.driver.starts == 1 && f.driver.callbacks == ["failure"])
        try await f.start()
        f.player.allowsPictureInPicturePlayback = false
        old(.didStop)
        #expect(f.player.pictureInPictureState == .active)
        f.driver.event?(.willStop)
        f.driver.event?(.didStop)
        #expect(f.driver.starts == 2 && f.driver.stops == 0 && f.player.pictureInPictureState == .disabled)
        #expect(f.driver.callbacks == ["failure", "willStart", "didStart", "willStop", "didStop"])
    }

    @Test(arguments: [false, true])
    func stopWaitsForLayoutAndSystem(didStopFirst: Bool) async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true }
        try await f.player.enterFullscreen(animated: false)
        try await f.start()
        var replies: [Bool] = []
        var completed = 0
        f.driver.onStop = {
            f.driver.event?(.willStop)
            f.driver.event?(.restore { replies.append($0) })
            if didStopFirst {
                #expect(replies.isEmpty && completed == 0)
                f.driver.event?(.didStop)
                #expect(f.player.pictureInPictureState == .stopping)
            }
        }
        let a = Task { try await f.player.stopPictureInPicture(); completed += 1 }
        let b = Task { try await f.player.stopPictureInPicture(); completed += 1 }
        try #require(await waitForCondition { replies == [true] })
        if !didStopFirst {
            #expect(completed == 0 && f.player.pictureInPictureState == .stopping)
            await #expect(throws: VideoPresentationError.transitionInProgress) { try await f.player.enterFullscreen() }
            f.driver.event?(.didStop)
        }
        try await a.value
        try await b.value
        #expect(replies == [true] && completed == 2 && f.driver.stops == 1 && f.player.displayMode == .fullscreen)
    }

    @Test(arguments: [true, false])
    func lostHostDuringRestore(rebind: Bool) async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true }
        try await f.start()
        f.player.detach()
        await #expect(throws: VideoPresentationError.hostUnavailable) { try await f.player.stopPictureInPicture() }
        #expect(f.driver.stops == 0 && f.player.pictureInPictureState == .active)
        f.bind()
        var replies: [Bool] = []
        f.driver.onStop = { f.player.detach() }
        let stop = Task { try await f.player.stopPictureInPicture() }
        try #require(await waitForCondition { f.driver.stops == 1 })
        f.driver.event?(.restore { replies.append($0) })
        f.driver.event?(.didStop)
        try #require(await waitForCondition { f.driver.restore != nil })
        if rebind { f.bind() }
        f.driver.restore?.resume(returning: true)
        if rebind { try await stop.value } else {
            await #expect(throws: VideoPresentationError.hostUnavailable) { try await stop.value }
        }
        #expect(replies == [rebind] && f.driver.stops == 1)
    }
}

@MainActor
private final class DelayedVideoEpisodeSource: VideoEpisodeSource {
    var reply: CheckedContinuation<QuickLayoutKitUIKit.VideoItem, any Error>?
    var requested: [String] = []
    func episodes() -> [VideoEpisode] {
        [VideoEpisode(id: "A", title: "A"), VideoEpisode(id: "B", title: "B")]
    }
    func resolve(_ episode: VideoEpisode) async throws -> QuickLayoutKitUIKit.VideoItem {
        requested.append(episode.id)
        return try await withCheckedThrowingContinuation { reply = $0 }
    }
}

extension VideoPiPHandoffTests {
    @Test(arguments: ["closed-success", "closed-failure", "restored-success"])
    func pendingEpisodeAtEndOfPiP(outcome: String) async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true; f.player.session.stop() }
        let source = DelayedVideoEpisodeSource()
        let url = try #require(VideoItem.titles[0].url)
        f.player.episodeSource = source
        f.player.automaticallyPlaysNextEpisode = true
        f.player.session.load(.init(id: "A", url: url), autoplay: true)
        try #require(await waitForCondition { f.player.session.state.effectiveRate > 0 })
        let duration = try #require(f.player.session.state.progress.duration)
        f.player.session.seek(to: duration - CMTime(seconds: 0.35, preferredTimescale: 600))
        try await f.start()
        try #require(await waitForCondition { source.reply != nil })
        f.driver.event?(.willStop)
        var replies: [Bool] = []
        if outcome == "restored-success" {
            f.driver.event?(.restore { replies.append($0) })
            try #require(await waitForCondition { replies == [true] })
        }
        f.driver.event?(.didStop)
        if outcome == "closed-failure" { source.reply?.resume(throwing: URLError(.badURL)) }
        else { source.reply?.resume(returning: .init(id: "B", url: url)) }
        if outcome == "restored-success" {
            try #require(await waitForCondition { f.player.session.state.item?.id == "B" })
            #expect(f.player.session.state.intent == .play)
        } else {
            for _ in 0..<4 { await Task.yield() }
            #expect(f.player.session.state.item?.id == "A" && f.player.session.state.intent == .pause)
            guard case .ended = f.player.session.state.playbackState else { Issue.record("Expected A at its natural end"); return }
        }
        #expect(source.requested == ["B"])
    }

    @Test func finishWhileRecoveryIsSuspendedRejectsLateHost() async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true }
        try await f.start()
        f.player.detach()
        var replies: [Bool] = []
        f.driver.event?(.willStop)
        f.driver.event?(.restore { replies.append($0) })
        try #require(await waitForCondition { f.driver.restore != nil })
        let first = Task { await f.player.finishViewing() }
        let second = Task { await f.player.finishViewing() }
        try #require(await waitForCondition { replies == [false] })
        f.driver.event?(.didStop)
        f.driver.restore?.resume(returning: true)
        let a = await first.value
        let b = await second.value
        f.bind()
        #expect(a.progress.position == b.progress.position && replies == [false] && f.player.displayMode == nil)
    }
}

extension VideoPiPHandoffTests {
    @Test(arguments: ["continuous", "crossed-twice", "background-gap"])
    func fullscreenRestoresFromWindowHistory(history: String) async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true }
        f.window.frame.size = CGSize(width: 390, height: 844)
        f.window.traitOverrides.horizontalSizeClass = .compact
        try await f.player.enterFullscreen(animated: false)
        try await f.player.setFullscreenOrientation(.landscape)
        try await f.start()
        if history == "crossed-twice" {
            for category in [UIUserInterfaceSizeClass.regular, .compact] {
                f.window.traitOverrides.horizontalSizeClass = category
                f.window.setNeedsLayout()
                f.window.layoutIfNeeded()
                await Task.yield()
            }
        }
        if history == "background-gap" {
            NotificationCenter.default.post(name: UIScene.didEnterBackgroundNotification, object: f.window.windowScene)
        }
        if history != "continuous" {
            f.window.frame.size = CGSize(width: 390, height: 844)
            f.window.layoutIfNeeded()
        }
        var returned: Bool?
        f.driver.event?(.willStop)
        f.driver.event?(.restore { returned = $0 })
        try #require(await waitForCondition { returned == true })
        f.driver.event?(.didStop)
        #expect(f.player.displayMode == .fullscreen)
        #expect(f.player.targetFullscreenOrientation == (history == "continuous" ? .landscape : .portrait))
    }

    @Test func deniedEntryWithLandscapePolicyKeepsFullscreenAndRestoresHost() async throws {
        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host)
        let player = VideoPlayerViewController(session: VideoPlayerSession(), fullscreenOrientationPolicy: { _, _ in .landscapeOnly })
        defer { player.detach(); window.isHidden = true }
        window.frame.size = CGSize(width: 390, height: 844)
        player.setInlineContainer(host.view, in: host)
        window.layoutIfNeeded()
        let url = try #require(VideoItem.titles[0].url)
        player.session.load(.init(id: "denial", url: url), autoplay: false)
        var requests: [UIInterfaceOrientationMask] = []
        player.requestSceneOrientation = { _, mask, denied in requests.append(mask); denied() }
        try await player.enterFullscreen(animated: false)
        #expect(requests == [.landscape])
        #expect(player.targetFullscreenOrientation == .portrait && player.displayMode == .fullscreen)
        #expect(player.surface.transform.isIdentity && player.surface.bounds.size == window.bounds.size)
        try await player.exitFullscreen(animated: false)
        #expect(player.displayMode == .inline && player.fullscreenInterfaceOrientations == nil)
    }

    @Test(arguments: [false, true])
    func portraitOnlyAcceptsUprightWithoutUpsideDown(alreadyPortrait: Bool) async throws {
        let host = UIViewController()
        let upright = CGSize(width: 390, height: 844)
        let window = try makeVisibleTestWindow(rootViewController: host, size: alreadyPortrait ? upright : CGSize(width: 844, height: 390))
        let player = VideoPlayerViewController(session: VideoPlayerSession()) { _, _ in .portraitOnly }
        defer { player.detach(); window.isHidden = true }
        player.setInlineContainer(host.view, in: host)
        player.session.load(.init(id: "portrait", url: try #require(VideoItem.titles[0].url)), autoplay: false)
        var requested: UIInterfaceOrientationMask?
        player.requestSceneOrientation = { window, mask, denied in
            requested = mask
            guard mask.contains(.portrait) else { denied(); return }
            window.frame.size = upright
            window.layoutIfNeeded()
        }
        try await player.enterFullscreen(animated: false)
        #expect(requested?.intersection(.allButUpsideDown) == .portrait)
        #expect(player.effectiveFullscreenOrientationPolicy == .portraitOnly)
        #expect(player.targetFullscreenOrientation == .portrait)
        await #expect(throws: VideoPresentationError.fullscreenOrientationUnsupported) {
            try await player.setFullscreenOrientation(.landscape)
        }
    }

    @Test func rejectedLandscapeKeepsWindowGeometryAndMenuSelection() async throws {
        let f = try PlayerPiPFixture()
        defer { f.player.detach(); f.window.isHidden = true }
        f.window.frame.size = CGSize(width: 390, height: 844)
        f.player.requestSceneOrientation = { _, _, denied in denied() }
        f.player.localizationLocale = Locale(identifier: "en")
        try await f.player.enterFullscreen(animated: false)
        await #expect(throws: VideoPresentationError.fullscreenOrientationUnsupported) {
            try await f.player.setFullscreenOrientation(.landscape)
        }
        #expect(f.player.displayMode == .fullscreen && f.player.targetFullscreenOrientation == .portrait)
        #expect(f.player.fullscreenInterfaceOrientations == .all)
        #expect(f.player.surface.transform.isIdentity && f.player.surface.bounds.size == f.window.bounds.size)
        let actions = f.player.moreMenu(from: f.player.surface.more).children.compactMap { $0 as? UIAction }
        #expect(actions.first { $0.title == "Portrait" }?.state == .on)
        #expect(actions.first { $0.title == "Landscape" }?.state == .off)
        try await f.player.setFullscreenOrientation(.portrait)
        #expect(f.player.fullscreenInterfaceOrientations == [.portrait, .portraitUpsideDown])
    }

    @Test func orientationRequestsCoalesceAndExitPreemptsRotation() async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true }
        try await f.player.enterFullscreen(animated: false)
        let target: PlayerFullscreenOrientation = f.player.targetFullscreenOrientation == .portrait ? .landscape : .portrait
        f.player.requestSceneOrientation = { _, _, _ in }
        let first = Task { try await f.player.setFullscreenOrientation(target) }
        let second = Task { try await f.player.setFullscreenOrientation(target) }
        try #require(await waitForCondition { f.player.changingOrientation })
        await #expect(throws: VideoPresentationError.transitionInProgress) { try await f.player.startPictureInPicture() }
        try await f.player.exitFullscreen(animated: false)
        for call in [first, second] { await #expect(throws: CancellationError.self) { try await call.value } }
        #expect(f.player.displayMode == .inline && f.driver.starts == 0)
    }
}

@MainActor
private final class CaptionControls: UIView, PlayerFullHeightOverlay {
    let timeline = UISlider()
    var interactiveViews: [UIView] { [timeline] }
    var subtitleAvoidanceViews: [UIView] { [timeline] }
    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(timeline)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        timeline.frame = CGRect(x: 0, y: bounds.maxY - 58, width: bounds.width, height: 58)
    }
}

extension VideoPiPHandoffTests {
    @Test func customControlsKeepCaptionAndActiveTrackingAcrossConfigurationChanges() async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true; f.player.session.stop() }
        let url = try #require(VideoItem.titles[0].url)
        let overlay = CaptionControls()
        var config = PlayerControlsConfiguration()
        config.makeView = { slot, _, _ in if case .overlay = slot { return overlay }; return nil }
        f.player.controlsConfiguration = config
        f.player.session.load(.init(id: "subtitles", url: url), startAt: CMTime(seconds: 4, preferredTimescale: 600), autoplay: false)
        f.player.subtitleText = "字幕第一行\nSubtitle line two"
        try await f.player.enterFullscreen(animated: false)
        let surface = f.player.surface
        try #require(await waitForCondition {
            surface.layoutIfNeeded()
            return surface.playerLayer.isReadyForDisplay && !surface.subtitle.isHidden && !surface.subtitle.frame.isEmpty
        })
        let bar = overlay.timeline.convert(overlay.timeline.bounds, to: surface)
        #expect(surface.displayedVideoRect.contains(surface.subtitle.frame))
        #expect(bar.intersection(surface.subtitle.frame).isEmpty)
        #expect(surface.subtitle.frame.height > surface.subtitle.font.lineHeight)
        overlay.timeline.sendActions(for: .touchDown)
        let next = CaptionControls()
        config.makeView = { slot, _, _ in if case .overlay = slot { return next }; return nil }
        f.player.controlsConfiguration = config
        f.player.allowsPictureInPicturePlayback = false
        #expect(overlay.window === f.window && next.superview == nil)
        overlay.timeline.sendActions(for: .touchCancel)
        try #require(await waitForCondition { next.window === f.window && overlay.superview == nil })
        try await f.player.exitFullscreen(animated: false)
        #expect(f.player.subtitleText == "字幕第一行\nSubtitle line two")
        f.player.session.load(.init(id: "subtitles", url: url), autoplay: false)
        try #require(await waitForCondition { surface.subtitle.text == nil })
    }
}

extension VideoPiPHandoffTests {
    @Test(.enabled(if: {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }()))
    func systemPiPStopsBackInFullscreen() async throws {
        try #require(AVPictureInPictureController.isPictureInPictureSupported())
        let session = VideoPlayerSession()
        let player = VideoPlayerViewController(session: session)
        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host)
        defer { session.stop(); window.isHidden = true }
        let events = ControlledPiP()
        player.pictureInPictureDelegate = events
        player.setInlineContainer(host.view, in: host)
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .moviePlayback)
        try audio.setActive(true)
        let url = try #require(VideoItem.titles[0].url)
        session.load(.init(id: "system-pip", url: url), startAt: CMTime(seconds: 4, preferredTimescale: 600), autoplay: true)
        try #require(await waitForCondition(attempts: 800) { session.state.effectiveRate > 0 })
        session.pause()
        try await player.enterFullscreen(animated: false)
        try #require(await waitForCondition(attempts: 800) { player.pictureInPictureState == .ready })
        let item = session.player.currentItem
        let position = session.player.currentTime()
        try await player.startPictureInPicture()
        #expect(player.pictureInPictureState == .active)
        try await player.stopPictureInPicture()
        #expect(events.callbacks == ["willStart", "didStart", "willStop", "didStop"])
        #expect(session.player.currentItem === item && abs((session.player.currentTime() - position).seconds) < 0.1)
        #expect(player.displayMode == .fullscreen && session.state.intent == .pause)
    }
}

@MainActor
private final class ThreeEpisodeSource: VideoEpisodeSource {
    var pending: [String: CheckedContinuation<QuickLayoutKitUIKit.VideoItem, any Error>] = [:]
    func episodes() -> [VideoEpisode] { ["A", "B", "C"].map { .init(id: $0, title: $0) } }
    func resolve(_ episode: VideoEpisode) async throws -> QuickLayoutKitUIKit.VideoItem {
        try await withCheckedThrowingContinuation { pending[episode.id] = $0 }
    }
}

extension VideoPiPHandoffTests {
    @Test func manualEpisodePreemptsAutomaticResolutionAndRetriesWithoutLosingA() async throws {
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true; f.player.session.stop() }
        let source = ThreeEpisodeSource()
        let url = try #require(VideoItem.titles[0].url)
        f.player.episodeSource = source
        f.player.localizationLocale = Locale(identifier: "en")
        f.player.session.load(.init(id: "A", url: url), autoplay: true)
        try #require(await waitForCondition { f.player.session.state.effectiveRate > 0 })
        let duration = try #require(f.player.session.state.progress.duration)
        f.player.session.seek(to: duration - CMTime(seconds: 0.2, preferredTimescale: 600))
        try #require(await waitForCondition { if case .ended = f.player.session.state.playbackState { return true }; return false })
        #expect(source.pending.isEmpty && f.player.session.state.item?.id == "A")
        f.player.automaticallyPlaysNextEpisode = true
        f.player.session.play()
        f.player.session.seek(to: duration - CMTime(seconds: 0.35, preferredTimescale: 600))
        try #require(await waitForCondition { source.pending["B"] != nil })
        try await f.player.enterFullscreen(animated: false)
        let more = f.player.moreMenu(from: f.player.surface.more)
        let episodes = try #require(more.children.compactMap { $0 as? UIAction }.first { $0.title == "Episodes" })
        let command = UIButton()
        command.addAction(episodes, for: .touchUpInside)
        command.sendActions(for: .touchUpInside)
        func tap(_ title: String) throws {
            let button = try #require(f.player.panel?.allSubviews(of: UIButton.self).first { $0.currentTitle == title })
            button.sendActions(for: .touchUpInside)
        }
        try tap("C")
        try #require(await waitForCondition { source.pending["C"] != nil })
        source.pending.removeValue(forKey: "B")?.resume(returning: .init(id: "B", url: url))
        source.pending.removeValue(forKey: "C")?.resume(throwing: URLError(.timedOut))
        try #require(await waitForCondition { f.player.panel?.allSubviews(of: UIButton.self).contains { $0.currentTitle == "Retry · C" } == true })
        #expect(f.player.session.state.item?.id == "A")
        try tap("Retry · C")
        try #require(await waitForCondition { source.pending["C"] != nil })
        source.pending.removeValue(forKey: "C")?.resume(returning: .init(id: "C", url: url))
        try #require(await waitForCondition { f.player.session.state.item?.id == "C" && f.player.session.state.effectiveRate > 0 })
        f.player.session.seek(to: duration - CMTime(seconds: 0.2, preferredTimescale: 600))
        try #require(await waitForCondition { if case .ended = f.player.session.state.playbackState { return true }; return false })
        #expect(source.pending.isEmpty && f.player.session.state.item?.id == "C")
    }
}

extension VideoPiPHandoffTests {
    @Test func portraitPictureAndCaptionStayInsideLandscapePlayerWhenResized() async throws {
        let source = AVURLAsset(url: try #require(VideoItem.titles[0].url))
        let sourceTrack = try #require(try await source.loadTracks(withMediaType: .video).first)
        let size = try await sourceTrack.load(.naturalSize)
        let composition = AVMutableComposition()
        let track = try #require(composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        try track.insertTimeRange(.init(start: .zero, duration: CMTime(seconds: 2, preferredTimescale: 600)), of: sourceTrack, at: .zero)
        track.preferredTransform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: size.height, ty: 0)
        let export = try #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: file) }
        export.outputURL = file
        export.outputFileType = .mov
        await withCheckedContinuation { result in export.exportAsynchronously { result.resume() } }
        try #require(export.status == .completed)
        let f = try PlayerPiPFixture()
        defer { f.window.isHidden = true; f.player.session.stop() }
        f.window.frame.size = CGSize(width: 390, height: 844)
        f.player.session.load(.init(id: "portrait", url: file), startAt: CMTime(seconds: 1, preferredTimescale: 600), autoplay: false)
        f.player.subtitleText = "A\nB"
        try #require(await waitForCondition { f.player.session.state.videoOrientation == .portrait })
        try await f.player.enterFullscreen(animated: false)
        try await f.player.setFullscreenOrientation(.landscape)
        let surface = f.player.surface
        for width in [844, 800] {
            f.window.frame.size.width = CGFloat(width)
            f.window.layoutIfNeeded()
            surface.setNeedsLayout()
            surface.layoutIfNeeded()
            try #require(await waitForCondition { surface.playerLayer.isReadyForDisplay && !surface.subtitle.frame.isEmpty })
            let picture = surface.displayedVideoRect
            #expect(picture.width < picture.height && picture.minX > 0 && picture.maxX < surface.bounds.maxX)
            #expect(picture.contains(surface.subtitle.frame) && !surface.subtitle.isHidden)
            #expect(surface.more.showsMenuAsPrimaryAction && surface.more.menu != nil)
            let catalog = ThreeEpisodeSource()
            f.player.episodeSource = catalog
            f.player.localizationLocale = Locale(identifier: "en")
            let actions = f.player.moreMenu(from: surface.more).children.compactMap { $0 as? UIAction }
            let episodes = try #require(actions.first { $0.title == "Episodes" })
            let trigger = UIButton(type: .system)
            trigger.addAction(episodes, for: .touchUpInside)
            trigger.sendActions(for: .touchUpInside)
            let panel = try #require(f.player.panel)
            surface.layoutIfNeeded()
            #expect(picture == surface.displayedVideoRect)
            #expect(!surface.subtitle.isHidden && picture.contains(surface.subtitle.frame))
            #expect(panel.convert(panel.bounds, to: surface).intersection(surface.subtitle.frame).isEmpty)
            f.player.userBack()
            #expect(f.player.displayMode == .fullscreen && f.player.panel == nil)
        }
    }
}

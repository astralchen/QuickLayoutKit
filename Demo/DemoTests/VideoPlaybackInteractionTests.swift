import AVFoundation
import Testing
import UIKit
@testable import Demo
import struct Demo.VideoItem
@testable import QuickLayoutKitUIKit

@MainActor
struct VideoPlaybackInteractionTests {
    private func mount() throws -> (UIWindow, VideoPlayerViewController) {
        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host)
        let player = VideoPlayerViewController(session: VideoPlayerSession())
        let width = host.view.bounds.width
        let slot = UIView(frame: CGRect(x: 0, y: host.view.safeAreaInsets.top, width: width, height: width * 9 / 16))
        host.view.addSubview(slot)
        player.setInlineContainer(slot, in: host)
        window.layoutIfNeeded()
        return (window, player)
    }

    @Test func timelineUsesPlaceholdersUntilDurationArrives() async throws {
        let (window, player) = try mount()
        defer { player.session.stop(); window.isHidden = true }
        let surface = player.surface
        let label = try #require(surface.allSubviews(of: UILabel.self).first { $0.accessibilityIdentifier == "playback.time" })
        let url = try #require(VideoItem.titles[0].url)
        player.session.load(.init(id: "timeline", url: url), autoplay: false)
        player.setVisible(true)
        window.layoutIfNeeded()
        surface.layoutIfNeeded()
        let track = surface.slider.frame
        #expect(label.text == "--:-- / --:--")
        #expect(label.frame.width >= label.intrinsicContentSize.width)
        let bar = try #require(label.superview)
        let image = UIGraphicsImageRenderer(bounds: CGRect(x: 0, y: label.frame.minY, width: bar.bounds.width, height: label.frame.height)).image { _ in
            bar.drawHierarchy(in: bar.bounds, afterScreenUpdates: true)
        }
        Attachment.record(try #require(image.pngData()), named: "TimelineLoading.png")
        try #require(await waitForCondition(attempts: 800) {
            player.session.state.progress.duration != nil && label.text != "--:-- / --:--"
        })
        surface.layoutIfNeeded()
        #expect(label.text == surface.slider.accessibilityValue)
        #expect(surface.slider.frame == track)
    }

    @Test func switchControlCancelsHideAndKeepsScanningTargetsAvailable() async throws {
        let (window, player) = try mount()
        defer { player.session.stop(); window.isHidden = true }
        let url = try #require(VideoItem.titles[0].url)
        player.session.load(.init(id: "scan", url: url), autoplay: true)
        try await player.enterFullscreen(animated: false)
        try #require(await waitForCondition { player.session.state.effectiveRate > 0 })
        let surface = player.surface
        player.switchControlRunning = { false }
        player.setVisible(true)
        player.switchControlRunning = { true }
        NotificationCenter.default.post(name: UIAccessibility.switchControlStatusDidChangeNotification, object: nil)
        surface.tapped?()
        try await Task.sleep(for: .milliseconds(3300))
        #expect(surface.controlsVisible)
        for control in [surface.play, surface.slider, surface.expand] as [UIControl] {
            let point = CGPoint(x: control.bounds.midX, y: control.bounds.midY)
            let hit = window.hitTest(control.convert(point, to: window), with: nil)
            #expect(hit?.isDescendant(of: control) == true)
        }
        player.switchControlRunning = { false }
        NotificationCenter.default.post(name: UIAccessibility.switchControlStatusDidChangeNotification, object: nil)
        try #require(await waitForCondition(attempts: 500) { !surface.controlsVisible })
        player.switchControlRunning = { true }
        NotificationCenter.default.post(name: UIAccessibility.switchControlStatusDidChangeNotification, object: nil)
        #expect(surface.controlsVisible)
    }

    @Test func missingFirstFrameShowsRetryAndRecoversAtTheSameURL() async throws {
        let (window, player) = try mount()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { player.session.stop(); window.isHidden = true; try? FileManager.default.removeItem(at: url) }
        player.localizationLocale = Locale(identifier: "zh-Hans")
        let resumeTime = CMTime(seconds: 2, preferredTimescale: 600)
        player.session.load(.init(id: "recover", url: url), startAt: resumeTime, autoplay: true)
        let surface = player.surface
        let loading = try #require(surface.allSubviews(of: UIActivityIndicatorView.self).first)
        let message = try #require(surface.allSubviews(of: UILabel.self).first { $0.accessibilityIdentifier == "playback.failure" })
        let errorView = try #require(surface.retry.superview)
        try #require(await waitForCondition { !errorView.isHidden && !loading.isAnimating })
        #expect(message.text == "视频无法播放" && surface.retry.currentTitle == "重试")
        try await player.enterFullscreen(animated: false)
        window.layoutIfNeeded()
        for control in [surface.retry, surface.expand] {
            let point = control.convert(CGPoint(x: control.bounds.midX, y: control.bounds.midY), to: window)
            #expect(window.hitTest(point, with: nil)?.isDescendant(of: control) == true)
        }
        try await player.exitFullscreen(animated: false)
        let failedItem = player.session.player.currentItem
        try FileManager.default.copyItem(at: #require(VideoItem.titles[0].url), to: url)
        surface.retry.sendActions(for: .touchUpInside)
        #expect(player.session.state.progress.position == resumeTime)
        #expect(player.session.player.currentItem !== failedItem && errorView.isHidden && loading.isAnimating)
        try #require(await waitForCondition(attempts: 800) {
            surface.playerLayer.isReadyForDisplay && loading.superview?.isHidden == true && !loading.isAnimating
        })
        #expect(errorView.isHidden && player.session.state.item?.id == "recover")
    }

    @Test(arguments: [false, true])
    func fullscreenFadesOnlyControlsAndRestoresThem(playing: Bool) async throws {
        let (window, player) = try mount()
        defer { player.session.stop(); window.isHidden = true }
        player.reduceMotionEnabled = { false }
        player.session.load(.init(id: "transition", url: try #require(VideoItem.titles[0].url)), autoplay: playing)
        let surface = player.surface
        let controls = try #require(surface.play.superview)
        try #require(await waitForCondition { surface.playerLayer.isReadyForDisplay })
        let item = player.session.player.currentItem
        for entering in [true, false] {
            let transition = Task {
                if entering { try await player.enterFullscreen() } else { try await player.exitFullscreen() }
            }
            try #require(await waitForCondition { controls.alpha == 0 })
            #expect(surface.alpha == 1 && surface.playerLayer.opacity == 1)
            try await transition.value
            #expect(controls.alpha == 1 && !controls.isHidden && surface.expand.window === window)
            #expect(player.session.player.currentItem === item && player.session.state.intent == (playing ? .play : .pause))
        }
        try await player.enterFullscreen(animated: false)
        player.dragExit(0.20, completed: nil)
        #expect(controls.alpha == 0 && surface.playerLayer.opacity == 1)
        player.dragExit(0.20, completed: false)
        #expect(player.displayMode == .fullscreen && controls.alpha == 1 && surface.expand.window === window)
        try await player.exitFullscreen(animated: false)
        player.reduceMotionEnabled = { true }
        try await player.enterFullscreen()
        #expect(controls.alpha == 1 && controls.layer.animationKeys()?.isEmpty != false)
        try await player.exitFullscreen()
        #expect(player.displayMode == .inline && controls.alpha == 1)
    }
}

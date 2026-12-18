import PhotosUI
import Testing
import UIKit
@testable import Demo

/// 仅复制到隔离构建的 DemoTests。只读应用包内实况，不请求照片图库或录音权限。
@MainActor
@Suite(.serialized)
struct ChatLivePhotoPerformanceTests {
    // 用相同预览的未播放组区分转场、循环初始化与原生播放后清理的影响。
    @Test(arguments: [false, true])
    func closeAfterPlayback(played: Bool) async throws {
        try await run(switchToLoop: false, played: played)
    }

    @Test(arguments: [false, true])
    func loopAfterPlayback(played: Bool) async throws {
        try await run(switchToLoop: true, played: played)
    }

    private func run(switchToLoop: Bool, played: Bool) async throws {
        guard #available(iOS 26, *) else {
            Issue.record("此专项需要 iOS 26 或更高版本")
            return
        }
        let bundle = try #require(Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
        let photo = bundle.appendingPathComponent("live-photo.jpg")
        let movie = bundle.appendingPathComponent("live-photo.mov")
        let item = MediaItem(assetIdentifier: nil, originalFileURL: photo, thumbnailFileURL: photo,
                             pixelSize: CGSize(width: 480, height: 640), kind: .image, livePhotoVideoURL: movie)
        let items = AttachmentPreviewItem.prepare(.mediaGroup(.init(items: [item])))
        let root = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: root)
        defer { window.isHidden = true; window.rootViewController = nil }

        let preview = AttachmentPreviewController(items: items, initialIndex: 0, playbackCoordinator: .init())
        defer { preview.completeDismissal() }
        var closedAt: CFTimeInterval?
        preview.didClose = { closedAt = CACurrentMediaTime() }
        root.present(preview, animated: false)
        try await waitUntil { preview.currentPage?.livePhotoPlayer?.isReady == true }
        // 弱引用不阻止页面正常释放。切换循环时应由当前页面继续持有播放器。
        weak let player = preview.currentPage?.livePhotoPlayer
        weak let originalView = player?.view
        try #require(player != nil && originalView?.livePhoto == nil)
        if played {
            player?.play()
            try await waitUntil { player?.isPlaying == true && originalView?.livePhoto != nil }
        }
        try await Task.sleep(for: .seconds(3))
        if played { player?.stop() }
        try #require(player?.isPlaying == false && originalView?.isHidden == true)
        try #require((originalView?.livePhoto != nil) == played)

        let monitor = RefreshMonitor()
        monitor.start()
        defer { monitor.stop() }
        try await Task.sleep(for: .seconds(1))
        let baseline = monitor.summary
        try #require(monitor.ticks >= 2)
        // 只观察弱引用，分别记录首次检测到解绑、循环首帧和视图释放的时间上界。
        var unboundAt: CFTimeInterval?
        var motionAt: CFTimeInterval?
        var releasedAt: CFTimeInterval?
        monitor.observe = { now in
            if unboundAt == nil && player?.isReady != true && originalView?.livePhoto == nil {
                unboundAt = now
            }
            if motionAt == nil && player?.effect.view.image != nil { motionAt = now }
            if releasedAt == nil && originalView == nil && player == nil { releasedAt = now }
        }
        let start = monitor.reset()
        if switchToLoop {
            preview.setLivePhotoMode(.loop)
        } else {
            preview.closeTapped()
        }
        let sync = CACurrentMediaTime() - start
        // 保留操作前最后一次回调的时间戳，避免漏掉操作本身造成的长间隔。
        try await Task.sleep(for: .seconds(1))
        let observation = CACurrentMediaTime() - start
        let sample = monitor.summary
        try #require(monitor.ticks >= 2)
        let unbound = try #require(unboundAt)
        let action = (switchToLoop ? "loop" : "close") + (played ? "_played" : "_control")
        print("H13 \(action) baseline \(baseline) action \(sample) sync_ms=\(ms(sync)) window_ms=\(ms(observation)) unbound_by_ms=\(ms(unbound - start))")

        if switchToLoop {
            try #require(originalView != nil && originalView?.livePhoto == nil && player?.isReady == false)
            try await waitUntil { motionAt != nil && player?.isPlaying == true }
            let ready = try #require(motionAt) - start
            let index = player?.effect.displayedFrameIndex
            try await waitUntil { player?.effect.displayedFrameIndex != index }
            try #require(player?.effect.view.isHidden == false)
            print("H13 \(action) observed_by_ms=\(ms(ready)) motion=true")
            preview.closeTapped()
        }
        try await waitUntil { closedAt != nil && root.presentedViewController == nil && releasedAt != nil }
        let closed = try #require(closedAt)
        let released = try #require(releasedAt)
        print("H13 \(action) didClose_ms=\(ms(closed - start)) released_by_ms=\(ms(released - start))")
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let end = CACurrentMediaTime() + 45
        while !condition(), CACurrentMediaTime() < end {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(condition())
    }
}

private func ms(_ interval: CFTimeInterval) -> String {
    String(format: "%.2f", interval * 1000)
}

/// 记录主线程定时回调间隔和显示刷新时间戳。错过的刷新机会不能直接当作渲染掉帧数。
@MainActor
private final class RefreshMonitor: NSObject {
    private var link: CADisplayLink?
    private var timer: Timer?
    private var lastPulse = CACurrentMediaTime()
    private var lastFrame: CFTimeInterval?
    private var origin = CACurrentMediaTime()
    private var peakEnd: CFTimeInterval = 0
    private var longestPulse: CFTimeInterval = 0
    private var longestFrame: CFTimeInterval = 0
    private var missed = 0
    var observe: ((CFTimeInterval) -> Void)?
    private(set) var ticks = 0

    var summary: String {
        "ticks=\(ticks) max_refresh_ms=\(ms(longestFrame)) missed=\(missed) max_pulse_ms=\(ms(longestPulse)) peak_end_ms=\(ms(peakEnd))"
    }

    func start() {
        link = CADisplayLink(target: self, selector: #selector(refresh(_:)))
        link?.add(to: .main, forMode: .common)
        let timer = Timer(timeInterval: 0.005, target: self, selector: #selector(pulse), userInfo: nil, repeats: true)
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        link?.invalidate()
    }

    func reset() -> CFTimeInterval {
        longestPulse = 0
        longestFrame = 0
        missed = 0
        ticks = 0
        peakEnd = 0
        origin = CACurrentMediaTime()
        return origin
    }

    @objc private func pulse() {
        let now = CACurrentMediaTime()
        if now - lastPulse > longestPulse {
            longestPulse = now - lastPulse
            peakEnd = now - origin
        }
        lastPulse = now
        observe?(now)
    }

    @objc private func refresh(_ link: CADisplayLink) {
        if let lastFrame, link.duration > 0 {
            let delta = link.timestamp - lastFrame
            longestFrame = max(longestFrame, delta)
            missed += max(0, Int((delta / link.duration).rounded()) - 1)
            ticks += 1
        }
        lastFrame = link.timestamp
    }
}

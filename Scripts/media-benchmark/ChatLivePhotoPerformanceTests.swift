import os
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

    /// 同一张 JPG 分别作为普通照片和实况封面，来源组额外验证收回目标恢复。
    enum Content: String, CaseIterable, Sendable {
        case still, live, played
    }

    @Test(arguments: Content.allCases, [false, true])
    func dismissPreview(content: Content, source: Bool) async throws {
        try await run(switchToLoop: false, played: content == .played,
                      still: content == .still, source: source, label: content.rawValue)
    }

    /// 单独检查淡出和命中，不把展示层查询计入前后对比的耗时。
    @Test(arguments: [false, true])
    func closeControls(immersed: Bool) async throws {
        try await run(switchToLoop: false, played: false, source: true,
                      label: "controls", checkImmersion: immersed)
    }

    /// 只供 Instruments 单独选中。预留附加进程的时间，采样结果与普通测量分开。
    @Test func profileDismissals() async throws {
        print("H14_PROFILE_PID=\(ProcessInfo.processInfo.processIdentifier)")
        try await Task.sleep(for: .seconds(25))
        for source in [false, true] {
            for content in Content.allCases {
                try await dismissPreview(content: content, source: source)
            }
        }
    }

    /// 单独采集静态图收尾，交替调整来源顺序，避免将首次启动误判为来源差异。
    @Test func profileStillDismissals() async throws {
        print("H15_PROFILE_PID=\(ProcessInfo.processInfo.processIdentifier)")
        try await Task.sleep(for: .seconds(25))
        for round in 0..<3 {
            let first = round.isMultiple(of: 2)
            for source in [first, !first] {
                try await run(switchToLoop: false, played: false, still: true,
                              source: source, label: "still", markCompletion: true)
            }
        }
    }

    private func run(switchToLoop: Bool, played: Bool, still: Bool = false,
                     source: Bool = false, label: String? = nil, checkImmersion: Bool? = nil,
                     markCompletion: Bool = false) async throws {
        guard #available(iOS 26, *) else {
            Issue.record("此专项需要 iOS 26 或更高版本")
            return
        }
        let bundle = try #require(Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
        let photo = bundle.appendingPathComponent("live-photo.jpg")
        let movie = bundle.appendingPathComponent("live-photo.mov")
        let item = MediaItem(assetIdentifier: nil, originalFileURL: photo, thumbnailFileURL: photo,
                             pixelSize: CGSize(width: 480, height: 640), kind: .image, livePhotoVideoURL: still ? nil : movie)
        let items = AttachmentPreviewItem.prepare(.mediaGroup(.init(items: [item])))
        let root = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: root)
        defer { window.isHidden = true; window.rootViewController = nil }

        let preview = AttachmentPreviewController(items: items, initialIndex: 0, playbackCoordinator: .init())
        defer { preview.completeDismissal() }
        let thumbnail = UIImageView(image: UIImage(contentsOfFile: photo.path))
        if source {
            thumbnail.frame = CGRect(x: 32, y: 100, width: 96, height: 128)
            thumbnail.layer.cornerRadius = 12
            thumbnail.clipsToBounds = true
            root.view.addSubview(thumbnail)
            preview.sourceResolver = { _, _ in thumbnail }
        }
        var closedAt: CFTimeInterval?
        let signposter = OSSignposter(subsystem: "com.sondra.Demo", category: .pointsOfInterest)
        preview.didClose = {
            closedAt = CACurrentMediaTime()
            // 回调与实际显示分开记录，通过 Instruments 的帧时间线核对。
            if markCompletion { signposter.emitEvent("PreviewDidClose") }
        }
        root.present(preview, animated: false)
        try await waitUntil {
            guard let page = preview.currentPage, page.imageView.image != nil else { return false }
            return still ? page.livePhotoPlayer == nil : page.livePhotoPlayer?.isReady == true
        }
        weak let page = preview.currentPage
        // 弱引用不阻止页面正常释放。切换循环时应由当前页面继续持有播放器。
        weak let player = preview.currentPage?.livePhotoPlayer
        weak let originalView = player?.view
        try #require((player != nil) == !still && originalView?.livePhoto == nil)
        if played {
            player?.play()
            try await waitUntil { player?.isPlaying == true && originalView?.livePhoto != nil }
        }
        try await Task.sleep(for: .seconds(3))
        if played { player?.stop() }
        try #require(still || (player?.isPlaying == false && originalView?.isHidden == true))
        try #require((originalView?.livePhoto != nil) == played)

        if checkImmersion == true { preview.toggleControls() }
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
        var sourceHidden = false
        var sawFade = false
        var unexpectedlyVisible = false
        var receivedHit = false
        let chrome = preview.chrome
        let button = chrome.closeButton
        let point = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: chrome)
        if let immersed = checkImmersion {
            try #require(chrome.controlsVisible == !immersed)
            try #require((chrome.hitTest(point, with: nil) == nil) == immersed)
        }
        monitor.observe = { now in
            if let immersed = checkImmersion, closedAt == nil,
               let opacity = chrome.layer.presentation()?.opacity {
                if immersed && opacity > 0 { unexpectedlyVisible = true }
                if opacity > 0 && opacity < 1 {
                    sawFade = true
                    if chrome.hitTest(point, with: nil) != nil { receivedHit = true }
                }
            }
            if source && thumbnail.alpha == 0 { sourceHidden = true }
            // 静态图没有播放器，观察页面清理，不把空的播放器引用当成释放。
            if still {
                if closedAt != nil && page?.imageView.image == nil && releasedAt == nil {
                    unboundAt = now
                    releasedAt = now
                }
                return
            }
            if unboundAt == nil && player?.isReady != true && originalView?.livePhoto == nil {
                unboundAt = now
            }
            if motionAt == nil && player?.effect.view.image != nil { motionAt = now }
            if releasedAt == nil && originalView == nil && player == nil { releasedAt = now }
        }
        let action = label.map { $0 + (source ? "_source" : "_plain") }
            ?? ((switchToLoop ? "loop" : "close") + (played ? "_played" : "_control"))
        let prefix = markCompletion ? "H15" : (label == nil ? "H13" : "H14")
        let interval = signposter.beginInterval("PreviewAction", id: signposter.makeSignpostID(), "\(action, privacy: .public)")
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
        signposter.endInterval("PreviewAction", interval)
        try #require(monitor.ticks >= 2)
        let unbound = try #require(unboundAt)
        print("\(prefix) \(action) baseline \(baseline) action \(sample) sync_ms=\(ms(sync)) window_ms=\(ms(observation)) unbound_by_ms=\(ms(unbound - start))")

        if switchToLoop {
            try #require(originalView != nil && originalView?.livePhoto == nil && player?.isReady == false)
            try await waitUntil { motionAt != nil && player?.isPlaying == true }
            let ready = try #require(motionAt) - start
            let index = player?.effect.displayedFrameIndex
            try await waitUntil { player?.effect.displayedFrameIndex != index }
            try #require(player?.effect.view.isHidden == false)
            print("\(prefix) \(action) observed_by_ms=\(ms(ready)) motion=true")
            preview.closeTapped()
        }
        try await waitUntil { closedAt != nil && root.presentedViewController == nil && releasedAt != nil }
        if source {
            try #require(thumbnail.alpha == 1 && thumbnail.window === window)
            if !UIAccessibility.isReduceMotionEnabled { try #require(sourceHidden) }
        }
        if let immersed = checkImmersion {
            try #require(!unexpectedlyVisible && !receivedHit)
            try #require(immersed || sawFade)
            try #require(chrome.layer.opacity == (immersed ? 0 : 1))
            try #require(chrome.isUserInteractionEnabled == !immersed)
            try #require(chrome.accessibilityElementsHidden == immersed)
        }
        let closed = try #require(closedAt)
        let released = try #require(releasedAt)
        print("\(prefix) \(action) didClose_ms=\(ms(closed - start)) released_by_ms=\(ms(released - start))")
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

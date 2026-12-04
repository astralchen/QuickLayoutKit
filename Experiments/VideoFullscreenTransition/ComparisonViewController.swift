import AVKit
import UIKit

/// 在同一详情页、同一影片上对照两种转场。启动参数 dissolve 使用旧流程，默认演示实时画面缩放。
final class ComparisonViewController: UIViewController {
    private let player = AVPlayer()
    private lazy var playback = QuickVideoPlayerViewController(player: player)
    private let slot = UIView()
    private let detail = UILabel()
    private let baseline = ProcessInfo.processInfo.arguments.contains("dissolve")
    private var baselineHost: UIViewController?
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        detail.text = baseline ? "影片详情 · 淡入淡出" : "影片详情 · 实时画面缩放"
        detail.font = .preferredFont(forTextStyle: .headline)
        view.addSubview(detail)
        slot.backgroundColor = .black
        view.addSubview(slot)
        addChild(playback)
        slot.addSubview(playback.view)
        playback.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        playback.didMove(toParent: self)
        if baseline { playback.automaticallyEntersFullscreenOnRotation = false }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        slot.frame = CGRect(x: 0, y: view.safeAreaInsets.top, width: width, height: min(width * 9 / 16, view.bounds.height * 0.55))
        if playback.view.superview === slot { playback.view.frame = slot.bounds }
        detail.frame = CGRect(x: 20, y: slot.frame.maxY + 8, width: width - 40, height: 44)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started, let url = Bundle.main.url(forResource: "bunny", withExtension: "mp4") else { return }
        started = true
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        Task { @MainActor in
            await player.seek(to: CMTime(seconds: 3.8, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            player.play()
            try? await Task.sleep(nanoseconds: 750_000_000)
            switchMode(true)
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            switchMode(false)
        }
    }

    private func switchMode(_ fullscreen: Bool) {
        if !baseline {
            playback.setFullscreen(fullscreen, animated: true)
        } else if fullscreen {
            let host = UIViewController()
            baselineHost = host
            host.modalPresentationStyle = .fullScreen
            host.modalTransitionStyle = .crossDissolve
            host.view.addSubview(playback.view)
            playback.view.frame = host.view.bounds
            let scene = view.window?.windowScene
            present(host, animated: true) {
                scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
            }
        } else {
            let scene = baselineHost?.view.window?.windowScene
            baselineHost?.dismiss(animated: true) { [self] in
                slot.addSubview(playback.view)
                playback.view.frame = slot.bounds
                baselineHost = nil
                scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            }
        }
    }

    override var prefersStatusBarHidden: Bool { true }
}

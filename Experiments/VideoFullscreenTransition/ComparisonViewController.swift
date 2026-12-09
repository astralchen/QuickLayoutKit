import AVFoundation
import QuickLayoutKit
import UIKit

/// 以同一时间码重复进出全屏，供逐帧检查画面连续性。
final class ComparisonViewController: UIViewController {
    private let session = VideoPlayerSession()
    private lazy var playback = VideoPlayerViewController(session: session)
    private let slot = UIView()
    private let detail = UILabel()
    private var run: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        detail.text = "影片详情 · 实时画面往返"
        view.addSubview(slot)
        view.addSubview(detail)
        playback.setInlineContainer(slot, in: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        slot.frame = CGRect(x: 0, y: view.safeAreaInsets.top, width: width, height: min(width * 9 / 16, view.bounds.height * 0.55))
        detail.frame = CGRect(x: 20, y: slot.frame.maxY + 8, width: width - 40, height: 44)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard run == nil, let url = Bundle.main.url(forResource: "bunny", withExtension: "mp4") else { return }
        let paused = ProcessInfo.processInfo.arguments.contains("--paused")
        session.load(.init(id: "bunny", url: url), startAt: CMTime(seconds: 3.8, preferredTimescale: 600), autoplay: !paused)
        run = Task { [weak self] in
            guard let self else { return }
            for await state in session.states() {
                if case .failed = state.playbackState { return }
                if case .playing = state.playbackState, !paused { break }
                if case .paused = state.playbackState, paused { break }
            }
            try? await Task.sleep(for: .milliseconds(800))
            print("VIDEO_AUDIT enter position=\(session.state.progress.position.seconds)")
            try? await playback.enterFullscreen()
            try? await Task.sleep(for: .seconds(1))
            try? await playback.exitFullscreen()
            print("VIDEO_AUDIT inline position=\(session.state.progress.position.seconds)")
        }
    }

    override var prefersStatusBarHidden: Bool { true }
}

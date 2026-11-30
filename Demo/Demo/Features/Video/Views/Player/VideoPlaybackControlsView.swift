import QuickLayoutKit
import UIKit

/// 桌面姿态的触控面板与 AVKit 共用一个播放器。拖动滑块期间保留手指位置，到松手时再 seek。
final class VideoPlaybackControlsView: QuickLayoutView {
    var showDetails: (() -> Void)?
    private let viewModel: VideoPlayerViewModel
    private let name = JournalLabel(.headline, color: .white)
    private let clock = JournalLabel(.caption1, color: .white)
    private let slider = UISlider()
    private let play = UIButton(type: .system), mute = UIButton(type: .system)
    private let back = UIButton(type: .system), forward = UIButton(type: .system), info = UIButton(type: .system)
    private let scroll = QuickLayoutScrollView()

    init(viewModel: VideoPlayerViewModel) {
        self.viewModel = viewModel
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.075, alpha: 1)
        tintColor = .white
        slider.minimumTrackTintColor = .systemMint
        slider.semanticContentAttribute = .playback
        slider.isContinuous = false
        slider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            viewModel.seek(Double(slider.value))
        }, for: .valueChanged)
        back.addAction(UIAction { [weak viewModel] _ in guard let viewModel else { return }; viewModel.seek(viewModel.time - 10) }, for: .touchUpInside)
        forward.addAction(UIAction { [weak viewModel] _ in guard let viewModel else { return }; viewModel.seek(viewModel.time + 10) }, for: .touchUpInside)
        play.addAction(UIAction { [weak viewModel] _ in viewModel?.togglePlayback() }, for: .touchUpInside)
        mute.addAction(UIAction { [weak viewModel] _ in viewModel?.toggleMute() }, for: .touchUpInside)
        info.addAction(UIAction { [weak self] _ in self?.showDetails?() }, for: .touchUpInside)
        play.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        play.layer.cornerRadius = 30
        play.accessibilityIdentifier = "video.remote.play"
        info.accessibilityIdentifier = "video.remote.info"
        accessibilityIdentifier = "video.remote.panel"
    }
    required init?(coder: NSCoder) { fatalError() }

    func render() {
        name.text = viewModel.video.title
        for (button, symbol, key) in [(back,"gobackward.10","rewind"), (forward,"goforward.10","forward"), (info,"info.circle","details")] {
            button.setImage(UIImage(systemName: symbol), for: .normal)
            button.accessibilityLabel = Localization.text("video." + key)
        }
        slider.accessibilityLabel = Localization.text("video.progress")
        updateTime()
        setNeedsQuickLayout()
    }

    func updateTime() {
        let time = viewModel.time
        if !slider.isTracking {
            slider.maximumValue = Float(viewModel.duration)
            slider.value = Float(time)
        }
        clock.text = VideoItem.time(time) + " / " + VideoItem.time(viewModel.duration)
        play.setImage(UIImage(systemName: viewModel.playing ? "pause.fill" : "play.fill"), for: .normal)
        play.accessibilityLabel = Localization.text(viewModel.playing ? "video.pause" : "video.play")
        mute.setImage(UIImage(systemName: viewModel.muted ? "speaker.slash.fill" : "speaker.wave.2.fill"), for: .normal)
        mute.accessibilityLabel = Localization.text(viewModel.muted ? "video.unmute" : "video.mute")
    }

    override var body: Layout {
        ScrollView(scroll) {
            VStack(spacing: 12) {
                HStack { name.frame(maxWidth: .infinity, alignment: .leading); info.frame(width: 44, height: 44) }
                HStack(spacing: 28) { back.frame(width: 44, height: 44); play.frame(width: 60, height: 60); forward.frame(width: 44, height: 44) }
                HStack(spacing: 8) { clock; slider.resizable(axis: .horizontal); mute.frame(width: 44, height: 44) }
            }.padding(14).frame(maxWidth: 540).frame(maxWidth: .infinity)
        }
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("桌面姿态 · 播放控制台") {
    let viewModel = VideoPreviewData.makePlayerViewModel()
    let controls = VideoPlaybackControlsView(viewModel: viewModel)
    viewModel.timeDidChange = { [weak controls] in controls?.updateTime() }
    viewModel.play(VideoPreviewData.film)
    viewModel.pause()
    controls.render()
    return controls
}
#endif

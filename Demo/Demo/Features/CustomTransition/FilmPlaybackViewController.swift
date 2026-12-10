import AppLocalization
import QuickLayoutKit
import UIKit

final class FilmPlaybackViewController: FilmProgramHostingController, InterfaceOrientationPolicyProviding, AppTabActivity {
    override var localizedTitleKey: String? { "transition.screening" }
    private let progressSlider = QuickLayoutSlider()
    private var isScrubbing = false
    private let model: VideoPlayerViewModel
    private let surface = UIView()
    private lazy var playback = model.makePlayer(in: self)
    private let name = FilmProgram.label(.largeTitle, filmTitle: true)
    private let credit = FilmProgram.label(.subheadline, color: .secondaryLabel)
    private let elapsed = FilmProgram.label(.caption1, color: .secondaryLabel)
    private let duration = FilmProgram.label(.caption1, color: .secondaryLabel)
    private let expand = UIButton(configuration: .filled())
    private let toggle = UIButton(configuration: .filled())
    private let queue = UIButton(configuration: .plain())
    private var progressTask: Task<Void, Never>?
    private var stateTask: Task<Void, Never>?

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
    }
    var interfaceOrientationPolicy: UIInterfaceOrientationMask? { playback.demoFullscreenInterfaceOrientations }

    init(film: VideoItem) {
        model = VideoPlayerViewModel(video: film, library: VideoLibraryStore(defaults: nil))
        super.init(nibName: nil, bundle: nil)
        customPreferredTransition = .card(interaction: .pan(direction: .down).excludingTouches(in: progressSlider, padding: 8))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    isolated deinit {
        progressTask?.cancel()
        stateTask?.cancel()
    }

    func resignActiveTab() { model.pause() }

    override var programContent: Layout {
        VStack(alignment: .leading, spacing: 16) {
            surface.resizable().aspectRatio(16.0 / 9, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    expand.resizable().frame(width: 44, height: 44).padding(8)
                }
            VStack(alignment: .leading, spacing: 6) {
                name
                credit
            }
            VStack(spacing: 0) {
                progressSlider.resizable().frame(height: 44)
                HStack {
                    elapsed
                    Spacer()
                    duration
                }
            }
            toggle.resizable(axis: .horizontal).frame(minHeight: 48)
            queue.resizable(axis: .horizontal).frame(minHeight: 44)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        surface.backgroundColor = .black
        surface.layer.cornerRadius = 12
        surface.clipsToBounds = true
        // 内嵌时使用片单自己的播放控件；全屏仍使用播放器内建工具栏。
        playback.controlsConfiguration.makeView = { slot, placement, _ in
            guard placement == .inline, case .overlay = slot else { return nil }
            return UIView()
        }
        playback.setInlineContainer(surface, in: self)
        expand.accessibilityIdentifier = "transition.enterFullscreen"
        expand.configuration?.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right")
        expand.configuration?.baseForegroundColor = .white
        expand.configuration?.baseBackgroundColor = UIColor.black.withAlphaComponent(0.65)
        expand.configuration?.cornerStyle = .capsule
        expand.addAction(UIAction { [weak self] _ in
            Task { [weak self] in try? await self?.playback.enterFullscreen() }
        }, for: .touchUpInside)
        name.accessibilityTraits.insert(.header)
        progressSlider.accessibilityIdentifier = "transition.progress"
        progressSlider.minimumTrackTintColor = FilmProgram.accent
        progressSlider.maximumTrackTintColor = .tertiarySystemFill
        progressSlider.thumbTintColor = FilmProgram.accent
        progressSlider.trackHeight = 4
        progressSlider.thumbSize = CGSize(width: 12, height: 12)
        progressSlider.highlightedThumbScale = 1.4
        progressSlider.highlightedTrackScale = 1.5
        progressSlider.addAction(UIAction { [weak self] _ in self?.isScrubbing = true }, for: .editingDidBegin)
        progressSlider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let seconds = Double(progressSlider.value) * model.duration
            displayTime(seconds, total: model.duration)
            // VoiceOver 的增减直接发送 valueChanged，没有触摸编辑阶段。
            if !isScrubbing { model.seek(seconds) }
        }, for: .valueChanged)
        progressSlider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            isScrubbing = false
            model.seek(Double(progressSlider.value) * model.duration)
        }, for: .editingDidEnd)
        progressSlider.addAction(UIAction { [weak self] _ in
            self?.isScrubbing = false
            self?.updateTime()
        }, for: .touchCancel)
        toggle.accessibilityIdentifier = "transition.playPause"
        toggle.configuration?.baseBackgroundColor = .label
        toggle.configuration?.baseForegroundColor = .systemBackground
        toggle.configuration?.cornerStyle = .capsule
        toggle.configuration?.imagePadding = 8
        toggle.addAction(UIAction { [weak self] _ in self?.togglePlayback() }, for: .touchUpInside)
        queue.accessibilityIdentifier = "transition.openQueue"
        queue.configuration?.baseForegroundColor = .label
        queue.configuration?.image = UIImage(systemName: "list.bullet")
        queue.configuration?.imagePadding = 8
        queue.addAction(UIAction { [weak self] _ in self?.openQueue() }, for: .touchUpInside)

        model.play(model.video)
        let progress = model.session.progressUpdates()
        progressTask = Task { [weak self] in
            for await _ in progress { self?.updateTime() }
        }
        let states = model.session.states()
        stateTask = Task { [weak self] in
            for await _ in states { self?.updateTransport() }
        }
        reloadLocalizedContent()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 内容能完整显示时，让播放器的下拉返回直接接管手势。
        scrollView.isScrollEnabled = scrollView.contentSize.height > scrollView.bounds.height + 1
    }

    private var showsPause: Bool {
        if case .ended = model.session.state.playbackState { return false }
        if case .failed = model.session.state.playbackState { return false }
        return model.playing
    }

    private func togglePlayback() {
        if case .failed = model.session.state.playbackState { model.play(model.video) }
        else if showsPause { model.pause() }
        else { model.session.play() }
        updateTransport()
    }

    private func updateTransport() {
        let title = Localization.text(showsPause ? "video.pause" : "video.play")
        toggle.configuration?.title = title
        toggle.configuration?.image = UIImage(systemName: showsPause ? "pause.fill" : "play.fill")
        toggle.accessibilityLabel = title
    }

    private func updateTime() {
        guard !isScrubbing else { return }
        let total = model.duration
        let seconds = model.time
        progressSlider.value = total > 0 ? Float(seconds / total) : 0
        progressSlider.accessibilityStep = total > 0 ? Float(5 / total) : 0
        displayTime(seconds, total: total)
    }

    private func displayTime(_ seconds: Double, total: Double) {
        let position = VideoItem.time(seconds)
        let length = VideoItem.time(total)
        elapsed.text = position
        duration.text = length
        progressSlider.accessibilityValue = "\(position) / \(length)"
    }

    private func openQueue() {
        let page = FilmQueueViewController(selected: model.video)
        page.onSelect = { [weak self] film in
            guard let self, film != model.video else { return }
            model.play(film)
            reloadLocalizedContent()
        }
        page.modalPresentationStyle = .fullScreen
        page.customPreferredTransition = .slide(from: .trailing, interaction: .screenEdgePan(from: .leading))
        present(page, animated: true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isMovingFromParent else { return }
        guard let coordinator = transitionCoordinator else {
            model.pause()
            return
        }
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            guard let self else { return }
            if !context.isCancelled {
                model.pause()
            } else if ProcessInfo.processInfo.arguments.contains("-transition-test-events") {
                toggle.accessibilityIdentifier = "transition.playPause.afterCancellation"
            }
        }
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        playback.localizationLocale = Localization.localizationController.locale
        name.text = model.video.title
        credit.text = [model.video.year, model.video.credit].compactMap { $0 }.joined(separator: "  ·  ")
        progressSlider.accessibilityLabel = Localization.text("video.progress")
        queue.configuration?.title = Localization.text("transition.queue")
        expand.accessibilityLabel = Localization.text("transition.fullscreen")
        updateTime()
        updateTransport()
    }
}

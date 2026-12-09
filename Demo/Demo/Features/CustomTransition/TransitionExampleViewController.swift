import AVFoundation
import QuickLayoutKit
import UIKit

/// 四级示例复用放映室本地短片及封面。所有导航仍通过 UIKit 发起。
final class TransitionExampleViewController: TransitionExamplePage {
    override var localizedTitleKey: String? { "demo.customTransition.title" }
    private var covers: [String: UIButton] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        for film in films {
            let button = addButton(id: "transition.album." + film.id) { [weak self] in self?.open(film) }
            covers[film.id] = button
        }
        reloadLocalizedContent()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        for film in films {
            guard let button = covers[film.id] else { continue }
            configureFilm(button, film: film)
        }
    }

    private func open(_ film: VideoItem) {
        guard let navigationController else { return }
        navigationController.enableCustomPreferredTransitions()
        let detail = TransitionAlbumPage()
        detail.film = film
        var options = CustomTransition.ZoomOptions()
        options.alignmentRectProvider = { context in
            guard let detail = context.zoomedViewController as? TransitionAlbumPage else { return nil }
            return detail.cover.convert(detail.cover.bounds, to: detail.view)
        }
        detail.customPreferredTransition = .zoom(options: options) { [weak self] context in
            guard let detail = context.zoomedViewController as? TransitionAlbumPage else { return nil }
            return self?.covers[detail.film.id]?.imageView
        }
        navigationController.pushViewController(detail, animated: true)
    }
}

class TransitionExamplePage: LocalizedViewController {
    let films = Array(VideoItem.titles.prefix(3))
    let stack = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        let fill = stack.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -40)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -40),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 520), fill
        ])
    }

    func addButton(id: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(configuration: .tinted(), primaryAction: UIAction { _ in action() })
        button.accessibilityIdentifier = id
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        stack.addArrangedSubview(button)
        return button
    }

    func configureFilm(_ button: UIButton, film: VideoItem) {
        var config = UIButton.Configuration.gray()
        config.title = film.title
        config.subtitle = film.duration
        config.image = film.cover?.preparingThumbnail(of: CGSize(width: 88, height: 52))
        config.imagePadding = 16
        config.titleAlignment = .leading
        config.cornerStyle = .medium
        button.configuration = config
        button.contentHorizontalAlignment = .leading
    }
}

private final class TransitionAlbumPage: TransitionExamplePage {
    var film = VideoItem.titles[0]
    let cover = UIImageView()
    private var play: UIButton?
    private var nextAlbum: UIButton?

    override func viewDidLoad() {
        super.viewDidLoad()
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 16
        stack.addArrangedSubview(cover)
        constrainArtwork(cover)
        play = addButton(id: "transition.openPlayer") { [weak self] in
            guard let self else { return }
            let player = TransitionPlayerPage(film: self.film)
            player.customPreferredTransition = .playerCard
            self.navigationController?.pushViewController(player, animated: true)
        }
        nextAlbum = addButton(id: "transition.nextAlbum") { [weak self] in
            guard let self, let index = self.films.firstIndex(of: self.film) else { return }
            self.film = self.films[(index + 1) % self.films.count]
            self.reloadLocalizedContent()
        }
        reloadLocalizedContent()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        title = film.title
        cover.image = film.cover
        play?.configuration?.title = Localization.text("video.play")
        nextAlbum?.configuration?.title = Localization.text("transition.nextAlbum")
    }
}

private extension TransitionExamplePage {
    func constrainArtwork(_ art: UIView) {
        let aspect = art.heightAnchor.constraint(equalTo: art.widthAnchor, multiplier: 9.0 / 16)
        aspect.priority = .defaultHigh
        NSLayoutConstraint.activate([aspect, art.heightAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.heightAnchor, multiplier: 0.42)])
    }
}

final class TransitionPlayerPage: TransitionExamplePage, InterfaceOrientationPolicyProviding {
    let slider = UISlider()
    private let model: VideoPlayerViewModel
    private let surface = UIView()
    private lazy var playback = model.makePlayer(in: self)
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
    }
    var interfaceOrientationPolicy: UIInterfaceOrientationMask? {
        playback.demoFullscreenInterfaceOrientations
    }
    private var toggle: UIButton?
    private var queue: UIButton?
    private var observer: Task<Void, Never>?

    init(film: VideoItem) {
        model = VideoPlayerViewModel(video: film, library: VideoLibraryStore(defaults: nil))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    isolated deinit { observer?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        surface.backgroundColor = .black
        playback.setInlineContainer(surface, in: self)
        stack.addArrangedSubview(surface)
        constrainArtwork(surface)
        slider.accessibilityIdentifier = "transition.progress"
        slider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.model.seek(Double(self.slider.value) * self.model.duration)
        }, for: .valueChanged)
        stack.addArrangedSubview(slider)
        toggle = addButton(id: "transition.playPause") { [weak self] in
            guard let self else { return }
            if self.model.playing { self.model.pause() } else { self.model.session.play() }
            self.reloadLocalizedContent()
        }
        queue = addButton(id: "transition.openQueue") { [weak self] in self?.openQueue() }
        model.play(model.video)
        let progress = model.session.progressUpdates()
        observer = Task { [weak self] in
            for await _ in progress {
                guard let self else { return }
                if !slider.isTracking, model.duration > 0 { slider.value = Float(model.time / model.duration) }
            }
        }
        reloadLocalizedContent()
    }

    private func openQueue() {
        let page = TransitionQueuePage()
        page.onSelect = { [weak self] film in self?.model.play(film); self?.reloadLocalizedContent() }
        page.modalPresentationStyle = .fullScreen
        page.customPreferredTransition = .queueSlide
        present(page, animated: true)
    }

    func returnDidEnd(_ outcome: CustomTransitionContext.Outcome) {
        if outcome == .completed { model.pause() }
        if outcome == .cancelled, ProcessInfo.processInfo.arguments.contains("-transition-test-events") {
            toggle?.accessibilityIdentifier = "transition.playPause.afterCancellation"
        }
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        title = model.video.title
        slider.accessibilityLabel = Localization.text("video.progress")
        toggle?.configuration?.title = Localization.text(model.playing ? "video.pause" : "video.play")
        queue?.configuration?.title = Localization.text("transition.queue")
    }
}

private final class TransitionQueuePage: TransitionExamplePage {
    var onSelect: ((VideoItem) -> Void)?
    private var rows: [UIButton] = []
    private var close: UIButton?
    private let heading = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        heading.font = .preferredFont(forTextStyle: .title1)
        heading.adjustsFontForContentSizeCategory = true
        stack.addArrangedSubview(heading)
        for film in films {
            rows.append(addButton(id: "transition.queue." + film.id) { [weak self] in
                self?.onSelect?(film)
                self?.dismiss(animated: true)
            })
        }
        close = addButton(id: "transition.closeQueue") { [weak self] in self?.dismiss(animated: true) }
        reloadLocalizedContent()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        heading.text = Localization.text("transition.queue")
        for (row, film) in zip(rows, films) { configureFilm(row, film: film) }
        close?.configuration?.title = Localization.text("common.close")
    }
}

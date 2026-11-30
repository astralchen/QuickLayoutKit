import AVKit
import QuickLayoutKit
import UIKit

/// 嵌入一个持续存在的 AVKit 控制器，并处理编辑、导出和分享的系统转场。
final class VideoPlayerViewController: LocalizedQuickLayoutHostingController, AppTabActivity {
    private let viewModel: VideoPlayerViewModel
    private let screen = AVPlayerViewController()
    private lazy var playerHost = QuickLayoutViewControllerRepresentable(screen)
    private lazy var details = VideoDetailView(viewModel: viewModel)
    private lazy var remote = VideoPlaybackControlsView(viewModel: viewModel)
    private var initialPlay = true
    private var tabletopDetails = false

    init(video: VideoItem, library: VideoLibraryStore) {
        viewModel = VideoPlayerViewModel(video: video, library: library)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemBackground
        screen.player = viewModel.player
        screen.allowsPictureInPicturePlayback = false
        playerHost.accessibilityIdentifier = "video.player"
        details.action = { [weak self] in self?.perform($0) }
        remote.showDetails = { [weak self] in self?.setTabletopDetails(true) }
        details.showRemote = { [weak self] in self?.setTabletopDetails(false) }
        viewModel.didChange = { [weak self] in self?.render() }
        viewModel.timeDidChange = { [weak self] in
            guard let self, remote.window != nil else { return }
            remote.updateTime()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(background(_:)), name: UIScene.didEnterBackgroundNotification, object: nil)
        render()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if initialPlay { initialPlay = false; viewModel.play(viewModel.video) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true { resignActiveTab() }
    }
    func resignActiveTab() { viewModel.pause() }
    @objc private func background(_ note: Notification) {
        if (note.object as? UIWindowScene) === view.window?.windowScene { resignActiveTab() }
    }
    private func setTabletopDetails(_ show: Bool) { tabletopDetails = show; setNeedsQuickLayout() }
    override func reloadLocalizedContent() { super.reloadLocalizedContent(); render() }

    private func render() {
        title = viewModel.video.title
        details.render()
        remote.render()
    }

    override var body: Layout {
        GeometryReader { [self] proxy in
            let division = VideoPlayerLayoutMode.division(in: proxy)
            let wide = VideoPlayerLayoutMode.resolve(size: proxy.size, divisions: []) == .wide
            if let division {
                ArrangementView {
                    playerHost.resizable()
                } secondary: {
                    if division == .tabletop && !tabletopDetails { remote.resizable() }
                    else { details.resizable() }
                }.arrangementViewStyle(.overlay)
            } else if wide {
                HStack(spacing: 0) {
                    playerHost.resizable().frame(width: proxy.size.width * 0.56)
                    details.resizable()
                }
            } else {
                VStack(spacing: 0) {
                    playerHost.resizable().frame(height: min(proxy.size.width * 9 / 16, proxy.size.height * 0.48))
                    details.resizable()
                }
            }
        }
        .onGeometryChange(for: Bool.self, of: { VideoPlayerLayoutMode.division(in: $0) == .tabletop }) { [weak self] tabletop in
            self?.details.setTabletop(tabletop)
            self?.screen.showsPlaybackControls = !tabletop
        }
        .safeAreaPadding([.top, .horizontal], 0)
    }

    private func perform(_ action: VideoDetailView.Action) {
        switch action {
        case .comment:
            let editor = VideoCommentEditorViewController(title: viewModel.video.title) { [weak self] in self?.viewModel.post($0) }
            let navigation = UINavigationController(rootViewController: editor)
            navigation.modalPresentationStyle = .pageSheet
            navigation.sheetPresentationController?.detents = [.medium(), .large()]
            navigation.sheetPresentationController?.prefersGrabberVisible = true
            present(navigation, animated: true)
        case .export:
            guard let url = viewModel.video.url else { return }
            present(UIDocumentPickerViewController(forExporting: [url], asCopy: true), animated: true)
        case .share:
            guard let url = viewModel.video.url else { return }
            let activity = UIActivityViewController(activityItems: [viewModel.video.title, url], applicationActivities: nil)
            activity.popoverPresentationController?.sourceView = details.shareButton
            activity.popoverPresentationController?.sourceRect = details.shareButton.bounds
            present(activity, animated: true)
        }
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("影片播放详情") {
    UINavigationController(rootViewController: VideoPlayerViewController(video: VideoPreviewData.film, library: VideoPreviewData.makeLibrary()))
}
#endif

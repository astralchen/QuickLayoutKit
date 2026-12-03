import AVKit
import QuickLayoutKit
import UIKit

/// 嵌入一个持续存在的 AVKit 控制器，并处理编辑、导出和分享的系统转场。
final class VideoPlayerViewController: LocalizedQuickLayoutHostingController, AppTabActivity {
    private let viewModel: VideoPlayerViewModel
    private let screen = AVPlayerViewController()
    private lazy var playerHost = QuickLayoutViewControllerRepresentable(screen)
    private lazy var details = VideoDetailView(viewModel: viewModel)
    private let playerNavigation = VideoPlayerNavigationView()
    private var initialPlay = true

    init(video: VideoItem, library: VideoLibraryStore) {
        viewModel = VideoPlayerViewModel(video: video, library: library)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        playerNavigation.goBack = { [weak self] in self?.navigationController?.popViewController(animated: true) }
        // 仅为 AVKit 控件预留按钮高度，视频画面仍使用播放器的完整边界。
        screen.additionalSafeAreaInsets.top = VideoPlayerNavigationView.controlsInset
        view.backgroundColor = .black
        screen.player = viewModel.player
        screen.allowsPictureInPicturePlayback = false
        playerHost.accessibilityIdentifier = "video.player"
        details.action = { [weak self] in self?.perform($0) }
        viewModel.didChange = { [weak self] in self?.details.render() }
        NotificationCenter.default.addObserver(self, selector: #selector(background(_:)), name: UIScene.didEnterBackgroundNotification, object: nil)
        details.render()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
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
    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        playerNavigation.reloadLocalizedContent()
        details.render()
    }

    private var playback: Layout {
        playerHost.resizable().overlay { playerNavigation.resizable() }
    }

    override var body: Layout {
        GeometryReader { [self] proxy in
            // 姿态变化只修改栈的尺寸与间距，播放器和详情始终挂在同一宿主上。
            switch VideoPlayerLayoutMode.resolve(in: proxy) {
            case let .vertical(height, spacing):
                VStack(spacing: spacing) {
                    playback.frame(height: height)
                    details.resizable()
                }
            case let .horizontal(width, spacing):
                HStack(spacing: spacing) {
                    playback.frame(width: width)
                    details.resizable()
                }
            }
        }
        .safeAreaPadding(.top)
    }

    override var prefersStatusBarHidden: Bool { true }

    override func accessibilityPerformEscape() -> Bool {
        navigationController?.popViewController(animated: true) != nil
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

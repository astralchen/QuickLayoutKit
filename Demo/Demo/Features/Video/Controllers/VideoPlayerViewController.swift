import AVKit
import AppLocalization
import QuickLayoutKit
import UIKit

/// 嵌入一个持续存在的通用播放器，并处理编辑、导出和分享的系统转场。
final class VideoPlayerViewController: LocalizedQuickLayoutHostingController, AppTabActivity {
    private let viewModel: VideoPlayerViewModel
    private lazy var screen = QuickVideoPlayerViewController(player: viewModel.player)
    private lazy var playerHost = QuickLayoutViewControllerRepresentable(screen)
    private lazy var details = VideoDetailView(viewModel: viewModel)
    private let playerNavigation = VideoPlayerNavigationView()
    private lazy var commentItem = UIBarButtonItem(image: UIImage(systemName: "square.and.pencil"), primaryAction: UIAction { [weak self] _ in
        self?.showCommentEditor()
    })
    private lazy var saveItem = UIBarButtonItem(image: UIImage(systemName: "bookmark"), primaryAction: UIAction { [weak self] _ in
        self?.viewModel.toggleSaved()
    })
    private lazy var exportItem = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.down"), primaryAction: UIAction { [weak self] _ in
        self?.exportVideo()
    })
    private lazy var shareItem = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"), primaryAction: UIAction { [weak self] _ in
        self?.shareVideo()
    })
    private let roomMediaActivity = RoomFloatingWindowCoordinator.MediaActivity()
    private var statusObservation: NSKeyValueObservation?
    private var initialPlay = true
    private var portraitReadingPosition: (collection: UICollectionView, anchor: CollectionReadingAnchor, width: CGFloat)?
    private var preparePlayback: Task<Void, Never>?
    private weak var pictureInPictureNavigation: UINavigationController?
    var pictureInPictureDidChange: ((VideoPlayerViewController?) -> Void)?

    init(video: VideoItem, library: VideoLibraryStore) {
        viewModel = VideoPlayerViewModel(video: video, library: library)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        playerNavigation.goBack = { [weak self] in self?.navigationController?.popViewController(animated: true) }
        view.backgroundColor = .black
        screen.inlineControlsOverlay = playerNavigation
        statusObservation = viewModel.player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                switch self.viewModel.player.timeControlStatus {
                case .playing: self.roomMediaActivity.update(active: true, from: self)
                case .paused: self.roomMediaActivity.update(active: false, from: self)
                default: break // 短暂缓冲保留已经开始的播放请求。
                }
            }
        }
        screen.pictureInPictureDelegate = self
        screen.allowsPictureInPicturePlayback = true
        playerHost.accessibilityIdentifier = "video.player"
        toolbarItems {
            UIBarButtonItem.flexibleSpace()
            commentItem
            toolbarItemSpacer()
            saveItem
            toolbarItemSpacer()
            exportItem
            toolbarItemSpacer()
            shareItem
            UIBarButtonItem.flexibleSpace()
        }
        viewModel.didChange = { [weak self] in self?.renderDetails() }
        renderDetails()
    }

    private func toolbarItemSpacer() -> UIBarButtonItem {
        let spacer = UIBarButtonItem.fixedSpace(12)
        if #available(iOS 26.0, *) {
            // 组内的留白也绘制共享玻璃背景，只有两端的弹性留白位于组外。
            spacer.hidesSharedBackground = false
        }
        return spacer
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        navigationController?.toolbarVisibility(.visible, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 外部关闭全屏时，也要在详情页布局完成后恢复阅读位置。
        DispatchQueue.main.async { [weak self] in self?.restorePortraitReadingPosition() }
        // 与聊天的音频操作按顺序配置，在开始播放前激活影片所需的音频会话。
        let configuration = AudioSessionOperationQueue.shared.enqueue {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        }
        preparePlayback?.cancel()
        preparePlayback = Task { [weak self] in
            if case let .failure(error) = await configuration.result {
                NSLog("Video audio session: %@", error.localizedDescription)
            }
            guard !Task.isCancelled, let self, initialPlay else { return }
            initialPlay = false
            viewModel.play(viewModel.video)
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        // 在横屏布局重算列数前捕获竖屏的可见卡片及其相对偏移。
        if traitCollection.userInterfaceIdiom == .phone, view.bounds.height > view.bounds.width,
           size.width > size.height, let collection = details.visibleCollection,
           let anchor = collection.captureReadingAnchor() {
            portraitReadingPosition = (collection, anchor, view.bounds.width)
        }
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            guard !context.isCancelled, size.height > size.width else { return }
            self?.restorePortraitReadingPosition()
        }
    }

    private func restorePortraitReadingPosition() {
        // 实时画面收回时，底层详情页已恢复竖屏布局，全屏宿主会在同一轮动画完成后才关闭。
        guard let position = portraitReadingPosition,
              view.window != nil, abs(view.bounds.width - position.width) < 1 else { return }
        view.layoutIfNeeded()
        guard details.visibleCollection === position.collection else {
            portraitReadingPosition = nil
            return
        }
        if position.collection.restoreReadingAnchor(position.anchor) {
            portraitReadingPosition = nil
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true { resignActiveTab() }
    }
    func resignActiveTab() {
        guard pictureInPictureNavigation == nil else { return }
        preparePlayback?.cancel()
        viewModel.pause()
    }

    func selectVideo(_ video: VideoItem) {
        if video != viewModel.video { viewModel.play(video) }
    }
    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        screen.localizationLocale = Localization.localizationController.locale
        playerNavigation.reloadLocalizedContent()
        renderDetails()
    }

    private func renderDetails() {
        details.render()
        setContentScrollView(details.visibleCollection, for: .bottom)
        let saved = viewModel.saved
        saveItem.image = UIImage(systemName: saved ? "bookmark.fill" : "bookmark")
        saveItem.tintColor = saved ? VideoTheme.accent : nil
        for (item, key) in [(commentItem, "comment"), (saveItem, saved ? "savedItem" : "save"),
                            (exportItem, "export"), (shareItem, "share")] {
            item.title = Localization.text("video." + key)
            item.accessibilityLabel = item.title
            item.accessibilityIdentifier = "video.action." + key
        }
    }

    private var playback: Layout {
        playerHost.resizable()
    }

    override var body: Layout {
        GeometryReader { [self] proxy in
            let layout = VideoPlayerLayoutMode.resolve(in: proxy)
            VStack(spacing: layout.spacing) {
                playback.frame(height: layout.playerHeight)
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).maxY }) { [weak self] _ in
                        self?.presentedViewController?.customSheetPresentationController?.invalidateDetents()
                    }
                details.resizable()
            }
        }
        .safeAreaPadding(.top)
    }

    override var prefersStatusBarHidden: Bool { true }

    override func accessibilityPerformEscape() -> Bool {
        navigationController?.popViewController(animated: true) != nil
    }

    private func showCommentEditor() {
        let editor = VideoCommentEditorViewController(title: viewModel.video.title) { [weak self] in self?.viewModel.post($0) }
        let navigation = UINavigationController(rootViewController: editor)
        presentSheet(navigation) { [weak playerHost] sheet in
            sheet.prefersPageSizing = true
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.prefersGrabberVisible = true
            sheet.expandsToMaximumHeightWhenKeyboardAppears = false
            sheet.horizontalInset = 0
            sheet.bottomInset = 0
            sheet.presentedView?.accessibilityIdentifier = "video.comment.sheet"
            sheet.detents = [.custom(identifier: "video.comment") { [weak sheet] context in
                guard let playerHost, let container = sheet?.containerView,
                      let window = container.window, playerHost.window === window else {
                    return context.maximumDetentValue
                }
                let videoBottom = playerHost.convert(playerHost.bounds, to: container).maxY
                let safeBottom = container.convert(window.safeAreaLayoutGuide.layoutFrame, from: window).maxY
                return max(1, min(container.bounds.maxY, safeBottom) - videoBottom)
            }]
        }
    }

    private func exportVideo() {
        guard let url = viewModel.video.url else { return }
        present(UIDocumentPickerViewController(forExporting: [url], asCopy: true), animated: true)
    }

    private func shareVideo() {
        guard let url = viewModel.video.url else { return }
        let activity = UIActivityViewController(activityItems: [viewModel.video.title, url], applicationActivities: nil)
        activity.popoverPresentationController?.barButtonItem = shareItem
        present(activity, animated: true)
    }
}

extension VideoPlayerViewController: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        pictureInPictureNavigation = navigationController
        pictureInPictureDidChange?(self)
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                              failedToStartPictureInPictureWithError error: Error) {
        finishPictureInPicture()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        finishPictureInPicture()
    }

    private func finishPictureInPicture() {
        pictureInPictureNavigation = nil
        if viewIfLoaded?.window == nil { resignActiveTab() }
        pictureInPictureDidChange?(nil)
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                              restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        guard let navigation = pictureInPictureNavigation ?? navigationController else {
            completionHandler(false)
            return
        }
        (navigation.tabBarController as? AppTabBarController)?.select(.video)
        if navigation.viewControllers.contains(self) {
            navigation.popToViewController(self, animated: false)
        } else {
            navigation.pushViewController(self, animated: false)
        }
        if presentedViewController != nil {
            dismiss(animated: false) { completionHandler(true) }
        } else {
            completionHandler(navigation.visibleViewController === self)
        }
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("影片播放详情") {
    UINavigationController(rootViewController: VideoPlayerViewController(video: VideoPreviewData.film, library: VideoPreviewData.makeLibrary()))
}
#endif

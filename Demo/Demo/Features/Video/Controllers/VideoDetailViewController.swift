import AVKit
import AppLocalization
import QuickLayoutKit
import UIKit

/// 嵌入一个持续存在的通用播放器，并处理编辑、导出和分享的系统转场。
final class VideoDetailViewController: LocalizedQuickLayoutHostingController, AppTabActivity, MediaColumnMoving, InterfaceOrientationPolicyProviding, UIGestureRecognizerDelegate {
    private let viewModel: VideoPlayerViewModel
    private(set) lazy var screen = viewModel.makePlayer(in: self)
    private let playerHost = UIView()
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
    private var statusObservation: Task<Void, Never>?
    var isMovingBetweenMediaColumns = false
    private var initialPlay = true
    private var portraitReadingPosition: (collection: UICollectionView, anchor: CollectionReadingAnchor, width: CGFloat)?
    private var preparePlayback: Task<Void, Never>?
    private weak var libraryBackGesture: UIGestureRecognizer?
    private weak var previousBackDelegate: UIGestureRecognizerDelegate?
    private var wasBackGestureEnabled = false
    private weak var pictureInPictureScene: UIWindowScene?
    private weak var pictureInPictureTabs: AppTabBarController?
    private weak var pictureInPictureNavigation: UINavigationController?
    private var releaseAfterHandoff: Task<Void, Never>?
    var pictureInPictureDidChange: ((VideoDetailViewController?) -> Void)?

    init(video: VideoItem, library: VideoLibraryStore) {
        viewModel = VideoPlayerViewModel(video: video, library: library)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        statusObservation?.cancel()
        releaseAfterHandoff?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        playerNavigation.goBack = { [weak self] in self?.navigationController?.popViewController(animated: true) }
        view.backgroundColor = .black
        if #available(iOS 17, *) {
            registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (controller: VideoDetailViewController, _) in
                controller.invalidateInterfaceOrientationPolicy()
            }
        }
        screen.episodeSource = viewModel
        screen.inlineControlsOverlay = playerNavigation
        screen.controlsConfiguration.makeView = { [weak playerNavigation] slot, placement, factory in
            guard placement == .inline, case .part(.pictureInPictureButton) = slot,
                  let playerNavigation else { return nil }
            let button = factory.makeDefaultView(for: .pictureInPictureButton)
            playerNavigation.installPictureInPictureButton(button)
            return button
        }
        screen.setInlineContainer(playerHost, in: self)
        let states = viewModel.session.states()
        statusObservation = Task { [weak self] in
            for await state in states {
                guard let self else { return }
                viewModel.adoptPlayingItem(state.item?.id)
                switch state.playbackState {
                case .playing: roomMediaActivity.update(active: true, from: self)
                case .paused, .ended, .failed, .idle: roomMediaActivity.update(active: false, from: self)
                default: break
                }
            }
        }
        screen.pictureInPictureDelegate = self
        screen.allowsPictureInPicturePlayback = true
        playerHost.accessibilityIdentifier = "video.player"
        setToolbarItems {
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
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        playerNavigation.setBackButtonHidden(isExpandedMediaSelection)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 播放器隐藏了系统导航栏。仅在片库压入详情时接管边缘手势的启动条件。
        if canPopToLibrary, let edge = navigationController?.interactivePopGestureRecognizer,
           edge.delegate !== self {
            libraryBackGesture = edge
            previousBackDelegate = edge.delegate
            wasBackGestureEnabled = edge.isEnabled
            edge.delegate = self
            edge.isEnabled = true
        }
        if #available(iOS 16, *), supportedInterfaceOrientations == .portrait {
            invalidateInterfaceOrientationPolicy()
        }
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

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if let edge = libraryBackGesture, edge.delegate === self {
            edge.delegate = previousBackDelegate
            edge.isEnabled = wasBackGestureEnabled
        }
        libraryBackGesture = nil
        previousBackDelegate = nil
        if !isMovingBetweenMediaColumns, isMovingFromParent || navigationController?.isBeingDismissed == true { resignActiveTab() }
    }

    private var canPopToLibrary: Bool {
        guard let navigationController, navigationController.topViewController === self else { return false }
        return navigationController.viewControllers.dropLast().last is VideoLibraryViewController
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === libraryBackGesture && canPopToLibrary &&
            navigationController?.transitionCoordinator == nil && presentedViewController == nil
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

    override var body: Layout {
        GeometryReader { [weak self] proxy in
            guard let self else { return [] }
            return pageLayout(in: proxy)
        }
        .safeAreaPadding(.top)
    }

    @FastArrayBuilder<Element>
    private func pageLayout(in proxy: GeometryProxy) -> [Element] {
        let layout = VideoPlayerLayoutMode.resolve(in: proxy)
        VStack(spacing: layout.spacing) {
            playerHost.resizable().frame(height: layout.playerHeight)
                .safeAreaPadding(.horizontal)
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).maxY }) { [weak self] _ in
                    self?.presentedViewController?.customSheetPresentationController?.invalidateDetents()
                }
            details.resizable()
        }
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
    }

    var interfaceOrientationPolicy: UIInterfaceOrientationMask? {
        if let mask = screen.demoFullscreenInterfaceOrientations { return mask }
        guard traitCollection.userInterfaceIdiom == .phone else { return nil }
        return traitCollection.horizontalSizeClass == .compact ? .portrait : .all
    }

    override var prefersStatusBarHidden: Bool { true }

    override func accessibilityPerformEscape() -> Bool {
        guard !isExpandedMediaSelection else { return false }
        return navigationController?.popViewController(animated: true) != nil
    }

    private func showCommentEditor() {
        let editor = VideoCommentEditorViewController(title: viewModel.video.title) { [weak self] in self?.viewModel.post($0) }
        let navigation = AppNavigationController(rootViewController: editor)
        presentSheet(navigation) { [weak playerHost] sheet in
            sheet.prefersPageSizing = true
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.prefersGrabberVisible = true
            sheet.expandsToMaximumHeightWhenKeyboardAppears = false
            sheet.horizontalInset = 0
            sheet.bottomInset = 0
            sheet.presentedView?.accessibilityIdentifier = "video.comment.sheet"
            sheet.detents = [.custom(identifier: "video.comment") { [weak sheet] context in
                // 紧凑高度下，播放器下方的空间可能被停靠键盘完全占满。
                guard context.containerTraitCollection.verticalSizeClass != .compact,
                      let playerHost, let container = sheet?.containerView,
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

extension VideoDetailViewController: VideoPlayerPictureInPictureDelegate {
    func videoPlayerWillStartPictureInPicture(_ player: VideoPlayerViewController) {
        releaseAfterHandoff?.cancel()
        pictureInPictureTabs = appTabs
        pictureInPictureNavigation = navigationController
        pictureInPictureScene = view.window?.windowScene
        pictureInPictureDidChange?(self)
    }

    func videoPlayer(_ player: VideoPlayerViewController, failedToStartPictureInPictureWithError error: any Error) {
        releasePictureInPictureHost()
    }

    func videoPlayerDidStopPictureInPicture(_ player: VideoPlayerViewController) {
        guard player.pictureInPictureState == .stopping else { releasePictureInPictureHost(); return }
        let states = player.pictureInPictureStates()
        releaseAfterHandoff = Task { [weak self] in
            for await state in states {
                guard !Task.isCancelled else { return }
                if state != .stopping {
                    self?.releasePictureInPictureHost()
                    return
                }
            }
        }
    }

    private func releasePictureInPictureHost() {
        pictureInPictureScene = nil
        pictureInPictureTabs = nil
        pictureInPictureNavigation = nil
        pictureInPictureDidChange?(nil)
    }

    func videoPlayer(_ player: VideoPlayerViewController, restoreHostForPictureInPictureStopIn scene: UIWindowScene) async -> Bool {
        guard pictureInPictureScene === scene, !Task.isCancelled else { return false }
        let navigation: UINavigationController
        if let tabs = pictureInPictureTabs, let section = tabs.sections[.video] as? MediaSection {
            UIView.performWithoutAnimation {
                tabs.select(.video)
                section.open(self, animated: false)
                tabs.view.window?.layoutIfNeeded()
            }
            navigation = navigationController ?? section.detail
        } else {
            guard let original = pictureInPictureNavigation ?? navigationController else { return false }
            navigation = original
            if navigation.viewControllers.contains(self) {
                navigation.popToViewController(self, animated: false)
            } else {
                navigation.pushViewController(self, animated: false)
            }
        }
        if presentedViewController != nil {
            await withCheckedContinuation { continuation in
                dismiss(animated: false) { continuation.resume() }
            }
        }
        if let transition = navigation.transitionCoordinator {
            let completed = await withCheckedContinuation { result in
                if !transition.animate(alongsideTransition: nil, completion: { result.resume(returning: !$0.isCancelled) }) {
                    result.resume(returning: !transition.isCancelled)
                }
            }
            guard completed else { return false }
        }
        navigation.view.layoutIfNeeded()
        guard !Task.isCancelled, navigation.visibleViewController === self, playerHost.window?.windowScene === scene else { return false }
        view.layoutIfNeeded()
        player.setInlineContainer(playerHost, in: self)
        return true
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("影片播放详情") {
    AppNavigationController(rootViewController: VideoDetailViewController(video: VideoPreviewData.film, library: VideoPreviewData.makeLibrary()))
}
#endif

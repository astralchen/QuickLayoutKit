import AVKit
import UIKit

/// 使用同一个 AVPlayer 和显示图层完成内嵌播放、全屏及系统画中画。
/// 宿主负责选择影片、持久化播放位置，以及配置应用的音频会话。
@MainActor
public final class QuickVideoPlayerViewController: UIViewController {
    /// 可由调用方直接替换 currentItem；控制栏自动跟随新影片。
    public let player: AVPlayer

    /// 播放控件的显示语言与数字格式。应用内切换语言时可直接更新，默认跟随系统。
    public var localizationLocale: Locale? {
        didSet {
            guard localizationLocale != oldValue else { return }
            surface.localization = VideoPlaybackLocalization(locale: localizationLocale)
            guard isViewLoaded else { return }
            configureSpeedMenu()
            configurePresentation()
            updatePlayButtonLabel()
        }
    }

    /// 内嵌与全屏播放共用的进度条样式。
    public var timelineSliderStyle: QuickLayoutSlider.Style {
        get { surface.slider.sliderStyle }
        set { surface.slider.sliderStyle = newValue }
    }

    /// 内嵌与全屏共用轨道配置，章节位置使用整段影片的播放比例。
    public var timelineTrackConfiguration: QuickLayoutSlider.TrackConfiguration? {
        get { surface.slider.trackConfiguration }
        set { surface.slider.trackConfiguration = newValue }
    }

    /// 可选的内嵌导航层，随播放控件一起显隐。自定义视图应让空白区域透传触摸。
    public var inlineControlsOverlay: UIView? {
        get { surface.inlineOverlay }
        set { surface.inlineOverlay = newValue }
    }

    /// 手机在播放页从竖屏转入横屏时自动全屏，转回竖屏后返回内嵌布局。首次显示仅记录方向。
    public var automaticallyEntersFullscreenOnRotation = true

    /// 全屏容器存在期间为真。
    public var isFullscreen: Bool { fullscreenHost != nil }

    /// 播放速度；支持 0.5、0.75、1、1.25、1.5、2 倍，其他值会被忽略。
    /// 暂停期间修改只影响下次播放。
    public var playbackSpeed: Float {
        get { selectedSpeed }
        set {
            guard Self.speeds.contains(newValue), newValue != selectedSpeed else { return }
            selectedSpeed = newValue
            if #available(iOS 16.0, *) { player.defaultRate = newValue }
            if player.timeControlStatus != .paused { player.rate = newValue }
            configureSpeedMenu()
        }
    }

    /// 启用系统画中画和内嵌自动进入画中画。宿主需要支持后台音视频播放。
    public var allowsPictureInPicturePlayback = false {
        didSet { if isViewLoaded { configurePictureInPicture() } }
    }

    /// 接收系统画中画生命周期事件，包括用户返回应用时恢复原播放页的请求。
    public weak var pictureInPictureDelegate: (any AVPictureInPictureControllerDelegate)? {
        didSet { pictureInPicture?.delegate = pictureInPictureDelegate }
    }

    private static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]
    private var selectedSpeed: Float = 1
    private let surface = VideoPlaybackSurface()
    private var fullscreenHost: VideoFullscreenHost?
    private var pictureInPicture: AVPictureInPictureController?
    private var playerObservations: [NSKeyValueObservation] = []
    private var itemObservations: [NSKeyValueObservation] = []
    private weak var observedItem: AVPlayerItem?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var hideTask: Task<Void, Never>?
    private var menuOpen = false
    private var ended = false
    private var wasPlayingBeforeScrub = false
    private var scrubbing = false
    private var previewGenerator: AVAssetImageGenerator?
    private var requestedPreviewSecond: Int?
    private var previewGeneration = 0
    private var previewInFlight = false
    private var pendingTarget: Double?
    private var seekGeneration = 0
    private var transitioning = false
    private var requestedFullscreen = false
    private var rotationRequestID: UUID?
    private var pendingRotation: (((any UIViewControllerTransitionCoordinator)?) -> Void)?
    private var latestRequestAnimated = true
    private var lastOrientation: UIInterfaceOrientation = .unknown

    /// 创建一个可作为 UIKit 子控制器嵌入的播放器。初始化不会开始播放。
    public init(player: AVPlayer) {
        self.player = player
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        attachSurface(to: view)
        surface.playerLayer.player = player
        surface.playerLayer.videoGravity = .resizeAspect
        surface.play.addTarget(self, action: #selector(togglePlayback), for: .touchUpInside)
        surface.expand.addTarget(self, action: #selector(toggleFullscreen), for: .touchUpInside)
        surface.pip.addTarget(self, action: #selector(startPictureInPicture), for: .touchUpInside)
        surface.tapped = { [weak self] in
            guard let self else { return }
            setVisible(player.timeControlStatus != .playing || hasAccessibilityFocus || !surface.controlsVisible)
        }
        surface.speed.menuVisibilityChanged = { [weak self] open in
            self?.menuOpen = open
            self?.scheduleHide()
        }
        surface.slider.addTarget(self, action: #selector(beginScrub), for: .editingDidBegin)
        surface.slider.addTarget(self, action: #selector(changeScrub), for: .valueChanged)
        surface.slider.addTarget(self, action: #selector(commitScrub), for: .editingDidEnd)
        surface.slider.addTarget(self, action: #selector(cancelScrub), for: .touchCancel)
        configurePresentation()
        configureSpeedMenu()
        configurePictureInPicture()

        playerObservations = [
            player.observe(\.currentItem) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, self.observedItem !== self.player.currentItem else { return }
                    self.bindCurrentItem()
                }
            },
            player.observe(\.timeControlStatus) { [weak self] _, _ in
                Task { @MainActor in self?.playbackChanged() }
            }
        ]
        bindCurrentItem()
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTimeline() }
        }
        for name in [UIAccessibility.elementFocusedNotification, UIAccessibility.voiceOverStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(accessibilityChanged), name: name, object: nil)
        }
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let scene = view.window?.windowScene { lastOrientation = orientation(of: scene) }
    }

    public override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        observeRotation(with: coordinator)
    }

    private func orientation(of scene: UIWindowScene) -> UIInterfaceOrientation {
        if #available(iOS 26, *) { return scene.effectiveGeometry.interfaceOrientation }
        return scene.interfaceOrientation
    }

    private func observeRotation(with coordinator: any UIViewControllerTransitionCoordinator) {
        if let pendingRotation {
            pendingRotation(coordinator)
        } else if abs(coordinator.targetTransform.b) > 0.9, !transitioning {
            // 使用窗口方向和旋转矩阵识别四分之一圈；分屏调整尺寸不会触发全屏。
            if lastOrientation.isPortrait {
                followDeviceRotation(toFullscreen: true, coordinator: coordinator)
            } else if lastOrientation.isLandscape {
                followDeviceRotation(toFullscreen: false, coordinator: coordinator)
            }
        }
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            guard !context.isCancelled else { return }
            DispatchQueue.main.async { self?.applyWindowOrientation() }
        }
    }

    private func applyWindowOrientation() {
        guard let scene = surface.window?.windowScene else { return }
        let current = orientation(of: scene)
        let previous = lastOrientation
        guard current.isPortrait || current.isLandscape else { return }
        lastOrientation = current
        if previous.isPortrait && current.isLandscape {
            followDeviceRotation(toFullscreen: true, coordinator: nil)
        } else if previous.isLandscape && current.isPortrait {
            followDeviceRotation(toFullscreen: false, coordinator: nil)
        }
    }

    private func followDeviceRotation(toFullscreen fullscreen: Bool, coordinator: (any UIViewControllerTransitionCoordinator)?) {
        guard automaticallyEntersFullscreenOnRotation, !transitioning, fullscreen != isFullscreen,
              let window = surface.window, window.traitCollection.userInterfaceIdiom == .phone,
              window.windowScene?.activationState == .foregroundActive, pictureInPicture?.isPictureInPictureActive != true else { return }
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), !window.reservedRegions(kind: .division).isEmpty { return }
        #endif
        if fullscreen {
            var ancestor: UIViewController? = self
            while let controller = ancestor {
                if controller.presentedViewController != nil { return }
                ancestor = controller.parent
            }
        }
        requestedFullscreen = fullscreen
        latestRequestAnimated = true
        transitionFullscreen(fullscreen, animated: true, rotation: coordinator, followsDevice: true)
    }

    isolated deinit {
        hideTask?.cancel()
        previewGenerator?.cancelAllCGImageGeneration()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    private func bindCurrentItem() {
        endScrubPreview()
        surface.slider.cancelTracking(with: nil)
        itemObservations.removeAll()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        observedItem = player.currentItem
        seekGeneration += 1
        pendingTarget = nil
        scrubbing = false
        ended = false
        if let item = observedItem {
            itemObservations = [
                item.observe(\.status) { [weak self] _, _ in Task { @MainActor in self?.playbackChanged() } },
                item.observe(\.duration) { [weak self] _, _ in Task { @MainActor in self?.refreshTimeline() } },
                item.observe(\.seekableTimeRanges) { [weak self] _, _ in Task { @MainActor in self?.refreshTimeline() } }
            ]
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    guard let self, let item, item === self.player.currentItem else { return }
                    self.ended = true
                    self.playbackChanged()
                }
            }
        }
        playbackChanged()
        setVisible(true)
    }

    private var duration: Double { player.currentItem?.duration.seconds ?? .nan }

    private func playbackChanged() {
        let paused = player.timeControlStatus == .paused
        let symbol = ended ? "arrow.counterclockwise" : (paused ? "play.fill" : "pause.fill")
        surface.play.setImage(UIImage(systemName: symbol), for: .normal)
        updatePlayButtonLabel()
        surface.play.isEnabled = player.currentItem?.status == .readyToPlay
        refreshTimeline()
        if ended || paused { setVisible(true) } else { scheduleHide() }
    }

    private func updatePlayButtonLabel() {
        let key = ended ? "Replay" : (player.timeControlStatus == .paused ? "Play" : "Pause")
        surface.play.accessibilityLabel = surface.localization.text(key)
    }

    private func refreshTimeline() {
        guard observedItem === player.currentItem else { return }
        let total = duration
        let canSeek = total.isFinite && total > 0 && player.currentItem?.seekableTimeRanges.isEmpty == false
        surface.slider.isEnabled = canSeek
        let current = max(0, player.currentTime().seconds)
        let displayed = scrubbing ? Double(surface.slider.value) * total : (pendingTarget ?? current)
        if !scrubbing { surface.slider.value = canSeek ? Float(min(1, displayed / total)) : 0 }
        surface.updateTime(elapsed: displayed, duration: total)
        if scrubbing, canSeek, displayed.isFinite, displayed < Double(Int.max) {
            let second = Int(min(max(0, displayed), max(0, total - 0.01)))
            if second != requestedPreviewSecond {
                requestedPreviewSecond = second
                generateLatestPreview()
            }
        }
        // 宿主也可以直接 seek；移出结尾后恢复正常的播放按钮。
        if ended, pendingTarget == nil, total.isFinite, current < total - 0.15 {
            ended = false
            playbackChanged()
        }
    }

    @objc private func togglePlayback() {
        if ended {
            seek(to: 0, replay: true)
        } else if player.timeControlStatus == .paused {
            player.rate = selectedSpeed
        } else {
            player.pause()
        }
    }

    @objc private func beginScrub() {
        wasPlayingBeforeScrub = player.timeControlStatus != .paused
        scrubbing = true
        surface.showScrubPreview(true)
        if let item = player.currentItem {
            let generator = AVAssetImageGenerator(asset: item.asset)
            generator.appliesPreferredTrackTransform = true
            generator.videoComposition = item.videoComposition
            generator.maximumSize = CGSize(width: 400, height: 400)
            generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 2)
            generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
            previewGenerator = generator
        }
        refreshTimeline()
        scheduleHide()
    }

    // 同时只解码一帧。拖动过程中积累的请求合并为最近一秒，换片和松手使旧回调失效。
    private func generateLatestPreview() {
        guard !previewInFlight, let generator = previewGenerator, let second = requestedPreviewSecond else { return }
        previewInFlight = true
        let time = NSValue(time: CMTime(seconds: Double(second), preferredTimescale: 600))
        let generation = previewGeneration
        generator.generateCGImagesAsynchronously(forTimes: [time]) { [weak self] _, image, _, _, _ in
            Task { @MainActor in
                guard let self, self.previewGeneration == generation else { return }
                self.previewInFlight = false
                self.surface.setPreviewFrame(image)
                if self.requestedPreviewSecond != second { self.generateLatestPreview() }
            }
        }
    }

    private func endScrubPreview() {
        previewGeneration += 1
        previewGenerator?.cancelAllCGImageGeneration()
        previewGenerator = nil
        requestedPreviewSecond = nil
        previewInFlight = false
        surface.showScrubPreview(false)
    }

    @objc private func changeScrub() {
        // VoiceOver 的调节操作只发送 valueChanged，没有触摸开始和结束事件。
        if scrubbing {
            refreshTimeline()
        } else if !surface.slider.isTracking {
            seek(to: Double(surface.slider.value) * duration)
        }
    }

    @objc private func commitScrub() {
        guard scrubbing else { return }
        scrubbing = false
        endScrubPreview()
        // 拖动时视频继续播放；若此时自然播完，定位后恢复用户拖动前的播放意图。
        seek(to: Double(surface.slider.value) * duration, replay: ended && wasPlayingBeforeScrub)
        scheduleHide()
    }

    @objc private func cancelScrub() {
        scrubbing = false
        endScrubPreview()
        refreshTimeline()
        scheduleHide()
    }

    private func seek(to seconds: Double, replay: Bool = false) {
        guard let item = player.currentItem, observedItem === item, seconds.isFinite else { return }
        // 非连续可定位区间内，选择距离目标最近的合法位置。
        let targets = item.seekableTimeRanges.map(\.timeRangeValue).filter { !$0.isEmpty }.map {
            min(max(seconds, $0.start.seconds), $0.end.seconds)
        }
        guard let target = targets.min(by: { abs($0 - seconds) < abs($1 - seconds) }) else { return }
        ended = false
        seekGeneration += 1
        let generation = seekGeneration
        pendingTarget = target
        playbackChanged()
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak item] finished in
            Task { @MainActor in
                guard let self, generation == self.seekGeneration, self.player.currentItem === item else { return }
                self.pendingTarget = nil
                if finished && replay { self.player.rate = self.selectedSpeed }
                self.refreshTimeline()
            }
        }
    }

    private func configureSpeedMenu() {
        let localization = surface.localization
        let label = localization.text("Playback speed")
        let selectedTitle = localization.speedTitle(selectedSpeed)
        surface.speed.setTitle(selectedTitle, for: .normal)
        surface.speed.accessibilityLabel = label
        surface.speed.accessibilityValue = selectedTitle
        surface.speed.menu = UIMenu(title: label, children: Self.speeds.map { value in
            UIAction(title: localization.speedTitle(value), state: value == selectedSpeed ? .on : .off) { [weak self] _ in
                self?.playbackSpeed = value
            }
        })
        surface.setNeedsLayout()
    }

    private func setVisible(_ visible: Bool) {
        surface.setControlsVisible(visible)
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard surface.controlsVisible, !transitioning, !scrubbing, !ended, !menuOpen, !hasAccessibilityFocus,
              player.timeControlStatus == .playing else { return }
        hideTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
            self?.surface.setControlsVisible(false)
        }
    }

    private var hasAccessibilityFocus: Bool {
        guard UIAccessibility.isVoiceOverRunning else { return false }
        let focus = UIAccessibility.focusedElement(using: .notificationVoiceOver)
        let view = (focus as? UIView) ?? (focus as? UIAccessibilityElement)?.accessibilityContainer as? UIView
        return view?.isDescendant(of: surface) == true
    }

    @objc private func accessibilityChanged() {
        if UIAccessibility.isVoiceOverRunning { setVisible(true) } else { scheduleHide() }
    }

    private func configurePictureInPicture() {
        if allowsPictureInPicturePlayback, AVPictureInPictureController.isPictureInPictureSupported() {
            if pictureInPicture == nil { pictureInPicture = AVPictureInPictureController(playerLayer: surface.playerLayer) }
            pictureInPicture?.delegate = pictureInPictureDelegate
            pictureInPicture?.canStartPictureInPictureAutomaticallyFromInline = true
        } else {
            pictureInPicture?.stopPictureInPicture()
            pictureInPicture = nil
        }
        configurePresentation()
    }

    @objc private func startPictureInPicture() {
        if pictureInPicture?.isPictureInPicturePossible == true { pictureInPicture?.startPictureInPicture() }
    }

    private func attachSurface(to host: UIView) {
        host.addSubview(surface)
        surface.frame = host.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    @objc private func toggleFullscreen() { setFullscreen(!isFullscreen, animated: true) }

    /// 在当前窗口进出全屏。转场期间再次调用时，以最后一次请求为准。
    public func setFullscreen(_ fullscreen: Bool, animated: Bool) {
        requestedFullscreen = fullscreen
        latestRequestAnimated = animated
        transitionFullscreen(fullscreen, animated: animated, rotation: nil, followsDevice: false)
    }

    private func transitionFullscreen(_ entering: Bool, animated: Bool,
                                      rotation: (any UIViewControllerTransitionCoordinator)?, followsDevice: Bool) {
        guard !transitioning, entering != isFullscreen, let window = surface.window,
              let scene = window.windowScene, let source = surface.superview else { return }
        let host: VideoFullscreenHost
        var geometry: UIInterfaceOrientationMask?
        if entering {
            guard presentedViewController == nil else { return }
            host = makeFullscreenHost(in: window, scene: scene)
            if followsDevice {
                host.originalOrientation = lastOrientation.isPortrait ? lastOrientation : .portrait
            } else if orientation(of: scene).isPortrait, prefersLandscape(in: window, allowed: host.allowed) {
                host.originalOrientation = orientation(of: scene)
                geometry = host.allowed.intersection(.landscape)
            }
            fullscreenHost = host
        } else {
            guard let existing = fullscreenHost else { return }
            host = existing
            if !followsDevice, let original = host.originalOrientation, orientation(of: scene) != original {
                geometry = .init(rawValue: 1 << original.rawValue)
            }
        }

        transitioning = true
        hideTask?.cancel()
        // 跨层级前转换当前可见矩形。整个转场中画面仍由同一个窗口里的 AVPlayerLayer 播放。
        let start = source.convert(surface.frame, to: window)
        UIView.performWithoutAnimation {
            window.addSubview(surface)
            surface.autoresizingMask = []
            surface.frame = start
            surface.layoutIfNeeded()
        }
        surface.setControlsTransitioning(true, animated: animated)
        let move = { [self] (coordinator: (any UIViewControllerTransitionCoordinator)?) in
            animateSurface(in: window, host: host, entering: entering, animated: animated,
                           rotation: coordinator, followsDevice: followsDevice)
        }

        if let geometry, #available(iOS 16, *) {
            // 几何请求只有失败回调。窗口接受旋转时使用协调器；方向锁定或无旋转通知时仍能完成缩放。
            let token = UUID()
            rotationRequestID = token
            let startMotion = { [weak self] (coordinator: (any UIViewControllerTransitionCoordinator)?) in
                guard let self, rotationRequestID == token else { return }
                rotationRequestID = nil
                pendingRotation = nil
                move(coordinator)
            }
            pendingRotation = startMotion
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: geometry)) { _ in startMotion(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { startMotion(nil) }
        } else {
            move(rotation)
        }
    }

    private func makeFullscreenHost(in window: UIWindow, scene: UIWindowScene) -> VideoFullscreenHost {
        let host = VideoFullscreenHost()
        // 保留详情页参与系统旋转，收回时可直接使用内嵌容器的新位置。
        host.modalPresentationStyle = .overFullScreen
        host.modalPresentationCapturesStatusBarAppearance = true
        host.view.backgroundColor = .clear
        host.view.accessibilityIdentifier = "playback.fullscreen.container"
        host.view.accessibilityViewIsModal = true
        let appMask = UIApplication.shared.supportedInterfaceOrientations(for: window)
        let hostMask = (parent ?? self).supportedInterfaceOrientations.intersection(appMask)
        host.allowed = hostMask.isEmpty ? appMask : hostMask
        host.didClose = { [weak self, weak host] in
            guard let self, let host, fullscreenHost === host else { return }
            let external = !transitioning
            if external { requestedFullscreen = false }
            attachSurface(to: view)
            fullscreenHost = nil
            configurePresentation()
            if external, let original = host.originalOrientation, #available(iOS 16, *) {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .init(rawValue: 1 << original.rawValue))) { _ in }
            }
            finishFullscreenTransition()
        }
        host.willRotate = { [weak self] coordinator in self?.observeRotation(with: coordinator) }
        host.escape = { [weak self] in self?.setFullscreen(false, animated: true) }
        return host
    }

    private func animateSurface(in window: UIWindow, host: VideoFullscreenHost, entering: Bool, animated: Bool,
                                rotation coordinator: (any UIViewControllerTransitionCoordinator)?, followsDevice: Bool) {
        let layout = {
            window.rootViewController?.view.layoutIfNeeded()
            self.surface.fullscreen = entering
            self.surface.frame = entering ? window.bounds : self.view.convert(self.view.bounds, to: window)
            self.surface.layoutIfNeeded()
        }
        let finish = { [self] in
            if entering {
                // 弹层只接管已到位的画面，本身不再叠加淡入或旋转动画。
                guard viewIfLoaded?.window === window, presentedViewController == nil else {
                    fullscreenHost = nil
                    requestedFullscreen = false
                    attachSurface(to: view)
                    configurePresentation()
                    finishFullscreenTransition()
                    return
                }
                present(host, animated: false) { [self] in
                    attachSurface(to: host.view)
                    configurePresentation()
                    finishFullscreenTransition()
                }
            } else {
                attachSurface(to: view)
                host.dismiss(animated: false)
            }
        }
        if let coordinator {
            // 播放器暂在 UIWindow 上，使用能同步容器层级以外视图的协调器接口。
            var accepted = false
            accepted = coordinator.animateAlongsideTransition(in: surface, animation: { _ in layout() }) { context in
                guard accepted else { return }
                if context.isCancelled && followsDevice {
                    self.attachSurface(to: entering ? self.view : host.view)
                    if entering { self.fullscreenHost = nil }
                    self.requestedFullscreen = self.isFullscreen
                    self.configurePresentation()
                    self.finishFullscreenTransition()
                } else {
                    DispatchQueue.main.async { finish() }
                }
            }
            if accepted { return }
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.32, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState],
                           animations: layout) { _ in finish() }
        } else {
            UIView.performWithoutAnimation(layout)
            finish()
        }
    }

    private func prefersLandscape(in window: UIWindow, allowed: UIInterfaceOrientationMask) -> Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), !window.reservedRegions(kind: .division).isEmpty { return false }
        #endif
        let size = player.currentItem?.presentationSize ?? .zero
        return window.traitCollection.userInterfaceIdiom == .phone && window.traitCollection.horizontalSizeClass == .compact
            && size.width > size.height && !allowed.intersection(.landscape).isEmpty
    }

    private func finishFullscreenTransition() {
        transitioning = false
        surface.setControlsTransitioning(false, animated: latestRequestAnimated)
        // 保留用户操作时的控制栏可见性，再从转场结束重新计算自动隐藏时间。
        scheduleHide()
        if requestedFullscreen != isFullscreen {
            setFullscreen(requestedFullscreen, animated: latestRequestAnimated)
        }
    }

    private func configurePresentation() {
        surface.fullscreen = isFullscreen
        surface.expand.setImage(UIImage(systemName: isFullscreen ? "chevron.backward" : "arrow.up.left.and.arrow.down.right"), for: .normal)
        surface.expand.accessibilityLabel = surface.localization.text(isFullscreen ? "Exit fullscreen" : "Enter fullscreen")
        surface.pip.isHidden = !isFullscreen || pictureInPicture == nil
    }
}

private final class VideoFullscreenHost: UIViewController {
    var allowed: UIInterfaceOrientationMask = .all
    var originalOrientation: UIInterfaceOrientation?
    var didClose: (() -> Void)?
    var escape: (() -> Void)?
    var willRotate: ((any UIViewControllerTransitionCoordinator) -> Void)?

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        willRotate?(coordinator)
    }
    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { allowed }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
        if #available(iOS 16, *), let scene = presentingViewController?.view.window?.windowScene {
            if #available(iOS 26, *) { return scene.effectiveGeometry.interfaceOrientation }
            return scene.interfaceOrientation
        }
        guard originalOrientation != nil else { return super.preferredInterfaceOrientationForPresentation }
        return allowed.contains(.landscapeRight) ? .landscapeRight : .landscapeLeft
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { didClose?() }
    }

    override func accessibilityPerformEscape() -> Bool {
        escape?()
        return true
    }
}

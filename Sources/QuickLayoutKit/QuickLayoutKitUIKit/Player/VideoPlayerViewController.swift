import AVKit
import OSLog
import UIKit

/// 在来源窗口内迁移同一画面。业务持有会话，宿主与内嵌容器均为弱引用。
@MainActor
public final class VideoPlayerViewController: UIViewController, InterfaceOrientationPolicyProviding {
    public let session: VideoPlayerSession
    public private(set) var displayMode: PlayerDisplayMode?
    public private(set) var targetFullscreenOrientation: PlayerFullscreenOrientation?
    public private(set) var effectiveFullscreenOrientationPolicy = PlayerFullscreenOrientationPolicy.automatic
    public var currentInterfaceOrientation: UIInterfaceOrientation {
        guard let scene = surface.window?.windowScene else { return .unknown }
        if #available(iOS 26, *) { return scene.effectiveGeometry.interfaceOrientation }
        return scene.interfaceOrientation
    }
    private let policy: (@MainActor (VideoItem, UITraitCollection) -> PlayerFullscreenOrientationPolicy)?
    private var host: UIViewController? {
        if let parent { return parent }
        if let presentingViewController { return presentingViewController }
        if viewIfLoaded?.window?.rootViewController === self { return self }
        return nil
    }
    private var inlineContainer: UIView? { host == nil ? nil : viewIfLoaded }
    private var rebinding = false
    private var fullscreen: FullscreenContainerView?
    private var animator: UIViewPropertyAnimator?
    private var transitionConstraints: [NSLayoutConstraint] = []
    /// 嵌入宿主可在 supportedInterfaceOrientations 中转发此值。离开全屏后恢复宿主策略。
    public private(set) var fullscreenInterfaceOrientations: UIInterfaceOrientationMask?
    public var interfaceOrientationPolicy: UIInterfaceOrientationMask? { fullscreenInterfaceOrientations }
    public override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        fullscreenInterfaceOrientations ?? super.supportedInterfaceOrientations
    }
    private var inlineOrientation: UIInterfaceOrientationMask?
    private var fullscreenWidthClass: UIUserInterfaceSizeClass?
    private var pendingDirection: PlayerFullscreenOrientation?
    private var orientationRequestID = UUID()
    private var orientationTimeout: Task<Void, Never>?
    var requestSceneOrientation: @MainActor (UIWindow, UIInterfaceOrientationMask, @escaping @MainActor () -> Void) -> Void = { window, mask, denied in
        guard let scene = window.windowScene else { denied(); return }
        if #available(iOS 16, *) {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in denied() }
        } else {
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
    private var orientationWaiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
    private var operation = UUID()
    private var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
    private var manualDirection = false
    private var lastWindowDirection: PlayerFullscreenOrientation?
    let surface = VideoPlaybackSurface()
    /// 内嵌时随默认控件显隐的附加视图。未放置按钮的区域应允许触摸穿透。
    public var inlineControlsOverlay: UIView? {
        get { surface.inlineOverlay }
        set { surface.inlineOverlay = newValue }
    }
    private weak var subtitleItem: AVPlayerItem?

    /// 业务在字幕提示开始和结束时设置文本。媒体自带字幕仍由 AVFoundation 渲染。
    public var subtitleText: String? {
        get { subtitleItem === player.currentItem ? surface.subtitle.text : nil }
        set {
            subtitleItem = player.currentItem
            surface.subtitle.text = subtitleItem == nil ? nil : newValue
            surface.setNeedsLayout()
        }
    }

    private var player: AVPlayer { session.player }
    private var duration: Double { session.state.progress.duration?.seconds ?? .nan }
    private var ended: Bool { if case .ended = session.state.playbackState { return true }; return false }
    private var statusTask: Task<Void, Never>?
    private var progressTask: Task<Void, Never>?
    var switchControlRunning = { UIAccessibility.isSwitchControlRunning }
    var reduceMotionEnabled = { UIAccessibility.isReduceMotionEnabled }
    private var hideTask: Task<Void, Never>?
    private(set) var scrubbing = false
    private var previewGenerator: AVAssetImageGenerator?
    private var requestedPreviewSecond: Int?
    private var previewGeneration = 0
    private var previewInFlight = false
    private var observedMedia: AVPlayerItem?
    static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    public var controlsConfiguration = PlayerControlsConfiguration() { didSet { controlsDirty = true; installControlsIfReady() } }
    var controlsDirty = true
    let trackingControls = NSHashTable<UIControl>.weakObjects()
    let customInputs = NSHashTable<UIControl>.weakObjects()
    var installedPlacement: PlayerControlsPlacement?
    weak var activeMenuButton: PlaybackMenuButton?
    weak var panelTrigger: UIView?
    var panel: UIScrollView? { didSet { surface.panel = panel; surface.setNeedsLayout() } }
    public weak var episodeSource: (any VideoEpisodeSource)?
    public var automaticallyPlaysNextEpisode = false { didSet { if !automaticallyPlaysNextEpisode { cancelAutomaticEpisode() } } }
    var episodeResolution: Task<Void, Never>?
    var automaticEpisode = false
    var pendingNext: (() -> Void)?
    private var lastObservedSizeClass: UIUserInterfaceSizeClass?
    private var gap = false
    private var crossed = false
    private var sourceWidthChanged = false
    private var sourceWasWide = false
    private var sceneObservation: NSObjectProtocol?
    private var inputBindings = NSHashTable<UIButton>.weakObjects()

    var boundControls: [UIButton] { inputBindings.allObjects }
    func registerBinding(_ button: UIButton) { inputBindings.add(button) }
    let customMenuBindings = NSMapTable<UIButton, PlayerMenuBinding>.weakToStrongObjects()
    func unbindControls() {
        for button in boundControls { removeControlBinding(from: button) }
        inputBindings.removeAllObjects()
    }

    public var localizationLocale: Locale? {
        didSet {
            surface.localization = VideoPlaybackLocalization(locale: localizationLocale)
            render()
        }
    }

    public init(session: VideoPlayerSession,
                fullscreenOrientationPolicy: (@MainActor (VideoItem, UITraitCollection) -> PlayerFullscreenOrientationPolicy)? = nil) {
        self.session = session
        policy = fullscreenOrientationPolicy
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError() }

    public override func loadView() {
        view = UIView()
        view.backgroundColor = .black
        attach(to: view)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        surface.playerLayer.player = player
        surface.playerLayer.videoGravity = .resizeAspect
        surface.play.addTarget(self, action: #selector(togglePlayback), for: .touchUpInside)
        surface.retry.addTarget(self, action: #selector(retryPlayback), for: .touchUpInside)
        surface.expand.addTarget(self, action: #selector(toggleFullscreen), for: .touchUpInside)
        surface.pip.addTarget(self, action: #selector(startSmallWindow), for: .touchUpInside)
        surface.slider.addTarget(self, action: #selector(beginScrub), for: .editingDidBegin)
        surface.slider.addTarget(self, action: #selector(changeScrub), for: .valueChanged)
        surface.slider.addTarget(self, action: #selector(commitScrub), for: .editingDidEnd)
        surface.slider.addTarget(self, action: #selector(cancelScrub), for: .touchCancel)
        surface.tapped = { [weak self] in
            guard let self else { return }
            setVisible(session.state.intent == .pause || hasAccessibilityFocus || !surface.controlsVisible)
        }
        configureMenuButtons()
        let states = session.states()
        statusTask = Task { [weak self] in
            for await _ in states { self?.render() }
        }
        let progress = session.progressUpdates()
        progressTask = Task { [weak self] in
            for await _ in progress { self?.refreshTimeline() }
        }
        for name in [UIAccessibility.elementFocusedNotification, UIAccessibility.voiceOverStatusDidChangeNotification, UIAccessibility.switchControlStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(accessibilityChanged), name: name, object: nil)
        }
        surface.doubleTapped = { [weak self] forward in self?.skip(seconds: forward ? 10 : -10) }
        surface.longPressed = { [weak self] active in self?.session.setTemporarySpeed(active) }
        surface.gesturesAllowed = { [weak self] in
            guard let self, displayMode == .fullscreen, panel == nil else { return (false, false) }
            return (controlsConfiguration.allowsDoubleTapSeek, controlsConfiguration.allowsLongPressSpeed)
        }
        session.mediaChanged = { [weak self] in self?.syncMediaSurface() }
        session.mediaEnded = { [weak self] in self?.startNextEpisode() }
        session.commandChanged = { [weak self] in self?.cancelAutomaticEpisode() }
        NotificationCenter.default.addObserver(self, selector: #selector(sceneWillDeactivate(_:)), name: UIScene.willDeactivateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sceneDidActivate(_:)), name: UIScene.didActivateNotification, object: nil)
        setupPiP()
    }

    /// 将本控制器作为 host 的子控制器嵌入；view 在全屏播放期间保留页面内的位置。
    public func setInlineContainer(_ container: UIView, in host: UIViewController) {
        guard finishing == nil, host !== self, container !== viewIfLoaded,
              viewIfLoaded.map({ !container.isDescendant(of: $0) }) ?? true else { return }
        if let scene = fullscreen?.window?.windowScene, let next = container.window?.windowScene, next !== scene { return }
        let changesParent = parent !== host
        rebinding = true
        defer { rebinding = false }
        if changesParent {
            if parent != nil {
                willMove(toParent: nil)
                view.removeFromSuperview()
                removeFromParent()
            }
            host.addChild(self)
        }
        if view.superview !== container {
            view.removeFromSuperview()
            view.translatesAutoresizingMaskIntoConstraints = true
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.frame = container.bounds
            container.insertSubview(view, at: 0)
        }
        if changesParent { didMove(toParent: host) }
        bindIfNeeded()
    }

    public override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent != nil { bindIfNeeded() }
        else if !rebinding { clearPresentation(error: VideoPresentationError.hostUnavailable) }
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        bindIfNeeded()
        refreshPiP()
    }

    private func bindIfNeeded() {
        guard finishing == nil, displayMode == nil, host != nil else { return }
        loadViewIfNeeded()
        displayMode = .inline
        if surface.superview !== view { attach(to: view) }
        render()
    }

    public func detach() {
        rebinding = true
        defer { rebinding = false }
        if parent != nil { willMove(toParent: nil) }
        viewIfLoaded?.removeFromSuperview()
        if parent != nil { removeFromParent() }
        clearPresentation(error: CancellationError())
    }

    private func clearPresentation(error: any Error) {
        if pictureInPictureState == .stopping { lostFullscreenHost = true }
        cancelOrientation()
        if !pipBusy { cancelEpisode() }
        dismissPlayerMenus()
        invalidateTransition(error)
        surface.setControlsTransitioning(false, animated: false)
        removeFullscreenHost()
        surface.removeFromSuperview()
        displayMode = nil
        targetFullscreenOrientation = nil
        hideTask?.cancel()
        endScrubPreview()
        refreshPiP()
    }

    private func removeFullscreenHost() {
        let window = fullscreen?.window
        fullscreen?.removeFromSuperview()
        fullscreen = nil
        fullscreenWidthClass = nil
        if let window { restoreInlineOrientation(in: window) }
        fullscreenInterfaceOrientations = nil
        inlineOrientation = nil
    }

    // UIKit 查询填满窗口的最上层模态或窗口根控制器。局部 sheet 沿用下层宿主。
    private func orientationHost(in window: UIWindow) -> UIViewController? {
        var host = window.rootViewController
        var presented = host?.presentedViewController
        while let current = presented, !current.isBeingDismissed {
            if let view = current.viewIfLoaded, view.window === window,
               view.convert(view.bounds, to: window) == window.bounds {
                host = current
            }
            presented = current.presentedViewController
        }
        return host
    }

    private func restoreInlineOrientation(in window: UIWindow) {
        guard fullscreenInterfaceOrientations != nil else { return }
        fullscreenInterfaceOrientations = nil
        invalidateInterfaceOrientationPolicy(in: window)
        if let mask = inlineOrientation {
            // 宿主已限定返回方向时，让场景接受所有方向，由宿主约束当前页面。
            // 空掩码可能保留外屏上一次显式横屏请求，直到场景重建。
            let supported = orientationHost(in: window)?.supportedInterfaceOrientations ?? .all
            let previous = supported.intersection(mask)
            // 换页或换屏后，旧方向可能已超出宿主的新策略。
            requestSceneOrientation(window, previous.isEmpty || previous == supported ? .all : previous) {}
        }
    }

    private func attach(to parent: UIView) {
        parent.insertSubview(surface, at: 0)
        surface.transform = .identity
        updateMenuPresentation(usesSystemMenu: true)
        surface.frame = parent.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    public func enterFullscreen(animated: Bool = true) async throws {
        try await move(toFullscreen: true, animated: animated)
    }

    public func exitFullscreen(animated: Bool = true) async throws {
        try await move(toFullscreen: false, animated: animated)
    }

    private func move(toFullscreen entering: Bool, animated: Bool) async throws {
        try Task.checkCancellation()
        guard !pipBusy else { throw VideoPresentationError.transitionInProgress }
        guard let container = inlineContainer, host != nil else { throw VideoPresentationError.hostUnavailable }
        guard let window = container.window else { throw VideoPresentationError.windowUnavailable }
        let destination: PlayerDisplayMode = entering ? .fullscreen : .inline
        if displayMode == destination { return }
        cancelOrientation()
        let waiting: PlayerDisplayMode = entering ? .enteringFullscreen : .exitingFullscreen
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if displayMode == waiting {
                    waiters[id] = continuation
                    return
                }
                invalidateTransition(CancellationError())
                waiters[id] = continuation
                displayMode = waiting
                beginTransition(entering, in: window, from: container, animated: animated)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.waiters.removeValue(forKey: id)?.resume(throwing: CancellationError()) }
        }
    }

    private func beginTransition(_ entering: Bool, in window: UIWindow, from container: UIView, animated: Bool, restoring: Bool = false) {
        let token = operation
        let frame = surface.convert(surface.bounds, to: window)
        let overlay = fullscreen ?? FullscreenContainerView()
        // Reversing a dismissal can supersede an in-flight return to the inline orientation.
        let reversingExit = entering && fullscreen != nil
        var entryDirection = reversingExit ? targetFullscreenOrientation : nil
        if fullscreen == nil {
            fullscreen = overlay
            // A system menu needs a presenting controller in the button's responder chain.
            // A sheet may only cover part of the window; keep full-window playback in that case.
            var presenter = window.rootViewController
            while let presented = presenter?.presentedViewController { presenter = presented }
            let parent: UIView
            if let view = presenter?.viewIfLoaded, view.window === window,
               view.convert(view.bounds, to: window) == window.bounds {
                parent = view
            } else {
                parent = window
            }
            overlay.frame = window.convert(window.bounds, to: parent)
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.accessibilityViewIsModal = true
            overlay.accessibilityIdentifier = "playback.fullscreen.container"
            parent.addSubview(overlay)
            fullscreenWidthClass = window.traitCollection.horizontalSizeClass
            let target = windowDirection(in: window)
            let size = session.displaySize
            manualDirection = false
            refreshPolicy(in: window)
            let area = window.safeAreaLayoutGuide.layoutFrame.size
            let prefersLandscape = !restoring && window.traitCollection.userInterfaceIdiom == .phone && FullscreenPolicyManager.prefersLandscape(video: size, window: area,
                horizontal: window.traitCollection.horizontalSizeClass, vertical: window.traitCollection.verticalSizeClass)
            if restoring {
                manualDirection = sourceManual && !crossed && !gap
                let followWindow = crossed || gap || (sourceWidthChanged && !sourceManual)
                entryDirection = constrained(followWindow ? target : sourceDirection ?? target)
            } else {
                entryDirection = constrained(prefersLandscape ? .landscape : target)
            }
            targetFullscreenOrientation = target
            overlay.geometryChanged = { [weak self] in self?.layoutFullscreen() }
            overlay.back = { [weak self] in self?.userBack() }
            overlay.toggle = { [weak self] in self?.togglePlayback() }
            overlay.exitFraction = { [weak self] fraction, completed in self?.dragExit(fraction, completed: completed) }

            attach(to: overlay)
            surface.autoresizingMask = []
            surface.frame = overlay.convert(frame, from: window)
            surface.layoutIfNeeded()
        }
        dismissPlayerMenus()
        surface.fullscreen = entering
        session.setTemporarySpeed(false)
        refreshPiP()
        let animate = animated && !reduceMotionEnabled()
        if animate { fadeControlsForTransition() }
        // 系统旋转或 Duo 换屏时，动画终点随同一窗口里的实际容器重新布局。
        let target = entering ? overlay : container
        surface.translatesAutoresizingMaskIntoConstraints = false
        transitionConstraints = [
            surface.leadingAnchor.constraint(equalTo: target.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: target.trailingAnchor),
            surface.topAnchor.constraint(equalTo: target.topAnchor),
            surface.bottomAnchor.constraint(equalTo: target.bottomAnchor)
        ]
        let layout = { [self] in
            overlay.backgroundColor = entering ? .black : .clear
            surface.transform = .identity
            NSLayoutConstraint.activate(transitionConstraints)
            window.layoutIfNeeded()
            surface.layoutIfNeeded()
        }
        let finish = { [weak self] in
            guard let self, operation == token else { return }
            animator = nil
            releaseTransitionConstraints()
            guard let destination = inlineContainer, host != nil, destination.window === window else {
                invalidateTransition(VideoPresentationError.hostUnavailable)
                detach()
                return
            }
            if entering {
                displayMode = .fullscreen
                layoutFullscreen()
                overlay.becomeFirstResponder()
            }
            else {
                attach(to: destination)
                removeFullscreenHost()
                displayMode = .inline
                targetFullscreenOrientation = nil
            }
            render()
            restoreControlsAfterTransition()
            let completed = waiters
            waiters.removeAll()
            for waiter in completed.values { waiter.resume() }
        }
        if let direction = entryDirection,
           direction != windowDirection(in: window) || effectiveFullscreenOrientationPolicy != .automatic || reversingExit {
            requestOrientation(direction, in: window, supersedesRequest: reversingExit)
        } else if entering && !manualDirection {
            followWindowOrientation(in: window)
        } else if !entering {
            restoreInlineOrientation(in: window)
        }
        if animate {
            let animation = UIViewPropertyAnimator(duration: 0.25, curve: .easeInOut, animations: layout)
            animator = animation
            animation.addCompletion { _ in finish() }
            animation.startAnimation()
        } else {
            layout()
            finish()
        }
    }

    private func fadeControlsForTransition() {
        guard !switchControlRunning(), !UIAccessibility.isVoiceOverRunning else { return }
        surface.setControlsTransitioning(true, animated: true)
    }

    private func restoreControlsAfterTransition() {
        setVisible(true)
        surface.setControlsTransitioning(false, animated: false)
        UIAccessibility.post(notification: .layoutChanged, argument: surface.fullscreenFocusTarget)
    }

    private func invalidateTransition(_ error: any Error) {
        operation = UUID()
        if let animator, animator.state == .active {
            animator.stopAnimation(false)
            animator.finishAnimation(at: .current)
        }
        animator = nil
        releaseTransitionConstraints()
        let previous = waiters
        waiters.removeAll()
        for waiter in previous.values { waiter.resume(throwing: error) }
    }

    private func releaseTransitionConstraints() {
        guard !transitionConstraints.isEmpty else { return }
        NSLayoutConstraint.deactivate(transitionConstraints)
        transitionConstraints.removeAll()
        surface.translatesAutoresizingMaskIntoConstraints = true
    }

    private func observeSourceWindow(_ window: UIWindow) {
        guard pipBusy, window.windowScene === sourceScene else { return }
        let category = window.traitCollection.horizontalSizeClass
        if category != .unspecified {
            if let previous = lastObservedSizeClass, previous != .unspecified, previous != category { crossed = true }
            lastObservedSizeClass = category
        } else { gap = true }
        let wide = window.bounds.width > window.bounds.height || category == .regular
        if !sourceWasWide && wide { sourceWidthChanged = true }
        sourceWasWide = wide
        sample += 1
        let scene = window.windowScene?.session.persistentIdentifier ?? ""
        log.debug("handoff=\(self.handoff) scene=\(scene, privacy: .public) sample=\(self.sample) horizontal=\(category.rawValue) size=\(window.bounds.debugDescription, privacy: .public) crossed=\(self.crossed) gap=\(self.gap)")
    }

    func dragExit(_ fraction: CGFloat, completed: Bool?) {
        guard !pipBusy, panel == nil, let overlay = fullscreen, let slot = inlineContainer else { return }
        if displayMode == .fullscreen {
            cancelOrientation()
            displayMode = .exitingFullscreen
            if !reduceMotionEnabled() { fadeControlsForTransition() }
            refreshPiP()
        }
        guard displayMode == .exitingFullscreen, animator == nil else { return }
        if let completed {
            if completed, let window = slot.window {
                beginTransition(false, in: window, from: slot, animated: true)
            }
            else {
                invalidateTransition(CancellationError())
                displayMode = .fullscreen
                layoutFullscreen()
                render()
                restoreControlsAfterTransition()
            }
            return
        }
        guard !reduceMotionEnabled() else { return }
        let target = slot.convert(slot.bounds, to: overlay)
        let scale = 1 - fraction * 0.4
        positionFullscreen(in: overlay)
        surface.transform = surface.transform.scaledBy(x: scale, y: scale)
        surface.center = CGPoint(x: overlay.bounds.midX + (target.midX - overlay.bounds.midX) * fraction,
                                 y: overlay.bounds.midY + (target.midY - overlay.bounds.midY) * fraction)
    }

    public func setFullscreenOrientation(_ orientation: PlayerFullscreenOrientation) async throws {
        try Task.checkCancellation()
        guard displayMode != nil else { throw VideoPresentationError.hostUnavailable }
        guard !pipBusy, displayMode != .enteringFullscreen, displayMode != .exitingFullscreen else {
            throw VideoPresentationError.transitionInProgress
        }
        guard displayMode == .fullscreen else { throw VideoPresentationError.notFullscreen }
        guard constrained(orientation) == orientation else { throw VideoPresentationError.fullscreenOrientationUnsupported }
        guard let window = fullscreen?.window else { throw VideoPresentationError.windowUnavailable }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let supersedesRequest = pendingDirection != nil && pendingDirection != orientation
                if supersedesRequest { cancelOrientation() }
                orientationWaiters[id] = continuation
                manualDirection = true
                if pendingDirection == nil { requestOrientation(orientation, in: window, supersedesRequest: supersedesRequest) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.orientationWaiters.removeValue(forKey: id)?.resume(throwing: CancellationError()) }
        }
    }

    var changingOrientation: Bool { pendingDirection != nil }

    private func followWindowOrientation(in window: UIWindow) {
        // Duo 内屏的两种竖拿姿态分别对应 portrait 和 portraitUpsideDown。
        // 由场景和宿主应用决定可用方向，播放器撤销自己的方向限制。
        fullscreenInterfaceOrientations = .all
        invalidateInterfaceOrientationPolicy(in: window)
        requestSceneOrientation(window, .all) {}
    }

    private func requestOrientation(_ direction: PlayerFullscreenOrientation, in window: UIWindow,
                                    supersedesRequest: Bool = false, adoptingWindowGeometry: Bool = false) {
        if inlineOrientation == nil {
            let source = currentInterfaceOrientation
            inlineOrientation = source == .unknown
                ? (windowDirection(in: window) == .portrait ? .portrait : .landscape)
                : UIInterfaceOrientationMask(rawValue: 1 << source.rawValue)
        }
        let mask = direction.interfaceOrientations
        fullscreenInterfaceOrientations = mask
        pendingDirection = direction
        let token = UUID()
        orientationRequestID = token
        invalidateInterfaceOrientationPolicy(in: window)
        if windowDirection(in: window) == direction {
            // 当前窗口可能恰好同向，仍需让场景采用业务限制，后续转动设备时才会维持方向。
            let sceneOrientation = currentInterfaceOrientation
            let sceneAlreadyMatches = adoptingWindowGeometry && sceneOrientation != .unknown
                && mask.contains(UIInterfaceOrientationMask(rawValue: 1 << sceneOrientation.rawValue))
                && orientationHost(in: window)?.supportedInterfaceOrientations == mask
            // 合屏时 UIKit 可能已经按宿主的限制选定左横屏。再请求两个横向会触发第二次旋转。
            if supersedesRequest || (effectiveFullscreenOrientationPolicy != .automatic && !sceneAlreadyMatches) {
                requestSceneOrientation(window, mask) {}
            }
            targetFullscreenOrientation = direction
            finishOrientation()
            return
        }
        let denied: @MainActor @Sendable () -> Void = { [weak self, weak window] in
            guard let self, let window, orientationRequestID == token, pendingDirection != nil else { return }
            let actual = windowDirection(in: window)
            targetFullscreenOrientation = actual
            manualDirection = false
            finishOrientation(VideoPresentationError.fullscreenOrientationUnsupported)
            if effectiveFullscreenOrientationPolicy == .automatic {
                followWindowOrientation(in: window)
            } else {
                fullscreenInterfaceOrientations = actual.interfaceOrientations
                invalidateInterfaceOrientationPolicy(in: window)
            }
        }
        // UIKit reports denial, but has no success callback. Window layout confirms success.
        // A scene that never submits new geometry must also release concurrent API callers.
        orientationTimeout = Task { @MainActor [weak self, weak window] in
            do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            guard let self, orientationRequestID == token else { return }
            guard let window, fullscreen?.window === window else {
                finishOrientation(VideoPresentationError.windowUnavailable)
                return
            }
            if windowDirection(in: window) == direction { layoutFullscreen() } else { denied() }
        }
        refreshPiP()
        requestSceneOrientation(window, mask, denied)
    }

    private func finishOrientation(_ error: (any Error)? = nil) {
        pendingDirection = nil
        orientationTimeout?.cancel()
        orientationTimeout = nil
        let completed = orientationWaiters
        orientationWaiters.removeAll()
        for waiter in completed.values {
            if let error { waiter.resume(throwing: error) } else { waiter.resume() }
        }
        refreshPiP()
    }

    private func cancelOrientation() {
        guard pendingDirection != nil || !orientationWaiters.isEmpty else { return }
        finishOrientation(CancellationError())
    }

    private func windowDirection(in window: UIWindow) -> PlayerFullscreenOrientation {
        if window.bounds.width == window.bounds.height {
            if currentInterfaceOrientation.isLandscape { return .landscape }
            if currentInterfaceOrientation.isPortrait { return .portrait }
            return lastWindowDirection ?? .portrait
        }
        let direction: PlayerFullscreenOrientation = window.bounds.width > window.bounds.height ? .landscape : .portrait
        lastWindowDirection = direction
        return direction
    }

    private func refreshPolicy(in window: UIWindow) {
        effectiveFullscreenOrientationPolicy = session.state.item.flatMap { policy?($0, window.traitCollection) } ?? .automatic
    }

    private func constrained(_ direction: PlayerFullscreenOrientation) -> PlayerFullscreenOrientation {
        switch effectiveFullscreenOrientationPolicy {
        case .automatic: direction
        case .landscapeOnly: .landscape
        case .portraitOnly: .portrait
        }
    }

    private func layoutFullscreen() {
        guard displayMode == .fullscreen, let overlay = fullscreen, let window = overlay.window else { return }
        observeSourceWindow(window)
        let direction = windowDirection(in: window)
        targetFullscreenOrientation = direction
        let previous = effectiveFullscreenOrientationPolicy
        refreshPolicy(in: window)
        positionFullscreen(in: overlay)
        let widthClass = window.traitCollection.horizontalSizeClass
        let crossedWidth = fullscreenWidthClass != widthClass && widthClass != .unspecified
        if widthClass != .unspecified { fullscreenWidthClass = widthClass }
        let reachedDirection = pendingDirection == direction
        if reachedDirection { finishOrientation() }
        if previous != effectiveFullscreenOrientationPolicy || (crossedWidth && !reachedDirection) {
            cancelOrientation()
            manualDirection = false
            if effectiveFullscreenOrientationPolicy == .automatic {
                followWindowOrientation(in: window)
            } else {
                requestOrientation(constrained(direction), in: window, adoptingWindowGeometry: true)
            }
        }
    }

    private func positionFullscreen(in overlay: UIView) {
        surface.transform = .identity
        surface.frame = overlay.bounds
        updateMenuPresentation(usesSystemMenu: !(overlay.superview is UIWindow))
    }

    @objc private func toggleFullscreen() {
        let exiting = displayMode == .fullscreen || displayMode == .exitingFullscreen
        Task { try? await move(toFullscreen: !exiting, animated: true) }
    }

    @objc private func togglePlayback() {
        let state = session.state
        switch state.playbackState {
        case .ended: session.play()
        case .failed:
            retryPlayback()
        default:
            if state.intent == .pause { session.play() } else { session.pause() }
        }
    }

    @objc private func retryPlayback() {
        let state = session.state
        guard case .failed = state.playbackState, let item = state.item else { return }
        session.load(item, startAt: state.progress.position, autoplay: true)
    }

    private func syncMediaSurface() {
        if observedMedia !== player.currentItem {
            observedMedia = player.currentItem
            if subtitleItem !== observedMedia || observedMedia == nil { subtitleText = nil }
            scrubbing = false
            surface.slider.cancelTracking(with: nil)
            endScrubPreview()
            surface.bindFirstFrame(to: player.currentItem)
        }
    }

    private func render() {
        syncMediaSurface()
        let snapshot = session.state
        var label = snapshot.intent == .play ? "Pause" : "Play"
        var symbol = snapshot.intent == .play ? "pause.fill" : "play.fill"
        let failed: Bool
        switch snapshot.playbackState {
        case .ended:
            label = "Replay"
            symbol = "arrow.counterclockwise"
            failed = false
        case .failed:
            label = "Retry"
            symbol = "arrow.clockwise"
            failed = true
        default: failed = false
        }
        surface.setPlaybackFailed(failed)
        surface.play.setImage(UIImage(systemName: symbol), for: .normal)
        surface.play.isEnabled = snapshot.item != nil
        surface.play.accessibilityLabel = surface.localization.text(label)
        let full = displayMode == .fullscreen || displayMode == .enteringFullscreen
        surface.fullscreen = full
        surface.expand.setImage(UIImage(systemName: full ? "chevron.backward" : "arrow.up.left.and.arrow.down.right"), for: .normal)
        surface.expand.accessibilityLabel = surface.localization.text(full ? "Exit fullscreen" : "Enter fullscreen")
        installControlsIfReady()
        surface.updateCustomControls(using: self)
        updateSpeedButton()
        refreshTimeline()
        layoutFullscreen()
        refreshPiP()
        if snapshot.effectiveRate == 0 { setVisible(true) } else { scheduleHide() }
    }

    private func refreshTimeline() {
        let total = duration
        surface.slider.isEnabled = total.isFinite && total > 0 && player.currentItem?.status == .readyToPlay
        let current = session.state.progress.position.seconds
        let displayed = scrubbing ? Double(surface.slider.value) * total : current
        if !scrubbing { surface.slider.value = surface.slider.isEnabled ? Float(min(1, displayed / total)) : 0 }
        surface.updateTime(elapsed: displayed, duration: total)
        if scrubbing, displayed.isFinite, displayed >= 0, displayed < Double(Int.max) {
            let second = Int(min(displayed, max(0, total - 0.01)))
            if requestedPreviewSecond != second {
                requestedPreviewSecond = second
                generateLatestPreview()
            }
        }
    }

    private func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        session.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }
    @objc private func beginScrub() {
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
        installControlsIfReady()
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
        seek(to: Double(surface.slider.value) * duration)
        scheduleHide()
    }

    @objc private func cancelScrub() {
        scrubbing = false
        endScrubPreview()
        refreshTimeline()
        scheduleHide()
    }

    private func updateSpeedButton() {
        let localization = surface.localization
        let label = localization.text("Playback speed")
        let selectedTitle = localization.speedTitle(session.preferredRate)
        surface.speed.setTitle(selectedTitle, for: .normal)
        surface.speed.accessibilityLabel = label
        surface.speed.accessibilityValue = selectedTitle
        surface.setNeedsLayout()
    }

    func setVisible(_ visible: Bool) {
        surface.setControlsVisible(visible || switchControlRunning())
        scheduleHide()
    }

    func scheduleHide() {
        hideTask?.cancel()
        guard !switchControlRunning(), trackingControls.allObjects.isEmpty, surface.controlsVisible, displayMode == .inline || displayMode == .fullscreen, !scrubbing, !ended, panel == nil, activeMenuButton == nil, !hasAccessibilityFocus,
              player.timeControlStatus == .playing else { return }
        hideTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
            guard let self, !switchControlRunning() else { return }
            if visibleCustomMenu != nil { scheduleHide(); return }
            surface.setControlsVisible(false)
        }
    }

    private var hasAccessibilityFocus: Bool {
        guard UIAccessibility.isVoiceOverRunning else { return false }
        let focus = UIAccessibility.focusedElement(using: .notificationVoiceOver)
        let view = (focus as? UIView) ?? (focus as? UIAccessibilityElement)?.accessibilityContainer as? UIView
        return view?.isDescendant(of: surface) == true
    }

    @objc private func accessibilityChanged() {
        if switchControlRunning() || UIAccessibility.isVoiceOverRunning {
            surface.setControlsTransitioning(false, animated: false)
            setVisible(true)
        } else { scheduleHide() }
    }


    public var allowsPictureInPicturePlayback = true { didSet { updatePiPSource() } }
    private var sceneDeactivated = false

    @objc private func sceneWillDeactivate(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene, scene === surface.window?.windowScene else { return }
        sceneDeactivated = true
        updatePiPSource()
    }

    @objc private func sceneDidActivate(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene, scene === surface.window?.windowScene else { return }
        sceneDeactivated = false
        updatePiPSource()
    }

    private func updatePiPSource() {
        if !pipBusy { pip?.setSourceEnabled(allowsPictureInPicturePlayback && !sceneDeactivated) }
        refreshPiP()
    }
    public weak var pictureInPictureDelegate: (any VideoPlayerPictureInPictureDelegate)?
    public private(set) var pictureInPictureState = VideoPictureInPictureState.unavailable
    private let pipUpdates = PlayerUpdates<VideoPictureInPictureState>()
    var makePiPDriver: (AVPlayerLayer) -> (any PlayerPiPDriver)? = { SystemPlayerPiPDriver(layer: $0) }
    private var pip: (any PlayerPiPDriver)?
    private var handoff = UUID()
    private var sentWillStart = false
    private var sentWillStop = false
    private var windowProbe: PlayerWindowProbe?
    private var sample = 0
    private let log = Logger(subsystem: "QuickLayoutKit", category: "PlayerPiP")
    private weak var sourceScene: UIWindowScene?
    private var sourceWasFullscreen = false
    private var lostFullscreenHost = false
    private var sourceDirection: PlayerFullscreenOrientation?
    private var sourceManual = false
    private var startWaiters: [CheckedContinuation<Void, any Error>] = []
    private var stopWaiters: [CheckedContinuation<Void, any Error>] = []
    private var restoreCallbacks: [(Bool) -> Void] = []
    private var recovery: Task<Void, Never>?
    private var returned: Bool?
    private var stopped = false
    private var finishing: VideoPlaybackSnapshot?
    private var finishWaiters: [CheckedContinuation<VideoPlaybackSnapshot, Never>] = []
    private var finished = false
    var pipBusy: Bool {
        [.starting, .active, .stopping].contains(pictureInPictureState)
    }

    private func setupPiP() {
        pip = makePiPDriver(surface.playerLayer)
        pip?.availabilityChanged = { [weak self] in self?.refreshPiP() }
        updatePiPSource()
    }

    private func renewPiPDriver() {
        // A late callback from the old system controller must retain its old handoff identity.
        pip?.availabilityChanged = nil
        pip = nil
        setupPiP()
    }

    private func updatePiP(_ state: VideoPictureInPictureState) {
        surface.pip.isHidden = state == .disabled || state == .unsupported
        surface.pip.isEnabled = state == .ready
        guard state != pictureInPictureState else { return }
        pictureInPictureState = state
        pipUpdates.send(state)
        surface.updateCustomControls(using: self)
    }

    private func refreshPiP() {
        guard !pipBusy else { return }
        if pip == nil { updatePiP(.unsupported) }
        else if !allowsPictureInPicturePlayback { updatePiP(.disabled) }
        else if !sceneDeactivated && pip?.possible == true && !changingOrientation && surface.window != nil &&
                    (displayMode == .inline || displayMode == .fullscreen) { updatePiP(.ready) }
        else { updatePiP(.unavailable) }
    }

    public func pictureInPictureStates() -> AsyncStream<VideoPictureInPictureState> {
        pipUpdates.stream(initial: pictureInPictureState)
    }

    @objc private func startSmallWindow() { Task { try? await startPictureInPicture() } }

    public func startPictureInPicture() async throws {
        if pictureInPictureState == .active { return }
        if pictureInPictureState == .starting {
            return try await withCheckedThrowingContinuation { startWaiters.append($0) }
        }
        guard pictureInPictureState != .stopping, !changingOrientation, displayMode != .enteringFullscreen, displayMode != .exitingFullscreen else {
            throw VideoPresentationError.transitionInProgress
        }
        refreshPiP()
        guard finishing == nil, pictureInPictureState == .ready, let pip else { throw VideoPresentationError.pictureInPictureUnavailable }
        sourceScene = surface.window?.windowScene
        sourceWasFullscreen = displayMode == .fullscreen
        lostFullscreenHost = false
        sourceDirection = targetFullscreenOrientation
        sourceManual = manualDirection
        gap = false
        crossed = false
        sourceWidthChanged = false
        sourceWasWide = surface.window.map { $0.bounds.width > $0.bounds.height || $0.traitCollection.horizontalSizeClass == .regular } ?? false
        lastObservedSizeClass = surface.window?.traitCollection.horizontalSizeClass
        if let sceneObservation { NotificationCenter.default.removeObserver(sceneObservation) }
        sceneObservation = NotificationCenter.default.addObserver(forName: UIScene.didEnterBackgroundNotification, object: sourceScene, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.gap = true }
        }
        handoff = UUID()
        let token = handoff
        pip.event = { [weak self] event in
            guard let self, self.handoff == token, self.pipBusy else {
                if case let .restore(reply) = event { reply(false) }
                return
            }
            self.handlePiP(event)
        }
        stopped = false
        sentWillStart = false
        sentWillStop = false
        returned = nil
        updatePiP(.starting)
        if let window = surface.window {
            let probe = PlayerWindowProbe(frame: window.bounds)
            probe.isUserInteractionEnabled = false
            probe.accessibilityElementsHidden = true
            probe.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            probe.changed = { [weak self, weak window] in
                if let window { self?.observeSourceWindow(window) }
            }
            probe.observationInterrupted = { [weak self] in self?.gap = true }
            window.insertSubview(probe, at: 0)
            windowProbe = probe
            sample = 0
            observeSourceWindow(window)
        }
        try await withCheckedThrowingContinuation {
            startWaiters.append($0)
            pip.startPictureInPicture()
        }
    }

    private var visibleContainer: UIView? {
        guard let host, let container = inlineContainer, let scene = sourceScene, let window = container.window,
              window.windowScene === scene, !window.isHidden, host.viewIfLoaded?.window === window,
              container.isDescendant(of: host.view), !container.bounds.isEmpty else { return nil }
        var parent: UIViewController? = host
        while let current = parent {
            if current.presentedViewController != nil || current.isBeingDismissed { return nil }
            if let nav = current.parent as? UINavigationController, nav.visibleViewController !== current { return nil }
            if let tabs = current.parent as? UITabBarController, tabs.selectedViewController !== current { return nil }
            parent = current.parent
        }
        if sourceWasFullscreen, let fullscreen, displayMode == .fullscreen,
           fullscreen.window === window, surface.superview === fullscreen,
           !fullscreen.isHidden, fullscreen.alpha > 0.01, fullscreen.isUserInteractionEnabled,
           !fullscreen.bounds.isEmpty { return container }
        var visible = container.convert(container.bounds, to: window).intersection(window.bounds)
        var view: UIView? = container
        while let current = view {
            if current.isHidden || current.alpha < 0.01 || !current.isUserInteractionEnabled { return nil }
            if current.clipsToBounds { visible = visible.intersection(current.convert(current.bounds, to: window)) }
            guard !visible.isEmpty else { return nil }
            view = current.superview
        }
        return container
    }

    public func stopPictureInPicture() async throws {
        if pictureInPictureState == .starting { throw VideoPresentationError.transitionInProgress }
        guard pipBusy else { return }
        if pictureInPictureState == .stopping {
            return try await withCheckedThrowingContinuation { stopWaiters.append($0) }
        }
        guard visibleContainer != nil else { throw VideoPresentationError.hostUnavailable }
        updatePiP(.stopping)
        try await withCheckedThrowingContinuation {
            stopWaiters.append($0)
            requestRestore()
            pip?.stopPictureInPicture()
        }
    }

    private func requestRestore() {
        guard recovery == nil, returned == nil else { return }
        recovery = Task { [weak self] in
            guard let self else { return }
            var ready = visibleContainer != nil
            if !ready, let scene = sourceScene {
                ready = await pictureInPictureDelegate?.videoPlayer(self, restoreHostForPictureInPictureStopIn: scene) == true
            }
            guard !Task.isCancelled else { return }
            if let destination = visibleContainer, ready || lostFullscreenHost {
                destination.window?.layoutIfNeeded()
                // A replacement host may only offer an inline destination.
                let restoreFullscreen = sourceWasFullscreen && !lostFullscreenHost
                if restoreFullscreen, fullscreen == nil, let window = destination.window {
                    displayMode = .enteringFullscreen
                    observeSourceWindow(window)
                    beginTransition(true, in: window, from: destination, animated: false, restoring: true)
                }
                if restoreFullscreen, let window = destination.window, displayMode == .fullscreen {
                    observeSourceWindow(window)
                    if effectiveFullscreenOrientationPolicy == .automatic && (crossed || gap || (sourceWidthChanged && !sourceManual)) {
                        manualDirection = false
                        followWindowOrientation(in: window)
                    }
                }
                layoutFullscreen()
                destination.window?.layoutIfNeeded()
                ready = visibleContainer === destination && surface.window?.windowScene === sourceScene
                let reason = effectiveFullscreenOrientationPolicy != .automatic ? "policy" : crossed ? "crossed" : gap ? "gap" : sourceManual ? "manual" : "window/default"
                log.debug("handoff=\(self.handoff) restore=\(reason, privacy: .public) final=\(String(describing: self.targetFullscreenOrientation), privacy: .public) ready=\(ready)")
            } else { ready = false }
            returned = ready
            recovery = nil
            let completions = restoreCallbacks
            restoreCallbacks.removeAll()
            for completion in completions { completion(ready) }
            settleStop()
        }
    }

    private func endObservation() {
        if let sceneObservation { NotificationCenter.default.removeObserver(sceneObservation) }
        sceneObservation = nil
        windowProbe?.observationInterrupted = nil
        windowProbe?.removeFromSuperview()
        windowProbe = nil
    }

    private func settleStop() {
        guard stopped, recovery == nil else { return }
        if finishing != nil { completeViewing(); return }
        session.acceptsSystemControls = false
        let success = returned == true
        if !success { cancelAutomaticEpisode() }
        let next = pendingNext
        pendingNext = nil
        let waiters = stopWaiters
        stopWaiters.removeAll()
        if !success { session.pause() }
        endObservation()
        sourceScene = nil
        updatePiP(.unavailable)
        renewPiPDriver()
        if success { next?() }
        for waiter in waiters {
            if success { waiter.resume() } else { waiter.resume(throwing: VideoPresentationError.hostUnavailable) }
        }
    }

    public func finishViewing() async -> VideoPlaybackSnapshot {
        if let finishing {
            if finished { return finishing }
            return await withCheckedContinuation { finishWaiters.append($0) }
        }
        finishing = session.state
        cancelEpisode()
        cancelOrientation()
        session.pause()
        recovery?.cancel()
        recovery = nil
        let completions = restoreCallbacks
        restoreCallbacks.removeAll()
        for completion in completions { completion(false) }
        let pending = startWaiters + stopWaiters
        startWaiters.removeAll()
        stopWaiters.removeAll()
        for waiter in pending { waiter.resume(throwing: CancellationError()) }
        invalidateTransition(CancellationError())
        return await withCheckedContinuation {
            finishWaiters.append($0)
            if pictureInPictureState == .active {
                updatePiP(.stopping)
                pip?.stopPictureInPicture()
            } else if !pipBusy || stopped { completeViewing() }
        }
    }

    private func completeViewing() {
        guard let finishing, !finished else { return }
        finished = true
        detach()
        session.stop()
        endObservation()
        pip?.event = nil
        pip = nil
        surface.playerLayer.player = nil
        updatePiP(.unavailable)
        let waiters = finishWaiters
        finishWaiters.removeAll()
        for waiter in waiters { waiter.resume(returning: finishing) }
    }

    isolated deinit {
        statusTask?.cancel()
        progressTask?.cancel()
        hideTask?.cancel()
        recovery?.cancel()
        episodeResolution?.cancel()
        endObservation()
        cancelOrientation()
        invalidateTransition(CancellationError())
        removeFullscreenHost()
        surface.removeFromSuperview()
        previewGenerator?.cancelAllCGImageGeneration()
    }
}

extension VideoPlayerViewController {
    private func handlePiP(_ event: PlayerPiPEvent) {
        switch event {
        case .willStart:
            guard pictureInPictureState == .starting, !sentWillStart else { return }
            sentWillStart = true
            pictureInPictureDelegate?.videoPlayerWillStartPictureInPicture(self)
        case .didStart:
            guard pictureInPictureState == .starting else { return }
            session.acceptsSystemControls = true
            updatePiP(.active)
            let waiters = startWaiters
            startWaiters.removeAll()
            pictureInPictureDelegate?.videoPlayerDidStartPictureInPicture(self)
            for waiter in waiters { waiter.resume() }
            if finishing != nil {
                updatePiP(.stopping)
                pip?.stopPictureInPicture()
            }
        case let .failed(error):
            guard pictureInPictureState == .starting else { return }
            let waiters = startWaiters
            startWaiters.removeAll()
            endObservation()
            updatePiP(.unavailable)
            if finishing == nil { renewPiPDriver() }
            pictureInPictureDelegate?.videoPlayer(self, failedToStartPictureInPictureWithError: error)
            for waiter in waiters { waiter.resume(throwing: error) }
            if finishing != nil { completeViewing() }
        case .willStop:
            guard !sentWillStop, !stopped else { return }
            sentWillStop = true
            updatePiP(.stopping)
            pictureInPictureDelegate?.videoPlayerWillStopPictureInPicture(self)
        case let .restore(reply):
            guard finishing == nil else { reply(false); return }
            updatePiP(.stopping)
            if let returned { reply(returned); return }
            restoreCallbacks.append(reply)
            requestRestore()
        case .didStop:
            guard !stopped else { return }
            stopped = true
            updatePiP(.stopping)
            pictureInPictureDelegate?.videoPlayerDidStopPictureInPicture(self)
            settleStop()
        }
    }
}

private final class PlayerWindowProbe: UIView {
    var observationInterrupted: (() -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { observationInterrupted?() }
    }
    var changed: (() -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        changed?()
    }
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        changed?()
    }
}

private final class FullscreenContainerView: UIView {
    var geometryChanged: (() -> Void)?
    var back: (() -> Void)?
    var toggle: (() -> Void)?
    var exitFraction: ((CGFloat, Bool?) -> Void)?

    private lazy var edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(pan(_:)))

    override init(frame: CGRect) {
        super.init(frame: frame)
        edge.edges = .left
        addGestureRecognizer(edge)
        backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func pan(_ gesture: UIScreenEdgePanGestureRecognizer) {
        let sign: CGFloat = edge.edges == .right ? -1 : 1
        let amount = max(0, min(1, sign * gesture.translation(in: self).x / max(1, bounds.width)))
        switch gesture.state {
        case .began, .changed: exitFraction?(amount, nil)
        case .ended: exitFraction?(amount, amount > 0.33 || sign * gesture.velocity(in: self).x > 550)
        case .cancelled, .failed: exitFraction?(amount, false)
        default: break
        }
    }
    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escape)),
         UIKeyCommand(input: " ", modifierFlags: [], action: #selector(space))]
    }
    @objc private func escape() { back?() }
    @objc private func space() { toggle?() }
    override func layoutSubviews() {
        super.layoutSubviews()
        edge.edges = effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
        geometryChanged?()
    }
    override func accessibilityPerformEscape() -> Bool {
        back?()
        return true
    }
}

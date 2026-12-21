import AVFoundation
import UIKit

struct VideoPlaybackLocalization {
    let locale: Locale
    private let bundle: Bundle

    init(locale: Locale? = nil) {
        #if SWIFT_PACKAGE
        let resources = Bundle.module
        #else
        let resources = Bundle.main
        #endif
        self.locale = locale ?? .current
        if let locale,
           let language = Bundle.preferredLocalizations(from: resources.localizations, forPreferences: [locale.identifier]).first,
           let path = resources.path(forResource: language, ofType: "lproj"),
           let localized = Bundle(path: path) {
            bundle = localized
        } else {
            bundle = resources
        }
    }

    func text(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: nil, table: "VideoPlayback")
    }

    func speedTitle(_ speed: Float) -> String {
        String(format: text("playback.speed.format"), locale: locale, speed.formatted(.number.locale(locale)))
    }
}

/// 在视图的局部坐标系中，为画面和控制栏分别选取连续的可用区域。
struct VideoPlaybackRegions: Equatable {
    let picture: CGRect
    let controls: CGRect

    /// 上下折叠时控制栏在独立下区内居中；其他姿态沿可用区底边放置。
    func controlRow(in safeBounds: CGRect, height: CGFloat) -> CGRect {
        let area = controls.intersection(safeBounds)
        guard !area.isEmpty else { return .zero }
        let width = min(900, max(0, area.width - 16))
        let y = controls.minY > picture.minY ? area.midY - height / 2 : area.maxY - height
        return CGRect(x: area.midX - width / 2, y: y, width: width, height: height)
    }

    init(bounds: CGRect, divisions: [CGRect], rightToLeft: Bool) {
        for division in divisions {
            let cut = bounds.intersection(division)
            guard !cut.isEmpty else { continue }
            if cut.width >= bounds.width - 1, cut.minY > bounds.minY, cut.maxY < bounds.maxY {
                picture = bounds.divided(atDistance: cut.minY - bounds.minY, from: .minYEdge).slice
                controls = bounds.divided(atDistance: bounds.maxY - cut.maxY, from: .maxYEdge).slice
                return
            }
            if cut.height >= bounds.height - 1, cut.minX > bounds.minX, cut.maxX < bounds.maxX {
                picture = rightToLeft
                    ? bounds.divided(atDistance: bounds.maxX - cut.maxX, from: .maxXEdge).slice
                    : bounds.divided(atDistance: cut.minX - bounds.minX, from: .minXEdge).slice
                controls = picture
                return
            }
        }
        picture = bounds
        controls = bounds
    }
}

private final class VideoCanvas: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

final class PlaybackMenuButton: UIButton {
    var menuVisibilityChanged: ((Bool) -> Void)?

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        menuVisibilityChanged?(true)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willEndFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        menuVisibilityChanged?(false)
    }
}

final class VideoPlaybackSurface: UIView, UIGestureRecognizerDelegate {
    let subtitle = UILabel()
    weak var panel: UIScrollView?
    private let canvas = VideoCanvas()
    var playerLayer: AVPlayerLayer { canvas.playerLayer }
    let play = UIButton(type: .system)
    let expand = UIButton(type: .system)
    let speed = PlaybackMenuButton(type: .system)
    let pip = UIButton(type: .system)
    let more = PlaybackMenuButton(type: .system)
    private let overlayHost = PlayerOverlayHost()
    private var replacements: [PlayerControlPart: UIView] = [:]
    private let cover = UIView()
    private let failureStack = UIStackView()
    private let failureMessage = UILabel()
    let retry = UIButton(type: .system)
    private let loading = UIActivityIndicatorView(style: .medium)
    private var firstFrameObservation: NSKeyValueObservation?
    private var firstItemObservation: NSKeyValueObservation?
    private var rectObservation: NSKeyValueObservation?
    private var hasShownFrame = false
    let slider = QuickLayoutSlider()
    private static let unknownTime = "--:-- / --:--"
    private let time = UILabel()
    private let preview = UIView()
    private let thumbnail = UIImageView()
    private let chapters = UIStackView()
    private let chapterTitles = [UILabel(), UILabel(), UILabel()]
    private let previewTime = UILabel()
    private let scrubHint = UILabel()
    var localization = VideoPlaybackLocalization() {
        didSet { updateLocalizedControls() }
    }
    private let controls = UIView()
    private let shade = CAGradientLayer()
    var inlineOverlay: UIView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let inlineOverlay { controls.addSubview(inlineOverlay) }
            setNeedsLayout()
        }
    }
    var doubleTapped: ((Bool) -> Void)?
    var longPressed: ((Bool) -> Void)?
    var gesturesAllowed: (() -> (Bool, Bool))?
    var tapped: (() -> Void)?
    var fullscreen = false { didSet { setNeedsLayout() } }
    private(set) var controlsVisible = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        addSubview(canvas)
        rectObservation = playerLayer.observe(\.videoRect) { [weak self] _, _ in
            Task { @MainActor in self?.setNeedsLayout() }
        }
        cover.backgroundColor = .black
        cover.isUserInteractionEnabled = false
        cover.addSubview(loading)
        loading.color = .white
        addSubview(cover)
        subtitle.numberOfLines = 0
        subtitle.textAlignment = .center
        subtitle.textColor = .white
        subtitle.backgroundColor = UIColor(white: 0.1, alpha: 0.94)
        subtitle.font = .preferredFont(forTextStyle: .body)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.accessibilityIdentifier = "playback.subtitle"
        subtitle.isUserInteractionEnabled = false
        addSubview(subtitle)
        addSubview(controls)
        controls.layer.addSublayer(shade)
        shade.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.78).cgColor]
        for control in [play, expand, speed, pip, more, slider, time] { controls.addSubview(control) }
        controls.addSubview(overlayHost)
        overlayHost.isHidden = true
        more.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
        more.accessibilityIdentifier = "playback.more"
        loading.accessibilityIdentifier = "playback.loading"
        failureStack.axis = .vertical
        failureStack.alignment = .center
        failureStack.isHidden = true
        failureMessage.font = .preferredFont(forTextStyle: .body)
        failureMessage.adjustsFontForContentSizeCategory = true
        failureMessage.textColor = .white
        failureMessage.textAlignment = .center
        failureMessage.numberOfLines = 0
        failureMessage.accessibilityIdentifier = "playback.failure"
        retry.accessibilityIdentifier = "playback.retry"
        retry.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        retry.titleLabel?.adjustsFontForContentSizeCategory = true
        failureStack.addArrangedSubview(failureMessage)
        failureStack.addArrangedSubview(retry)
        retry.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        retry.widthAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true
        controls.addSubview(failureStack)
        controls.tintColor = .white
        for button in [play, expand, speed, pip, more] {
            button.tintColor = .white
            button.setPreferredSymbolConfiguration(.init(pointSize: 19, weight: .semibold), forImageIn: .normal)
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowOpacity = 0.7
            button.layer.shadowRadius = 2
            button.layer.shadowOffset = .zero
        }
        time.accessibilityIdentifier = "playback.time"
        time.isAccessibilityElement = false // 由进度条统一朗读，避免重复读出占位符。
        time.textColor = .white
        time.adjustsFontForContentSizeCategory = true
        time.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .monospacedDigitSystemFont(ofSize: 13, weight: .medium))
        speed.titleLabel?.font = .preferredFont(forTextStyle: .callout)
        speed.titleLabel?.adjustsFontForContentSizeCategory = true
        pip.setImage(UIImage(systemName: "pip.enter"), for: .normal)
        pip.isHidden = true
        play.accessibilityIdentifier = "playback.play"
        expand.accessibilityIdentifier = "playback.fullscreen"
        slider.accessibilityIdentifier = "playback.progress"
        speed.accessibilityIdentifier = "playback.speed"
        pip.accessibilityIdentifier = "playback.pip"
        updateLocalizedControls()
        preview.isUserInteractionEnabled = false
        preview.isHidden = true
        preview.accessibilityElementsHidden = true
        controls.addSubview(preview)
        thumbnail.accessibilityIdentifier = "playback.scrubThumbnail"
        thumbnail.clipsToBounds = true
        thumbnail.layer.cornerRadius = 4
        thumbnail.layer.borderWidth = 1
        thumbnail.layer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
        preview.addSubview(thumbnail)
        chapters.distribution = .fillEqually
        chapters.spacing = 6
        for (index, label) in chapterTitles.enumerated() {
            label.textAlignment = .center
            label.font = .preferredFont(forTextStyle: .caption2)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = UIColor.white.withAlphaComponent(index == 1 ? 1 : 0.62)
            label.layer.shadowColor = UIColor.black.cgColor
            label.layer.shadowOpacity = 1
            label.layer.shadowRadius = 2
            label.layer.shadowOffset = .zero
            chapters.addArrangedSubview(label)
        }
        preview.addSubview(chapters)
        preview.addSubview(previewTime)
        preview.addSubview(scrubHint)
        previewTime.accessibilityIdentifier = "playback.previewTime"
        previewTime.font = time.font
        previewTime.textColor = .white
        for label in [time, previewTime] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.5
        }
        updateTime(elapsed: 0, duration: .nan)
        scrubHint.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .systemFont(ofSize: 11))
        scrubHint.textColor = UIColor(white: 0.82, alpha: 1)
        for label in [previewTime, scrubHint] {
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
            label.layer.shadowColor = UIColor.black.cgColor
            label.layer.shadowRadius = 2
            label.layer.shadowOpacity = 1
            label.layer.shadowOffset = .zero
        }
        slider.precisionDidChange = { [weak self] fine in self?.updateScrubHint(fine) }
        let tap = UITapGestureRecognizer(target: self, action: #selector(toggleControls))
        let twice = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        twice.numberOfTapsRequired = 2
        twice.delegate = self
        addGestureRecognizer(twice)
        tap.require(toFail: twice)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
        hold.delegate = self
        addGestureRecognizer(hold)
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func doubleTap(_ gesture: UITapGestureRecognizer) { doubleTapped?(gesture.location(in: self).x >= bounds.midX) }
    @objc private func hold(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began: longPressed?(true)
        case .ended, .failed, .cancelled: longPressed?(false)
        default: break
        }
    }
    @objc private func toggleControls() { tapped?() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let tap = gestureRecognizer as? UITapGestureRecognizer, tap.numberOfTapsRequired == 2, gesturesAllowed?().0 != true { return false }
        if gestureRecognizer is UILongPressGestureRecognizer, gesturesAllowed?().1 != true { return false }
        var view = touch.view
        while let current = view, current !== self {
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }

    func setControlsVisible(_ visible: Bool) {
        controlsVisible = visible || !failureStack.isHidden
        controls.isHidden = !controlsVisible
        setNeedsLayout()
    }

    /// 控制按钮在切换布局时短暂淡出，视频图层始终保持不透明。
    func setControlsTransitioning(_ transitioning: Bool, animated: Bool) {
        if !animated { controls.layer.removeAllAnimations() }
        let changes = { self.controls.alpha = transitioning ? 0 : 1 }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
        } else {
            UIView.performWithoutAnimation(changes)
        }
    }

    func showScrubPreview(_ visible: Bool) {
        preview.isHidden = !visible
        time.isHidden = visible
        for control in [play, expand, speed, pip, more] { control.alpha = visible ? 0 : 1 }
        thumbnail.image = nil
        updateScrubHint(false)
        setNeedsLayout()
    }

    private func updateLocalizedControls() {
        failureMessage.text = localization.text("Video unavailable")
        retry.setTitle(localization.text("Retry"), for: .normal)
        more.accessibilityLabel = localization.text("More")
        pip.accessibilityLabel = localization.text("Picture in Picture")
        slider.accessibilityLabel = localization.text("Playback position")
        if time.text == Self.unknownTime { slider.accessibilityValue = localization.text("Duration unknown") }
        updateScrubHint(slider.isPrecisionScrubbing)
    }

    private func updateScrubHint(_ fine: Bool) {
        scrubHint.text = localization.text(fine ? "Precision scrubbing" : "↑ Swipe up for precise seeking")
    }

    func setPreviewFrame(_ image: CGImage?) {
        thumbnail.image = image.map { UIImage(cgImage: $0) }
        setNeedsLayout()
    }

    private func layoutPreview(in area: CGRect) {
        guard !preview.isHidden else { return }
        preview.frame = area
        let box = preview.bounds
        let hintHeight = ceil(scrubHint.font.lineHeight)
        let timeHeight = ceil(previewTime.font.lineHeight)
        // 很矮的内嵌窗口优先保留时间，缩略图按影片的实际宽高比缩放。
        scrubHint.isHidden = box.height < hintHeight + timeHeight + 8
        let bottom = box.maxY - (scrubHint.isHidden ? 0 : hintHeight + 4)
        scrubHint.frame = CGRect(x: 0, y: box.maxY - hintHeight, width: box.width, height: hintHeight)
        previewTime.frame = CGRect(x: 0, y: max(0, bottom - timeHeight), width: box.width, height: min(timeHeight, box.height))
        let chapterHeight = ceil(chapterTitles[1].font.lineHeight)
        chapters.isHidden = chapterTitles[1].text == nil || previewTime.frame.minY < chapterHeight + 4
        let contentBottom = previewTime.frame.minY - 4
        chapters.frame = CGRect(x: 0, y: contentBottom - chapterHeight, width: box.width, height: chapterHeight)
        let imageBottom = chapters.isHidden ? contentBottom : chapters.frame.minY - 4
        let imageSpace = min(128, imageBottom)
        thumbnail.isHidden = thumbnail.image == nil || imageSpace < 24
        if !thumbnail.isHidden, let size = thumbnail.image?.size {
            let scale = min(min(144, box.width) / size.width, imageSpace / size.height)
            let width = size.width * scale
            let height = size.height * scale
            thumbnail.frame = CGRect(x: box.midX - width / 2, y: imageBottom - height, width: width, height: height)
        }
    }

    func updateTime(elapsed: Double, duration: Double) {
        let hasDuration = duration.isFinite && duration > 0 && duration < Double(Int.max)
        slider.accessibilityStep = hasDuration ? Float(10 / duration) : 0
        if !preview.isHidden {
            let ticks = slider.trackConfiguration?.ticks ?? []
            let position = hasDuration ? Float(elapsed / duration) : 0
            let chapter = ticks.lastIndex { $0.position <= position && $0.title != nil }
            for (offset, label) in chapterTitles.enumerated() {
                let title = chapter.flatMap { index in
                    let neighbor = index + offset - 1
                    return ticks.indices.contains(neighbor) ? ticks[neighbor].title : nil
                }
                if label.text != title {
                    label.text = title
                    setNeedsLayout()
                }
            }
        }
        let text: String
        if hasDuration, elapsed.isFinite, elapsed >= 0 {
            let current = Self.timecode(min(elapsed, duration), showsHours: duration >= 3600)
            let total = Self.timecode(duration)
            text = "\(current) / \(total)"
        } else {
            text = Self.unknownTime
        }
        guard time.text != text else { return }
        time.text = text
        previewTime.text = text
        slider.accessibilityValue = text == Self.unknownTime ? localization.text("Duration unknown") : text
        setNeedsLayout()
    }

    static func timecode(_ seconds: Double, showsHours: Bool = false) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "--:--" }
        let value = Int(seconds)
        if showsHours || value >= 3600 { return String(format: "%ld:%02ld:%02ld", value / 3600, value / 60 % 60, value % 60) }
        return String(format: "%02ld:%02ld", value / 60, value % 60)
    }

    func bindFirstFrame(to item: AVPlayerItem?) {
        failureStack.isHidden = true
        firstFrameObservation = nil
        firstItemObservation = nil
        hasShownFrame = false
        cover.isHidden = false
        if item != nil { loading.startAnimating() } else { loading.stopAnimating() }
        guard let item else { return }
        let reveal: @MainActor @Sendable () -> Void = { [weak self, weak item] in
            guard let self, let item, self.playerLayer.player?.currentItem === item,
                  self.failureStack.isHidden, item.status == .readyToPlay, self.playerLayer.isReadyForDisplay, !self.hasShownFrame else { return }
            self.hasShownFrame = true
            self.cover.isHidden = true
            self.loading.stopAnimating()
            self.setNeedsLayout()
        }
        firstFrameObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { _, _ in
            Task { @MainActor in reveal() }
        }
        firstItemObservation = item.observe(\.status, options: [.initial, .new]) { _, _ in
            Task { @MainActor in reveal() }
        }
    }

    func setPlaybackFailed(_ failed: Bool) {
        guard failureStack.isHidden == failed else { return }
        failureStack.isHidden = !failed
        if failed {
            loading.stopAnimating()
            cover.isHidden = false
            controls.bringSubviewToFront(failureStack)
            UIAccessibility.post(notification: .layoutChanged, argument: failureMessage)
        }
        setNeedsLayout()
    }

    var fullscreenFocusTarget: UIView? {
        let button = replacements[.fullscreenButton] ?? expand
        return button.window == nil ? nil : button
    }

    var displayedVideoRect: CGRect { canvas.convert(playerLayer.videoRect, to: self) }

    /// Try the full picture first, then the free rectangles beside or above each obstruction.
    static func subtitleFrame(in picture: CGRect, avoiding obstacles: [CGRect], fitting: (CGFloat) -> CGSize) -> CGRect {
        guard !picture.isNull, !picture.isEmpty else { return .zero }
        let spaces = SheetRegionGeometry.excluding(obstacles, from: [picture])
        var best = CGRect.zero
        for space in spaces where space.width >= 16 {
            let size = fitting(space.width)
            guard size.height <= space.height, size.width <= space.width else { continue }
            let x = min(max(picture.midX - size.width / 2, space.minX), space.maxX - size.width)
            let frame = CGRect(x: x, y: space.maxY - size.height, width: size.width, height: size.height)
            if best.isEmpty || size.height < best.height || (size.height == best.height && frame.maxY > best.maxY) { best = frame }
        }
        return best
    }

    private func layoutSubtitle(in safe: CGRect, occlusions: [CGRect]) {
        guard subtitle.text?.isEmpty == false else { subtitle.isHidden = true; return }
        var obstacles: [UIView] = [panel].compactMap { $0 }
        if controlsVisible {
            if let overlay = overlayHost.overlay {
                overlay.layoutIfNeeded()
                obstacles += (overlay as? any PlayerFullHeightOverlay)?.subtitleAvoidanceViews ?? [overlay]
            } else {
                obstacles += Self.parts.map { replacements[$0] ?? defaultView($0) } + [speed, time]
            }
            if !preview.isHidden { obstacles += [thumbnail, previewTime, scrubHint, chapters] }
        }
        func visibleRect(_ view: UIView) -> CGRect? {
            var ancestor: UIView? = view
            while let current = ancestor, current !== self {
                guard !current.isHidden, current.alpha > 0.01 else { return nil }
                ancestor = current.superview
            }
            guard ancestor === self else { return nil }
            return view.convert(view.bounds, to: self).insetBy(dx: -3, dy: -3)
        }
        let area = displayedVideoRect.intersection(safe).insetBy(dx: 4, dy: 4)
        func fit() -> CGRect {
            Self.subtitleFrame(in: area, avoiding: obstacles.compactMap(visibleRect) + occlusions) { width in
                let size = self.subtitle.sizeThatFits(CGSize(width: width - 8, height: CGFloat.greatestFiniteMagnitude))
                return CGSize(width: ceil(size.width) + 8, height: ceil(size.height) + 2)
            }
        }
        var frame = fit()
        if frame.isEmpty, !preview.isHidden, !thumbnail.isHidden {
            thumbnail.isHidden = true
            frame = fit()
        }
        subtitle.isHidden = frame.isEmpty
        subtitle.frame = frame
    }

    func defaultView(_ part: PlayerControlPart) -> UIView {
        switch part {
        case .playbackButton: play
        case .timeline: slider
        case .fullscreenButton: expand
        case .moreButton: more
        case .pictureInPictureButton: pip
        }
    }

    static let parts: [PlayerControlPart] = [.playbackButton, .timeline, .fullscreenButton, .moreButton, .pictureInPictureButton]

    func resetControlViews() {
        for view in replacements.values { view.removeFromSuperview() }
        replacements.removeAll()
        overlayHost.overlay?.removeFromSuperview()
        overlayHost.overlay = nil
        overlayHost.isHidden = true
        for part in Self.parts {
            let view = defaultView(part)
            controls.insertSubview(view, belowSubview: preview)
        }
        time.isHidden = false
        shade.isHidden = false
        setNeedsLayout()
    }

    func install(_ view: UIView, for part: PlayerControlPart) {
        guard view !== defaultView(part) else { return }
        defaultView(part).removeFromSuperview()
        replacements[part] = view
        controls.insertSubview(view, belowSubview: preview)
    }

    func installOverlay(_ overlay: UIView) {
        for part in Self.parts where defaultView(part).superview === controls { defaultView(part).removeFromSuperview() }
        overlayHost.overlay = overlay
        overlayHost.addSubview(overlay)
        more.isHidden = false
        overlayHost.isHidden = false
        overlayHost.accessibilityElementsHidden = false
        time.isHidden = true
        shade.isHidden = true
        setNeedsLayout()
    }

    func updateCustomControls(using controller: VideoPlayerViewController) {
        for view in Array(replacements.values) + [overlayHost.overlay].compactMap({ $0 }) {
            (view as? any PlayerControlsUpdating)?.updateControls(using: controller)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        var divisions: [CGRect] = []
        var occlusions: [CGRect] = []
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), fullscreen {
            divisions = reservedRegions(kind: .division).map(\.frame)
            occlusions = reservedRegions(kind: .occlusion).map(\.frame)
        }
        #endif
        let regions = VideoPlaybackRegions(bounds: bounds, divisions: divisions, rightToLeft: rtl)
        cover.frame = regions.picture
        loading.center = CGPoint(x: cover.bounds.midX, y: cover.bounds.midY)
        canvas.frame = regions.picture
        controls.frame = bounds
        inlineOverlay?.isHidden = fullscreen || !preview.isHidden
        inlineOverlay?.frame = bounds
        var safe = bounds.inset(by: safeAreaInsets)
        if fullscreen, let window {
            safe = safe.intersection(convert(window.safeAreaLayoutGuide.layoutFrame, from: window))
        }
        func usable(_ region: CGRect) -> CGRect {
            let candidates = SheetRegionGeometry.excluding(occlusions, from: [safe.intersection(region)])
            return candidates.max { $0.width * $0.height < $1.width * $1.height } ?? .zero
        }
        let controlArea = usable(regions.controls)
        if let panel, let stack = panel.subviews.first(where: { $0 is UIStackView }) {
            let available = controlArea.insetBy(dx: 8, dy: 8)
            if !available.isEmpty {
                let bottom = available.width < 480
                let width = bottom ? available.width : min(380, available.width * 0.65)
                let content = stack.systemLayoutSizeFitting(CGSize(width: width, height: 0),
                    withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
                let height = min(content.height, available.height * (bottom ? 0.65 : 1))
                panel.frame = CGRect(x: rtl || bottom ? available.minX : available.maxX - width,
                                     y: bottom ? available.maxY - height : available.midY - height / 2,
                                     width: width, height: height)
                panel.layoutIfNeeded()
            }
        }
        let font = time.font!
        let row = max(44, ceil(font.lineHeight) + 4)
        let bar = regions.controlRow(in: controlArea, height: row)
        defer { layoutSubtitle(in: safe, occlusions: occlusions) }
        guard !bar.isEmpty else { return }
        let width = bar.width
        let left = bar.minX
        let y = bar.minY
        let separateTimeline = traitCollection.preferredContentSizeCategory.isAccessibilityCategory || width < 245
        let showsSpeed = fullscreen && !separateTimeline
        let lastWidth = showsSpeed ? min(width / 3, max(54, speed.intrinsicContentSize.width + 12)) : 44
        // 短横线比数字窄。加载时预留完整分秒宽度，获取时长后轨道不会跳动。
        let reservedWidth = ("00:00 / 00:00" as NSString).size(withAttributes: [.font: font]).width
        let timeWidth = min(ceil(max(reservedWidth, time.intrinsicContentSize.width)),
                            max(0, width - 52 - lastWidth - (separateTimeline ? 0 : 64)))
        func rect(_ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: left + (rtl ? width - x - w : x), y: top, width: w, height: h)
        }
        let picture = usable(regions.picture)
        if !failureStack.isHidden {
            // Keep both the top navigation row and the timeline clear on a short inline player.
            let top = min(picture.maxY, picture.minY + 44)
            let bottom = min(picture.maxY, separateTimeline ? y - row : y)
            let area = CGRect(x: picture.minX + 8, y: top, width: max(0, picture.width - 16), height: max(0, bottom - top))
            failureStack.axis = area.height < failureMessage.font.lineHeight + 44 ? .horizontal : .vertical
            failureStack.spacing = failureStack.axis == .horizontal ? 8 : 0
            let size = failureStack.systemLayoutSizeFitting(CGSize(width: area.width, height: 0),
                withHorizontalFittingPriority: .fittingSizeLevel, verticalFittingPriority: .fittingSizeLevel)
            let centerY = area.isEmpty ? picture.midY : area.midY
            let width = min(size.width, area.width)
            failureStack.frame = CGRect(x: picture.midX - width / 2, y: centerY - size.height / 2,
                                        width: width, height: size.height)
            controls.bringSubviewToFront(failureStack)
        }
        // 窗口化 iPad 的系统窗口按钮可能覆盖左上角，视频仍可延伸到窗口边缘。
        let topControlsY = fullscreen && SheetRegionGeometry.isWindowedPad(self)
            ? max(picture.minY, bounds.minY + 44) : picture.minY
        let exitRect = fullscreen
            ? CGRect(x: rtl ? picture.maxX - 48 : picture.minX + 4, y: topControlsY, width: 44, height: 44)
            : rect(width - 44, y, 44, row)
        let pipRect = fullscreen
            ? CGRect(x: rtl ? picture.minX + 4 : picture.maxX - 48, y: topControlsY, width: 44, height: 44)
            : CGRect(x: rtl ? safe.maxX - 96 : safe.minX + 52, y: safe.minY, width: 44, height: 44)
        let timelineRect = separateTimeline ? rect(0, y - row, width, row) : rect(48, y, max(0, width - 52 - lastWidth - timeWidth), row)
        let frames: [PlayerControlPart: CGRect] = [
            .playbackButton: rect(0, y, 44, row), .fullscreenButton: exitRect,
            .pictureInPictureButton: pipRect, .timeline: timelineRect,
            .moreButton: CGRect(x: rtl ? picture.minX + 52 : picture.maxX - 96, y: topControlsY, width: 44, height: 44)
        ]
        for (part, frame) in frames {
            let view = replacements[part] ?? defaultView(part)
            if view.superview === controls { view.frame = frame }
        }
        speed.isHidden = !showsSpeed
        speed.frame = rect(width - lastWidth, y, lastWidth, row)
        if more.superview === controls { more.isHidden = !fullscreen }
        time.frame = rect(width - lastWidth - timeWidth, y, timeWidth, row)
        if let overlay = overlayHost.overlay {
            let height = overlay is any PlayerFullHeightOverlay ? controlArea.height :
                min(controlArea.height, overlay.systemLayoutSizeFitting(CGSize(width: controlArea.width, height: 0),
                    withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height)
            overlayHost.frame = CGRect(x: controlArea.minX, y: controlArea.maxY - height, width: controlArea.width, height: height)
            overlay.frame = overlayHost.bounds
            if speed.superview === controls { speed.isHidden = true }
        }
        let pictureArea = safe.intersection(regions.picture)
        if !pictureArea.isEmpty {
            let bottom = min(pictureArea.maxY, timelineRect.minY) - 4
            layoutPreview(in: CGRect(x: pictureArea.minX, y: pictureArea.minY, width: pictureArea.width,
                                     height: max(0, bottom - pictureArea.minY)))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let top = max(regions.controls.minY, min(timelineRect.minY, time.frame.minY) - 24)
        shade.frame = CGRect(x: regions.controls.minX, y: top, width: regions.controls.width, height: max(0, min(bounds.maxY, y + row + safeAreaInsets.bottom) - top))
        CATransaction.commit()
    }
}

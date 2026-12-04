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

final class VideoSpeedButton: UIButton {
    var menuVisibilityChanged: ((Bool) -> Void)?

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                         animator: UIContextMenuInteractionAnimating?) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        menuVisibilityChanged?(true)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willEndFor configuration: UIContextMenuConfiguration,
                                         animator: UIContextMenuInteractionAnimating?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        menuVisibilityChanged?(false)
    }
}

final class VideoPlaybackSurface: UIView, UIGestureRecognizerDelegate {
    private let canvas = VideoCanvas()
    var playerLayer: AVPlayerLayer { canvas.playerLayer }
    let play = UIButton(type: .system)
    let expand = UIButton(type: .system)
    let speed = VideoSpeedButton(type: .system)
    let pip = UIButton(type: .system)
    let slider = QuickLayoutSlider()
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
    var tapped: (() -> Void)?
    var fullscreen = false { didSet { setNeedsLayout() } }
    private(set) var controlsVisible = true
    private var elapsedText = timecode(0)
    private var durationText = timecode(.nan)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        addSubview(canvas)
        addSubview(controls)
        controls.layer.addSublayer(shade)
        shade.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.78).cgColor]
        for control in [play, expand, speed, pip, slider, time] { controls.addSubview(control) }
        controls.tintColor = .white
        for button in [play, expand, speed, pip] {
            button.tintColor = .white
            button.setPreferredSymbolConfiguration(.init(pointSize: 19, weight: .semibold), forImageIn: .normal)
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowOpacity = 0.7
            button.layer.shadowRadius = 2
            button.layer.shadowOffset = .zero
        }
        time.textColor = .white
        time.adjustsFontForContentSizeCategory = true
        time.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .monospacedDigitSystemFont(ofSize: 13, weight: .medium))
        speed.titleLabel?.font = .preferredFont(forTextStyle: .callout)
        speed.titleLabel?.adjustsFontForContentSizeCategory = true
        speed.showsMenuAsPrimaryAction = true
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
        previewTime.font = time.font
        previewTime.textColor = .white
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
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func toggleControls() { tapped?() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view, current !== self {
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }

    func setControlsVisible(_ visible: Bool) {
        controlsVisible = visible
        controls.isHidden = !visible
    }

    /// 控制按钮在切换布局时短暂淡出，视频图层始终保持不透明。
    func setControlsTransitioning(_ transitioning: Bool, animated: Bool) {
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
        for control in [play, expand, speed, pip] { control.alpha = visible ? 0 : 1 }
        thumbnail.image = nil
        updateScrubHint(false)
        setNeedsLayout()
    }

    private func updateLocalizedControls() {
        pip.accessibilityLabel = localization.text("Picture in Picture")
        slider.accessibilityLabel = localization.text("Playback position")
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
        slider.accessibilityStep = duration.isFinite && duration > 0 ? Float(10 / duration) : 0
        let current = Self.timecode(elapsed)
        let total = Self.timecode(duration)
        if !preview.isHidden {
            let ticks = slider.trackConfiguration?.ticks ?? []
            let position = Float(elapsed / duration)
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
        guard current != elapsedText || total != durationText || time.text == nil else { return }
        previewTime.text = current + "  /  " + total
        elapsedText = current
        durationText = total
        slider.accessibilityValue = "\(current) / \(total)"
        setNeedsLayout()
    }

    static func timecode(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "––:––" }
        let value = Int(seconds)
        if value >= 3600 { return String(format: "%ld:%02ld:%02ld", value / 3600, value / 60 % 60, value % 60) }
        return String(format: "%02ld:%02ld", value / 60, value % 60)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        var divisions: [CGRect] = []
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), fullscreen { divisions = reservedRegions(kind: .division).map(\.frame) }
        #endif
        let regions = VideoPlaybackRegions(bounds: bounds, divisions: divisions, rightToLeft: rtl)
        canvas.frame = regions.picture
        controls.frame = bounds
        inlineOverlay?.isHidden = fullscreen || !preview.isHidden
        inlineOverlay?.frame = bounds
        let safe = bounds.inset(by: safeAreaInsets)
        let font = time.font!
        let row = max(44, ceil(font.lineHeight) + 4)
        let bar = regions.controlRow(in: safe, height: row)
        guard !bar.isEmpty else { return }
        let width = bar.width
        let left = bar.minX
        let y = bar.minY
        let lastWidth = fullscreen ? min(width / 3, max(54, speed.intrinsicContentSize.width + 12)) : 44
        // 始终使用单行。空间不足时优先保留可拖动轨道，并缩短可视时间；旁白仍读出完整时间。
        let fullTime = elapsedText + " / " + durationText
        let availableTimeWidth = max(0, width - 52 - lastWidth - 64)
        let fullTimeWidth = ceil(((durationText + " / " + durationText) as NSString).size(withAttributes: [.font: font]).width)
        time.text = fullTimeWidth <= availableTimeWidth ? fullTime : elapsedText
        let timeWidth = min(fullTimeWidth <= availableTimeWidth ? fullTimeWidth : ceil((durationText as NSString).size(withAttributes: [.font: font]).width), availableTimeWidth)
        func rect(_ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: left + (rtl ? width - x - w : x), y: top, width: w, height: h)
        }
        play.frame = rect(0, y, 44, row)
        speed.isHidden = !fullscreen
        speed.frame = rect(width - lastWidth, y, lastWidth, row)
        if fullscreen {
            let picture = safe.intersection(regions.picture)
            expand.frame = CGRect(x: rtl ? picture.maxX - 48 : picture.minX + 4, y: picture.minY, width: 44, height: 44)
            pip.frame = CGRect(x: rtl ? picture.minX + 4 : picture.maxX - 48, y: picture.minY, width: 44, height: 44)
        } else {
            expand.frame = rect(width - 44, y, 44, row)
        }
        time.frame = rect(width - lastWidth - timeWidth, y, timeWidth, row)
        slider.frame = rect(48, y, max(0, width - 52 - lastWidth - timeWidth), row)
        let pictureArea = safe.intersection(regions.picture)
        if !pictureArea.isEmpty {
            let bottom = min(pictureArea.maxY, slider.frame.minY) - 4
            layoutPreview(in: CGRect(x: pictureArea.minX, y: pictureArea.minY, width: pictureArea.width,
                                     height: max(0, bottom - pictureArea.minY)))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let top = max(regions.controls.minY, min(slider.frame.minY, time.frame.minY) - 24)
        shade.frame = CGRect(x: regions.controls.minX, y: top, width: regions.controls.width, height: max(0, min(bounds.maxY, y + row + safeAreaInsets.bottom) - top))
        CATransaction.commit()
    }
}

import AppLocalization
import QuickLayoutKit
import UIKit

/// 联动模式便于对照外观，独立模式记录每个控件自己的翻页事件。
final class PageControlViewController: LocalizedQuickLayoutHostingController {
    override var localizedTitleKey: String? { "demo.pageControl.title" }

    private let scroll = QuickLayoutScrollView()
    private let custom = QuickLayoutPageControl()
    private let reference = UIPageControl()
    private let panel = QuickLayoutLinearGradientView(colors: [
        UIColor(red: 0.23, green: 0.29, blue: 0.57, alpha: 1),
        UIColor(red: 0.07, green: 0.11, blue: 0.24, alpha: 1)
    ])
    private let counter = UILabel()
    private let customTitle = UILabel()
    private let referenceTitle = UILabel()
    private let hint = UILabel()
    private let countTitle = UILabel()
    private let styleTitle = UILabel()
    private let continuousTitle = UILabel()
    private let symbolsTitle = UILabel()
    private let timer = DemoPageTimer(preferredDuration: 4)
    private let autoplay = UISwitch()
    private let playback = UIButton(configuration: .tinted())
    private let manual = UISegmentedControl(items: ["0%", "25%", "50%", "75%", "100%"])
    private var paused = false
    private let autoplayTitle = UILabel()
    private let hideTitle = UILabel()
    private let mode = UISegmentedControl(items: ["", ""])
    private let reset = UIButton(configuration: .tinted())
    private let direction = UISegmentedControl(items: ["", "→", "←", "↓", "↑"])
    private let customLog = UILabel()
    private let referenceLog = UILabel()
    private var customEvents = 0
    private var referenceEvents = 0
    private var linked: Bool { mode.selectedSegmentIndex != 1 }
    private let enabled = UISwitch()
    private let enabledTitle = UILabel()
    private let tinted = UISwitch()
    private let tintedTitle = UILabel()
    private let counts = [0, 1, 5, 10, 30]
    private lazy var count = UISegmentedControl(items: counts.map(String.init))
    private let style = UISegmentedControl(items: ["", "", ""])
    private let continuous = UISwitch()
    private let symbols = UISegmentedControl(items: ["", "", "", "", ""])
    private let limits = [131, 132, 133, 152, 180, 220]
    private lazy var limit = UISegmentedControl(items: limits.map(String.init))
    private var constrainedLength: CGFloat? {
        symbols.selectedSegmentIndex == 4 ? CGFloat(limits[limit.selectedSegmentIndex]) : nil
    }
    private lazy var irregular: [UIImage] = {
        let widths: [CGFloat] = [12, 28, 8, 12, 32, 6, 14, 24, 10, 26, 12, 8, 18, 30, 14]
        return widths.enumerated().map { index, width in
            PageControlViewController.indicator(width: width, height: CGFloat(index + 6), radius: 3)
        }
    }()
    private let mixedNormal = PageControlViewController.indicator(width: 14, height: 10, radius: 3)
    private let mixedSelected = PageControlViewController.indicator(width: 18, height: 18, radius: 9)
    private let wide = PageControlViewController.indicator(width: 28, height: 12, radius: 6)
    private let wideSelected = PageControlViewController.indicator(width: 22, height: 16, radius: 2)
    private let tall = PageControlViewController.indicator(width: 10, height: 22, radius: 5)
    private let hide = UISwitch()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        panel.layer.cornerRadius = 22
        panel.layer.cornerCurve = .continuous
        counter.font = .monospacedDigitSystemFont(ofSize: 32, weight: .semibold)
        counter.textColor = .white
        counter.accessibilityIdentifier = "pageControl.counter"
        customTitle.text = "QuickLayoutPageControl"
        referenceTitle.text = "UIPageControl"
        for title in [customTitle, referenceTitle] {
            title.font = .preferredFont(forTextStyle: .subheadline)
            title.textColor = .white
            title.textAlignment = .center
        }
        for label in [countTitle, styleTitle, continuousTitle, symbolsTitle, autoplayTitle, hideTitle, hint, customTitle, referenceTitle] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }
        hint.font = .preferredFont(forTextStyle: .footnote)
        hint.textColor = .secondaryLabel
        custom.accessibilityIdentifier = "pageControl.custom"
        reference.accessibilityIdentifier = "pageControl.reference"
        custom.addTarget(self, action: #selector(changePage), for: .valueChanged)
        reference.addTarget(self, action: #selector(changePage), for: .valueChanged)
        scroll.delaysContentTouches = false
        customLog.accessibilityIdentifier = "pageControl.customLog"
        referenceLog.accessibilityIdentifier = "pageControl.referenceLog"
        for label in [customLog, referenceLog] {
            label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            label.textColor = .white
            label.numberOfLines = 0
            label.textAlignment = .center
        }
        enabledTitle.numberOfLines = 0
        tintedTitle.numberOfLines = 0
        enabled.isOn = true
        mode.selectedSegmentIndex = 0
        if #unavailable(iOS 16.0) {
            direction.setEnabled(false, forSegmentAt: 3)
            direction.setEnabled(false, forSegmentAt: 4)
        }
        direction.selectedSegmentIndex = 0
        continuous.accessibilityIdentifier = "pageControl.continuous"
        symbols.selectedSegmentIndex = 0
        symbols.accessibilityIdentifier = "pageControl.symbols"
        limit.selectedSegmentIndex = 1
        limit.accessibilityIdentifier = "pageControl.limit"
        limit.addTarget(self, action: #selector(changeLimit), for: .valueChanged)
        hide.accessibilityIdentifier = "pageControl.hide"
        enabled.accessibilityIdentifier = "pageControl.enabled"
        tinted.accessibilityIdentifier = "pageControl.tinted"
        autoplay.accessibilityIdentifier = "pageControl.autoplay"
        mode.accessibilityIdentifier = "pageControl.mode"
        style.accessibilityIdentifier = "pageControl.style"
        direction.accessibilityIdentifier = "pageControl.direction"
        count.accessibilityIdentifier = "pageControl.count"
        reset.configuration?.image = UIImage(systemName: "arrow.counterclockwise")
        reset.accessibilityIdentifier = "pageControl.reset"
        reset.addTarget(self, action: #selector(resetPages), for: .touchUpInside)
        mode.addTarget(self, action: #selector(changeMode), for: .valueChanged)
        count.selectedSegmentIndex = 2
        style.selectedSegmentIndex = 0
        continuous.isOn = true
        for control: UIControl in [count, style, continuous, symbols, hide, direction, enabled, tinted] {
            control.addTarget(self, action: #selector(updateOptions), for: .valueChanged)
        }
        manual.accessibilityIdentifier = "pageControl.manual"
        manual.addTarget(self, action: #selector(updateManual), for: .valueChanged)
        playback.accessibilityIdentifier = "pageControl.playback"
        playback.addTarget(self, action: #selector(togglePlayback), for: .touchUpInside)
        timer.resetsToInitialPageAfterEnd = true
        autoplay.addTarget(self, action: #selector(updateAutoplay), for: .valueChanged)
        updatePlaybackButton()
        updateOptions()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-pageControlMotion") {
            PageControlMotionProbe.install(on: custom, output: customLog)
            PageControlMotionProbe.install(on: reference, output: referenceLog)
        }
        #endif
    }

    override var body: Layout {
        ScrollView(scroll) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    mode.resizable(axis: .horizontal)
                    reset.resizable().frame(width: 44, height: 36)
                }
                VStack(spacing: 4) {
                    if linked { counter.padding(.bottom, 6) }
                    if direction.selectedSegmentIndex >= 3 {
                        HStack(spacing: 4) {
                            VStack(spacing: 4) {
                                customTitle
                                custom.resizable().frame(height: constrainedLength ?? 204)
                                if !linked { customLog }
                            }
                            VStack(spacing: 4) {
                                referenceTitle
                                reference.resizable().frame(height: constrainedLength ?? 204)
                                if !linked { referenceLog }
                            }
                        }
                    } else {
                        customTitle
                        custom.resizable().frame(width: constrainedLength, height: 52)
                        if !linked { customLog.padding(.bottom, 8) }
                        referenceTitle
                        reference.resizable().frame(width: constrainedLength, height: 52)
                        if !linked { referenceLog }
                    }
                }
                .padding(.vertical, 16)
                .background { panel.resizable() }
                hint
                VStack(alignment: .leading, spacing: 8) {
                    countTitle
                    count.resizable(axis: .horizontal)
                }
                direction.resizable(axis: .horizontal)
                VStack(alignment: .leading, spacing: 8) {
                    styleTitle
                    style.resizable(axis: .horizontal)
                }
                VStack(alignment: .leading, spacing: 8) {
                    symbolsTitle
                    symbols.resizable(axis: .horizontal)
                    if constrainedLength != nil { limit.resizable(axis: .horizontal) }
                }
                HStack {
                    autoplayTitle
                    Spacer()
                    playback.resizable().frame(width: 44, height: 36)
                    autoplay
                }
                manual.resizable(axis: .horizontal)
                HStack {
                    continuousTitle
                    Spacer()
                    continuous
                }
                HStack {
                    tintedTitle
                    Spacer()
                    tinted
                }
                HStack {
                    enabledTitle
                    Spacer()
                    enabled
                }
                HStack {
                    hideTitle
                    Spacer()
                    hide
                }
            }
            .padding(.vertical, 16)
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        hint.text = Localization.text(linked ? "pageControl.hint" : "pageControl.compareHint")
        mode.setTitle(Localization.text("pageControl.linked"), forSegmentAt: 0)
        mode.setTitle(Localization.text("pageControl.compare"), forSegmentAt: 1)
        direction.setTitle(Localization.text("pageControl.natural"), forSegmentAt: 0)
        direction.accessibilityLabel = Localization.text("pageControl.direction")
        enabledTitle.text = Localization.text("pageControl.enabled")
        enabled.accessibilityLabel = enabledTitle.text
        tintedTitle.text = Localization.text("pageControl.tinted")
        tinted.accessibilityLabel = tintedTitle.text
        reset.accessibilityLabel = Localization.text("pageControl.reset")
        countTitle.text = Localization.text("pageControl.pages")
        styleTitle.text = Localization.text("pageControl.background")
        for (index, key) in ["pageControl.automatic", "pageControl.prominent", "pageControl.minimal"].enumerated() {
            style.setTitle(Localization.text(key), forSegmentAt: index)
        }
        updatePlaybackButton()
        autoplayTitle.text = Localization.text("pageControl.autoplay")
        autoplay.accessibilityLabel = autoplayTitle.text
        continuousTitle.text = Localization.text("pageControl.continuous")
        symbolsTitle.text = Localization.text("pageControl.symbols")
        hideTitle.text = Localization.text("pageControl.hide")
        continuous.accessibilityLabel = continuousTitle.text
        symbols.accessibilityLabel = symbolsTitle.text
        limit.accessibilityLabel = Localization.text("pageControl.limit")
        for (index, key) in ["dots", "stars", "selected", "mixed", "irregular"].enumerated() {
            symbols.setTitle(Localization.text("pageControl." + key), forSegmentAt: index)
        }
        hide.accessibilityLabel = hideTitle.text
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        updateTimers()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pauseTimers()
    }

    private func pauseTimers() {
        timer.pauseTimer()
        if #available(iOS 17.0, *) {
            (reference.progress as? UIPageControlTimerProgress)?.pauseTimer()
        }
    }

    private func updateTimers() {
        guard autoplay.isOn, !paused else { return pauseTimers() }
        if #available(iOS 17.0, *) {
            if linked && reference.progress?.isProgressVisible == false { return pauseTimers() }
            (reference.progress as? UIPageControlTimerProgress)?.resumeTimer()
        }
        timer.resumeTimer()
    }

    private func updatePlaybackButton() {
        playback.isEnabled = autoplay.isOn
        playback.configuration?.image = UIImage(systemName: paused ? "play.fill" : "pause.fill")
        playback.accessibilityLabel = Localization.text(paused ? "pageControl.resume" : "pageControl.pause")
    }

    @objc private func togglePlayback() {
        paused.toggle()
        updateTimers()
        updatePlaybackButton()
    }

    @objc private func updateAutoplay() {
        pauseTimers()
        timer.mirror = nil
        paused = false
        manual.selectedSegmentIndex = UISegmentedControl.noSegment
        timer.currentProgress = 0
        custom.progress = autoplay.isOn ? timer : nil
        if #available(iOS 17.0, *) {
            if !autoplay.isOn {
                reference.progress = nil
            } else if linked {
                // 联动时只让一个计时器翻页，避免同时发送两次事件。
                let progress = UIPageControlProgress()
                progress.delegate = self
                reference.progress = progress
                timer.mirror = reference
            } else {
                let progress = UIPageControlTimerProgress(preferredDuration: timer.preferredDuration)
                progress.resetsToInitialPageAfterEnd = true
                reference.progress = progress
            }
        }
        updateTimers()
        updatePlaybackButton()
    }

    @objc private func updateManual() {
        let index = manual.selectedSegmentIndex
        if autoplay.isOn {
            autoplay.setOn(false, animated: true)
            updateAutoplay()
            manual.selectedSegmentIndex = index
        }
        let value = Float(index) / 4
        if custom.progress == nil { custom.progress = QuickLayoutPageControlProgress() }
        custom.progress?.currentProgress = value
        if #available(iOS 17.0, *) {
            if reference.progress == nil { reference.progress = UIPageControlProgress() }
            reference.progress?.currentProgress = value
        }
    }

    @objc private func changeMode() {
        hint.text = Localization.text(linked ? "pageControl.hint" : "pageControl.compareHint")
        autoplay.setOn(false, animated: false)
        updateAutoplay()
        resetPages()
    }

    @objc private func resetPages() {
        custom.currentPage = 0
        reference.currentPage = 0
        custom.progress?.currentProgress = 0
        if #available(iOS 17.0, *) { reference.progress?.currentProgress = 0 }
        manual.selectedSegmentIndex = UISegmentedControl.noSegment
        clearLog()
    }

    private func clearLog() {
        customEvents = 0
        referenceEvents = 0
        customLog.text = eventText(page: custom.currentPage, state: 0, events: 0)
        referenceLog.text = eventText(page: reference.currentPage, state: 0, events: 0)
        refreshCounter()
    }

    private func eventText(page: Int, state: Int, events: Int) -> String {
        let name = state == 2 ? "continuous" : state == 1 ? "discrete" : "none"
        return "\(custom.numberOfPages == 0 ? 0 : page + 1) / \(custom.numberOfPages)  ·  \(name)  × \(events)"
    }

    @objc private func changeLimit() {
        view.setNeedsLayout()
    }

    @objc private func updateOptions() {
        let pages = counts[count.selectedSegmentIndex]
        custom.numberOfPages = pages
        reference.numberOfPages = pages
        custom.backgroundStyle = .init(rawValue: style.selectedSegmentIndex) ?? .automatic
        reference.backgroundStyle = .init(rawValue: style.selectedSegmentIndex) ?? .automatic
        custom.allowsContinuousInteraction = continuous.isOn
        reference.allowsContinuousInteraction = continuous.isOn
        custom.hidesForSinglePage = hide.isOn
        reference.hidesForSinglePage = hide.isOn
        updateIndicators(pages: pages)
        custom.direction = .init(rawValue: direction.selectedSegmentIndex) ?? .natural
        if #available(iOS 16.0, *) {
            reference.direction = .init(rawValue: direction.selectedSegmentIndex) ?? .natural
        } else {
            reference.semanticContentAttribute = direction.selectedSegmentIndex == 1 ? .forceLeftToRight
                : direction.selectedSegmentIndex == 2 ? .forceRightToLeft : .unspecified
        }
        custom.isEnabled = enabled.isOn
        reference.isEnabled = enabled.isOn
        let tint: UIColor? = tinted.isOn ? .systemYellow : nil
        custom.currentPageIndicatorTintColor = tint
        reference.currentPageIndicatorTintColor = tint
        custom.pageIndicatorTintColor = tint?.withAlphaComponent(0.4)
        reference.pageIndicatorTintColor = tint?.withAlphaComponent(0.4)
        clearLog()
    }

    private static func indicator(width: CGFloat, height: CGFloat, radius: CGFloat) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            UIColor.white.setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: radius).fill()
        }.withRenderingMode(.alwaysTemplate)
    }

    private func updateIndicators(pages: Int) {
        let normal: UIImage?
        let selected: UIImage?
        let mixed = symbols.selectedSegmentIndex == 3
        switch symbols.selectedSegmentIndex {
        case 1: (normal, selected) = (UIImage(systemName: "star.fill"), nil)
        case 2: (normal, selected) = (UIImage(systemName: "heart"), UIImage(systemName: "heart.fill"))
        case 3: (normal, selected) = (mixedNormal, mixedSelected)
        default: (normal, selected) = (nil, nil)
        }
        custom.preferredIndicatorImage = normal
        custom.preferredCurrentPageIndicatorImage = selected
        reference.preferredIndicatorImage = normal
        if #available(iOS 16, *) { reference.preferredCurrentPageIndicatorImage = selected }

        // 不等宽模式覆盖所有页。切换到其他模式时逐页清除之前的覆盖。
        for page in 0..<pages {
            let image: UIImage?
            if symbols.selectedSegmentIndex == 4 {
                image = irregular[page % irregular.count]
            } else if mixed && (page == 1 || page == 2) {
                image = page == 1 ? wide : tall
            } else {
                image = nil
            }
            if image == nil && page > 2 && custom.indicatorImage(forPage: page) == nil &&
                reference.indicatorImage(forPage: page) == nil { continue }
            custom.setIndicatorImage(image, forPage: page)
            reference.setIndicatorImage(image, forPage: page)
        }
        // 混合尺寸模式的第 2 页单独设置选中图，第 3 页仅覆盖普通图。
        if pages > 1 {
            let active = mixed ? wideSelected : nil
            custom.setCurrentPageIndicatorImage(active, forPage: 1)
            if #available(iOS 16, *) { reference.setCurrentPageIndicatorImage(active, forPage: 1) }
        }
    }

    @objc private func changePage(_ sender: UIControl) {
        manual.selectedSegmentIndex = UISegmentedControl.noSegment
        if sender === custom {
            customEvents += 1
            customLog.text = eventText(page: custom.currentPage, state: custom.interactionState.rawValue, events: customEvents)
            if linked { reference.currentPage = custom.currentPage }
        } else {
            referenceEvents += 1
            referenceLog.text = eventText(page: reference.currentPage, state: reference.interactionState.rawValue, events: referenceEvents)
            if linked { custom.currentPage = reference.currentPage }
        }
        refreshCounter()
    }

    private func refreshCounter() {
        counter.text = "\(custom.numberOfPages == 0 ? 0 : custom.currentPage + 1) / \(custom.numberOfPages)"
        view.setNeedsLayout()
    }
}

// 联动模式观察实际进度值，不依赖系统计时代理逐帧通知，也无需第二个时钟。
private final class DemoPageTimer: QuickLayoutPageControlTimerProgress {
    weak var mirror: UIPageControl?

    override var currentProgress: Float {
        didSet {
            if #available(iOS 17.0, *) { mirror?.progress?.currentProgress = currentProgress }
        }
    }
}

@available(iOS 17.0, *)
extension PageControlViewController: @preconcurrency UIPageControlProgressDelegate {
    func pageControlProgressVisibilityDidChange(_ progress: UIPageControlProgress) {
        if linked, autoplay.isOn { updateTimers() }
    }
}

import UIKit
import struct SwiftUI.Spring
import struct SwiftUI.UnitCurve

/// 分页指示器。用户翻页时发送 `.valueChanged`，程序设置页码只更新显示。
open class QuickLayoutPageControl: UIControl {
    public enum BackgroundStyle: Int, Sendable {
        case automatic, prominent, minimal
    }

    public enum InteractionState: Int, Sendable {
        case none, discrete, continuous
    }

    public enum Direction: Int, Sendable {
        case natural, leftToRight, rightToLeft, topToBottom, bottomToTop
    }

    /// 页数减少时，将当前页限制在新范围内，清理已移除页面的图标。
    open var numberOfPages: Int = 0 {
        didSet {
            numberOfPages = max(0, numberOfPages)
            guard numberOfPages != oldValue else { return }
            measuredPreferredSize = nil
            if numberOfPages < oldValue {
                images = images.filter { $0.key < numberOfPages }
                selectedImages = selectedImages.filter { $0.key < numberOfPages }
                if firstVisiblePage >= numberOfPages { firstVisiblePage = 0 }
            }
            currentPage = clampedPage(currentPage)
            invalidateMetrics()
        }
    }

    /// 从 0 开始计数。没有页面时为 0。
    open var currentPage: Int = 0 {
        didSet {
            currentPage = clampedPage(currentPage)
            guard currentPage != oldValue else { return }
            progress?.reset(for: currentPage)
            setNeedsLayout()
        }
    }

    /// 非空时将选中指示器展开为进度条。一个进度对象同一时间只驱动一个控件。
    open var progress: QuickLayoutPageControlProgress? {
        didSet {
            guard oldValue !== progress else { return }
            oldValue?.attach(to: nil)
            progress?.control?.progress = nil
            progress?.attach(to: self)
            invalidateMetrics()
        }
    }

    open var hidesForSinglePage = false {
        didSet { if oldValue != hidesForSinglePage { invalidateMetrics() } }
    }
    open var direction: Direction = .natural {
        didSet {
            guard oldValue != direction else { return }
            if resolved(oldValue) != resolved(direction) { measuredPreferredSize = nil }
            invalidateMetrics()
        }
    }
    open var backgroundStyle: BackgroundStyle = .automatic {
        didSet { setNeedsLayout() }
    }
    open var allowsContinuousInteraction = true {
        didSet { if !allowsContinuousInteraction { finishInteraction() } }
    }
    /// 在 `.valueChanged` 回调中区分单次翻页和连续拖动。
    public private(set) var interactionState: InteractionState = .none

    open var pageIndicatorTintColor: UIColor? { didSet { setNeedsLayout() } }
    open var currentPageIndicatorTintColor: UIColor? { didSet { setNeedsLayout() } }
    open var preferredIndicatorImage: UIImage? {
        didSet {
            guard oldValue !== preferredIndicatorImage else { return }
            preferred = preferredIndicatorImage.map(Artwork.init)
            reloadIndicators()
        }
    }

    open var preferredCurrentPageIndicatorImage: UIImage? {
        didSet {
            guard oldValue !== preferredCurrentPageIndicatorImage else { return }
            preferredSelected = preferredCurrentPageIndicatorImage.map(Artwork.init)
            reloadIndicators()
        }
    }

    open func indicatorImage(forPage page: Int) -> UIImage? { images[page]?.original }
    open func currentPageIndicatorImage(forPage page: Int) -> UIImage? { selectedImages[page]?.original }

    open func setIndicatorImage(_ image: UIImage?, forPage page: Int) {
        guard (0..<numberOfPages).contains(page) else { return }
        if let image, images[page]?.original == image { return }
        images[page] = image.map(Artwork.init)
        refreshIndicator(at: page)
    }

    open func setCurrentPageIndicatorImage(_ image: UIImage?, forPage page: Int) {
        guard (0..<numberOfPages).contains(page) else { return }
        if let image, selectedImages[page]?.original == image { return }
        selectedImages[page] = image.map(Artwork.init)
        refreshIndicator(at: page)
    }

    private var preferred: Artwork?
    private var preferredSelected: Artwork?
    // UIKit 首次测量后保留全局普通图的占位，换图只更新内容，直到逐页设置或布局环境改变。
    private var measuredPreferredSize: CGSize?
    private var measuredViewport: (available: CGFloat, length: CGFloat, thickness: CGFloat)?
    private var needsIndicatorReload = false
    private var images: [Int: Artwork] = [:]
    private var selectedImages: [Int: Artwork] = [:]
    private let backdrop = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private var progressFill: UIView?
    private var progressExtension: CGFloat = 0
    private var indicators: [UIImageView] = []
    private var slide: Slide?
    private var firstVisiblePage = 0
    private var touchOrigin: CGFloat?
    private var scrub: Scrub?
    private var edgeTask: Task<Void, Never>?
    private var discreteTask: Task<Void, Never>?
    private var stretch: CGFloat = 0
    private var displayedPage: Int?
    private var animatesChanges: Bool {
        window != nil && UIView.areAnimationsEnabled && !UIAccessibility.isReduceMotionEnabled
    }
    private let scrubPan = UIPanGestureRecognizer()
    private let scrubHold = UILongPressGestureRecognizer()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        isAccessibilityElement = showsIndicators
        accessibilityTraits.insert(.adjustable)
        backdrop.isUserInteractionEnabled = false
        backdrop.clipsToBounds = true
        addSubview(backdrop)
        if #available(iOS 17, *) {
            registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self,
                                     UITraitLayoutDirection.self]) { (control: QuickLayoutPageControl, _) in
                control.resetImageMeasurement()
            }
        }

        // 手势识别器只负责与滚动容器、导航返回手势仲裁。页码仍由 UIControl 跟踪触摸。
        scrubHold.addTarget(self, action: #selector(held))
        scrubHold.minimumPressDuration = 0.15
        for recognizer in [scrubHold, scrubPan] {
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesEnded = false
            addGestureRecognizer(recognizer)
        }
    }

    private func clampedPage(_ page: Int) -> Int {
        max(0, min(page, numberOfPages - 1))
    }

    private func resetImageMeasurement() {
        measuredPreferredSize = nil
        slide?.stop()
        measuredViewport = nil
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    private func reloadIndicators() {
        needsIndicatorReload = true
        for indicator in indicators { indicator.isHidden = true }
        setNeedsLayout()
    }

    private func artwork(for page: Int) -> Artwork? {
        if page == currentPage { return selectedImages[page] ?? images[page] ?? preferredSelected ?? preferred }
        return images[page] ?? preferred
    }

    private func refreshIndicator(at page: Int) {
        // 即使原本没有覆盖，传 nil 也会触发重新测量。逐页换图在布局前就更新当前可见的图片。
        resetImageMeasurement()
        let index = page - firstVisiblePage
        guard !needsIndicatorReload, indicators.indices.contains(index),
              page != currentPage || progress?.isProgressVisible != true else { return }
        prepare(indicators[index], for: artwork(for: page))
    }

    private func prepare(_ indicator: UIImageView, for artwork: Artwork?) {
        UIView.performWithoutAnimation {
            indicator.image = artwork?.display
            indicator.bounds.size = artwork?.size ?? Metrics.dot
        }
    }

    private func invalidateMetrics() {
        slide?.stop()
        measuredViewport = nil
        finishInteraction()
        displayedPage = nil
        isAccessibilityElement = showsIndicators
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    open override var isEnabled: Bool {
        didSet {
            if !isEnabled { finishInteraction() }
            setNeedsLayout()
        }
    }

    open override var semanticContentAttribute: UISemanticContentAttribute {
        didSet {
            if direction == .natural && UIView.userInterfaceLayoutDirection(for: oldValue) != effectiveUserInterfaceLayoutDirection {
                resetImageMeasurement()
            }
            setNeedsLayout()
        }
    }

    private var vertical: Bool { direction == .topToBottom || direction == .bottomToTop }

    private func resolved(_ direction: Direction) -> Direction {
        guard direction == .natural else { return direction }
        return effectiveUserInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
    }

    private var reversed: Bool {
        resolved(direction) == .rightToLeft || direction == .bottomToTop
    }

    private var showsIndicators: Bool {
        numberOfPages > 0 && !(hidesForSinglePage && numberOfPages == 1)
    }

    open override var accessibilityValue: String? {
        get {
            if let value = super.accessibilityValue { return value }
            guard showsIndicators else { return nil }
            let format = String(localized: "Page %ld of %ld", table: "PageControl", bundle: .module)
            return String.localizedStringWithFormat(format, currentPage + 1, numberOfPages)
        }
        set { super.accessibilityValue = newValue }
    }

    open override func accessibilityIncrement() { step(by: 1) }
    open override func accessibilityDecrement() { step(by: -1) }

    private func step(by delta: Int) {
        guard isEnabled, numberOfPages > 1 else { return }
        selectDiscretePage(currentPage + delta)
    }

    func selectDiscretePage(_ page: Int) {
        discreteTask?.cancel()
        interactionState = .discrete
        selectPage(page)
        guard window != nil else {
            interactionState = .none
            return
        }
        let delay: UInt64 = progress == nil ? 300_000_000 : 600_000_000
        discreteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, self?.interactionState == .discrete else { return }
            self?.interactionState = .none
        }
    }

    func selectPage(_ page: Int) {
        let target = clampedPage(page)
        guard target != currentPage else { return }
        currentPage = target
        sendActions(for: .valueChanged)
    }

    // 统一在沿翻页方向递增、以控件中心为原点的坐标系中计算点击和拖动。
    private func position(of touch: UITouch) -> CGFloat {
        let point = touch.location(in: self)
        let offset = vertical ? point.y - bounds.midY : point.x - bounds.midX
        return reversed ? -offset : offset
    }

    open override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard showsIndicators else { return false }
        return bounds.insetBy(dx: min(0, (bounds.width - 44) / 2),
                              dy: min(0, (bounds.height - 44) / 2)).contains(point)
    }

    open override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled, numberOfPages > 1 else { return false }
        touchOrigin = position(of: touch)
        return true
    }

    open override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === scrubPan {
            let velocity = scrubPan.velocity(in: self)
            let along = vertical ? velocity.y : velocity.x
            let across = vertical ? velocity.x : velocity.y
            return isEnabled && numberOfPages > 1 && allowsContinuousInteraction && abs(along) > abs(across)
        }
        if gestureRecognizer === scrubHold {
            return isEnabled && numberOfPages > 1 && allowsContinuousInteraction
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        if recognizer.state == .began, touchOrigin != nil { beginScrubbing() }
    }

    open override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard let touchOrigin else { return false }
        let offset = position(of: touch)
        if allowsContinuousInteraction && (scrub?.moved == true || abs(offset - touchOrigin) >= 5) {
            beginScrubbing()
            moveScrub(to: offset)
        }
        return true
    }

    open override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        guard touchOrigin != nil, let touch else {
            finishInteraction()
            return
        }
        let offset = position(of: touch)
        if interactionState == .continuous {
            if scrub?.moved == true { moveScrub(to: offset) }
            finishInteraction()
        } else {
            touchOrigin = nil
            guard point(inside: touch.location(in: self), with: event) else { return }
            let layout = metrics
            guard layout.pages.contains(currentPage) else { return }
            let delta = offset - layout.offset(for: currentPage)
            let currentWidth = layout.pitch(currentPage) * (progress == nil ? 1 : 2)
            if abs(delta) > currentWidth / 2 { step(by: delta > 0 ? 1 : -1) }
        }
    }

    open override func cancelTracking(with event: UIEvent?) {
        finishInteraction()
        super.cancelTracking(with: event)
    }

    open override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            slide?.stop()
            finishInteraction()
        } else {
            resetImageMeasurement()
        }
        progress?.updateClock()
    }

    private func beginScrubbing() {
        guard interactionState != .continuous, let touchOrigin else { return }
        discreteTask?.cancel()
        scrub = Scrub(layout: metrics, origin: touchOrigin, page: currentPage)
        interactionState = .continuous
        progress?.setVisible(false)
        updateStretch(touchOrigin)
        updateAppearance()
    }

    private func moveScrub(to offset: CGFloat) {
        guard var session = scrub else { return }
        updateStretch(offset)
        let target = session.move(to: offset)
        scrub = session
        let destination = clampedPage(target)
        // 一次触摸采样可能跨过多个槽位，仍按顺序通知每次翻页。
        let delta = destination > currentPage ? 1 : -1
        for _ in 0..<min(abs(destination - currentPage), session.layout.pages.count + 1) {
            guard scrub != nil else { return }
            let next = currentPage + delta
            selectPage(next)
            guard currentPage == next else { return }
        }
        scheduleEdgeStep()
    }

    private func updateStretch(_ offset: CGFloat) {
        guard let layout = scrub?.layout else { return }
        let limit = layout.edgeBoundary
        let amount = numberOfPages > layout.pages.count ? min(14, max(0, abs(offset) - limit) * 0.25) : 0
        let newValue = offset < 0 ? -amount : amount
        if stretch != newValue {
            stretch = newValue
            setNeedsLayout()
        }
    }

    private func scheduleEdgeStep() {
        edgeTask?.cancel()
        edgeTask = nil
        guard let session = scrub, session.edge != 0,
              clampedPage(currentPage + session.edge) != currentPage else { return }
        let remaining = max(0, session.deadline - CACurrentMediaTime())
        edgeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            guard !Task.isCancelled, let self, let edge = self.scrub?.edge else { return }
            self.scrub?.repeatStep()
            self.selectPage(self.currentPage + edge)
            self.scheduleEdgeStep()
        }
    }

    private func finishInteraction() {
        discreteTask?.cancel()
        edgeTask?.cancel()
        edgeTask = nil
        touchOrigin = nil
        scrub = nil
        stretch = 0
        let wasContinuous = interactionState == .continuous
        interactionState = .none
        if wasContinuous {
            progress?.setVisible(true)
            updateAppearance()
        }
    }

    private func updateAppearance() {
        setNeedsLayout()
        guard animatesChanges else { return }
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.layoutIfNeeded()
        }
    }

    private func sizes(for count: Int) -> IndicatorSizes {
        let size = measuredPreferredSize ?? preferred?.size ?? Metrics.dot
        // 零页或只查询有独立图片的页时，尚未用到全局图。
        if measuredPreferredSize == nil && count > 0 &&
            (count > images.count || (0..<count).contains { images[$0] == nil }) {
            measuredPreferredSize = size
        }
        return IndicatorSizes(vertical: vertical, preferred: size, overrides: images)
    }

    open func size(forNumberOfPages pageCount: Int) -> CGSize {
        sizes(for: pageCount).measure(count: pageCount, progress: progress != nil)
    }

    open override var intrinsicContentSize: CGSize {
        let sizes = sizes(for: numberOfPages)
        var result = sizes.measure(count: min(8, numberOfPages), progress: progress != nil, includeAllHeights: true)
        // 全部逐页指定时，UIKit 还会在五个最宽占位的预算内寻找更宽的连续区间。
        // 这只影响固有尺寸，size(forNumberOfPages:) 仍测量指定的前缀。
        if numberOfPages > 8, images.count == numberOfPages, progress == nil,
           let largest = images.keys.map(sizes.pitch).max() {
            let limit = 5 * largest + Metrics.endPadding
            if limit > sizes.along(result) {
                let fit = sizes.viewport(count: numberOfPages, available: limit, progress: false)
                if vertical { result.height = max(result.height, fit.length) }
                else { result.width = max(result.width, fit.length) }
            }
        }
        return result
    }

    open override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize }

    private var metrics: Metrics {
        let available = vertical ? bounds.height : bounds.width
        let sizes = sizes(for: numberOfPages)
        let reposition = displayedPage != currentPage || measuredViewport?.available != available
        // 连续拖动只改变可见范围，避免每帧重新扫描逐页图片。
        let viewport: (length: CGFloat, thickness: CGFloat)
        if let measuredViewport, measuredViewport.available == available {
            viewport = (measuredViewport.length, measuredViewport.thickness)
        } else {
            viewport = sizes.viewport(count: numberOfPages, available: available, progress: progress != nil)
            measuredViewport = (available, viewport.length, viewport.thickness)
        }
        return Metrics(count: numberOfPages, current: currentPage, start: firstVisiblePage, reposition: reposition,
                       viewport: viewport, sizes: sizes)
    }

    func updateProgressFill() {
        guard displayedPage == currentPage, let progressFill, let track = progressFill.superview,
              let progress else { return }
        let diameter = vertical ? track.bounds.width : track.bounds.height
        let full = vertical ? track.bounds.height : track.bounds.width
        let length = full - progressExtension * CGFloat(1 - progress.currentProgress)
        progressFill.frame = CGRect(
            x: reversed && !vertical ? track.bounds.width - length : 0,
            y: reversed && vertical ? track.bounds.height - length : 0,
            width: vertical ? diameter : length,
            height: vertical ? length : diameter
        )
    }

    private func retireProgressFill(animated: Bool) {
        guard let previous = progressFill else { return }
        progressFill = nil
        guard animated else {
            previous.removeFromSuperview()
            return
        }
        UIView.animate(withDuration: 0.25, delay: 0,
                       options: [.overrideInheritedDuration, .beginFromCurrentState, .allowUserInteraction]) {
            previous.alpha = 0
        } completion: { _ in previous.removeFromSuperview() }
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        let oldPage = displayedPage
        let animated = oldPage != nil && oldPage != currentPage && animatesChanges
        let oldPages = firstVisiblePage..<(firstVisiblePage + indicators.count)
        let available = vertical ? bounds.height : bounds.width
        if needsIndicatorReload || measuredViewport?.available != available || !animatesChanges ||
            progress?.isProgressVisible == true {
            slide?.stop()
        }
        var layout = slide?.layout ?? metrics
        if animated, let oldPage, slide == nil, !oldPages.isEmpty, !layout.pages.isEmpty, oldPages != layout.pages,
           !needsIndicatorReload, progress?.isProgressVisible != true {
            layout = layout.moving(to: CGFloat(firstVisiblePage), startSpan: layout.span, forward: false)
            slide = Slide(self, from: oldPage, layout: layout)
        }
        firstVisiblePage = layout.pages.lowerBound
        displayedPage = currentPage

        let active = interactionState == .continuous
        let showBackground = backgroundStyle == .prominent || (backgroundStyle == .automatic && active)
        let expanded = progress?.isProgressVisible == true && showsIndicators
        let extra = expanded ? layout.pitch(currentPage) : 0
        let length = layout.length + extra
        if !expanded || oldPage != currentPage {
            retireProgressFill(animated: animatesChanges && (animated || active))
        }

        // 自动样式以背景出现作为反馈。其余两种样式长按时，以整排中心为锚点放大。
        let zoom: CGFloat = active && backgroundStyle != .automatic && !UIAccessibility.isReduceMotionEnabled ? 1.05 : 1
        let sign: CGFloat = reversed ? -1 : 1
        let pull = UIAccessibility.isReduceMotionEnabled ? 0 : stretch
        func center(_ offset: CGFloat) -> CGPoint {
            let value = (offset * zoom + pull) * sign
            return CGPoint(x: bounds.midX + (vertical ? 0 : value), y: bounds.midY + (vertical ? value : 0))
        }
        let thickness = layout.thickness
        backdrop.bounds.size = vertical ? CGSize(width: thickness, height: length) : CGSize(width: length, height: thickness)
        backdrop.center = center(0)
        let along = zoom * (1 + abs(pull) * 0.0032)
        let across = zoom * (1 - abs(pull) * 0.0056)
        backdrop.transform = CGAffineTransform(scaleX: vertical ? across : along, y: vertical ? along : across)
        backdrop.layer.cornerRadius = thickness / 2
        let backgroundAlpha: CGFloat = showBackground && showsIndicators ? 1 : 0
        let changingBackdrop = oldPage != nil && backdrop.alpha != backgroundAlpha && animatesChanges
        backdrop.alpha = backgroundAlpha

        // 保留重叠页的视图，避免换页时所有图标在原地替换。
        let count = showsIndicators ? layout.pages.count : 0
        let reloading = needsIndicatorReload
        needsIndicatorReload = false
        // 全局换图时 UIKit 从末尾开始复用，外层 UIView 动画会让两侧图标交叉移动。
        if reloading && progressFill == nil {
            indicators.reverse()
            // 重叠时仍按页码绘制，后面的图标盖在前面。
            for indicator in indicators { bringSubviewToFront(indicator) }
        }
        func makeIndicator() -> UIImageView {
            let indicator = UIImageView()
            indicator.preferredSymbolConfiguration = Artwork.symbolConfiguration
            indicator.contentMode = .scaleToFill
            addSubview(indicator)
            return indicator
        }
        if !reloading && oldPages != layout.pages && count > 0 {
            // 只持有当前帧的图片。跨越很远时也不需要为中间的每一页创建视图。
            for (page, view) in zip(oldPages, indicators) where !layout.pages.contains(page) {
                view.removeFromSuperview()
            }
            indicators = layout.pages.map { page in
                oldPages.contains(page) ? indicators[page - oldPages.lowerBound] : makeIndicator()
            }
            for view in indicators { bringSubviewToFront(view) }
        } else {
            while indicators.count > count { indicators.removeLast().removeFromSuperview() }
            while indicators.count < count { indicators.append(makeIndicator()) }
        }
        let inactiveColor = pageIndicatorTintColor ?? UIColor.white.withAlphaComponent(showBackground ? 0.25 : 0.45)
        let activeColor = currentPageIndicatorTintColor ?? .white
        for (indicator, page) in zip(indicators, layout.pages) {
            let position = layout.offset(for: page)
            let selected = page == currentPage
            // 逐页普通图优先于全局选中图。选中只替换内容，始终使用普通图的占位尺寸。
            let normal = images[page] ?? preferred
            let isTrack = selected && expanded
            let artwork = isTrack ? nil : artwork(for: page)
            let image = artwork?.display
            if reloading {
                indicator.isHidden = false
                if !isTrack { prepare(indicator, for: artwork) }
            }
            let color = selected && !isTrack ? activeColor : inactiveColor
            let adjustment = selected ? 0 : (page < currentPage ? -extra / 2 : extra / 2)
            let offset = position + adjustment
            // 窗口增减页数时，选中页也可能暂时位于缩放区。
            let scale = zoom * (isTrack ? 1 : max(0.001, layout.scale(for: page)))
            var size = normal?.size ?? Metrics.dot
            var target = center(offset)
            if images[page] == nil {
                // 新图沿用原占位的左上角，偏移不随阅读方向翻转。
                target.x += (size.width - layout.sizes.preferred.width) * scale / 2
                target.y += (size.height - layout.sizes.preferred.height) * scale / 2
            }
            if image == nil && (normal?.original.isSymbolImage ?? true) {
                size.width = max(0, size.width - 2)
                size.height = max(0, size.height - 2)
            }
            if isTrack {
                if vertical { size.height += extra } else { size.width += extra }
            }
            let diameter = min(size.width, size.height)
            let move = {
                indicator.center = target
                indicator.bounds.size = size
                indicator.transform = CGAffineTransform(scaleX: scale, y: scale)
            }
            if animated && expanded {
                UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                               options: [.beginFromCurrentState, .allowUserInteraction], animations: move)
            } else {
                move()
            }
            indicator.clipsToBounds = isTrack || !indicator.subviews.isEmpty
            if isTrack {
                progressExtension = extra
                let progressFill = self.progressFill ?? UIView()
                self.progressFill = progressFill
                if progressFill.superview !== indicator { indicator.addSubview(progressFill) }
                progressFill.backgroundColor = activeColor
                progressFill.layer.cornerRadius = diameter / 2
                updateProgressFill()
            }
            indicator.layer.cornerRadius = image == nil ? diameter / 2 : 0
            if indicator.image !== image { indicator.image = image }
            let applyColor = {
                indicator.backgroundColor = image == nil ? color : .clear
                indicator.tintColor = color
            }
            let fading = animated && page == oldPage
            if fading || (animated && selected) || changingBackdrop {
                // 背景弹出时圆点应立即变色，只有原选中点需要较长的淡出。
                let duration = fading ? (interactionState == .discrete ? 0.125 : 0.25) : 0.015625
                UIView.animate(withDuration: duration, delay: 0, options: [
                    fading ? .curveEaseOut : .curveEaseInOut, .overrideInheritedDuration, .overrideInheritedCurve,
                    .beginFromCurrentState, .allowUserInteraction
                ], animations: applyColor)
            } else {
                applyColor()
            }
            indicator.alpha = isEnabled ? 1 : 0.45
        }
    }

}

private extension QuickLayoutPageControl {
    /// 固定手势起点与可见页范围，避免窗口滚动时把同一段手指位移重复换算成页码。
    struct Scrub {
        let layout: Metrics
        let originSlot: Int
        let page: Int
        var moved = false
        var edge = 0
        private var repeated = 0
        private var lastStep: CFTimeInterval = 0
        private var interval: TimeInterval = 0
        var deadline: CFTimeInterval { lastStep + interval }

        init(layout: Metrics, origin: CGFloat, page: Int) {
            self.layout = layout
            self.originSlot = layout.slot(at: origin)
            self.page = page
        }

        mutating func move(to offset: CGFloat) -> Int {
            moved = true
            guard !layout.pages.isEmpty else { return page }
            let delta = layout.slot(at: offset) - originSlot
            let margin = layout.margin
            let lower = layout.pages.lowerBound == 0 ? 0 : layout.pages.lowerBound + margin
            let upper = layout.pages.upperBound == layout.count ? layout.count - 1 : layout.pages.upperBound - margin - 1
            let steps = max(lower - page, min(upper - page, delta))
            let direction = delta > steps ? 1 : delta < steps ? -1 : 0
            if edge != direction {
                edge = direction
                lastStep = CACurrentMediaTime()
            }
            // 在边缘停留时逐页滚动。按 iOS 26 实测，越过边缘越远，间隔从约 0.85 秒缩短至 1/15 秒。
            let distance = max(0, abs(offset) - layout.edgeBoundary)
            interval = 1.0 / 15 + 0.8 * pow(max(0, 1 - Double(distance) / 90), 2.15)
            return page + steps + repeated
        }

        mutating func repeatStep() {
            repeated += edge
            lastStep = CACurrentMediaTime()
        }
    }

    /// 保留 API 传入的原图，仅在图片变化时生成显示用的模板和测量尺寸。
    struct Artwork {
        static let symbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small)
        let original: UIImage
        let display: UIImage
        let size: CGSize

        init(_ image: UIImage) {
            original = image
            if image.isSymbolImage {
                let base = Self.symbolConfiguration
                let configuration = image.configuration.map { base.applying($0) } ?? base
                size = image.withConfiguration(configuration).size
                display = image
            } else {
                let source = image.size
                // UIKit 以 42 点限制位图长边。横图的短边也超过 42 点时，按短边限制宽度。
                let limit: CGFloat = source.width > source.height ? max(42, source.height) : 42
                let longest = max(source.width, source.height)
                if longest > limit {
                    let scale = image.scale
                    func fitted(_ length: CGFloat) -> CGFloat {
                        max(1, floor(length * limit / longest * scale)) / scale
                    }
                    size = CGSize(width: fitted(source.width), height: fitted(source.height))
                } else {
                    size = source
                }
                display = image.withRenderingMode(.alwaysTemplate)
            }
        }
    }

    /// 只给页码施加弹簧。换目标时继承位置和速度，整排图标始终共享同一帧的几何信息。
    @MainActor final class Slide: NSObject {
        private weak var control: QuickLayoutPageControl?
        private var invalidateLink: (() -> Void)?
        private var time = CACurrentMediaTime()
        private var position: CGFloat
        private var velocity: CGFloat = 0
        private var target: CGFloat
        private var startSpan: CGFloat
        private var elapsed: TimeInterval = 0
        private(set) var layout: Metrics

        init(_ control: QuickLayoutPageControl, from page: Int, layout: Metrics) {
            self.control = control
            self.layout = layout
            startSpan = layout.span
            position = CGFloat(page)
            target = CGFloat(control.currentPage)
            super.init()
#if !targetEnvironment(macCatalyst)
            if #available(iOS 18, *) {
                let link = UIUpdateLink(view: control)
                var previous: CFTimeInterval?
                link.addAction(to: .beforeCATransactionCommit) { [weak self] _, info in
                    // UIKit 在提交时呈现上一轮更新的运动结果。显示回调可能跳帧或重复，
                    // 用同一视图的模型时间推进弹簧，不假设固定刷新率。
                    defer { previous = info.modelTime }
                    if let previous { self?.update(at: previous) }
                }
                link.requiresContinuousUpdates = true
                link.isEnabled = true
                invalidateLink = { link.isEnabled = false }
                return
            }
#endif
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            invalidateLink = { link.invalidate() }
        }

        func stop() {
            invalidateLink?()
            invalidateLink = nil
            control?.slide = nil
        }

        private func advance(to timestamp: CFTimeInterval) {
            let dt = timestamp - time
            guard dt > 0 else { return }
            time = timestamp
            elapsed += dt
            let previous = position
            let response = 0.2
            let dampingRatio = 0.95
            if #available(iOS 17, *) {
                let spring = Spring(response: response, dampingRatio: dampingRatio)
                spring.update(value: &position, velocity: &velocity, target: target, deltaTime: dt)
            } else {
                // iOS 15、16 没有 Spring.update，使用相同质量、刚度和阻尼的解析解。
                let frequency = 2 * Double.pi / response
                let damping = frequency * dampingRatio
                let omega = sqrt(frequency * frequency - damping * damping)
                let offset = position - target
                let decay = exp(-damping * dt)
                let sine = sin(omega * dt) / omega
                let cosine = cos(omega * dt)
                position = target + decay * (offset * cosine + (velocity + damping * offset) * sine)
                velocity = decay * (velocity * cosine - (damping * velocity + frequency * frequency * offset) * sine)
            }
            // 避免微小的过冲在临界宽度触发又一次滚动。
            if (previous - target) * (position - target) < 0 {
                position = target
                velocity = 0
            }
        }

        @objc private func tick(_ link: CADisplayLink) {
            update(at: link.timestamp)
        }

        private func update(at timestamp: CFTimeInterval) {
            guard let control, control.animatesChanges else {
                control?.setNeedsLayout()
                stop()
                return
            }
            // 先完成上个刷新周期，再接收新目标。不能用新目标反推已经过去的一帧。
            advance(to: timestamp)
            if target != CGFloat(control.currentPage) {
                target = CGFloat(control.currentPage)
                elapsed = 0
            }
            let finished = elapsed >= 0.3 || (position == target && velocity == 0)
            // 选中页在中间区域移动时，窗口保持不动。越过边缘后才跟随页码。
            let proposed = layout.firstPage(for: position)
            let first = finished ? proposed.rounded() : proposed
            layout = layout.moving(to: first, startSpan: startSpan, forward: target > position)
            if first == first.rounded() { startSpan = layout.span }
            control.setNeedsLayout()
            if finished {
                control.layoutIfNeeded()
                stop()
            }
        }
    }

    enum Edge {
        // 进入缩放区时先露出一个小点。后续用一条三次贝塞尔曲线过渡到原尺寸。
        private static let start = CGPoint(x: 0.021, y: 0.339)
        private static let end = CGPoint(x: 0.519, y: 0.712)

        static func scale(_ weight: CGFloat) -> CGFloat {
            guard weight > 0 else { return 0 }
            guard weight < 1 else { return 1 }
            let threshold: CGFloat = 0.13
            if weight <= threshold { return weight / 4 }
            let progress = (weight - threshold) / (1 - threshold)
            let value: CGFloat
            if #available(iOS 17, *) {
                let curve = UnitCurve.bezier(startControlPoint: .init(x: start.x, y: start.y),
                                             endControlPoint: .init(x: end.x, y: end.y))
                value = curve.value(at: progress)
            } else {
                value = bezier(progress)
            }
            return threshold / 4 + (1 - threshold / 4) * value
        }

        // 旧版 SDK 只公开控制点，按横坐标反求曲线参数。
        private static func bezier(_ progress: CGFloat) -> CGFloat {
            func component(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
                let u = 1 - t
                return 3 * u * t * (a * u + b * t) + t * t * t
            }
            var lower: CGFloat = 0
            var upper: CGFloat = 1
            for _ in 0..<16 {
                let t = (lower + upper) / 2
                if component(t, start.x, end.x) < progress { lower = t } else { upper = t }
            }
            return component((lower + upper) / 2, start.y, end.y)
        }
    }

    struct IndicatorSizes {
        let vertical: Bool
        let preferred: CGSize
        let overrides: [Int: Artwork]

        func along(_ size: CGSize) -> CGFloat { vertical ? size.height : size.width }
        func across(_ size: CGSize) -> CGFloat { vertical ? size.width : size.height }
        func pitch(_ page: Int) -> CGFloat { along(overrides[page]?.size ?? preferred) + Metrics.gap }

        /// 按相邻占位的半宽处理临界点。保留带符号的余量，不能在第一次超宽时截断。
        func capacity(from first: Int, count: Int, budget: CGFloat) -> Int {
            guard budget > 0, first < count else { return 0 }
            var remaining = budget
            var slots = 0
            let epsilon: CGFloat = 0.001
            while slots < count - first {
                let step = pitch(first + slots)
                guard remaining + epsilon >= step / 2 else { break }
                remaining -= step
                slots += 1
            }
            // 超出时由后续占位折算需要退回的格数；仍有空间时用前面的逐页图片补足。
            // 反复跨过半宽时，余量的符号会随着相邻图片的大小改变。
            func adjust(_ step: CGFloat) -> Bool {
                guard abs(remaining) + epsilon >= step / 2 else { return false }
                let delta = remaining > 0 ? 1 : -Int(((abs(remaining) + epsilon) / step).rounded())
                slots += delta
                remaining -= CGFloat(delta) * step
                return true
            }
            if remaining < 0 {
                for page in (first + slots)..<count {
                    if !adjust(pitch(page)) { break }
                }
            }
            if remaining + epsilon >= Metrics.gap / 2, first > 0, !overrides.isEmpty {
                if overrides.count == count {
                    for page in (0..<first).reversed() {
                        if !adjust(pitch(page)) { break }
                    }
                } else {
                    for page in overrides.keys.sorted(by: >) where page < first {
                        if !adjust(pitch(page)) { break }
                    }
                }
            }
            return max(0, slots)
        }

        // 背景取可容纳的连续区间中最宽的一组。只需遍历有覆盖图的邻域及一组普通图。
        func viewport(count: Int, available: CGFloat, progress: Bool) -> (length: CGFloat, thickness: CGFloat) {
            let limit = min(count, Metrics.maximum)
            let budget = available - Metrics.endPadding + 0.001
            let base = along(preferred) + Metrics.gap
            var height = overrides.count < count ? across(preferred) : 0
            var best: CGFloat = 0
            var next = 0
            func measure(from start: Int) {
                var used: CGFloat = 0
                var longest: CGFloat = 0
                for offset in 0..<min(limit, count - start) {
                    let step = pitch(start + offset)
                    used += step
                    if progress { longest = max(longest, step) }
                    guard used + longest <= budget else { break }
                    best = max(best, used + longest)
                }
            }
            for page in overrides.keys.sorted() {
                height = max(height, across(overrides[page]?.size ?? preferred))
                let first = max(next, page - limit + 1)
                if first > next { measure(from: next) }
                for start in first...page { measure(from: start) }
                next = page + 1
            }
            if next < count { measure(from: next) }
            return (best - (progress ? min(best, base) : 0) + Metrics.endPadding, height + 16)
        }

        func measure(count: Int, progress: Bool, includeAllHeights: Bool = false) -> CGSize {
            guard count > 0 else { return .zero }
            let base = along(preferred)
            var length = CGFloat(count) * (base + Metrics.gap) + Metrics.endPadding
            var height: CGFloat = 0
            var longest: CGFloat = 0
            var replaced = 0
            for (page, image) in overrides {
                if page < count || includeAllHeights { height = max(height, across(image.size)) }
                guard page < count else { continue }
                length += along(image.size) - base
                longest = max(longest, along(image.size))
                replaced += 1
            }
            if replaced < count {
                height = max(height, across(preferred))
                longest = max(longest, base)
            }
            if progress { length += longest + Metrics.gap }
            height += 16
            return vertical ? CGSize(width: height, height: length) : CGSize(width: length, height: height)
        }
    }

    /// 仅计算可见的指示器。点按、连续拖动和显示共用每个指示器的中心及边界。
    struct Metrics {
        static let dot = CGSize(width: 29.0 / 3, height: 29.0 / 3)
        static let gap: CGFloat = 8
        static let endPadding: CGFloat = 28 - gap
        static let maximum = 10

        let pages: Range<Int>
        let count: Int
        let margin: Int
        let capacity: Int
        let length: CGFloat
        let thickness: CGFloat
        let sizes: IndicatorSizes
        private let centers: [CGFloat]
        let span: CGFloat

        let first: CGFloat

        init(count: Int, current: Int, start: Int, reposition: Bool,
             viewport: (length: CGFloat, thickness: CGFloat), sizes: IndicatorSizes) {
            let first = reposition ? Self.firstPage(for: CGFloat(current), start: CGFloat(start), count: count,
                                                     length: viewport.length, sizes: sizes) : CGFloat(start)
            self.init(count: count, sizes: sizes, length: viewport.length, thickness: viewport.thickness,
                      first: first, startSpan: nil, forward: false)
        }

        private static func firstPage(for current: CGFloat, start: CGFloat, count: Int,
                                      length: CGFloat, sizes: IndicatorSizes, previousSlots: Int? = nil) -> CGFloat {
            let slots = sizes.capacity(from: Int(start), count: count, budget: length - endPadding)
            let inset = CGFloat(edgeCount(slots))
            let proposed = min(max(start, current - CGFloat(slots) + 1 + inset), current - inset)
            // 窗口扩容时选中页可能仍贴着原窗口的尾端。保留小数位置，避免提前跨过一格。
            let expanding = previousSlots.map { slots > $0 && current >= start + CGFloat($0 - 1 - edgeCount($0)) } ?? false
            let aligned = proposed == start && !expanding ? start.rounded() : proposed
            return max(0, min(CGFloat(count - slots), aligned))
        }

        func firstPage(for current: CGFloat) -> CGFloat {
            Self.firstPage(for: current, start: first, count: count, length: length, sizes: sizes, previousSlots: capacity)
        }

        func moving(to first: CGFloat, startSpan: CGFloat, forward: Bool) -> Metrics {
            Metrics(count: count, sizes: sizes, length: length, thickness: thickness,
                    first: first, startSpan: startSpan, forward: forward)
        }

        private init(count: Int, sizes: IndicatorSizes, length: CGFloat, thickness: CGFloat,
                     first: CGFloat, startSpan: CGFloat?, forward: Bool) {
            self.count = count
            self.sizes = sizes
            self.length = length
            self.thickness = thickness
            self.first = first
            let lower = Int(first)
            let fraction = first - CGFloat(lower)
            let budget = length - Self.endPadding
            // 在半页处切换容量。非整数位置需要额外绘制一张正进入或离开的图片。
            let nearest = Int(first.rounded())
            capacity = sizes.capacity(from: nearest, count: count, budget: budget)
            margin = Self.edgeCount(capacity)
            let upper = min(count, Int(ceil(first)) + capacity)
            pages = lower..<upper

            func width(at index: Int, slots: Int) -> CGFloat {
                let end = min(count, index + slots)
                var width = (index..<end).reduce(CGFloat.zero) { $0 + sizes.pitch($1) }
                // 末尾回填占位影响居中，但不会生成额外的页。
                let missing = slots - (end - index)
                if missing > 0 {
                    let widest = sizes.overrides.keys.lazy.map(sizes.pitch).max() ?? 0
                    let base = sizes.overrides.count < count ? sizes.along(sizes.preferred) + Self.gap : 0
                    width += CGFloat(missing) * max(widest, base)
                }
                return width
            }
            if let startSpan, fraction > 0 {
                // 正向移动时向下一整数窗口的宽度插值，反向时保留起始宽度直到落在整数页。
                if forward {
                    let slots = nearest == lower + 1 ? capacity :
                        sizes.capacity(from: lower + 1, count: count, budget: budget)
                    span = startSpan + (width(at: lower + 1, slots: slots) - startSpan) * fraction
                } else {
                    span = startSpan
                }
            } else {
                span = width(at: lower, slots: capacity)
            }
            var position = -span / 2 - fraction * sizes.pitch(lower)
            var points: [CGFloat] = []
            for page in pages {
                let pitch = sizes.pitch(page)
                points.append(position + pitch / 2)
                position += pitch
            }
            centers = points
        }

        static func edgeCount(_ visible: Int) -> Int { min(2, max(0, visible / 2 - 1)) }

        var edgeBoundary: CGFloat { max(0, (span - 3 * (sizes.along(sizes.preferred) + Self.gap)) / 2) }

        func pitch(_ page: Int) -> CGFloat { sizes.pitch(page) }

        func slot(at offset: CGFloat) -> Int {
            if offset <= -span / 2 { return -1 }
            for (index, center) in centers.enumerated() {
                if offset <= center + pitch(pages.lowerBound + index) / 2 { return index }
            }
            return pages.count
        }

        func offset(for page: Int) -> CGFloat {
            centers[page - pages.lowerBound]
        }

        func scale(for page: Int) -> CGFloat {
            let divisor = CGFloat(margin + 1)
            func weight(_ index: Int, from edge: CGFloat) -> CGFloat {
                if edge <= 0 { return 1 }
                if edge < 1 { return 1 - edge * max(0, 1 - CGFloat(index) / divisor) }
                return (CGFloat(index + 1) - edge) / divisor
            }
            let left = weight(page, from: first)
            let right = weight(count - 1 - page, from: CGFloat(count - capacity) - first)
            return Edge.scale(min(left, right))
        }
    }
}

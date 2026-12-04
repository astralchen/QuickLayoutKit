import UIKit

/// 用于选取数值的滑块，默认范围为 0...1，支持连续调节和离散刻度。
/// 按下发送 editingDidBegin，交互改变数值时发送 valueChanged，松手发送 editingDidEnd。
/// 系统取消触摸时恢复按下前的数值，宿主可通过 touchCancel 清理预览。
open class QuickLayoutSlider: UIControl {
    /// 滑块的显示样式。
    public enum Style: Int, Sendable {
        /// 显示轨道和滑块，按住时两者一起放大。
        case `default`
        /// 只显示轨道，按住时通过轨道加粗反馈拖动。
        case thumbless
    }

    /// 可随时切换样式，默认显示滑块。
    open var sliderStyle: Style = .default {
        didSet {
            guard oldValue != sliderStyle else { return }
            settleTask?.cancel()
            settleTask = nil
            updateAppearance()
            invalidateGeometry()
        }
    }

    /// 配置刻度、填充起点和可选区间。设为 nil 恢复连续调节。
    open var trackConfiguration: TrackConfiguration? {
        didSet {
            guard trackConfiguration != oldValue else { return }
            if let config = trackConfiguration {
                let range = config.selectableRange
                selectableTicks = config.ticks.filter { range.contains($0.position) }
            } else {
                selectableTicks = []
            }
            let needsHint = selectableTicks.contains { $0.image != nil || $0.title?.isEmpty == false }
            if reservesTickHint != needsHint {
                reservesTickHint = needsHint
                invalidateIntrinsicContentSize()
            }
            previousTrackingValue = nil
            marks.configuration = trackConfiguration
            marks.isHidden = trackConfiguration?.ticks.isEmpty ?? true
            value = progress
            setNeedsLayout()
        }
    }

    /// 设置数值只更新显示，超出范围的值会限制在两端。
    open var value: Float {
        get { progress }
        set {
            guard !newValue.isNaN else { return }
            let clamped = resolvedValue(newValue)
            guard progress != clamped else { return }
            progress = clamped
            setNeedsLayout()
        }
    }

    /// 轨道起点，默认值为 0。超过终点时会一并调整终点。
    open var minimumValue: Float {
        get { limits.lowerBound }
        set {
            guard newValue.isFinite else { return }
            limits = newValue...max(newValue, maximumValue)
        }
    }

    /// 轨道终点，默认值为 1。低于起点时会一并调整起点。
    open var maximumValue: Float {
        get { limits.upperBound }
        set {
            guard newValue.isFinite else { return }
            limits = min(minimumValue, newValue)...newValue
        }
    }

    /// 默认连续发送 valueChanged；关闭后仍实时显示拖动位置，在松手时发送最终变化。
    open var isContinuous: Bool = true

    /// 默认使用浅灰色填充轨道和深灰色剩余轨道，按住时增强对比。
    open var minimumTrackTintColor: UIColor? { didSet { updateAppearance() } }
    open var maximumTrackTintColor: UIColor? { didSet { updateAppearance() } }
    /// 滑块默认为白色。
    open var thumbTintColor: UIColor? { didSet { updateAppearance() } }

    /// 静止时的轨道高度和滑块尺寸，单位为点。
    open var trackHeight: CGFloat = 2 { didSet { invalidateGeometry() } }
    open var thumbSize = CGSize(width: 4, height: 4) { didSet { invalidateGeometry() } }

    /// 按住时仅改变外观，轨道两端和触摸区域保持稳定。设为 1 可关闭对应的放大效果。
    open var highlightedThumbScale: CGFloat = 2 { didSet { invalidateGeometry() } }
    open var highlightedTrackScale: CGFloat = 6 { didSet { invalidateGeometry() } }

    /// 为指定状态设置滑块、填充轨道或剩余轨道的图片。传入 nil 可移除该状态的图片。
    open func setThumbImage(_ image: UIImage?, for state: UIControl.State) {
        thumbImages[state.rawValue] = image
        updateAppearance()
    }

    open func setMinimumTrackImage(_ image: UIImage?, for state: UIControl.State) {
        minimumTrackImages[state.rawValue] = image
        updateAppearance()
    }

    open func setMaximumTrackImage(_ image: UIImage?, for state: UIControl.State) {
        maximumTrackImages[state.rawValue] = image
        updateAppearance()
    }

    open func thumbImage(for state: UIControl.State) -> UIImage? { thumbImages[state.rawValue] }
    open func minimumTrackImage(for state: UIControl.State) -> UIImage? { minimumTrackImages[state.rawValue] }
    open func maximumTrackImage(for state: UIControl.State) -> UIImage? { maximumTrackImages[state.rawValue] }

    /// 当前实际显示的图片。复合状态优先匹配，其次匹配单项状态，再回退到 normal。
    open var currentThumbImage: UIImage? { sliderStyle == .thumbless ? nil : resolvedImage(in: thumbImages) }
    open var currentMinimumTrackImage: UIImage? { resolvedImage(in: minimumTrackImages) }
    open var currentMaximumTrackImage: UIImage? { resolvedImage(in: maximumTrackImages) }

    /// 旁白每次调节的数值，默认移动全程的 5%。
    open var accessibilityStep: Float {
        get { customAccessibilityStep ?? Float(valueSpan * 0.05) }
        set { customAccessibilityStep = newValue }
    }

    /// 可选择以动画更新数值。程序设置数值不会发送 valueChanged。
    open func setValue(_ value: Float, animated: Bool) {
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            self.value = value
            return
        }
        layoutIfNeeded()
        self.value = value
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.layoutIfNeeded()
        }
    }

    private var limits: ClosedRange<Float> = 0...1 {
        didSet {
            value = progress
            setNeedsLayout()
        }
    }
    private var valueSpan: Double { Double(maximumValue) - Double(minimumValue) }
    private var customAccessibilityStep: Float?
    private let track = UIImageView()
    private let fill = UIImageView()
    private let thumb = UIImageView()
    private let marks = SliderTrackMarksView()
    private let tickHint = UILabel()
    private var reservesTickHint = false
    private static let hintSpacing: CGFloat = 2
    private static let nativeMinimumSize = UISlider().sizeThatFits(.zero)
    private var hintTick: TrackConfiguration.Tick?
    private var selectableTicks: [TrackConfiguration.Tick] = []
    private var thumbImages: [UInt: UIImage] = [:]
    private var minimumTrackImages: [UInt: UIImage] = [:]
    private var maximumTrackImages: [UInt: UIImage] = [:]
    private var progress: Float = 0
    private var initialValue: Float?
    private var previousTrackingValue: Float?
    lazy var tickFeedback: UISelectionFeedbackGenerator = {
        if #available(iOS 17.5, *) { return UISelectionFeedbackGenerator(view: self) }
        return UISelectionFeedbackGenerator()
    }()
    private var settleTask: Task<Void, Never>?
    private var previousTouch = CGPoint.zero
    private var touchDownY: CGFloat = 0
    private var scrubX: CGFloat = 0
    /// 手指向上移出普通拖动区域后，以四分之一速度调整数值。
    public private(set) var isPrecisionScrubbing = false
    // 纵向切换精度时通知宿主更新提示，即使数值没有改变。
    var precisionDidChange: ((Bool) -> Void)?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        isAccessibilityElement = true
        accessibilityTraits.insert(.adjustable)
        track.clipsToBounds = true
        thumb.contentMode = .scaleAspectFit
        addSubview(track)
        track.addSubview(fill)
        marks.backgroundColor = .clear
        marks.isOpaque = false
        marks.isUserInteractionEnabled = false
        marks.contentMode = .redraw
        marks.isHidden = true
        track.addSubview(marks)
        tickHint.font = .preferredFont(forTextStyle: .caption2)
        tickHint.adjustsFontForContentSizeCategory = true
        tickHint.isAccessibilityElement = false
        tickHint.lineBreakMode = .byTruncatingTail
        tickHint.isHidden = true
        addSubview(tickHint)
        addSubview(thumb)
        updateAppearance()
    }

    private var reservedThumbWidth: CGFloat {
        sliderStyle == .thumbless ? 0 : max(0, thumbSize.width) * max(1, highlightedThumbScale)
    }

    private func invalidateGeometry() {
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    /// 固有宽度由容器决定。预留展开后的轨道、滑块和可选提示所需的高度。
    open override var intrinsicContentSize: CGSize {
        let track = max(0, trackHeight)
        let knob = sliderStyle == .thumbless ? 0 : max(0, thumbSize.height)
        let held = artworkGeometry(track: track, knob: CGSize(width: 0, height: knob), held: true, released: false, usesCapsule: true)
        // 轨道中心会随展开向上移动，因此最上缘到中心的距离决定所需半高。
        let hint = reservesTickHint ? ceil(tickHint.font.lineHeight) + Self.hintSpacing : 0
        let height = max(held.track, held.knob.height) + 2 * (held.lift + hint)
        return CGSize(width: UIView.noIntrinsicMetric, height: max(Self.nativeMinimumSize.height, ceil(height)))
    }

    /// 接受水平提议，至少给两端滑块各留一份宽度。无界提议返回可用的最小尺寸。
    open override func sizeThatFits(_ size: CGSize) -> CGSize {
        let minimum = max(Self.nativeMinimumSize.width, 2 * reservedThumbWidth)
        let width = size.width.isFinite && size.width < .greatestFiniteMagnitude ? max(minimum, size.width) : minimum
        return CGSize(width: width, height: intrinsicContentSize.height)
    }

    open override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) { return true }
        guard !bounds.isEmpty, bounds.height < 44 else { return false }
        return bounds.insetBy(dx: 0, dy: (bounds.height - 44) / 2).contains(point)
    }

    open override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if reservesTickHint, previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            tickHint.font = .preferredFont(forTextStyle: .caption2, compatibleWith: traitCollection)
            hintTick = nil
            tickHint.isHidden = true
            invalidateGeometry()
        }
    }

    open override func tintColorDidChange() {
        super.tintColorDidChange()
        updateAppearance()
        hintTick = nil
        tickHint.isHidden = true
        setNeedsLayout()
    }

    private func updateAppearance() {
        func apply(_ image: UIImage?, color: UIColor, to view: UIImageView) {
            view.image = image
            view.tintColor = color
            view.backgroundColor = image == nil ? color : .clear
        }
        let held = initialValue != nil
        let filledWhite: CGFloat = held ? 208 : (settleTask == nil ? 154 : 201)
        apply(currentMinimumTrackImage, color: minimumTrackTintColor ?? UIColor(white: filledWhite / 255, alpha: 1), to: fill)
        apply(currentMaximumTrackImage, color: maximumTrackTintColor ?? UIColor(white: (held ? 45 : 54) / 255, alpha: 1), to: track)
        apply(currentThumbImage, color: thumbTintColor ?? .white, to: thumb)
        thumb.isHidden = sliderStyle == .thumbless
        tickHint.textColor = thumbTintColor ?? .white
    }

    private func resolvedImage(in images: [UInt: UIImage]) -> UIImage? {
        var appearance = state
        if initialValue != nil { appearance.insert(.highlighted) }
        if let exact = images[appearance.rawValue] { return exact }
        for flag: UIControl.State in [.disabled, .highlighted, .selected, .focused] where appearance.contains(flag) {
            if let image = images[flag.rawValue] { return image }
        }
        return images[UIControl.State.normal.rawValue]
    }

    open override var isHighlighted: Bool { didSet { updateAppearance() } }
    open override var isSelected: Bool { didSet { updateAppearance() } }

    open override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateAppearance()
    }

    open override var isEnabled: Bool {
        didSet {
            guard oldValue != isEnabled else { return }
            if !isEnabled, initialValue != nil {
                cancelTracking(with: nil)
                sendActions(for: .touchCancel)
            }
            updateAppearance()
            track.alpha = isEnabled ? 1 : 0.45
            thumb.alpha = track.alpha
        }
    }

    /// 返回静止轨道的位置。带滑块时为放大预留空间，纯轨道样式使用整个宽度。
    open func trackRect(forBounds bounds: CGRect) -> CGRect {
        let width = max(0, bounds.width - reservedThumbWidth)
        let height = max(0, trackHeight)
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    /// 返回给定数值的滑块位置。纯轨道样式用零尺寸矩形标记填充终点和触摸位置。
    open func thumbRect(forBounds bounds: CGRect, trackRect rect: CGRect, value: Float) -> CGRect {
        let fraction = fraction(for: value)
        let x = rect.minX + (isRightToLeft ? 1 - fraction : fraction) * rect.width
        if sliderStyle == .thumbless { return CGRect(x: x, y: rect.midY, width: 0, height: 0) }
        let size = CGSize(width: max(0, thumbSize.width), height: max(0, thumbSize.height))
        return CGRect(x: x - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    private var isRightToLeft: Bool { effectiveUserInterfaceLayoutDirection == .rightToLeft }

    private func fraction(for value: Float) -> CGFloat {
        guard valueSpan > 0 else { return 0 }
        return CGFloat(min(1, max(0, (Double(value) - Double(minimumValue)) / valueSpan)))
    }

    private func value(at position: Float) -> Float {
        if position <= 0 { return minimumValue }
        if position >= 1 { return maximumValue }
        return Float(Double(minimumValue) + Double(position) * valueSpan)
    }

    // 刻度已按位置排序。吸附和跨刻度检测都用二分查找。
    private func firstTickIndex(where matches: (TrackConfiguration.Tick) -> Bool) -> Int {
        var low = 0
        var high = selectableTicks.count
        while low < high {
            let mid = low + (high - low) / 2
            if matches(selectableTicks[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }

    private func nearestTick(to position: Float) -> TrackConfiguration.Tick? {
        guard !selectableTicks.isEmpty else { return nil }
        let low = firstTickIndex { $0.position >= position }
        if low == 0 { return selectableTicks[0] }
        let left = selectableTicks[low - 1]
        guard low < selectableTicks.count else { return left }
        let right = selectableTicks[low]
        return position - left.position <= right.position - position ? left : right
    }

    private func resolvedValue(_ proposed: Float) -> Float {
        let clamped = min(maximumValue, max(minimumValue, proposed))
        guard let config = trackConfiguration else { return clamped }
        let range = config.selectableRange
        let position = Float(fraction(for: clamped))
        if config.allowsTickValuesOnly, let tick = nearestTick(to: position) {
            return value(at: tick.position)
        }
        return min(value(at: range.upperBound), max(value(at: range.lowerBound), clamped))
    }

    private var currentTick: TrackConfiguration.Tick? {
        guard let tick = nearestTick(to: Float(fraction(for: value))), value(at: tick.position) == value else { return nil }
        return tick
    }

    private func layoutTickHint(above top: CGFloat, at x: CGFloat) {
        let tick = initialValue == nil ? nil : currentTick
        if tick != hintTick {
            hintTick = tick
            let text = NSMutableAttributedString(string: "")
            if let image = tick?.image, image.size.height > 0 {
                let attachment = NSTextAttachment()
                if image.renderingMode == .alwaysTemplate || (image.isSymbolImage && image.renderingMode != .alwaysOriginal) {
                    attachment.image = image.withTintColor(tickHint.textColor, renderingMode: .alwaysOriginal)
                } else {
                    attachment.image = image
                }
                let height = tickHint.font.capHeight
                attachment.bounds = CGRect(x: 0, y: 0, width: height * image.size.width / image.size.height, height: height)
                text.append(NSAttributedString(attachment: attachment))
            }
            if let title = tick?.title, !title.isEmpty {
                text.append(NSAttributedString(string: (text.length == 0 ? "" : " ") + title))
            }
            tickHint.attributedText = text
            tickHint.isHidden = text.length == 0
        }
        guard !tickHint.isHidden else { return }
        let size = tickHint.sizeThatFits(bounds.size)
        let width = min(bounds.width, ceil(size.width))
        let left = max(bounds.minX, min(bounds.maxX - width, x - width / 2))
        tickHint.frame = CGRect(x: left, y: max(bounds.minY, top - size.height - Self.hintSpacing),
                                width: width, height: size.height)
    }

    private func artworkGeometry(track: CGFloat, knob: CGSize, held: Bool, released: Bool,
                                 usesCapsule: Bool) -> (track: CGFloat, knob: CGSize, lift: CGFloat) {
        let trackScale = max(1, highlightedTrackScale)
        let thumbScale = max(1, highlightedThumbScale)
        let height = track * (held ? trackScale : (released ? min(2, trackScale) : 1))
        let scale = held ? thumbScale : (released ? min(1.5, thumbScale) : 1)
        var size = CGSize(width: knob.width * scale, height: knob.height * scale)
        if sliderStyle == .default, held, usesCapsule, scale > 1 {
            size.height = max(size.height, height + knob.height)
        }
        return (height, size, max(height - track, size.height - knob.height) / 2)
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        let rect = trackRect(forBounds: bounds)
        let knob = thumbRect(forBounds: bounds, trackRect: rect, value: value)
        let held = initialValue != nil
        let released = settleTask != nil
        let (height, thumbSize, lift) = artworkGeometry(track: rect.height, knob: knob.size, held: held,
                                                       released: released, usesCapsule: currentThumbImage == nil)
        track.bounds.size = CGSize(width: rect.width, height: height)
        track.center = CGPoint(x: rect.midX, y: rect.midY - lift)
        track.layer.cornerRadius = height / 2
        let x = min(rect.width, max(0, knob.midX - rect.minX))
        let neutral = trackConfiguration?.neutralValue ?? 0
        let origin: CGFloat
        if neutral.isFinite && neutral > 0 {
            let anchor = thumbRect(forBounds: bounds, trackRect: rect, value: value(at: neutral))
            origin = min(rect.width, max(0, anchor.midX - rect.minX))
        } else {
            origin = isRightToLeft ? rect.width : 0
        }
        fill.frame = CGRect(x: min(x, origin), y: 0, width: abs(x - origin), height: height)
        marks.frame = track.bounds
        marks.filledRange = min(x, origin)...max(x, origin)
        marks.rightToLeft = isRightToLeft
        thumb.bounds.size = thumbSize
        thumb.center = CGPoint(x: knob.midX, y: knob.midY - lift)
        thumb.layer.cornerRadius = min(thumbSize.width, thumbSize.height) / 2
        layoutTickHint(above: min(track.frame.minY, thumb.frame.minY), at: knob.midX)
    }

    private func animateTrackingAppearance() {
        setNeedsLayout()
        let changes = {
            self.updateAppearance()
            self.layoutIfNeeded()
        }
        if UIAccessibility.isReduceMotionEnabled {
            UIView.performWithoutAnimation(changes)
        } else {
            UIView.animate(withDuration: 0.15, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
                           animations: changes)
        }
    }

    private func trackTouch(_ point: CGPoint) {
        let fine = touchDownY - point.y >= (isPrecisionScrubbing ? 36 : 44)
        if fine != isPrecisionScrubbing {
            isPrecisionScrubbing = fine
            precisionDidChange?(fine)
        }
        scrubX += (point.x - previousTouch.x) * (fine ? 0.25 : 1)
        previousTouch = point
        updateValue(at: scrubX)
    }

    private func updateValue(at x: CGFloat) {
        let rect = trackRect(forBounds: bounds)
        let start = thumbRect(forBounds: bounds, trackRect: rect, value: minimumValue).midX
        let end = thumbRect(forBounds: bounds, trackRect: rect, value: maximumValue).midX
        guard start != end else { return }
        let fraction = Double(min(1, max(0, (x - start) / (end - start))))
        let previousValue = value
        // 连续模式保留自由拖动，在刻度附近提供很小的吸附区，方便选中刻度。
        if trackConfiguration?.allowsTickValuesOnly == false,
           let tick = nearestTick(to: Float(fraction)),
           abs(CGFloat(tick.position) - CGFloat(fraction)) * abs(end - start) <= 3 {
            value = value(at: tick.position)
        } else {
            value = value(at: Float(fraction))
        }
        if !selectableTicks.isEmpty, value != (previousTrackingValue ?? previousValue) {
            if currentTick != nil || crossedTick(from: previousTrackingValue, to: value) {
                tickFeedback.selectionChanged()
                tickFeedback.prepare()
            }
        }
        previousTrackingValue = value
        if isContinuous, value != previousValue { sendActions(for: .valueChanged) }
    }

    // 两次触摸采样可以跨过吸附区；一次移动最多反馈一次，离开刚命中的刻度时不重复反馈。
    private func crossedTick(from previous: Float?, to current: Float) -> Bool {
        guard let previous else { return false }
        let lower = min(previous, current)
        let upper = max(previous, current)
        let index = firstTickIndex { value(at: $0.position) > lower }
        return index < selectableTicks.count && value(at: selectableTicks[index].position) < upper
    }

    private func changeValue(to newValue: Float, notify: Bool) {
        let previous = value
        value = newValue
        if notify, value != previous { sendActions(for: .valueChanged) }
    }

    open override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled, valueSpan > 0, trackRect(forBounds: bounds).width > 0 else { return false }
        let point = touch.location(in: self)
        previousTouch = point
        touchDownY = point.y
        scrubX = point.x
        isPrecisionScrubbing = false
        settleTask?.cancel()
        settleTask = nil
        layoutIfNeeded()
        initialValue = value
        previousTrackingValue = nil
        if !selectableTicks.isEmpty { tickFeedback.prepare() }
        animateTrackingAppearance()
        sendActions(for: .editingDidBegin)
        guard initialValue != nil else { return false }
        trackTouch(touch.location(in: self))
        return true
    }

    open override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard initialValue != nil else { return false }
        trackTouch(touch.location(in: self))
        return true
    }

    open override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        guard initialValue != nil else { return }
        if let touch { trackTouch(touch.location(in: self)) }
        guard let startingValue = initialValue else { return }
        initialValue = nil
        isPrecisionScrubbing = false
        if currentThumbImage == nil {
            settleTask = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
                self?.settleTask = nil
                self?.animateTrackingAppearance()
            }
        }
        animateTrackingAppearance()
        if !isContinuous, value != startingValue { sendActions(for: .valueChanged) }
        sendActions(for: .editingDidEnd)
    }

    open override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        guard let initialValue else { return }
        self.initialValue = nil
        isPrecisionScrubbing = false
        value = initialValue
        animateTrackingAppearance()
    }

    open override var accessibilityValue: String? {
        get {
            let reading = super.accessibilityValue ?? Double(fraction(for: value)).formatted(.percent.precision(.fractionLength(0)))
            guard let title = currentTick?.title, !title.isEmpty else { return reading }
            return reading + "，" + title
        }
        set { super.accessibilityValue = newValue }
    }

    open override func accessibilityIncrement() { adjust(by: accessibilityStep) }
    open override func accessibilityDecrement() { adjust(by: -accessibilityStep) }

    private func adjust(by step: Float) {
        guard isEnabled, accessibilityStep.isFinite, accessibilityStep > 0 else { return }
        if trackConfiguration?.allowsTickValuesOnly == true, !selectableTicks.isEmpty {
            // 旁白一次选择一个可用刻度，保证步长小于刻度间距时也能前进。
            let next = step > 0
                ? selectableTicks.first { value(at: $0.position) > value }
                : selectableTicks.last { value(at: $0.position) < value }
            if let next { changeValue(to: value(at: next.position), notify: true) }
        } else {
            changeValue(to: value + step, notify: true)
        }
    }
}

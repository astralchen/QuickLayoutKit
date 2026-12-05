import UIKit

/// 沿垂直方向随内容增高的多行文本框，默认从一行开始，无行数上限。
/// 容器提供宽度，Auto Layout 或 QuickLayout 根据换行后的内容测量高度。
@MainActor
open class QuickLayoutTextField: UITextView {
    /// 文本框自身的边框。所有样式均保留调用方配置的文本内边距。
    public final class TextFieldStyle: Equatable, Sendable {
        /// 解析圆角时的布局快照，高度均含文本容器的上下内边距，单位为点。
        public struct ResolutionContext {
            /// 当前文本框的可见尺寸。
            public let size: CGSize
            /// 当前字体和内边距下，一行正文所需的自然高度。
            public let singleLineHeight: CGFloat
            /// 按当前宽度排版后，整段正文所需的高度，尚未套用高度上下限。
            public let contentHeight: CGFloat
            /// 当前视图的显示环境，包括内容字号类别和界面外观。
            public let traitCollection: UITraitCollection
            /// 当前可绘制的最大圆角，为短边的一半。
            public var maximumCornerRadius: CGFloat { min(size.width, size.height) / 2 }
        }

        /// 无边框样式，适合由外层输入栏绘制背景。
        public static let plain = TextFieldStyle(resolver: nil)
        /// 适合多行编辑区，半径取短边的四分之一，最多 16 点。
        public static let roundedBorder = custom { min($0.maximumCornerRadius / 2, 16) }
        /// 单行呈胶囊形；增加行数或预留更大的最小高度时，两侧直边延长。
        public static let message = custom { $0.singleLineHeight / 2 }

        /// 在主线程根据当前布局返回圆角半径。负值和非有限值按零处理。
        public static func custom(resolver: @escaping @MainActor @Sendable (ResolutionContext) -> CGFloat) -> TextFieldStyle {
            TextFieldStyle(resolver: resolver)
        }

        fileprivate let resolver: (@MainActor @Sendable (ResolutionContext) -> CGFloat)?
        private init(resolver: (@MainActor @Sendable (ResolutionContext) -> CGFloat)?) {
            self.resolver = resolver
        }

        /// 预设样式可直接比较；每次调用 custom 都创建独立的样式。
        public static func == (lhs: TextFieldStyle, rhs: TextFieldStyle) -> Bool { lhs === rhs }
    }

    /// 文本框样式，默认为 `.plain`。可见边框使用系统分隔线颜色和一像素线宽。
    public var textFieldStyle: TextFieldStyle = .plain {
        didSet { updateBorderAppearance() }
    }

    /// 设置文本框样式，并返回当前文本框以继续配置行数。
    @discardableResult
    public func textFieldStyle(_ style: TextFieldStyle) -> Self {
        textFieldStyle = style
        return self
    }

    /// 编辑器为空时显示的提示文字。设置普通文本会替换原有的富文本样式。
    open var placeholder: String? {
        get { attributedPlaceholder?.string }
        set { attributedPlaceholder = newValue.map { NSAttributedString(string: $0) } }
    }

    /// 带样式的占位文本。赋值时复制，设为 nil 会清除提示。
    @NSCopying open var attributedPlaceholder: NSAttributedString? {
        didSet { updatePlaceholderAppearance() }
    }

    private var visibleLines: (minimum: Int, maximum: Int?) = (1, nil) {
        didSet { refreshHeight() }
    }

    /// 设置最大可见行数。默认值为 nil，文本框按内容增高。仅指定上限时，空文本占一行。
    /// 超出上限后在文本框内滚动。传入 nil 可清除已有的行数限制和预留空间。
    /// 行数小于一时按一行计算。每次调用都会替换之前的行数限制。
    @discardableResult
    public func lineLimit(_ number: Int?) -> Self {
        visibleLines = (minimum: 1, maximum: number)
        return self
    }

    /// 至少预留指定行数，随后按内容继续增高。
    @discardableResult
    public func lineLimit(_ limit: PartialRangeFrom<Int>) -> Self {
        visibleLines = (minimum: limit.lowerBound, maximum: nil)
        return self
    }

    /// 从一行随内容增高，最多显示指定行数。
    @discardableResult
    public func lineLimit(_ limit: PartialRangeThrough<Int>) -> Self {
        lineLimit(limit.upperBound)
    }

    /// 将可见行数限制在闭区间内，空文本也预留下限行数的高度。
    @discardableResult
    public func lineLimit(_ limit: ClosedRange<Int>) -> Self {
        visibleLines = (minimum: limit.lowerBound, maximum: limit.upperBound)
        return self
    }

    /// 设置最大行数。reservesSpace 为 true 时始终预留该行数的高度。
    @discardableResult
    public func lineLimit(_ limit: Int, reservesSpace: Bool) -> Self {
        visibleLines = (minimum: reservesSpace ? limit : 1, maximum: limit)
        return self
    }

    /// 是否在编辑时为高度变化添加动画。系统开启“减弱动态效果”时直接应用新高度。
    public var animateHeightChange = true

    /// 高度动画的时长，单位为秒。默认 0.2 秒，设为 0 时立即应用新高度。
    public var animationDuration: TimeInterval = 0.2

    /// 父布局分配的高度不足以显示正文时，允许在输入框内滚动。默认仅在超出行数上限时滚动。
    public var scrollsWhenHeightConstrained = false {
        didSet { refreshHeight() }
    }

    private var isConfigured = false
    private var measuredContentHeight: CGFloat = 0
    private var measuredWidth: CGFloat = 0
    private var measuredLineFragmentPadding: CGFloat = 0
    private var displayedHeight: CGFloat?
    private var isRefreshing = false
    private var heightAnimator: UIViewPropertyAnimator?
    private var lineHeightFont: UIFont?
    private var lineHeights: [Int: CGFloat] = [:]
    private let placeholderLabel = UILabel()

    public override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        configure()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        if font == nil { font = .preferredFont(forTextStyle: .body) }
        adjustsFontForContentSizeCategory = true
        isScrollEnabled = false
        placeholderLabel.numberOfLines = 0
        placeholderLabel.isUserInteractionEnabled = false
        placeholderLabel.isAccessibilityElement = false
        addSubview(placeholderLabel)
        isConfigured = true
        updatePlaceholderAppearance()
        NotificationCenter.default.addObserver(self, selector: #selector(editingChanged),
                                               name: UITextView.textDidChangeNotification, object: self)
        refreshHeight()
    }

    public override var text: String! {
        didSet { refreshHeight(animated: isFirstResponder) }
    }
    public override var attributedText: NSAttributedString! {
        didSet { refreshHeight(animated: isFirstResponder) }
    }
    public override var font: UIFont? {
        didSet {
            updatePlaceholderAppearance()
            refreshHeight()
        }
    }
    public override var textAlignment: NSTextAlignment {
        didSet { updatePlaceholderAppearance() }
    }
    public override var textContainerInset: UIEdgeInsets {
        didSet {
            if textContainerInset.top != oldValue.top || textContainerInset.bottom != oldValue.bottom {
                lineHeights.removeAll(keepingCapacity: true)
            }
            refreshHeight()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if !hasCurrentMeasurement {
            refreshHeight()
        } else if scrollsWhenHeightConstrained, let displayedHeight {
            updateScrolling(fittedHeight: displayedHeight)
        }
        if textFieldStyle != .plain { updateBorderRadius() }
        updatePlaceholderVisibility()
        guard !placeholderLabel.isHidden else { return }
        // 与正文共用文本容器的内边距和行片段留白，提示文字不参与编辑器高度测量。
        let padding = textContainer.lineFragmentPadding
        let width = max(0, bounds.width - textContainerInset.left - textContainerInset.right - 2 * padding)
        let size = placeholderLabel.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: textContainerInset.left + padding, y: textContainerInset.top,
                                        width: width, height: size.height)
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if textFieldStyle != .plain { updateBorderAppearance() }
    }

    private func updateBorderAppearance() {
        layer.borderWidth = textFieldStyle != .plain ? 1 / max(1, traitCollection.displayScale) : 0
        layer.borderColor = textFieldStyle != .plain ? UIColor.separator.resolvedColor(with: traitCollection).cgColor : nil
        updateBorderRadius()
    }

    private func updateBorderRadius() {
        guard let resolver = textFieldStyle.resolver else {
            layer.cornerRadius = 0
            return
        }
        let contentHeight = hasCurrentMeasurement
            ? measuredContentHeight : measurement(width: bounds.width).contentHeight
        let context = TextFieldStyle.ResolutionContext(
            size: bounds.size, singleLineHeight: heightForLines(1),
            contentHeight: contentHeight, traitCollection: traitCollection
        )
        let value = resolver(context)
        let radius = value.isFinite ? min(max(0, value), context.maximumCornerRadius) : 0
        if layer.cornerRadius != radius { layer.cornerRadius = radius }
    }

    private func updatePlaceholderAppearance() {
        guard isConfigured else { return }
        placeholderLabel.font = font ?? .preferredFont(forTextStyle: .body)
        placeholderLabel.textColor = .placeholderText
        placeholderLabel.textAlignment = textAlignment
        placeholderLabel.attributedText = attributedPlaceholder
        updatePlaceholderVisibility()
        setNeedsLayout()
    }

    private func updatePlaceholderVisibility() {
        placeholderLabel.isHidden = textStorage.length > 0 || (placeholderLabel.attributedText?.length ?? 0) == 0
    }

    @objc private func editingChanged() {
        refreshHeight(animated: true)
    }

    private func heightForLines(_ count: Int) -> CGFloat {
        let font = font ?? .preferredFont(forTextStyle: .body)
        if lineHeightFont != font {
            lineHeightFont = font
            lineHeights.removeAll(keepingCapacity: true)
        }

        // 将内边距交给 UIKit 一起取整，让预留和上限与同样行数的正文对齐。
        let lines = max(1, count)
        let sampledLines = min(lines, 64)
        let sampledHeight = measuredHeight(for: sampledLines, font: font)
        guard lines > sampledLines else { return sampledHeight }

        // 上限可以任意大，避免为极大的行数创建整段测量文本。
        let firstHeight = measuredHeight(for: 1, font: font)
        let lineAdvance = (sampledHeight - firstHeight) / CGFloat(sampledLines - 1)
        return ceil(firstHeight + CGFloat(lines - 1) * lineAdvance)
    }

    private func measuredHeight(for lines: Int, font: UIFont) -> CGFloat {
        if let height = lineHeights[lines] { return height }
        let sample = UITextView()
        sample.font = font
        sample.textContainerInset = UIEdgeInsets(top: textContainerInset.top, left: 0,
                                                bottom: textContainerInset.bottom, right: 0)
        sample.text = String(repeating: "x\n", count: lines - 1) + "x"
        let proposal = CGSize(width: 1024, height: CGFloat.greatestFiniteMagnitude)
        let height = ceil(sample.sizeThatFits(proposal).height)
        lineHeights[lines] = height
        return height
    }

    private func measurement(width: CGFloat) -> (height: CGFloat, contentHeight: CGFloat) {
        let minimum = heightForLines(visibleLines.minimum)
        guard width > 0 else { return (minimum, 0) }
        let maximum = visibleLines.maximum.map(heightForLines) ?? .infinity
        let natural = ceil(super.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height)
        return (min(max(natural, minimum), maximum), natural)
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = size.width.isFinite && size.width < .greatestFiniteMagnitude
            ? max(0, size.width) : max(0, bounds.width)
        return CGSize(width: width, height: measurement(width: width).height)
    }

    public override var intrinsicContentSize: CGSize {
        let height = hasCurrentMeasurement ? displayedHeight : nil
        return CGSize(width: UIView.noIntrinsicMetric, height: height ?? measurement(width: bounds.width).height)
    }

    private var hasCurrentMeasurement: Bool {
        measuredWidth == bounds.width && measuredLineFragmentPadding == textContainer.lineFragmentPadding
    }

    private func updateScrolling(fittedHeight: CGFloat) {
        var availableHeight = fittedHeight
        if scrollsWhenHeightConstrained, bounds.height > 0 {
            let visibleHeight = bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
            availableHeight = min(fittedHeight, visibleHeight)
        }
        let shouldScroll = measuredContentHeight > availableHeight
        guard isScrollEnabled != shouldScroll else { return }
        isScrollEnabled = shouldScroll
        if shouldScroll, isFirstResponder { scrollRangeToVisible(selectedRange) }
    }

    private func refreshHeight(animated: Bool = false) {
        guard isConfigured else { return }
        updatePlaceholderVisibility()
        guard !isRefreshing, bounds.width > 0 else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let widthChanged = measuredWidth != bounds.width
        measuredWidth = bounds.width
        measuredLineFragmentPadding = textContainer.lineFragmentPadding
        let result = measurement(width: measuredWidth)
        if result.contentHeight != measuredContentHeight {
            measuredContentHeight = result.contentHeight
            if textFieldStyle != .plain { setNeedsLayout() }
        }
        updateScrolling(fittedHeight: result.height)
        guard widthChanged || result.height != displayedHeight else { return }
        let shouldAnimate = animated && animateHeightChange && animationDuration.isFinite && animationDuration > 0
            && displayedHeight != nil && !widthChanged && window != nil
            && UIView.areAnimationsEnabled && !UIAccessibility.isReduceMotionEnabled
        // 在当前可见高度结束上一段动画，让连续换行或删除触发的新动画从这里接续。
        if let animator = heightAnimator, animator.state == .active {
            animator.stopAnimation(false)
            animator.finishAnimation(at: .current)
        }
        heightAnimator = nil
        displayedHeight = result.height
        invalidateIntrinsicContentSize()
        // 通知外层 QuickLayout 宿主重新测量，让输入框和随它移动的视图一起完成动画。
        var ancestor = superview
        var layoutRoot = superview
        while let host = ancestor, !(host is UIWindow) {
            (host as? QuickLayoutUpdating)?.setNeedsQuickLayout()
            layoutRoot = host
            ancestor = host.superview
        }
        if shouldAnimate {
            let animator = UIViewPropertyAnimator(duration: animationDuration, curve: .easeInOut) { [weak layoutRoot] in
                layoutRoot?.layoutIfNeeded()
            }
            heightAnimator = animator
            animator.startAnimation()
        }
    }
}

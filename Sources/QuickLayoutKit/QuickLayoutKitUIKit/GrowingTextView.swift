import UIKit

/// 随文本内容自动伸缩的多行文本框。
/// 容器提供宽度，Auto Layout 或 QuickLayout 根据换行后的内容测量高度。
@MainActor
open class GrowingTextView: UITextView {
    /// 编辑器为空时显示的提示文字。设置普通文本会替换原有的富文本样式。
    open var placeholder: String? {
        get { attributedPlaceholder?.string }
        set { attributedPlaceholder = newValue.map { NSAttributedString(string: $0) } }
    }

    /// 带样式的占位文本。赋值时复制，设为 nil 会清除提示。
    @NSCopying open var attributedPlaceholder: NSAttributedString? {
        didSet { updatePlaceholderAppearance() }
    }

    /// 以当前字体的行数或文本框的总高度限定伸缩范围。
    public enum HeightLimits: Equatable {
        /// 按当前字体的可见行数计算高度，再加上文本容器的上下内边距。
        case lines(ClosedRange<Int>)
        /// 以点为单位指定文本框总高度，包含文本容器的上下内边距。
        case points(ClosedRange<CGFloat>)
    }

    /// 默认显示一至五行，内容超过上限时启用内部滚动。
    public var heightLimits: HeightLimits = .lines(1...5) {
        didSet { refreshHeight() }
    }
    /// 是否在编辑时为高度变化添加动画。系统开启“减弱动态效果”时直接应用新高度。
    public var animateHeightChange = true

    /// 高度动画的时长，单位为秒。默认 0.2 秒，设为 0 时立即应用新高度。
    public var animationDuration: TimeInterval = 0.2

    private var isConfigured = false
    private var measuredWidth: CGFloat = 0
    private var displayedHeight: CGFloat?
    private var isRefreshing = false
    private var heightAnimator: UIViewPropertyAnimator?
    private var lineMetrics: (font: UIFont, first: CGFloat, advance: CGFloat)?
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
        didSet { refreshHeight() }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != measuredWidth { refreshHeight() }
        updatePlaceholderVisibility()
        guard !placeholderLabel.isHidden else { return }
        // 与正文共用文本容器的内边距和行片段留白，提示文字不参与编辑器高度测量。
        let padding = textContainer.lineFragmentPadding
        let width = max(0, bounds.width - textContainerInset.left - textContainerInset.right - 2 * padding)
        let size = placeholderLabel.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: textContainerInset.left + padding, y: textContainerInset.top,
                                        width: width, height: size.height)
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

    private var heightRange: ClosedRange<CGFloat> {
        switch heightLimits {
        case .lines(let lines):
            let font = font ?? .preferredFont(forTextStyle: .body)
            // 用 UITextView 实测首行高度和后续每行的平均增量，将系统行距和像素取整计入行数上限。
            // 字体变化时才重新测量样本。
            if lineMetrics?.font != font {
                let sample = UITextView()
                sample.font = font
                sample.textContainerInset = .zero
                let proposal = CGSize(width: 1024, height: CGFloat.greatestFiniteMagnitude)
                sample.text = "x"
                let first = sample.sizeThatFits(proposal).height
                sample.text = Array(repeating: "x", count: 17).joined(separator: "\n")
                let advance = (sample.sizeThatFits(proposal).height - first) / 16
                lineMetrics = (font, first, advance)
            }
            let metrics = lineMetrics!
            let padding = textContainerInset.top + textContainerInset.bottom
            func height(for count: Int) -> CGFloat {
                ceil(metrics.first + CGFloat(max(1, count) - 1) * metrics.advance + padding)
            }
            let minimum = height(for: lines.lowerBound)
            let maximum = height(for: lines.upperBound)
            return minimum...maximum
        case .points(let points):
            return max(0, points.lowerBound)...max(0, points.upperBound)
        }
    }

    private func measurement(width: CGFloat) -> (height: CGFloat, overflows: Bool) {
        let limits = heightRange
        guard width > 0 else { return (limits.lowerBound, false) }
        let natural = super.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
        return (min(max(ceil(natural), limits.lowerBound), limits.upperBound), natural > limits.upperBound)
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = size.width.isFinite && size.width < .greatestFiniteMagnitude
            ? max(0, size.width) : max(0, bounds.width)
        return CGSize(width: width, height: measurement(width: width).height)
    }

    public override var intrinsicContentSize: CGSize {
        let height = bounds.width == measuredWidth ? displayedHeight : nil
        return CGSize(width: UIView.noIntrinsicMetric, height: height ?? measurement(width: bounds.width).height)
    }

    private func refreshHeight(animated: Bool = false) {
        guard isConfigured else { return }
        updatePlaceholderVisibility()
        guard !isRefreshing, bounds.width > 0 else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let widthChanged = measuredWidth != bounds.width
        measuredWidth = bounds.width
        let result = measurement(width: measuredWidth)
        if isScrollEnabled != result.overflows {
            isScrollEnabled = result.overflows
            if result.overflows, isFirstResponder { scrollRangeToVisible(selectedRange) }
        }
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

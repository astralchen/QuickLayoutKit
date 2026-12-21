import QuickLayout
import QuickLayoutKitCore
import UIKit

/// 采用 SwiftUI `TextField(axis: .vertical)` 布局方式的 UIKit 多行输入框。
///
/// 宽度由父布局分配。默认从一行开始，输入换行符或正文自动折行时，输入框沿垂直方向增高。
/// 使用 `lineLimit` 可以预留行高或限制可见行数。超过上限后仍可继续输入，并在框内滚动。
///
/// 例如，`QuickLayoutTextField().lineLimit(3)` 从一行增长到三行。
/// `QuickLayoutTextField().lineLimit(3, reservesSpace: true)` 在空文本时就预留三行。
///
/// 与 SwiftUI 对照尺寸时，应使用相同的字体和可用文本宽度。UIKit 的
/// `textContainerInset` 计入外框尺寸，`textContainer.lineFragmentPadding` 影响自动折行的位置。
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
        /// 以单行自然高度的一半作为圆角半径。输入框增高时，两侧直边随之延长。
        public static let message = custom { $0.singleLineHeight / 2 }

        /// 在主线程根据当前布局返回圆角半径。负值和非有限值按零处理。
        public static func custom(resolver: @escaping @MainActor @Sendable (ResolutionContext) -> CGFloat) -> TextFieldStyle {
            TextFieldStyle(resolver: resolver)
        }

        fileprivate let resolver: (@MainActor @Sendable (ResolutionContext) -> CGFloat)?
        private init(resolver: (@MainActor @Sendable (ResolutionContext) -> CGFloat)?) {
            self.resolver = resolver
        }

        /// 按实例比较样式。预设样式共享实例，每次调用 `custom(resolver:)` 都会创建新实例。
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

    /// 正文为空时显示的提示文字。提示与正文共用内边距，输入框高度只按正文和行数设置计算。
    /// 赋值会替换已有的富文本提示。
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

    /// 从一行开始随正文增高，直到指定的最大可见行数。
    ///
    /// 传入 `nil` 可恢复默认行为，清除上限和预留空间。所有 `lineLimit` 重载都会替换
    /// 上一次的行数设置，小于一的行数按一行计算。
    @discardableResult
    public func lineLimit(_ number: Int?) -> Self {
        visibleLines = (minimum: 1, maximum: number)
        return self
    }

    /// 预留起始行数，随后随正文继续增高。例如 `lineLimit(2...)` 在空文本时预留两行。
    @discardableResult
    public func lineLimit(_ limit: PartialRangeFrom<Int>) -> Self {
        visibleLines = (minimum: limit.lowerBound, maximum: nil)
        return self
    }

    /// 从一行增长到区间上限。例如 `lineLimit(...3)` 等效于 `lineLimit(3)`。
    @discardableResult
    public func lineLimit(_ limit: PartialRangeThrough<Int>) -> Self {
        lineLimit(limit.upperBound)
    }

    /// 同时设置预留行数和最大可见行数。例如 `lineLimit(2...5)` 从两行开始，超过五行后滚动。
    @discardableResult
    public func lineLimit(_ limit: ClosedRange<Int>) -> Self {
        visibleLines = (minimum: limit.lowerBound, maximum: limit.upperBound)
        return self
    }

    /// 设置最大可见行数。`reservesSpace` 为 `true` 时，即使正文为空也请求上限行数的高度。
    /// 为 `false` 时等效于 `lineLimit(limit)`。
    @discardableResult
    public func lineLimit(_ limit: Int, reservesSpace: Bool) -> Self {
        visibleLines = (minimum: reservesSpace ? limit : 1, maximum: limit)
        return self
    }

    /// 返回当前字体下指定行数的自然编辑高度，包含文本容器的上下内边距。
    public func naturalHeight(forLineCount count: Int) -> CGFloat {
        heightsForLines(count).editor
    }

    /// 是否在编辑时为高度变化添加动画。系统开启“减弱动态效果”时直接应用新高度。
    public var animateHeightChange = true

    /// 高度动画的时长，单位为秒。默认 0.2 秒，设为 0 时立即应用新高度。
    public var animationDuration: TimeInterval = 0.2

    /// 是否根据内容和行数限制自动更新 `isScrollEnabled`。父布局自行计算滚动范围时可关闭。
    public var automaticallyManagesScrolling = true {
        didSet { refreshHeight() }
    }

    /// 允许在父布局进一步压缩输入框高度时滚动查看正文，默认为 `false`。
    /// 行数限制本身会在内容溢出时启用滚动。编辑时，光标也可以滚入最后一行的可见区域。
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
    private struct LineHeights {
        /// 指定行数的排版高度，含上下内边距，用于设置预留高度和高度上限。
        let limit: CGFloat
        /// 编辑器容纳相同行数所需的自然高度，用于判断正文是否已达上限或溢出。
        let editor: CGFloat
    }
    private var lineHeights: [Int: LineHeights] = [:]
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
        for event in [UITextView.textDidBeginEditingNotification, UITextView.textDidEndEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(editingFocusChanged), name: event, object: self)
        }
        refreshHeight()
    }

    @objc private func editingFocusChanged() {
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

    open override func layoutSubviews() {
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

    open override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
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
            size: bounds.size, singleLineHeight: heightsForLines(1).editor,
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

    private func heightsForLines(_ count: Int) -> LineHeights {
        let font = font ?? .preferredFont(forTextStyle: .body)
        if lineHeightFont != font {
            lineHeightFont = font
            lineHeights.removeAll(keepingCapacity: true)
        }

        let lines = max(1, count)
        let sampledLines = min(lines, 64)
        let sample = measuredHeights(for: sampledLines, font: font)
        guard lines > sampledLines else { return sample }

        // 极大的行数按行距外推，避免创建与上限等长的样本文字。
        let first = measuredHeights(for: 1, font: font)
        let intervals = CGFloat(lines - 1) / CGFloat(sampledLines - 1)
        return LineHeights(limit: first.limit + (sample.limit - first.limit) * intervals,
                           editor: ceil(first.editor + (sample.editor - first.editor) * intervals))
    }

    private func measuredHeights(for lines: Int, font: UIFont) -> LineHeights {
        if let heights = lineHeights[lines] { return heights }
        let text = String(repeating: "x\n", count: lines - 1) + "x"
        let proposal = CGSize(width: 1024, height: CGFloat.greatestFiniteMagnitude)
        let label = UILabel()
        label.font = font
        label.numberOfLines = 0
        label.text = text
        // UILabel 的首末行度量对应 SwiftUI 的行数上限，保留屏幕像素精度。
        let limit = label.sizeThatFits(proposal).height + textContainerInset.top + textContainerInset.bottom

        let sample = UITextView()
        sample.font = font
        sample.textContainerInset = UIEdgeInsets(top: textContainerInset.top, left: 0,
                                                bottom: textContainerInset.bottom, right: 0)
        sample.text = text
        let heights = LineHeights(limit: limit, editor: ceil(sample.sizeThatFits(proposal).height))
        lineHeights[lines] = heights
        return heights
    }

    /// 在给定宽度下测量正文。`height` 已应用行数限制，`contentHeight` 保留编辑器的自然高度。
    /// 尚未获得正宽度时无法确定换行位置，先返回起始高度。
    private func measurement(width: CGFloat) -> (height: CGFloat, contentHeight: CGFloat) {
        let minimum = heightsForLines(visibleLines.minimum)
        let maximum = visibleLines.maximum.map(heightsForLines)
        guard width > 0 else {
            return (min(visibleLines.minimum > 1 ? minimum.limit : minimum.editor, maximum?.limit ?? .infinity), 0)
        }
        let natural = ceil(super.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height)
        // 分数内边距可能使两种测量在像素边界两侧取整。正文达到上限行数
        // 时直接采用上限，追加下一行不会再改变外框。
        if let maximum, natural >= maximum.editor { return (maximum.limit, natural) }
        return (min(max(natural, minimum.limit), maximum?.limit ?? .infinity), natural)
    }

    /// 按父布局给出的宽度计算换行，并返回该宽度下输入框需要的尺寸。QuickLayout 测量此视图时调用该方法。
    ///
    /// 宽度无上限时采用当前 `bounds.width`。高度先按正文与 `lineLimit` 计算，
    /// 再受传入的有限高度约束。传入无限高度可取得应用行数限制后的完整高度。
    open override func sizeThatFits(_ size: CGSize) -> CGSize {
        let proposal = ProposedSize(uiKitProposal: size)
        let width = proposal.width ?? max(0, bounds.width)
        let contentHeight = measurement(width: width).height
        let height = min(contentHeight, proposal.height ?? .infinity)
        return CGSize(width: width, height: height)
    }

    /// 宽度返回 `UIView.noIntrinsicMetric`，交由 Auto Layout 约束决定。
    /// 高度由 `sizeThatFits(_:)` 按当前宽度和无限提议高度测量，因此会反映换行和行数限制。
    open override var intrinsicContentSize: CGSize {
        let proposal = CGSize(width: bounds.width, height: CGFloat.infinity)
        return CGSize(width: UIView.noIntrinsicMetric, height: sizeThatFits(proposal).height)
    }

    /// 横向接受父布局的宽度，纵向在内容所需高度以内参与栈的空间分配。
    open override func quick_flexibility(for axis: Axis) -> Flexibility {
        axis == .horizontal ? .fullyFlexible : .partial
    }

    private var hasCurrentMeasurement: Bool {
        measuredWidth == bounds.width && measuredLineFragmentPadding == textContainer.lineFragmentPadding
    }

    /// 编辑时，最后一行的光标可能超出按行数计算的可见高度。让 UITextView
    /// 在这段高度差内跟随选区，回删到上限行时也能保留末行光标。
    private func updateScrolling(fittedHeight: CGFloat) {
        guard automaticallyManagesScrolling else { return }
        let editorLimit = visibleLines.maximum.map { heightsForLines($0).editor } ?? .infinity
        var shouldScroll = measuredContentHeight > (isFirstResponder ? fittedHeight : editorLimit)
        if scrollsWhenHeightConstrained, bounds.height > 0 {
            let visibleHeight = bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
            shouldScroll = shouldScroll || min(measuredContentHeight, fittedHeight) > visibleHeight
        }
        guard isScrollEnabled != shouldScroll else { return }
        isScrollEnabled = shouldScroll
    }

    private func refreshHeight(animated: Bool = false) {
        guard isConfigured else { return }
        updatePlaceholderVisibility()
        guard !isRefreshing else { return }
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
            if host is any HasBody {
                host.invalidateIntrinsicContentSize()
                host.setNeedsLayout()
            } else if host is QuickLayoutViewControllerRepresentable {
                host.setNeedsLayout()
            }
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

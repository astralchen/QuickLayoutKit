import ChatCore
import UIKit

/// 非编辑、非滚动的消息正文，保留系统数据识别、文字选择和上下文菜单。
final class MessageBodyTextView: UITextView, UITextViewDelegate {
    var usesMessageMenu = false
    private(set) var isSelectingMessageText = false
    private var selectionMenu: UIInteraction?
    weak var messageMenuCoordinator: MessageMenuCoordinator?
    private var amountInteraction: UIInteraction?
    private var amountMenu: UIMenu?
    /// 同一次布局会交替询问可用宽度、最小宽度和气泡收窄后的宽度。
    /// 只保存当前正文和环境的三组尺寸，宽度按原值匹配，避免换行边界被取整。
    private var measurements: [(width: CGFloat, size: CGSize)] = []
    private var measuredTraits: UITraitCollection?
    private var measuredDirection: UIUserInterfaceLayoutDirection?

    /// 列表重用单元格时只共享长文的边界宽度。视图仍按自己的 TextKit 状态拟合高度。
    /// 缓存归当前会话尾部的一条消息所有，单元格复用或离开时间线都不会延长其生命周期。
    weak var widthCache: WidthCache?

    @MainActor
    final class WidthCache {
        /// 短文直接测量，超长正文不额外保留副本。范围按 UTF-16 长度判断。
        static let lengths = 256...8192
        /// 回执刷新时直接统计各段长度，避免为筛选长文反复拼接富文本。
        static func accepts(_ content: MessagePresentationContent) -> Bool {
            switch content {
            case .text(let text):
                return lengths.contains(text.utf16.count)
            case .richText(let text):
                var length = 0
                for run in text.runs {
                    length += run.text.utf16.count
                    if length > lengths.upperBound { return false }
                }
                return lengths.contains(length)
            case .attachment:
                return false
            }
        }

        private struct Variant {
            let snapshot: NSAttributedString
            var widths: [(proposal: CGFloat, fitted: CGFloat)] = []
        }

        private var variants: [Variant] = []
        private var traits: UITraitCollection?
        private var direction: UIUserInterfaceLayoutDirection?

        /// 系统识别和动态字体都可能修改属性，不能只按消息编号或纯文字匹配。
        func fittingWidth(for text: NSAttributedString, proposal: CGFloat, traits: UITraitCollection,
                          direction: UIUserInterfaceLayoutDirection, measure: () -> CGFloat) -> CGFloat {
            guard Self.lengths.contains(text.length) else { return measure() }
            if self.traits != traits || self.direction != direction {
                variants.removeAll(keepingCapacity: true)
                self.traits = traits
                self.direction = direction
            }
            // 新建气泡与已完成系统识别的气泡可能交替测量。只复用属性完全相同的版本，
            // 两个版本共用原来的正文长度预算，文字改变时不再保留旧正文。
            if let index = variants.firstIndex(where: { $0.snapshot.isEqual(to: text) }) {
                if index != 0 { variants.swapAt(0, index) }
            } else {
                if let previous = variants.first,
                   text.length <= Self.lengths.upperBound / 2,
                   previous.snapshot.string.utf16.elementsEqual(text.string.utf16) {
                    if variants.count == 2 { variants.removeLast() }
                } else {
                    variants.removeAll(keepingCapacity: true)
                }
                variants.insert(Variant(snapshot: NSAttributedString(attributedString: text)), at: 0)
            }
            if let entry = variants[0].widths.first(where: { $0.proposal == proposal }) { return entry.fitted }
            let fitted = measure()
            if variants[0].widths.count == 3 { variants[0].widths.removeFirst() }
            variants[0].widths.append((proposal, fitted))
            return fitted
        }
    }

    /// 当前正文正在等待展示或已经展示由系统换算操作组成的编辑菜单。
    var hasAmountMenu: Bool { amountInteraction != nil }

    func beginMessageSelection() {
        guard !text.isEmpty else { return }
        dismissAmountMenu()
        isSelectingMessageText = true
        becomeFirstResponder()
        selectAll(nil)
        if #available(iOS 16.0, *) {
            let menu = (selectionMenu as? UIEditMenuInteraction) ?? UIEditMenuInteraction(delegate: nil)
            if selectionMenu == nil { selectionMenu = menu; addInteraction(menu) }
            menu.presentEditMenu(with: .init(identifier: nil,
                sourcePoint: CGPoint(x: bounds.midX, y: min(bounds.midY, 24))))
        }
    }

    func endMessageSelection() {
        dismissAmountMenu()
        guard isSelectingMessageText else { return }
        isSelectingMessageText = false
        if #available(iOS 16.0, *) { (selectionMenu as? UIEditMenuInteraction)?.dismissMenu() }
        selectedTextRange = nil
        _ = resignFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned && isSelectingMessageText {
            isSelectingMessageText = false
            selectedTextRange = nil
            if #available(iOS 16.0, *) { (selectionMenu as? UIEditMenuInteraction)?.dismissMenu() }
        }
        return resigned
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if usesMessageMenu && !isSelectingMessageText {
            if gestureRecognizer is UILongPressGestureRecognizer { return false }
            if let tap = gestureRecognizer as? UITapGestureRecognizer, tap.numberOfTapsRequired > 1 { return false }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    @available(iOS 17.0, *)
    func textView(_ textView: UITextView, menuConfigurationFor textItem: UITextItem,
                  defaultMenu: UIMenu) -> UITextItem.MenuConfiguration? {
        // 普通网址长按仍显示消息菜单。日期、电话、航班和换算等识别项由 UIKit 提供原生操作。
        // 不改变普通点击的行为，也不拦截「选择文本」模式下的系统菜单。
        if usesMessageMenu && !isSelectingMessageText {
            guard case let .link(url) = textItem.content,
                  let scheme = url.scheme?.lowercased(), scheme != "http", scheme != "https",
                  scheme != "mailto" else { return nil }
            // 原生换算菜单有时只有汇率操作。保留系统操作并允许复制识别到的原文。
            if #available(iOS 26.0, *), prepareAmountMenu(for: textItem.range, menu: defaultMenu),
               let amountMenu { return .init(menu: amountMenu) }
        }
        return .init(menu: defaultMenu)
    }

    @available(iOS 17.0, *)
    func textView(_ textView: UITextView, textItemMenuWillDisplayFor textItem: UITextItem,
                  animator: any UIContextMenuInteractionAnimating) {
        // 原菜单已展示，正常关闭时不能再次弹出。
        dismissAmountMenu()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { dismissAmountMenu() }
    }

    /// 先解除当前操作的绑定，防止旧菜单收起时误清理新菜单。
    func dismissAmountMenu() {
        guard let interaction = amountInteraction else { return }
        amountInteraction = nil
        amountMenu = nil
        if #available(iOS 16.0, *) { (interaction as? UIEditMenuInteraction)?.dismissMenu() }
        removeInteraction(interaction)
    }

    init() {
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        isEditable = false
        isSelectable = true
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        // 首屏会连续创建多个正文视图，一次提交完整识别类型，避免重复配置系统识别器。
        var detectors: UIDataDetectorTypes = [.phoneNumber, .link, .address, .calendarEvent, .flightNumber, .shipmentTrackingNumber]
        if #available(iOS 16.0, *) {
            detectors.formUnion([.money, .physicalValue])
        }
        dataDetectorTypes = detectors
        accessibilityIdentifier = "imessage.message.text"
        // 正文替换、富文本属性修改和系统识别都可能改变排版，按本视图的存储变更失效。
        NotificationCenter.default.addObserver(self, selector: #selector(invalidateMeasurement(_:)),
            name: NSTextStorage.didProcessEditingNotification, object: textStorage)
    }

    @objc private func invalidateMeasurement(_ notification: Notification) {
        measurements.removeAll(keepingCapacity: true)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// UITextView 默认占满建议宽度；正文按内容收窄，长文本才换行。
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = max(1, size.width)
        let direction = effectiveUserInterfaceLayoutDirection
        if measuredTraits != traitCollection || measuredDirection != direction {
            measurements.removeAll(keepingCapacity: true)
            measuredTraits = traitCollection
            measuredDirection = direction
        }
        if let cached = measurements.first(where: { $0.width == width }) {
            return cached.size
        }
        guard let attributedText, attributedText.length > 0 else { return .zero }
        func measureWidth() -> CGFloat {
            let bounds = attributedText.boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            return min(width, ceil(bounds.width))
        }
        let fittingWidth = widthCache?.fittingWidth(for: attributedText, proposal: width, traits: traitCollection,
                                                    direction: direction, measure: measureWidth) ?? measureWidth()
        let fitting = super.sizeThatFits(CGSize(width: fittingWidth, height: .greatestFiniteMagnitude))
        let measured = CGSize(width: fittingWidth, height: ceil(fitting.height))
        if measurements.count == 3 { measurements.removeFirst() }
        measurements.append((width, measured))
        return measured
    }
}

@available(iOS 26.0, *)
extension MessageBodyTextView: UIEditMenuInteractionDelegate {
    /// 只校验 UIKit 已识别的片段及其菜单，避免把日期、快递号和单位换算当作金额。
    static func containsCurrency(_ value: String) -> Bool {
        guard value.contains(where: \.isNumber) else { return false }
        guard value.rangeOfCharacter(from: CharacterSet(charactersIn: ":/@")) == nil else { return false }
        if value.unicodeScalars.contains(where: { $0.properties.generalCategory == .currencySymbol }) {
            return true
        }
        return value.split(whereSeparator: { !$0.isLetter }).contains {
            $0.count == 3 && Locale.commonISOCurrencyCodes.contains(String($0))
        }
    }

    /// 使用识别区间定位菜单。只复制原文，换算值和操作均来自当前系统菜单。
    @discardableResult
    func prepareAmountMenu(for range: NSRange, menu: UIMenu) -> Bool {
        dismissAmountMenu()
        guard usesMessageMenu, !isSelectingMessageText, let window, let text,
              let indices = Range(range, in: text), Self.containsCurrency(String(text[indices])) else { return false }
        let conversions = menu.children.compactMap { $0 as? UIAction }.filter {
            !$0.attributes.contains(.hidden) && !$0.attributes.contains(.disabled) && Self.containsCurrency($0.title)
        }
        guard !conversions.isEmpty else { return false }
        let original = String(text[indices])
        let copy = UIAction(title: ChatPresentation.strings.text("imessage.menu.copy"), image: UIImage(systemName: "doc.on.doc")) { _ in
            UIPasteboard.general.string = original
        }
        let interaction = UIEditMenuInteraction(delegate: self)
        amountInteraction = interaction
        amountMenu = menu.children.contains(where: { $0.title == copy.title })
            ? menu : menu.replacingChildren(menu.children + [copy])
        addInteraction(interaction)
        // 系统查询可能晚于松手，菜单动画的完成通知也可能先于选词手势结束。
        // 为当前交互保留短暂的收尾时间。任何新菜单、重配或离屏都会撤销本次操作。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self, weak interaction, weak window] in
            guard let self, let interaction, self.amountInteraction === interaction,
                  let window, self.window === window else { return }
            // 消息菜单已接手长按时，将换算并入同一菜单，保留整条消息的复制、选词和分享。
            if let coordinator = self.messageMenuCoordinator, coordinator.target != nil {
                coordinator.includeConversions(conversions, from: self)
                self.dismissAmountMenu()
                return
            }
            guard let start = self.position(from: self.beginningOfDocument, offset: range.location),
                  let end = self.position(from: start, offset: range.length),
                  let item = self.textRange(from: start, to: end) else { self.dismissAmountMenu(); return }
            let rect = self.firstRect(for: item)
            guard !rect.isEmpty, self.bounds.intersects(rect) else { self.dismissAmountMenu(); return }
            interaction.presentEditMenu(with: .init(identifier: nil, sourcePoint: CGPoint(x: rect.midX, y: rect.midY)))
        }
        return true
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        interaction === amountInteraction ? amountMenu : nil
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration,
                             animator: any UIEditMenuInteractionAnimating) {
        animator.addCompletion { [weak self] in
            guard let self, self.amountInteraction === interaction else { return }
            self.amountInteraction = nil
            self.amountMenu = nil
            self.removeInteraction(interaction)
        }
    }
}

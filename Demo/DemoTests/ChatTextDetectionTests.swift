@testable import ChatCore
import AppLocalization
import QuickLayoutKit
import Testing
import UIKit
@testable import Demo

@MainActor
@Suite(.serialized, .enabled(if: ChatTestAvailability.isSupported))
struct ChatTextDetectionTests {
    /// 单元格重建时可能在原始属性和识别后的属性之间切换。只命中完全相同的版本。
    @Test func longMessageVariantsShareALimitedTextBudget() {
        let traits = UITraitCollection()
        func exercise(length: Int) -> [Int] {
            let cache = MessageBodyTextView.WidthCache()
            let text = NSMutableAttributedString(string: String(repeating: "字", count: length))
            var calls = 0
            return [16, 24, 16, 32, 24].map { size in
                text.addAttribute(.font, value: UIFont.systemFont(ofSize: CGFloat(size)),
                                  range: NSRange(location: 0, length: text.length))
                let measured = cache.fittingWidth(for: text, proposal: 240, traits: traits, direction: .leftToRight) {
                    calls += 1
                    return CGFloat(size)
                }
                #expect(measured == CGFloat(size))
                return calls
            }
        }
        #expect(exercise(length: 4096) == [1, 2, 2, 3, 4])
        #expect(exercise(length: 4097) == [1, 2, 3, 4, 5])

        // 富文本按各段 UTF-16 长度累加，表情占两个单元。
        let prefix = MessageText.Run(String(repeating: "文", count: 254), style: .bold)
        let rich = MessageText(runs: [prefix, .init("🙂", style: .italic)])
        #expect(MessageBodyTextView.WidthCache.accepts(.richText(rich)))
        #expect(!MessageBodyTextView.WidthCache.accepts(.richText(.init(runs: [prefix]))))
    }

    /// 长文可在不同单元格间复用边界宽度。属性、方向、字号和正文变化都必须重新测量。
    @Test func longMessageWidthsRespectPresentationAndStorageEdits() {
        guard #available(iOS 26.0, *) else { return }
        let cache = MessageBodyTextView.WidthCache()
        let text = NSMutableAttributedString(string: String(repeating: "中文 Hello 👋 ", count: 40))
        var traits = UITraitCollection { $0.preferredContentSizeCategory = .large }
        var calls = 0
        func measure(_ width: CGFloat, direction: UIUserInterfaceLayoutDirection = .leftToRight) -> CGFloat {
            cache.fittingWidth(for: text, proposal: width, traits: traits, direction: direction) {
                calls += 1
                return CGFloat(calls)
            }
        }
        #expect(measure(240) == 1)
        #expect(measure(240.5) == 2)
        #expect(measure(1) == 3)
        #expect(measure(240) == 1)
        text.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 24),
                          range: NSRange(location: 0, length: text.length))
        #expect(measure(240) == 4)
        #expect(measure(240.5) == 5)
        text.replaceCharacters(in: NSRange(location: 0, length: 1), with: "新")
        #expect(measure(240) == 6)
        #expect(measure(240, direction: .rightToLeft) == 7)
        traits = UITraitCollection { $0.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge }
        #expect(measure(240, direction: .rightToLeft) == 8)
        #expect(measure(240, direction: .rightToLeft) == 8)
        // 短文和超出容量的正文即使连续提出相同宽度，也直接测量。
        for length in [255, 8193] {
            text.mutableString.setString(String(repeating: "字", count: length))
            let previous = calls
            #expect(measure(240) == CGFloat(previous + 1))
            #expect(measure(240) == CGFloat(previous + 2))
        }
    }

    /// 同一气泡在多个建议宽度间切换。只修改属性或替换正文时，所有旧尺寸都要失效。
    @Test func alternatingWidthsFollowLongTextAndStyleChanges() {
        let body = MessageBodyTextView()
        let cache = MessageBodyTextView.WidthCache()
        body.widthCache = cache
        let value = String(repeating: "长消息 🙂 مرحبا https://example.com\n", count: 12)
        body.attributedText = NSAttributedString(string: value, attributes: [.font: UIFont.systemFont(ofSize: 14)])
        let widths: [CGFloat] = [268.5, 124, 239, 268.5, 90, 124]
        func checkSizes() {
            let reference = MessageBodyTextView()
            reference.attributedText = body.attributedText
            for width in widths {
                let proposal = CGSize(width: width, height: 100)
                #expect(body.sizeThatFits(proposal) == reference.sizeThatFits(proposal))
            }
        }
        checkSizes()
        body.textStorage.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 25),
                                      range: NSRange(location: 0, length: body.textStorage.length))
        checkSizes()
        body.attributedText = NSAttributedString(string: value, attributes: [.font: UIFont.systemFont(ofSize: 14)])
        checkSizes()
        body.text = "短消息"
        checkSizes()
        #expect(body.widthCache === cache)
    }

    /// 回执刷新可复用正文尺寸，等宽下替换正文或只改字体也必须立即重新测量。
    @Test func measurementTracksTextAndAttributeEditsAtSameWidth() {
        let body = MessageBodyTextView()
        let proposal = CGSize(width: 180, height: 80)
        body.font = .systemFont(ofSize: 14)
        body.text = "Hello"
        let short = body.sizeThatFits(proposal)
        #expect(short.height > 0)
        #expect(body.sizeThatFits(proposal) == short)
        body.textStorage.addAttribute(.font, value: UIFont.systemFont(ofSize: 32),
                                      range: NSRange(location: 0, length: body.textStorage.length))
        let large = body.sizeThatFits(proposal)
        #expect(large.height > short.height)
        body.text = "Hello\nHello\nHello"
        #expect(body.sizeThatFits(proposal).height > large.height)
        body.attributedText = nil
        #expect(body.sizeThatFits(proposal) == .zero)
    }

    /// 用临时属性观察原文本存储是否被覆盖，不依赖 UIKit 异步完成号码识别的时间。
    @Test func deliveryRefreshPreservesDetectedBodyUntilReuse() {
        let cell = TextBubbleCell(frame: .zero)
        let body = cell.bubbleView.messageTextView
        let phone = "+1 (202) 555-0147"
        let marker = NSAttributedString.Key("ChatDetectionTestMarker")
        func mark() {
            body.textStorage.addAttribute(marker, value: true, range: NSRange(location: 0, length: 1))
        }
        func marked() -> Bool { body.textStorage.attribute(marker, at: 0, effectiveRange: nil) != nil }
        cell.configure(.init(id: 1, direction: .outgoing, text: phone, deliveryText: "Sent"))
        mark()
        cell.configure(.init(id: 1, direction: .outgoing, text: phone, deliveryText: "Read"))
        #expect(marked())
        #expect(cell.deliveryLabel.text == "Read")
        cell.configure(.init(id: 2, direction: .outgoing, text: phone, deliveryText: nil))
        #expect(!marked())
        mark()
        cell.configure(.init(id: 2, direction: .incoming, text: phone, deliveryText: nil))
        #expect(!marked())
        #expect(body.textColor == .label)
        cell.configure(.init(id: 2, direction: .incoming, text: "OK", deliveryText: nil))
        #expect(body.text == "OK")
        cell.prepareForReuse()
        cell.configure(.init(id: 2, direction: .incoming, text: "OK", deliveryText: nil))
        #expect(body.text == "OK")
    }

    /// 金额识别只在系统提供换算操作时走专用菜单，普通链接和其他数字保持原行为。
    @Test func monetaryTextRequiresAnAmountAndCurrency() {
        guard #available(iOS 26.0, *) else { return }
        for value in ["€18.50", "US$25.00", "142.31 CNY", "12,50 €", "JPY 100", "￥１２３"] {
            #expect(MessageBodyTextView.containsCurrency(value))
        }
        for value in ["€", "USD", "123", "10 km", "UA123", "https://example.org/€42", "14:00"] {
            #expect(!MessageBodyTextView.containsCurrency(value))
        }
    }

    /// 菜单只绑定本次排版与识别区间。重用相同正文也不得恢复上一次的换算菜单。
    @Test func amountMenuRejectsStaleActionsAndClearsOnReuse() async throws {
        guard #available(iOS 26.0, *) else { return }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let root = ChatAppearanceProbe()
        window.rootViewController = root
        window.isHidden = false
        try await root.waitForAppearance(in: window)
        defer { window.isHidden = true }
        let bubble = TextBubbleView(frame: CGRect(x: 10, y: 140, width: 270, height: 54))
        root.view.addSubview(bubble)
        let message = MessagePresentation(id: 1, direction: .incoming, text: "🍎 €18.50 · 10 km", deliveryText: nil)
        bubble.configure(message)
        bubble.layoutIfNeeded()
        let body = bubble.messageTextView
        body.usesMessageMenu = true
        let range = (message.text as NSString).range(of: "€18.50")
        let result = UIAction(title: "20 USD") { _ in }
        let disabled = UIAction(title: "20 USD", attributes: .disabled) { _ in }
        #expect(!body.prepareAmountMenu(for: range, menu: UIMenu(children: [disabled])))
        let menu = UIMenu(children: [result])
        let config = UIEditMenuConfiguration(identifier: nil, sourcePoint: .zero)
        #expect(!body.prepareAmountMenu(for: range, menu: UIMenu(children: [])))
        #expect(!body.prepareAmountMenu(for: range, menu: UIMenu(children: [UIAction(title: "Copy") { _ in }])))
        #expect(!body.prepareAmountMenu(for: (message.text as NSString).range(of: "10 km"), menu: menu))
        #expect(!body.prepareAmountMenu(for: NSRange(location: 500, length: 1), menu: menu))
        try #require(body.prepareAmountMenu(for: range, menu: menu))
        let interaction = try #require(body.interactions.compactMap { $0 as? UIEditMenuInteraction }.last)
        let actions = try #require(body.editMenuInteraction(interaction, menuFor: config, suggestedActions: [])?.children)
        #expect(actions.count == 2)
        #expect(actions.first?.title == result.title)
        bubble.configure(message)
        #expect(!body.interactions.contains { $0 === interaction })
        #expect(body.editMenuInteraction(interaction, menuFor: config, suggestedActions: []) == nil)
        try #require(body.prepareAmountMenu(for: range, menu: menu))
        body.endMessageSelection()
        #expect(!body.hasAmountMenu)
        try #require(body.prepareAmountMenu(for: range, menu: menu))
        bubble.removeFromSuperview()
        #expect(!body.hasAmountMenu)
        bubble.reset()
        #expect(!body.usesMessageMenu)
        #expect(!body.prepareAmountMenu(for: range, menu: menu))
    }

    /// 文本首次测量、宽窄切换和复用均不依赖列表预先调用 fitting 回调。
    @Test func textCellMeasuresBeforeFittingAcrossWidthsAndReuse() {
        let text = String(repeating: "长文本应按当前容器宽度换行，第一次测量就完整显示。", count: 12)
        for direction in [MessageDirection.incoming, .outgoing] {
            for rtl in [false, true] {
                let cell = TextBubbleCell(frame: .zero)
                cell.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
                cell.configure(.init(id: 1, direction: direction, text: text, deliveryText: "Read"))
                var firstWideSize: CGSize?
                for width: CGFloat in [834, 160, 390, 1210, 834] {
                    let measured = cell.sizeThatFits(CGSize(width: width, height: 52))
                    cell.frame = CGRect(origin: .zero, size: measured)
                    cell.setNeedsLayout()
                    cell.layoutIfNeeded()
                    let bubble = cell.bubbleView.convert(cell.bubbleView.bounds, to: cell)
                    let body = cell.bubbleView.messageTextView
                    #expect(abs(measured.width - width) < 1)
                    #expect(bubble.minX >= 11 && bubble.maxX <= width - 11)
                    let trailing = direction == .outgoing ? !rtl : rtl
                    #expect(abs(trailing ? width - 12 - bubble.maxX : bubble.minX - 12) < 1)
                    #expect(body.contentSize.height <= body.bounds.height + 1)
                    #expect(bubble.width <= 420)
                    if width >= 834 { #expect(bubble.width > 400) }
                    let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
                    attributes.size = CGSize(width: width, height: 52)
                    #expect(abs(cell.preferredLayoutAttributesFitting(attributes).size.height - measured.height) < 1)
                    if width == 834 {
                        if let firstWideSize { #expect(measured == firstWideSize) }
                        else { firstWideSize = measured }
                    }
                }
                cell.prepareForReuse()
                cell.configure(.init(id: 2, direction: direction, text: "OK", deliveryText: nil))
                let compact = cell.sizeThatFits(CGSize(width: 834, height: 52))
                cell.frame = CGRect(origin: .zero, size: compact)
                cell.setNeedsLayout()
                cell.layoutIfNeeded()
                #expect(cell.bubbleView.bounds.width < 100)
                #expect(cell.bubbleView.messageTextView.text == "OK")
            }
        }
    }

    @Test(arguments: ["en", "zh-Hans", "ar"])
    func localizedSamplesKeepAllElevenPairsInOrder(language: String) async throws {
        guard #available(iOS 26.0, *) else { return }
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let localizer = Localizer { key, _ in bundle.localizedString(forKey: key, value: nil, table: nil) }
        let store = PageAttachmentStore()
        defer { store.removeAll() }
        let history = try await SampleChatHistory.load(store: store, localizer: localizer)
        let names = ["plain", "phone", "address", "url", "email", "date", "flight", "shipment", "money", "physicalValue", "mixed"]
        #expect(history.count == 38)
        for (index, name) in names.enumerated() {
            let key = "imessage.seed.text.\(name)"
            let expected = localizer.text(key)
            #expect(!expected.isEmpty && expected != key)
            #expect(history[index * 2].direction == .incoming)
            #expect(history[index * 2 + 1].direction == .outgoing)
            #expect(history[index * 2].content == .userText(expected))
            #expect(history[index * 2 + 1].content == .userText(expected))
        }
        let detector = try NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue
            | NSTextCheckingResult.CheckingType.address.rawValue | NSTextCheckingResult.CheckingType.link.rawValue
            | NSTextCheckingResult.CheckingType.date.rawValue)
        let text = names.map { localizer.text("imessage.seed.text.\($0)") }.joined(separator: "\n")
        let results = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        #expect(results.contains { $0.resultType == .phoneNumber })
        #expect(results.contains { $0.resultType == .address })
        #expect(results.contains { $0.url?.scheme == "https" })
        #expect(results.contains { $0.url?.scheme == "mailto" })
        // Foundation 检测语言受当前系统环境影响；英语样例验证日期匹配，其余语言保留系统判定。
        if language == "en" { #expect(results.contains { $0.resultType == .date }) }
        #expect(localizer.text("imessage.seed.text.phone").contains("+86"))
        // 保留完整中文原址，供所有界面语言下的混合文字识别演示使用。
        #expect(localizer.text("imessage.seed.text.address")
            .components(separatedBy: "\n").contains("北京市朝阳区三里屯路19号"))
    }

    @Test func detectorTextFitsBubbleAndClearsOnReuse() throws {
        guard #available(iOS 16.0, *) else { return }
        let message = "电话 +1 (202) 555-0147\n1 Apple Park Way, Cupertino, CA 95014\nhttps://www.apple.com\nhello@example.com\ntomorrow at 3:30 PM\nUA123\n1Z999AA10123456784\nUS$25.00\n10 km; 72 °F"
        for direction in [MessageDirection.incoming, .outgoing] {
            for rtl in [false, true] {
                let bubble = TextBubbleView(frame: .zero)
                bubble.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
                bubble.configure(.init(id: 0, direction: direction, text: message, deliveryText: nil))
                let view = bubble.messageTextView
                #expect(!view.isEditable && view.isSelectable && !view.isScrollEnabled)
                #expect(view.dataDetectorTypes == [.phoneNumber, .link, .address, .calendarEvent,
                    .flightNumber, .shipmentTrackingNumber, .money, .physicalValue])
                #expect(!view.dataDetectorTypes.contains(.lookupSuggestion))
                #expect(view.linkTextAttributes[.foregroundColor] as? UIColor == (direction == .outgoing ? .white : .link))
                let wide = bubble.sizeThatFits(CGSize(width: 280, height: 1000))
                let narrow = bubble.sizeThatFits(CGSize(width: 140, height: 1000))
                #expect(wide.width <= 280 && wide.height > 50)
                #expect(narrow.width <= 140 && narrow.height >= wide.height)
                bubble.configure(.init(id: 1, direction: direction, text: "OK", deliveryText: nil))
                #expect(bubble.sizeThatFits(CGSize(width: 280, height: 1000)).width < 100)
                #expect(view.text == "OK")
                var links = 0
                view.attributedText.enumerateAttribute(.link, in: NSRange(location: 0, length: view.attributedText.length)) { value, _, _ in
                    if value != nil { links += 1 }
                }
                #expect(links == 0)
                bubble.reset()
                #expect(view.text.isEmpty && view.accessibilityLabel == nil)
            }
        }
    }

    @Test(arguments: ["en", "zh-Hans", "ar"])
    func localizedDetectedBubblesRenderInBothDirections(language: String) async throws {
        guard #available(iOS 26.0, *) else { return }
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let store = PageAttachmentStore()
        defer { store.removeAll() }
        let history = try await SampleChatHistory.load(store: store,
            localizer: Localizer { key, _ in bundle.localizedString(forKey: key, value: nil, table: nil) })
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let model = ChatTestViewModel()
        let controller = ChatViewController(viewModel: model)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UINavigationController(rootViewController: controller)
        window.makeKeyAndVisible()
        defer { model.cancelPendingReply(); window.isHidden = true; previous?.makeKey() }
        model.insertInitialHistory(Array(history[16..<20]))
        try await Task.sleep(for: .milliseconds(600))
        controller.conversationView.applyLayoutDirection(language == "ar" ? .rightToLeft : .leftToRight)
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(600))
        let cells = controller.conversationView.collectionView.visibleCells.compactMap { $0 as? TextBubbleCell }
        #expect(cells.count == 4)
        for cell in cells {
            let body = cell.bubbleView.messageTextView
            let center = body.convert(CGPoint(x: body.bounds.midX, y: body.bounds.midY), to: window)
            let hit = window.hitTest(center, with: nil)
            #expect(hit === body || hit?.isDescendant(of: body) == true, "Body hit intercepted by \(String(describing: hit))")
        }
        let capture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try capture.pngData()?.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("detected-bubbles-\(language).png"))
        #expect(model.messages.count == 4)
        #expect(model.sendTasks.isEmpty)
    }

    @Test func detectionKeepsRichTextStylesAtAccessibilitySizes() async throws {
        guard #available(iOS 26.0, *) else { return }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let root = UIViewController()
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        let bubble = TextBubbleView(frame: .zero)
        root.view.addSubview(bubble)
        let text = MessageText(runs: [.init("https://www.apple.com", style: .bold),
            .init("\nUS$25.00 · 10 km", style: [.italic, .underline]), .init("\nOld price", style: .strikethrough)])
        bubble.configure(.init(id: 1, direction: .incoming, richText: text, deliveryText: nil))
        let regularHeight = bubble.sizeThatFits(CGSize(width: 280, height: 2000)).height
        bubble.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        try await Task.sleep(for: .milliseconds(200))
        bubble.frame = CGRect(origin: CGPoint(x: 20, y: 100),
                              size: bubble.sizeThatFits(CGSize(width: 280, height: 2000)))
        bubble.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        #expect(bubble.sizeThatFits(CGSize(width: 280, height: 2000)).height > regularHeight)
        #expect(MessageText(attributedString: bubble.messageTextView.attributedText) == text)
        #expect(bubble.messageTextView.linkTextAttributes[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue)
        let capture = UIGraphicsImageRenderer(bounds: bubble.bounds).image { _ in
            UIColor.systemBackground.setFill()
            UIBezierPath(rect: bubble.bounds).fill()
            bubble.drawHierarchy(in: bubble.bounds, afterScreenUpdates: true)
        }
        try capture.pngData()?.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("detected-rich-accessibility.png"))
    }
}

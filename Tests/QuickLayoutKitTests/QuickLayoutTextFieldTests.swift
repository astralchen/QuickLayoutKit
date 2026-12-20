import QuickLayoutKit
import SwiftUI
import Testing
import UIKit

@MainActor
struct QuickLayoutTextFieldTests {
    private func editor(width: CGFloat = 240) -> QuickLayoutTextField {
        let view = QuickLayoutTextField(frame: CGRect(x: 0, y: 0, width: width, height: 44), textContainer: nil)
        view.font = .preferredFont(forTextStyle: .body)
        return view
    }

    @Test func visibleHeightChangesReachNestedHostsAndStopAtLineLimit() {
        let field = editor().lineLimit(2)
        let inner = QuickLayoutView { field.frame(width: 240) }
        let host = QuickLayoutHostingController(sizingOptions: [.preferredContentSize, .intrinsicContentSize]) {
            inner.fixedSize(axis: .vertical)
        }
        host.view.frame = CGRect(x: 0, y: 0, width: 240, height: 300)
        host.view.layoutIfNeeded()
        let initial = host.view.intrinsicContentSize.height
        field.text = "one\ntwo"
        host.view.layoutIfNeeded()
        let expanded = host.view.intrinsicContentSize.height
        #expect(expanded > initial)
        #expect(host.preferredContentSize.height == expanded)
        #expect(inner.bounds.height == expanded)
        field.text = "one\ntwo\nthree"
        host.view.layoutIfNeeded()
        #expect(host.preferredContentSize.height == expanded)
        #expect(field.isScrollEnabled)
        field.text = ""
        host.view.layoutIfNeeded()
        #expect(host.preferredContentSize.height == initial)
        #expect(inner.bounds.height == initial)
    }

    @Test func quickLayoutMeasuresAtProposedWidthBeforePlacement() {
        let field = editor(width: 0).lineLimit(3)
        field.text = String(repeating: "word ", count: 10)
        let narrow = CGSize(width: 70, height: 400)
        let wide = CGSize(width: 500, height: 400)
        let narrowSize = field.quick_layoutThatFits(narrow).size
        let wideSize = field.quick_layoutThatFits(wide).size
        #expect(field.quick_flexibility(for: .horizontal) == .fullyFlexible)
        #expect(field.quick_flexibility(for: .vertical) == .partial)
        #expect(narrowSize.width == narrow.width && wideSize.width == wide.width)
        #expect(narrowSize.height > wideSize.height)
        #expect(field.bounds.width == 0)
        for size in [narrowSize, wideSize, narrowSize] {
            field.bounds.size = size
            #expect(field.intrinsicContentSize == CGSize(width: UIView.noIntrinsicMetric, height: size.height))
        }
    }

    @available(iOS 16.0, *)
    @Test func proposedViewportMatchesVerticalSwiftUITextField() {
        let text = "The quick brown fox jumps over a lazy dog."
        let system = UIHostingController(rootView: SwiftUI.TextField("", text: .constant(text), axis: .vertical)
            .textFieldStyle(.plain))
        system.loadViewIfNeeded()
        let field = editor(width: 80)
        field.textContainerInset = .zero
        field.textContainer.lineFragmentPadding = 0
        field.text = text
        let intrinsic = field.intrinsicContentSize
        for width: CGFloat in [80, 240] {
            for height: CGFloat in [8, 400] {
                let proposal = CGSize(width: width, height: height)
                let actual = field.quick_layoutThatFits(proposal).size
                let reference = system.sizeThatFits(in: proposal)
                #expect(actual.width == reference.width)
                #expect(abs(actual.height - reference.height) <= 1)
            }
        }
        #expect(field.intrinsicContentSize == intrinsic)
    }

    @available(iOS 16.0, *)
    @Test(arguments: [UIFont.preferredFont(forTextStyle: .body), .systemFont(ofSize: 15.5), .systemFont(ofSize: 32)])
    func threeLineViewportMatchesSwiftUI(font: UIFont) {
        let proposal = CGSize(width: 120, height: 1000)
        let field = editor(width: proposal.width)
        field.textContainerInset = .zero
        field.textContainer.lineFragmentPadding = 0
        field.font = font
        for (text, reserved) in [("x\nx\nx", false), ("x\nx\nx\nx", false),
                                 (String(repeating: "word ", count: 40), false), ("", true)] {
            field.text = text
            field.lineLimit(3, reservesSpace: reserved)
            let system = UIHostingController(rootView: SwiftUI.TextField("", text: .constant(text), axis: .vertical)
                .textFieldStyle(.plain).font(Font(font)).lineLimit(3, reservesSpace: reserved))
            let expected = system.sizeThatFits(in: proposal).height
            #expect(abs(field.quick_layoutThatFits(proposal).size.height - expected) < 0.001)
            #expect(abs(field.intrinsicContentSize.height - expected) < 0.001)
        }
    }

    @Test func textFieldStylesPreserveEditorGeometry() {
        let view = editor()
        let height = view.intrinsicContentSize.height
        let insets = view.textContainerInset
        #expect(view.textFieldStyle == .plain)
        #expect(view.layer.borderWidth == 0)
        view.textFieldStyle(.roundedBorder)
        #expect(view.textFieldStyle == .roundedBorder)
        #expect(view.layer.cornerRadius == 11)
        #expect(view.layer.borderWidth == 1 / max(1, view.traitCollection.displayScale))
        #expect(view.layer.borderColor == UIColor.separator.resolvedColor(with: view.traitCollection).cgColor)
        view.bounds.size.height = 100
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == 16)
        view.bounds.size.width = 20
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == 5)
        view.textFieldStyle = .plain
        #expect(view.layer.borderWidth == 0)
        #expect(view.layer.borderColor == nil)
        #expect(view.layer.cornerRadius == 0)
        #expect(view.textContainerInset == insets)
        view.bounds.size.width = 240
        #expect(view.intrinsicContentSize.height == height)
    }

    @Test func messageBorderAdaptsToBoundsLineLimitsFontAndInsets() {
        let view = editor()
        let singleLine = view.intrinsicContentSize.height
        view.textFieldStyle = .message
        func fit() {
            view.bounds.size.height = view.intrinsicContentSize.height
            view.layoutIfNeeded()
        }
        view.bounds.size.height = 24
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == 12)
        view.bounds.size.height = 120
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == singleLine / 2)
        view.lineLimit(3...5)
        fit()
        #expect(view.layer.cornerRadius == singleLine / 2)
        view.font = .systemFont(ofSize: 32)
        fit()
        let largeFontRadius = view.layer.cornerRadius
        #expect(largeFontRadius > singleLine / 2)
        view.textContainerInset.top += 4
        view.textContainerInset.bottom += 4
        fit()
        #expect(view.layer.cornerRadius == largeFontRadius + 4)
    }

    @Test func messageBorderRetainsSingleLineCornersWhenScrolling() {
        let view = editor().lineLimit(5)
        view.bounds.size.height = view.intrinsicContentSize.height
        view.textFieldStyle = .message
        let radius = view.layer.cornerRadius
        #expect(radius == view.bounds.height / 2)
        view.text = Array(repeating: "消息", count: 8).joined(separator: "\n")
        view.bounds.size.height = view.intrinsicContentSize.height
        view.layoutIfNeeded()
        #expect(view.isScrollEnabled)
        #expect(view.bounds.height > radius * 2)
        view.contentOffset.y = 12
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == radius)
        view.bounds.size.width = radius
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == radius / 2)
    }

    @Test func customBorderResolvesContentAtTheSameVisibleHeight() {
        let view = editor()
        view.lineLimit(3, reservesSpace: true)
        let reservedHeight = view.intrinsicContentSize.height
        view.bounds.size.height = reservedHeight
        view.text = "消息"
        view.textFieldStyle = .custom { context in
            #expect(context.size.height == reservedHeight)
            return context.contentHeight > context.singleLineHeight ? 9 : 20
        }
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == 20)
        view.text = "第一行\n第二行"
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == 9)
        view.text = ""
        view.layoutIfNeeded()
        #expect(view.layer.cornerRadius == 20)
        view.text = "同一段文字在缩窄后会自动换行"
        view.bounds.size.width = 56
        // 在下一次布局之前换策略，回调中的内容高度也应对应新的宽度。
        view.textFieldStyle = .custom { context in context.contentHeight > context.singleLineHeight ? 7 : 17 }
        #expect(view.layer.cornerRadius == 7)
        view.textFieldStyle = .plain
        #expect(view.layer.borderWidth == 0)
    }

    @Test func customBorderClampsInvalidAndOversizedRadii() {
        let view = editor(width: 28)
        for value in [CGFloat.nan, .infinity, -.infinity, -1] {
            view.textFieldStyle = .custom { _ in value }
            #expect(view.layer.cornerRadius == 0)
        }
        view.textFieldStyle = .custom { context in context.maximumCornerRadius + 10 }
        #expect(view.layer.cornerRadius == 14)
    }

    @Test func trailingLineOverflowAndDeletion() {
        let view = editor().lineLimit(5)
        let empty = view.intrinsicContentSize.height
        view.text = "a"
        #expect(view.intrinsicContentSize.height == empty)
        view.text = "a\n"
        #expect(view.intrinsicContentSize.height > empty)
        view.text = "a\na\na\na\na"
        let five = view.intrinsicContentSize.height
        #expect(!view.isScrollEnabled)
        view.text.append("\n")
        #expect(view.intrinsicContentSize.height == five)
        #expect(view.isScrollEnabled)
        view.text = ""
        #expect(view.intrinsicContentSize.height == empty)
        #expect(!view.isScrollEnabled)
    }

    @Test func oneVisibleLineAllowsVerticalOverflow() {
        let view = editor()
        let field = view.textFieldStyle(.plain).lineLimit(1)
        #expect(field === view)
        #expect(field.textFieldStyle == .plain)
        let height = field.intrinsicContentSize.height
        field.insertText("一")
        #expect(!field.isScrollEnabled)
        field.insertText("\n二")
        #expect(field.text == "一\n二")
        #expect(field.intrinsicContentSize.height == height)
        #expect(field.isScrollEnabled)
        field.deleteBackward()
        field.deleteBackward()
        #expect(field.text == "一")
        #expect(!field.isScrollEnabled)
    }

    @Test func unlimitedGrowthAndReplacingLimits() {
        let view = editor()
        let empty = view.intrinsicContentSize.height
        view.text = "1\n2\n3\n4\n5"
        let five = view.intrinsicContentSize.height
        view.text.append("\n6")
        let six = view.intrinsicContentSize.height
        #expect(six > five)
        #expect(!view.isScrollEnabled)

        #expect(view.lineLimit(2...5) === view)
        let capped = view.intrinsicContentSize.height
        #expect(capped <= five)
        #expect(view.isScrollEnabled)
        view.text = "1\n2\n3\n4\n5"
        #expect(view.intrinsicContentSize.height == capped)
        #expect(!view.isScrollEnabled)
        view.text.append("\n6")
        view.lineLimit(nil)
        #expect(view.intrinsicContentSize.height == six)
        #expect(!view.isScrollEnabled)
        view.text = ""
        #expect(view.intrinsicContentSize.height == empty)
    }

    @Test func constrainedViewportScrollsWithoutALineLimit() {
        let view = editor()
        view.text = "One\nTwo\nThree\nFour"
        let fittedHeight = view.intrinsicContentSize.height
        #expect(!view.isScrollEnabled)

        view.scrollsWhenHeightConstrained = true
        #expect(view.isScrollEnabled)
        #expect(view.intrinsicContentSize.height == fittedHeight)

        view.bounds.size.height = fittedHeight
        view.layoutIfNeeded()
        #expect(!view.isScrollEnabled)

        view.bounds.size.height = fittedHeight / 2
        view.layoutIfNeeded()
        #expect(view.isScrollEnabled)

        view.scrollsWhenHeightConstrained = false
        #expect(!view.isScrollEnabled)
    }

    @available(iOS 16.0, *)
    @Test func defaultLineLimitsMatchVerticalSwiftUITextField() {
        let proposal = CGSize(width: 240, height: 1000)
        func height<V: View>(_ content: V) -> CGFloat {
            let host = UIHostingController(rootView: content.fixedSize(horizontal: false, vertical: true))
            host.loadViewIfNeeded()
            return host.sizeThatFits(in: proposal).height
        }

        #expect(EnvironmentValues().lineLimit == nil)
        var systemHeights: [CGFloat] = []
        var componentHeights: [CGFloat] = []
        var systemCappedHeights: [CGFloat] = []
        var componentCappedHeights: [CGFloat] = []
        for text in ["", "1", "1\n2\n3", "1\n2\n3\n4\n5\n6"] {
            let system = SwiftUI.TextField("", text: .constant(text), axis: .vertical).textFieldStyle(.plain)
            let field = editor()
            field.text = text
            let systemDefault = height(system)
            let componentDefault = field.intrinsicContentSize.height
            systemHeights.append(systemDefault)
            componentHeights.append(componentDefault)
            #expect(height(system.lineLimit(nil)) == systemDefault)
            #expect(field.lineLimit(nil).intrinsicContentSize.height == componentDefault)

            let systemMaximum = height(system.lineLimit(3))
            let componentMaximum = field.lineLimit(3).intrinsicContentSize.height
            systemCappedHeights.append(systemMaximum)
            componentCappedHeights.append(componentMaximum)
            #expect(height(system.lineLimit(3, reservesSpace: false)) == systemMaximum)
            #expect(field.lineLimit(3, reservesSpace: false).intrinsicContentSize.height == componentMaximum)
        }
        #expect(systemHeights[0] == systemHeights[1])
        #expect(componentHeights[0] == componentHeights[1])
        #expect(systemHeights[1] < systemHeights[2] && systemHeights[2] < systemHeights[3])
        #expect(componentHeights[1] < componentHeights[2] && componentHeights[2] < componentHeights[3])
        // 同一控件内比较：仅指定最大行数时从一行起步，第三行到第六行维持相同高度。
        for capped in [systemCappedHeights, componentCappedHeights] {
            #expect(capped[0] == capped[1])
            #expect(capped[1] < capped[2])
            #expect(capped[2] == capped[3])
        }
    }

    @Test func minimumLinesAndReservedSpace() {
        let view = editor()
        let one = view.intrinsicContentSize.height
        view.text = "1\n2\n3"
        let natural = view.intrinsicContentSize.height
        view.text = ""
        view.lineLimit(3...)
        let three = view.intrinsicContentSize.height
        #expect(three > one && three <= natural)
        view.text = "1\n2\n3\n4"
        #expect(view.intrinsicContentSize.height > three)
        #expect(!view.isScrollEnabled)
        view.lineLimit(3, reservesSpace: true)
        #expect(view.intrinsicContentSize.height == three)
        #expect(view.isScrollEnabled)
        view.text = ""
        #expect(view.intrinsicContentSize.height == three)
        #expect(!view.isScrollEnabled)
        view.lineLimit(3, reservesSpace: false)
        #expect(view.intrinsicContentSize.height == one)
        view.text = "1\n2\n3\n4"
        #expect(view.intrinsicContentSize.height == three)
        #expect(view.isScrollEnabled)
        view.lineLimit(-2...0)
        let cappedOne = view.intrinsicContentSize.height
        view.lineLimit(1)
        #expect(cappedOne == view.intrinsicContentSize.height)
        #expect(cappedOne <= one)
    }

    @Test func upperLineLimitRespondsToWrappingAndInsets() {
        let view = editor(width: 320).lineLimit(...2)
        view.text = "one\ntwo"
        let two = view.intrinsicContentSize.height
        view.textContainerInset.top += 6
        #expect(view.intrinsicContentSize.height == two + 6)
        view.text = "A line that wraps at narrow widths"
        let wide = view.intrinsicContentSize.height
        view.bounds.size.width = 60
        view.layoutIfNeeded()
        #expect(view.intrinsicContentSize.height == two + 6)
        #expect(view.isScrollEnabled)
        view.bounds.size.width = 320
        view.layoutIfNeeded()
        #expect(view.intrinsicContentSize.height == wide)
        #expect(!view.isScrollEnabled)
    }

    @Test(arguments: [11.25, 15.5, 17.25, 19.75, 23.5, 31.25, 42.5] as [CGFloat])
    func lineLimitFitsTheLastVisibleLine(fontSize: CGFloat) {
        let view = editor()
        view.font = .systemFont(ofSize: fontSize)
        view.textContainerInset = UIEdgeInsets(top: 4.25, left: 0, bottom: 5.5, right: 0)
        view.text = "x\nx\nx"
        view.lineLimit(3)
        let threeLines = view.intrinsicContentSize.height
        #expect(!view.isScrollEnabled)

        view.text.append("\nx")
        #expect(view.intrinsicContentSize.height == threeLines)
        #expect(view.isScrollEnabled)

        view.text = ""
        view.lineLimit(3, reservesSpace: true)
        #expect(view.intrinsicContentSize.height == threeLines)
        #expect(!view.isScrollEnabled)
    }

    @Test func lineFragmentPaddingUpdatesHeightWithoutChangingBoundsWidth() {
        let view = editor(width: 160).lineLimit(2)
        view.text = "width width width"
        let initial = view.intrinsicContentSize.height
        #expect(!view.isScrollEnabled)

        view.textContainer.lineFragmentPadding = 40
        view.setNeedsLayout()
        view.layoutIfNeeded()
        let wrapped = view.sizeThatFits(CGSize(width: view.bounds.width, height: CGFloat.infinity)).height
        #expect(wrapped > initial)
        #expect(view.intrinsicContentSize.height == wrapped)
        #expect(view.isScrollEnabled)

        view.textContainer.lineFragmentPadding = 5
        view.setNeedsLayout()
        view.layoutIfNeeded()
        #expect(view.intrinsicContentSize.height == initial)
        #expect(!view.isScrollEnabled)
    }

    @Test func fittingWidthLineLimitsAndAttributedText() {
        let view = editor()
        let font = UIFont.systemFont(ofSize: 18)
        view.font = font
        view.lineLimit(6, reservesSpace: true)
        let sixLines = view.intrinsicContentSize.height
        view.lineLimit(2...6)
        view.attributedText = NSAttributedString(string: String(repeating: "message ", count: 16),
                                                attributes: [.font: font])
        let narrow = view.sizeThatFits(CGSize(width: 85, height: 1000)).height
        let wide = view.sizeThatFits(CGSize(width: 320, height: 1000)).height
        #expect(narrow == sixLines)
        #expect(wide < narrow)
        view.bounds.size.width = 85
        view.layoutIfNeeded()
        #expect(view.intrinsicContentSize.height == narrow)
        #expect(view.isScrollEnabled)
        view.bounds.size.width = 320
        view.layoutIfNeeded()
        #expect(view.intrinsicContentSize.height == wide)
        #expect(!view.isScrollEnabled)
        view.lineLimit(2...3)
        view.text = ""
        let before = view.intrinsicContentSize.height
        view.font = .systemFont(ofSize: 32)
        #expect(view.intrinsicContentSize.height > before)
    }

    @Test func measuringPreservesMarkedTextAndSelection() {
        let view = editor()
        view.setMarkedText("nihao", selectedRange: NSRange(location: 5, length: 0))
        let selection = view.selectedRange
        view.semanticContentAttribute = .forceRightToLeft
        view.lineLimit(2...5)
        _ = view.sizeThatFits(CGSize(width: 120, height: 200))
        #expect(view.markedTextRange != nil)
        #expect(view.text == "nihao")
        #expect(view.selectedRange == selection)
    }

    @Test func placeholderCopiesAttributesAndSharesText() throws {
        let view = editor()
        let height = view.intrinsicContentSize.height
        let hint = NSMutableAttributedString(string: "输入消息", attributes: [.foregroundColor: UIColor.systemBlue])
        view.attributedPlaceholder = hint
        hint.mutableString.setString("已修改")
        let label = try #require(view.subviews.compactMap { $0 as? UILabel }.first { $0.text == "输入消息" })
        #expect(view.placeholder == "输入消息")
        #expect(label.attributedText?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor == .systemBlue)
        #expect(!label.isHidden)
        view.placeholder = "新的提示"
        #expect(view.attributedPlaceholder?.string == "新的提示")
        #expect(label.text == "新的提示")
        #expect(view.attributedPlaceholder?.attribute(.foregroundColor, at: 0, effectiveRange: nil) == nil)
        #expect(view.intrinsicContentSize.height == height)
        view.attributedPlaceholder = nil
        #expect(view.placeholder == nil)
        #expect(label.isHidden)
    }

    @Test func placeholderTracksEditingAndTextInsets() throws {
        let view = editor()
        view.placeholder = "提示"
        view.textAlignment = .right
        view.textContainerInset = UIEdgeInsets(top: 9, left: 12, bottom: 9, right: 8)
        view.textContainer.lineFragmentPadding = 3
        view.layoutIfNeeded()
        let label = try #require(view.subviews.compactMap { $0 as? UILabel }.first { $0.text == "提示" })
        #expect(abs(label.frame.minX - 15) < 0.01)
        #expect(abs(label.frame.minY - 9) < 0.01)
        #expect(abs(label.frame.maxX - (view.bounds.width - 11)) < 0.01)
        #expect(label.textAlignment == .right)
        view.insertText(" ")
        #expect(label.isHidden)
        view.deleteBackward()
        #expect(!label.isHidden)
        view.attributedText = NSAttributedString(string: "正文")
        #expect(label.isHidden)
        view.text = ""
        #expect(!label.isHidden)
    }
}

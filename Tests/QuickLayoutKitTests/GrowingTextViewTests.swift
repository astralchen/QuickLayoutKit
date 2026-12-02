import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct GrowingTextViewTests {
    private func editor(width: CGFloat = 240) -> GrowingTextView {
        let view = GrowingTextView(frame: CGRect(x: 0, y: 0, width: width, height: 44), textContainer: nil)
        view.font = .preferredFont(forTextStyle: .body)
        return view
    }

    @Test func trailingLineOverflowAndDeletion() {
        let view = editor()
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

    @Test func fittingWidthPointsAndAttributedText() {
        let view = editor()
        view.heightLimits = .points(44...160)
        #expect(view.intrinsicContentSize.height == 44)
        view.attributedText = NSAttributedString(string: String(repeating: "message ", count: 16),
                                                attributes: [.font: UIFont.systemFont(ofSize: 18)])
        let narrow = view.sizeThatFits(CGSize(width: 85, height: 1000)).height
        let wide = view.sizeThatFits(CGSize(width: 320, height: 1000)).height
        #expect(narrow == 160)
        #expect(wide < narrow)
        view.bounds.size.width = 85
        view.layoutIfNeeded()
        #expect(view.intrinsicContentSize.height == narrow)
        #expect(view.isScrollEnabled)
        view.bounds.size.width = 320
        view.layoutIfNeeded()
        #expect(view.intrinsicContentSize.height == wide)
        #expect(!view.isScrollEnabled)
        view.heightLimits = .lines(2...3)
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
        view.heightLimits = .points(44...160)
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

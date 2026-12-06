import QuickLayoutKit
import SwiftUI
import Testing
import UIKit
@testable import Demo

@MainActor
struct QuickLayoutTextFieldScrollingTests {
    private struct Sample {
        let offsetY: CGFloat
        let caret: CGRect
    }

    /// 分别编辑对照页上的两个输入框，光标坐标均相对于输入框的可见区域。
    @available(iOS 16.0, *)
    private func samples(quickLayout: Bool) async throws -> [Sample] {
        let host = UIHostingController(rootView: TextFieldSizingComparison())
        let window = try makeVisibleTestWindow(rootViewController: host)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let editor = try #require(host.view.allSubviews(of: UITextView.self).first {
            ($0 is QuickLayoutTextField) == quickLayout
        })
        #expect(editor.becomeFirstResponder())

        func sample() async throws -> Sample {
            try await Task.sleep(for: .milliseconds(450))
            window.layoutIfNeeded()
            let selection = try #require(editor.selectedTextRange)
            #expect(selection.isEmpty)
            #expect(editor.compare(selection.end, to: editor.endOfDocument) == .orderedSame)
            let caret = editor.caretRect(for: selection.end)
                .offsetBy(dx: -editor.bounds.minX, dy: -editor.bounds.minY)
            #expect(caret.width > 0 && caret.height > 0)
            return Sample(offsetY: editor.contentOffset.y, caret: caret)
        }

        editor.insertText("1\n2")
        _ = try await sample()
        editor.insertText("\n3")
        let third = try await sample()
        editor.insertText("\n4")
        let fourth = try await sample()
        editor.deleteBackward()
        editor.deleteBackward()
        let backToThird = try await sample()
        #expect(editor.text == "1\n2\n3")
        #expect(fourth.offsetY > third.offsetY)
        return [third, fourth, backToThird]
    }

    @Test func caretAndScrollingMatchVerticalTextFieldAtThreeLineLimit() async throws {
        guard #available(iOS 16.0, *) else { return }
        let system = try await samples(quickLayout: false)
        let component = try await samples(quickLayout: true)
        let pixel = 1 / UIScreen.main.scale
        for (actual, reference) in zip(component, system) {
            #expect(abs(actual.offsetY - reference.offsetY) <= pixel)
            #expect(abs(actual.caret.minY - reference.caret.minY) <= pixel)
            #expect(abs(actual.caret.maxY - reference.caret.maxY) <= pixel)
            #expect(abs(actual.caret.minX - reference.caret.minX) <= pixel)
            #expect(abs(actual.caret.maxX - reference.caret.maxX) <= pixel)
        }
    }
}

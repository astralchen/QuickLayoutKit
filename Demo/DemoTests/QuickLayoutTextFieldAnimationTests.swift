import QuickLayoutKit
import Testing
import UIKit
@testable import Demo

@MainActor
struct QuickLayoutTextFieldAnimationTests {
    @Test(.serialized, arguments: [false, true])
    func interruptedTypingKeepsBottomEdgeAndPresentationHeight(inExample: Bool) async throws {
        let controller = inExample ? QuickLayoutTextFieldExampleController() : UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: controller)
        defer { window.isHidden = true }
        let editor: QuickLayoutTextField
        if inExample {
            controller.view.layoutIfNeeded()
            editor = try #require(controller.view.subviews.compactMap { $0 as? QuickLayoutTextField }.first)
        } else {
            editor = QuickLayoutTextField()
            editor.textFieldStyle = .message
            editor.translatesAutoresizingMaskIntoConstraints = false
            controller.view.addSubview(editor)
            NSLayoutConstraint.activate([
                editor.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 16),
                editor.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -16),
                editor.bottomAnchor.constraint(equalTo: controller.view.centerYAnchor),
            ])
        }
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        #expect(editor.becomeFirstResponder())
        try await Task.sleep(for: .milliseconds(350))
        let initial = editor.frame
        if inExample {
            let keyboardTop = controller.view.keyboardLayoutGuide.layoutFrame.minY
            #expect(abs(initial.maxY - (keyboardTop - 6)) < 1)
            editor.textFieldStyle = .custom { context in context.size.height / 5 }
        }
        let originalRadius = editor.layer.cornerRadius

        editor.animationDuration = 0.8
        editor.insertText("One\nTwo\nThree\nFour")
        let expanded = editor.frame.height
        #expect(expanded > initial.height + 30)
        try await Task.sleep(for: .milliseconds(240))
        let expanding = try #require(editor.layer.presentation()).frame
        let border = try #require(editor.layer.presentation())
        if inExample {
            #expect(border.cornerRadius > originalRadius)
            #expect(border.cornerRadius < editor.layer.cornerRadius)
        } else {
            #expect(abs(border.cornerRadius - initial.height / 2) < 1)
        }
        #expect(border.borderWidth > 0)
        #expect(expanding.height > initial.height + 1)
        #expect(expanding.height < expanded - 1)
        #expect(abs(expanding.maxY - initial.maxY) < 1)

        editor.selectedRange = NSRange(location: 0, length: (editor.text as NSString).length)
        editor.deleteBackward()
        let reversal = try #require(editor.layer.presentation()).frame
        #expect(abs(reversal.height - expanding.height) < 5)
        try await Task.sleep(for: .milliseconds(240))
        let shrinking = try #require(editor.layer.presentation()).frame
        #expect(shrinking.height < reversal.height)
        #expect(shrinking.height > initial.height)
        #expect(abs(shrinking.maxY - initial.maxY) < 1)
        try await Task.sleep(for: .milliseconds(650))
        #expect(abs(editor.frame.height - initial.height) < 1)

        editor.animateHeightChange = false
        editor.insertText("A\nB\nC")
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(40))
        let immediate = try #require(editor.layer.presentation()).frame
        #expect(abs(immediate.height - editor.frame.height) < 1)
        #expect(immediate.height > initial.height + 20)
    }
}

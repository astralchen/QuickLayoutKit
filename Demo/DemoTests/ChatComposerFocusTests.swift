@testable import ChatCore
import Testing
import UIKit
import QuickLayoutKit
@testable import Demo

@MainActor
@Suite(.serialized, .enabled(if: ChatTestAvailability.isSupported))
struct ChatComposerFocusTests {
    /// 输入权限和占位符是独立状态。键盘续写、删回空白和清空都应保留当前焦点。
    @Test func typingSwitchesActionsWithoutLosingFocus() async throws {
        guard #available(iOS 26.0, *) else { return }
        let controller = UIViewController()
        let window = try await makeAppearedChatWindow(rootViewController: controller)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let composer = ComposerView(frame: CGRect(x: 0, y: 100, width: 390, height: 60))
        composer.configure(strings: ConversationPreviewData.composerStrings)
        controller.view.addSubview(composer)
        window.layoutIfNeeded()
        let editor = composer.textView
        try #require(editor.becomeFirstResponder())
        func check(_ text: String, canSend: Bool) {
            #expect(editor.text == text)
            #expect(editor.isFirstResponder)
            #expect(composer.placeholderLabel.alpha == (text.isEmpty ? 1 : 0))
            #expect(composer.sendButton.isUserInteractionEnabled == canSend)
            #expect(composer.sendButton.accessibilityTraits.contains(.notEnabled) == !canSend)
            let action = canSend ? composer.sendButton as UIButton : composer.dictationButton
            #expect(action.isDescendant(of: composer.textActionContainer))
        }
        UIView.performWithoutAnimation {
            editor.insertText(" ")
            check(" ", canSend: false)
            editor.insertText("你")
            check(" 你", canSend: true)
            editor.insertText("好")
            check(" 你好", canSend: true)
            editor.deleteBackward()
            editor.deleteBackward()
            check(" ", canSend: false)
            editor.deleteBackward()
            check("", canSend: false)
        }
    }

    @Test func singleLineCaretAndPlaceholderStayVerticallyCentered() async throws {
        guard #available(iOS 26.0, *) else { return }
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let previous = scene.windows.first(where: \.isKeyWindow)
        let controller = ChatAppearanceProbe()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        try await controller.waitForAppearance(in: window)
        defer { window.isHidden = true; previous?.makeKey() }
        let composer = ComposerView(
            frame: CGRect(x: 0, y: 100, width: 402, height: 60)
        )
        composer.configure(strings: ConversationPreviewData.composerStrings)
        controller.view.addSubview(composer)
        composer.layoutIfNeeded()
        #expect(composer.textView.becomeFirstResponder())
        for text in ["", "Hello", "你好", "one\ntwo\nthree", "Hello", ""] {
            composer.textView.text = text
            composer.textViewDidChange(composer.textView)
            composer.frame.size.height = composer.intrinsicContentSize.height
            composer.setNeedsLayout()
            composer.layoutIfNeeded()
            composer.textView.layoutIfNeeded()
            let editor = composer.textView
            if text.contains("\n") {
                #expect(editor.bounds.height > 44)
                #expect(editor.textContainerInset.top == 8)
                continue
            }
            let caret = editor.caretRect(for: editor.beginningOfDocument)
            #expect(abs(caret.midY - editor.bounds.midY) < 1,
                    "Text: \(text), caret: \(caret), editor: \(editor.bounds)")
            #expect(abs(editor.bounds.height - 44) < 0.5)
            if text.isEmpty {
                let placeholder = composer.placeholderLabel.convert(
                    composer.placeholderLabel.bounds, to: editor
                )
                #expect(abs(placeholder.midY - editor.bounds.midY) < 1)
            }
        }
    }

    /// 同行插入只更新发送权限和草稿。实际换行及收回时才通知聊天页调整消息区。
    @Test func batchTextOnlyNotifiesWhenHeightChanges() async throws {
        guard #available(iOS 26.0, *) else { return }
        let controller = UIViewController()
        let window = try await makeAppearedChatWindow(rootViewController: controller)
        defer { window.isHidden = true }
        let composer = ComposerView(frame: CGRect(x: 0, y: 100, width: 390, height: 60))
        composer.configure(strings: ConversationPreviewData.composerStrings)
        controller.view.addSubview(composer)
        window.layoutIfNeeded()
        let singleLine = composer.intrinsicContentSize.height
        var changes = 0
        var drafts = 0
        composer.heightDidChange = { _ in changes += 1 }
        composer.draftDidChange = { drafts += 1 }

        composer.insertContents([.text(" ")])
        #expect(!composer.sendButton.isUserInteractionEnabled)
        composer.insertContents([.text("你好"), .text("🙂")])
        #expect(composer.sendButton.isUserInteractionEnabled)
        #expect(composer.plainDraftText == " 你好🙂")
        #expect(changes == 0)
        composer.insertContents([.text("\n第二行")])
        #expect(composer.intrinsicContentSize.height > singleLine)
        #expect(changes == 1)
        composer.textView.selectedRange = NSRange(location: 0, length: composer.textView.textStorage.length)
        composer.insertContents([.text("abc")])
        #expect(composer.intrinsicContentSize.height == singleLine)
        #expect(changes == 2)
        #expect(drafts == 4)
        #expect(composer.textView.selectedRange == NSRange(location: 3, length: 0))
    }

    @Test func cappedComposerCanScrollToShowTheEntireLastLine() async throws {
        guard #available(iOS 26.0, *) else { return }
        let controller = UIViewController()
        let window = try await makeAppearedChatWindow(rootViewController: controller)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let composer = ComposerView(frame: CGRect(x: 0, y: 100, width: 390, height: 60))
        controller.view.addSubview(composer)
        window.layoutIfNeeded()
        let editor = composer.textView
        #expect(editor.becomeFirstResponder())
        editor.insertText("one\ntwo\nthree\nfour\nfive\nsix\nseven")
        composer.frame.size.height = composer.intrinsicContentSize.height
        composer.layoutIfNeeded()
        editor.layoutIfNeeded()

        #expect(editor.isScrollEnabled)
        let firstLineEnd = try #require(editor.position(from: editor.beginningOfDocument, offset: 3))
        let lastLineStart = try #require(editor.position(from: editor.endOfDocument, offset: -5))
        let firstLine = try #require(editor.textRange(from: editor.beginningOfDocument, to: firstLineEnd))
        let lastLine = try #require(editor.textRange(from: lastLineStart, to: editor.endOfDocument))
        let firstLineRect = editor.firstRect(for: firstLine)
        let lastLineRect = editor.firstRect(for: lastLine)
        let lastCaret = editor.caretRect(for: editor.endOfDocument)
        let inset = editor.adjustedContentInset

        func expectVisible(_ line: CGRect) {
            #expect(!line.isEmpty)
            #expect(editor.bounds.contains(line))
            let glass = composer.inputGlassView
            let lineInGlass = editor.convert(line, to: glass)
            #expect(glass.bounds.contains(lineInGlass))
            #expect(!lineInGlass.intersects(composer.sendButton.convert(composer.sendButton.bounds, to: glass)))
        }

        editor.contentOffset.y = -inset.top
        expectVisible(firstLineRect)
        #expect(lastLineRect.maxY > editor.bounds.maxY)

        editor.contentOffset.y = editor.contentSize.height - editor.bounds.height + inset.bottom
        expectVisible(lastLineRect)
        #expect(editor.bounds.contains(lastCaret))
    }

    @Test func audioStatesPreserveUserSelectedTextFocus() async throws {
        guard #available(iOS 26.0, *) else { return }
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        let controller = UIViewController()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            previousKeyWindow?.makeKey()
        }
        let composer = ComposerView(
            frame: CGRect(x: 0, y: 100, width: 390, height: 80)
        )
        controller.view.addSubview(composer)
        composer.layoutIfNeeded()
        let preview = ComposerState.audioPreview(
            attachment: AudioAttachment(
                fileURL: URL(fileURLWithPath: "/tmp/composer-focus.m4a"),
                duration: 2,
                waveform: [0.2, 0.5]
            ),
            isPlaying: false,
            progress: 0
        )
        let states: [ComposerState] = [
            .recording(elapsed: 0, waveform: [0.2]), preview, .idle
        ]
        // 模拟用户先点文本框，再切换录音、预览、返回文本；过程中不能丢失焦点。
        #expect(composer.textView.becomeFirstResponder())
        for state in states {
            composer.applyState(state)
            composer.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            #expect(composer.textView.isFirstResponder, "Focus lost in \(state)")
        }
        // 用户主动收起键盘后，相同切换也不能重新取得文本焦点。
        composer.textView.resignFirstResponder()
        for state in states {
            composer.applyState(state)
            composer.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            #expect(!composer.textView.isFirstResponder)
        }
    }
}

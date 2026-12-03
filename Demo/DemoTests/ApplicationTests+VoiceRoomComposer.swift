import AVFAudio
import CoreGraphics
import Testing
import UIKit
import AppLocalization
import QuickLayoutKit
@_spi(Testing) import QuickLayoutKitUIKit
@testable import Demo

extension ApplicationTests {

    @Test func voiceRoomMessageButtonSendsScrollsAndRemovesComposer() async throws {
        Localization.setLocale(identifier: "zh-Hans")
        defer { Localization.setLocale(identifier: "en") }

        let viewController = VoiceRoomViewController()
        viewController.configureQuickLayoutKeyboardSafeAreaForTesting(
            notificationCenter: .default
        ) { _, _ in true }
        let navigationController = UINavigationController(
            rootViewController: viewController
        )
        let window = try makeVisibleTestWindow(
            rootViewController: navigationController
        )
        defer { window.isHidden = true }
        viewController.overrideUserInterfaceStyle = .light

        layout(viewController, in: navigationController)
        let initialLatestMessage = viewController.latestPublicChatMessage
        let actionBarView = try #require(
            viewController.view.allSubviews(of: UIView.self).first {
                $0.accessibilityIdentifier == "liveRoom.actionBar"
            }
        )
        let defaultActionBarHeight = actionBarView.bounds.height
        #expect(
            viewController.publicChatScrollView.keyboardDismissMode
                == .interactive
        )
        if #available(iOS 17.0, *) {
            #expect(
                abs(
                    viewController.quickLayoutKeyboardDismissPadding
                        - defaultActionBarHeight
                ) < 1
            )
        }
        let defaultControlIdentifiers: Set<String> = [
            "liveRoom.message.button",
            "liveRoom.microphone.button",
            "liveRoom.gift.button",
            "liveRoom.more.button",
        ]
        let defaultControlViews = viewController.view
            .allSubviews(of: UIControl.self)
            .filter {
                guard let identifier = $0.accessibilityIdentifier else {
                    return false
                }
                return defaultControlIdentifiers.contains(identifier)
            }
        #expect(defaultControlViews.count == defaultControlIdentifiers.count)
        #expect(
            defaultControlViews.allSatisfy {
                abs($0.bounds.height - 35) < 1
            }
        )
        let hostSeatView = try #require(
            viewController.view.allSubviews(of: UIView.self).first {
                $0.accessibilityIdentifier == "liveRoom.seat.0"
            }
        )
        let messageButton = try #require(
            viewController.view
                .allSubviews(of: IconTitleButton.self).first {
                $0.accessibilityIdentifier == "liveRoom.message.button"
            }
        )
        #expect(abs(messageButton.layer.cornerRadius - messageButton.bounds.height / 2) < 0.5)
        if #available(iOS 26.0, *) {
            let glass = try #require(actionBarView.allSubviews(of: UIVisualEffectView.self).first {
                $0.effect is UIGlassEffect
            })
            #expect(abs(glass.bounds.width - actionBarView.bounds.width) < 0.001)
            #expect(abs(glass.bounds.height - actionBarView.bounds.height) < 0.001)
        }
        activate(messageButton)
        layout(viewController, in: navigationController)

        #expect(viewController.isShowingMessageComposer)
        #expect(abs(actionBarView.bounds.height - defaultActionBarHeight) < 1)
        if #available(iOS 17.0, *) {
            #expect(
                abs(
                    viewController.quickLayoutKeyboardDismissPadding
                        - actionBarView.bounds.height
                ) < 1
            )
        }
        let hostSeatWidthBeforeKeyboard = hostSeatView.bounds.width
        let seatStageHeightBeforeKeyboard = viewController
            .seatStageView.bounds.height
        let messagesHeightBeforeKeyboard = viewController
            .messagesView.bounds.height
        let textField = try #require(
            viewController.view.allSubviews(of: QuickLayoutTextField.self).first {
                $0.accessibilityIdentifier == "liveRoom.message.input"
            }
        )
        let inputContainer = try #require(
            viewController.view.allSubviews(of: UIView.self).first {
                $0.accessibilityIdentifier
                    == "liveRoom.message.input.container"
            }
        )
        let sendButton = try #require(
            viewController.view
                .allSubviews(of: SymbolButton.self).first {
                $0.accessibilityIdentifier == "liveRoom.message.send"
            }
        )
        let cancelButton = try #require(
            viewController.view
                .allSubviews(of: SymbolButton.self).first {
                $0.accessibilityIdentifier == "liveRoom.message.cancel"
            }
        )

        let keyboardHeight = min(340, window.bounds.height * 0.4)
        let keyboardFrameInWindow = CGRect(
            x: 0,
            y: window.bounds.maxY - keyboardHeight,
            width: window.bounds.width,
            height: keyboardHeight
        )
        let screen = try #require(window.windowScene?.screen)
        let keyboardFrameInScreen = window.convert(keyboardFrameInWindow, to: screen.coordinateSpace)
        NotificationCenter.default.post(
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: screen,
            userInfo: [
                UIResponder.keyboardFrameBeginUserInfoKey: CGRect(
                    x: 0,
                    y: window.bounds.maxY,
                    width: window.bounds.width,
                    height: 0
                ),
                UIResponder.keyboardFrameEndUserInfoKey: keyboardFrameInScreen,
                UIResponder.keyboardAnimationDurationUserInfoKey: 0.0,
                UIResponder.keyboardAnimationCurveUserInfoKey:
                    UInt(UIView.AnimationCurve.easeInOut.rawValue),
            ]
        )
        layout(viewController, in: navigationController)

        let textFieldFrame = textField.convert(
            textField.bounds,
            to: viewController.view
        )
        let inputContainerFrame = inputContainer.convert(
            inputContainer.bounds,
            to: viewController.view
        )
        let sendButtonFrame = sendButton.convert(
            sendButton.bounds,
            to: viewController.view
        )
        let cancelButtonFrame = cancelButton.convert(
            cancelButton.bounds,
            to: viewController.view
        )
        let keyboardTop = viewController.view.convert(
            keyboardFrameInWindow,
            from: window
        ).minY
        let actionBarFrame = actionBarView.convert(
            actionBarView.bounds,
            to: viewController.view
        )

        #expect(textField.textFieldStyle == .plain)
        #expect(textField.backgroundColor == .clear)
        #expect(textField.textColor == .white)
        #expect(textField.keyboardAppearance == .dark)
        #expect(actionBarView.traitCollection.userInterfaceStyle == .dark)
        #expect(textField.tintColor.resolvedColor(with: textField.traitCollection)
            == UIColor.label.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)))
        #expect(abs(inputContainer.layer.cornerRadius - inputContainerFrame.height / 2) < 0.5)
        #expect(inputContainer.clipsToBounds)
        #expect(inputContainer.bounds.height >= 35)
        #expect(textFieldFrame.minY >= inputContainerFrame.minY + 5)
        #expect(textFieldFrame.maxY <= inputContainerFrame.maxY - 5)
        #expect(abs(sendButtonFrame.height - 35) < 1)
        #expect(abs(cancelButtonFrame.height - 35) < 1)
        #expect(abs(sendButton.layer.cornerRadius - 17.5) < 0.5)
        #expect(textFieldFrame.width >= 96)
        #expect(sendButtonFrame.minX - textFieldFrame.maxX >= 7)
        #expect(cancelButtonFrame.minX - sendButtonFrame.maxX >= 7)
        #expect(abs(textFieldFrame.midY - sendButtonFrame.midY) < 1)
        #expect(abs(sendButtonFrame.midY - cancelButtonFrame.midY) < 1)
        #expect(cancelButtonFrame.maxY <= keyboardTop - 7)
        #expect(abs(actionBarFrame.maxY - keyboardTop) < 1)
        #expect(actionBarView.transform == .identity)
        #expect(
            abs(hostSeatView.bounds.width - hostSeatWidthBeforeKeyboard) < 1
        )
        #expect(
            abs(
                viewController.seatStageView.bounds.height
                    - seatStageHeightBeforeKeyboard
            ) < 1
        )
        #expect(
            abs(
                viewController.messagesView.bounds.height
                    - messagesHeightBeforeKeyboard
            ) < 1
        )
        #expect(!sendButton.isEnabled)
        let disabledFill = try #require(sendButton.backgroundColor)
        let arrow = try #require(sendButton.allSubviews(of: UIImageView.self).first)
        let disabledArrow = try #require(arrow.tintColor)
        let buttonTraits = sendButton.traitCollection
        #expect(disabledFill.resolvedColor(with: buttonTraits)
            == UIColor.systemGray.withAlphaComponent(0.8).resolvedColor(with: buttonTraits))
        #expect(disabledArrow.resolvedColor(with: buttonTraits)
            == UIColor.tertiaryLabel.resolvedColor(with: buttonTraits))
        #expect(sendButton.bounds.size == cancelButton.bounds.size)
        #expect(sendButton.bounds.width == sendButton.bounds.height)

        textField.text = "   "
        textField.delegate?.textViewDidChange?(textField)
        #expect(!sendButton.isEnabled)
        activate(sendButton)
        layout(viewController, in: navigationController)
        #expect(viewController.isShowingMessageComposer)
        #expect(viewController.latestPublicChatMessage == initialLatestMessage)

        textField.text = "  新消息已发送  "
        textField.delegate?.textViewDidChange?(textField)
        #expect(sendButton.isEnabled)
        actionBarView.tintColor = .systemTeal
        #expect(sendButton.backgroundColor?.resolvedColor(with: buttonTraits)
            == UIColor.systemBlue.resolvedColor(with: buttonTraits))
        #expect(arrow.tintColor.resolvedColor(with: buttonTraits)
            == UIColor.white.resolvedColor(with: buttonTraits))
        textField.text = ""
        textField.delegate?.textViewDidChange?(textField)
        #expect(!sendButton.isEnabled)
        #expect(sendButton.backgroundColor == disabledFill)
        #expect(arrow.tintColor == disabledArrow)
        textField.text = "  新消息已发送  "
        textField.delegate?.textViewDidChange?(textField)
        activate(sendButton)
        layout(viewController, in: navigationController)

        #expect(!viewController.isShowingMessageComposer)
        #expect(viewController.latestPublicChatMessage == "我：新消息已发送")
        #expect(
            !viewController.view.allSubviews(of: QuickLayoutTextField.self).contains {
                $0.accessibilityIdentifier == "liveRoom.message.input"
            }
        )
        #expect(
            viewController.view.allSubviews(of: QuickLayoutButton.self).contains {
                $0.accessibilityIdentifier == "liveRoom.message.button"
            }
        )

        try await settlePublicChat(viewController.messagesView)
        let scrollView = viewController.publicChatScrollView
        let bottomOffset = max(
            -scrollView.contentInset.top,
            scrollView.contentSize.height
                - scrollView.bounds.height
                + scrollView.contentInset.bottom
        )
        #expect(abs(scrollView.contentOffset.y - bottomOffset) < 1)
        checkVoiceRoomScrollOwners(viewController)
    }

    @Test func voiceRoomComposerGrowsToFiveLinesAndScrollsLongDrafts() async throws {
        let room = VoiceRoomViewController()
        let navigation = UINavigationController(rootViewController: room)
        let window = try makeVisibleTestWindow(rootViewController: navigation, size: CGSize(width: 390, height: 844))
        defer { window.isHidden = true }
        window.makeKeyAndVisible()
        layout(room, in: navigation)

        let bar = room.actionBarView
        let compose = try #require(bar.allSubviews(of: IconTitleButton.self).first)
        activate(compose)
        layout(room, in: navigation)
        let editor = try #require(bar.allSubviews(of: QuickLayoutTextField.self).first)
        let container = try #require(bar.allSubviews(of: RoomMessageInputView.self).first)
        let send = try #require(bar.allSubviews(of: SymbolButton.self).first {
            $0.accessibilityIdentifier == "liveRoom.message.send"
        })
        let singleLineHeight = editor.bounds.height
        let restingBarHeight = bar.bounds.height
        editor.animateHeightChange = false

        func enterDraft(_ text: String) {
            editor.text = text
            editor.delegate?.textViewDidChange?(editor)
            layout(room, in: navigation)
        }

        for lines in 2...5 {
            let previousHeight = editor.bounds.height
            enterDraft(Array(repeating: "abc", count: lines).joined(separator: "\n"))
            #expect(editor.bounds.height > previousHeight)
            #expect(!editor.isScrollEnabled)
        }
        let cappedHeight = editor.bounds.height
        let cappedBarHeight = bar.bounds.height
        #expect(abs(cappedBarHeight - restingBarHeight - (cappedHeight - singleLineHeight)) < 1)
        #expect(abs(container.convert(container.bounds, to: bar).maxY - send.convert(send.bounds, to: bar).maxY) < 1)
        if #available(iOS 17.0, *) {
            #expect(abs(room.quickLayoutKeyboardDismissPadding - cappedBarHeight) < 1)
        }

        let prefix = String(repeating: "他日重逢吧，😊", count: 40)
        let lastLines = ["重逢吧", "你好😊", "再见", "明天", "末行"]
        let longDraft = ([prefix] + lastLines).joined(separator: "\n")
        enterDraft(longDraft)
        #expect(editor.isScrollEnabled)
        #expect(editor.bounds.height == cappedHeight)
        #expect(bar.bounds.height == cappedBarHeight)

        // 在两端检查真实文字行的位置，覆盖中文、emoji 和自动换行。
        editor.setContentOffset(CGPoint(x: 0, y: -editor.adjustedContentInset.top), animated: false)
        let firstCaret = editor.caretRect(for: editor.beginningOfDocument)
        #expect(editor.convert(firstCaret, to: container).minY >= 5)

        editor.setContentOffset(CGPoint(x: 0, y: editor.contentSize.height - editor.bounds.height
            + editor.adjustedContentInset.bottom), animated: false)
        editor.layoutIfNeeded()
        let viewport = editor.convert(editor.bounds, to: container)
        #expect(viewport.minY >= 5)
        #expect(container.bounds.maxY - viewport.maxY >= 5)
        let startOfLastFive = try #require(editor.position(from: editor.beginningOfDocument,
                                                           offset: prefix.utf16.count + 1))
        #expect(editor.caretRect(for: startOfLastFive).minY >= editor.bounds.minY - 1)
        #expect(editor.caretRect(for: editor.endOfDocument).maxY <= editor.bounds.maxY + 1)

        let clear = try #require(bar.allSubviews(of: UIButton.self).first {
            $0.accessibilityIdentifier == "liveRoom.message.clear"
        })
        clear.sendActions(for: .touchUpInside)
        layout(room, in: navigation)
        #expect(editor.text.isEmpty && !editor.isScrollEnabled && !send.isEnabled)
        #expect(editor.bounds.height == singleLineHeight && bar.bounds.height == restingBarHeight)
        #expect(room.isShowingMessageComposer)

        try #require(editor.isFirstResponder)
        editor.insertText(prefix)
        layout(room, in: navigation)
        let showsInsertionPoint = await waitForCondition {
            let caret = editor.caretRect(for: editor.endOfDocument)
            // 混排 emoji 时系统光标可比行框高约 1 点，仍需完整落在容器留白以内。
            let visibleCaret = editor.convert(caret, to: container)
            return visibleCaret.minY >= 4 && visibleCaret.maxY <= container.bounds.maxY - 4
        }
        #expect(showsInsertionPoint)
        activate(send)
        layout(room, in: navigation)
        #expect(!room.isShowingMessageComposer)
        #expect(room.latestPublicChatMessage?.hasSuffix(prefix) == true)
        #expect(bar.bounds.height == restingBarHeight)
    }

    @Test func voiceRoomActionBarUsesSafeAreaOrViewBottomWithoutExtraSpacing() throws {
        Localization.setLocale(identifier: "zh-Hans")
        defer { Localization.setLocale(identifier: "en") }

        let viewController = VoiceRoomViewController()
        let navigationController = UINavigationController(
            rootViewController: viewController
        )
        let window = try makeVisibleTestWindow(
            rootViewController: navigationController,
            size: CGSize(width: 375, height: 667)
        )
        defer { window.isHidden = true }

        layout(viewController, in: navigationController)

        let actionBarView = try #require(
            viewController.view.allSubviews(of: UIView.self).first {
                $0.accessibilityIdentifier == "liveRoom.actionBar"
            }
        )
        let chatView = try #require(
            viewController.view.allSubviews(of: UIView.self).first {
                $0.accessibilityIdentifier == "liveRoom.publicChat.container"
            }
        )
        let actionBarFrame = actionBarView.convert(
            actionBarView.bounds,
            to: viewController.view
        )
        let chatFrame = chatView.convert(
            chatView.bounds,
            to: viewController.view
        )
        let safeAreaBottom = viewController.view.bounds.maxY
            - viewController.view.safeAreaInsets.bottom
        let bottomSpacing = safeAreaBottom - actionBarFrame.maxY
        let screenBottomSpacing = viewController.view.bounds.maxY
            - actionBarFrame.maxY
        #expect(abs(bottomSpacing) < 1)
        #expect(
            abs(
                screenBottomSpacing
                    - viewController.view.safeAreaInsets.bottom
            ) < 1
        )
        #expect(abs(actionBarFrame.minY - chatFrame.maxY - 10) < 1)
        checkVoiceRoomScrollOwners(viewController)
    }

    @Test func voiceRoomKeyboardDismissPaddingTracksActionBarLayoutChanges() throws {
        guard #available(iOS 17.0, *) else { return }

        let viewController = VoiceRoomViewController()
        let navigationController = UINavigationController(
            rootViewController: viewController
        )
        let window = try makeVisibleTestWindow(
            rootViewController: navigationController,
            size: CGSize(width: 390, height: 844)
        )
        defer { window.isHidden = true }

        func expectActionBarDismissPadding(
            sourceLocation: SourceLocation = #_sourceLocation
        ) {
            #expect(
                abs(
                    viewController.quickLayoutKeyboardDismissPadding
                        - viewController.actionBarView.bounds.height
                ) < 1,
                sourceLocation: sourceLocation
            )
        }

        layout(viewController, in: navigationController)
        expectActionBarDismissPadding()

        viewController.traitOverrides.preferredContentSizeCategory =
            .accessibilityExtraExtraExtraLarge
        layout(viewController, in: navigationController)
        expectActionBarDismissPadding()

        window.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
        navigationController.view.frame = window.bounds
        layout(viewController, in: navigationController)
        expectActionBarDismissPadding()
        #expect(viewController.publicChatScrollView.bounds.height >= 24, "page=\(viewController.view.bounds), safe=\(viewController.view.safeAreaInsets), header=\(viewController.roomHeaderView.frame), stage=\(viewController.seatStageView.frame), action=\(viewController.actionBarView.frame), chat=\(viewController.messagesView.frame)")
        #expect(
            viewController.publicChatScrollView.keyboardDismissMode
                == .interactive
        )
    }

    @Test func voiceRoomActionBarIgnoresFloatingKeyboard() throws {
        let viewController = VoiceRoomViewController()
        let navigationController = UINavigationController(
            rootViewController: viewController
        )
        let window = try makeVisibleTestWindow(
            rootViewController: navigationController,
            size: CGSize(width: 768, height: 1024)
        )
        defer { window.isHidden = true }

        layout(viewController, in: navigationController)
        let actionBarView = try #require(
            viewController.view.allSubviews(of: UIView.self).first {
                $0.accessibilityIdentifier == "liveRoom.actionBar"
            }
        )
        let restingFrame = actionBarView.convert(
            actionBarView.bounds,
            to: viewController.view
        )
        let floatingFrameInScreen = window.convert(
            CGRect(x: 180, y: 470, width: 360, height: 240),
            to: nil
        )

        NotificationCenter.default.post(
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            userInfo: [
                UIResponder.keyboardFrameEndUserInfoKey:
                    floatingFrameInScreen,
                UIResponder.keyboardAnimationDurationUserInfoKey: 0,
            ]
        )
        layout(viewController, in: navigationController)

        let floatingKeyboardActionBarFrame = actionBarView.convert(
            actionBarView.bounds,
            to: viewController.view
        )
        #expect(
            abs(floatingKeyboardActionBarFrame.maxY - restingFrame.maxY) < 1
        )
        #expect(actionBarView.transform == .identity)
    }
}

/// 键盘显隐后，页面仍只有公屏可以滚动。
@MainActor
private func checkVoiceRoomScrollOwners(_ controller: VoiceRoomViewController) {
    let enabled = controller.view.allSubviews(of: UIScrollView.self).filter(\.isScrollEnabled)
    #expect(enabled == [controller.publicChatScrollView])
}

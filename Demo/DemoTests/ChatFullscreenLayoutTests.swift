@testable import ChatCore
import AppLocalization
import QuickLayoutKit
import Testing
import UIKit
@testable import Demo

@MainActor
@Suite(.serialized, .enabled(if: ChatTestAvailability.isSupported))
struct ChatFullscreenLayoutTests {
    @Test func keyboardKeepsTheCaretAndLastLineVisibleAfterFiveLines() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: 0)
        defer { fixture.close() }
        let page = fixture.page
        let composer = page.composerView
        let keyboard = TestKeyboard()
        let editor = composer.textView
        try #require(editor.becomeFirstResponder())
        try #require(await eventually {
            page.bottomObstruction > 100 && page.view.keyboardLayoutGuide.layoutFrame.height > 100
        })

        var fiveLineHeight: CGFloat = 0
        var previousOffset: CGFloat = 0
        for line in 1...8 {
            if line > 1 { editor.insertText("\n") }
            let text = "Line \(line)"
            editor.insertText(text)
            try await Task.sleep(for: .milliseconds(300))
            if line == 5 {
                fiveLineHeight = composer.editorContainer.bounds.height
                previousOffset = editor.contentOffset.y
            }
            guard line > 5 else { continue }

            #expect(editor.isScrollEnabled)
            #expect(abs(composer.editorContainer.bounds.height - fiveLineHeight) <= 1)
            #expect(await eventually { editor.contentOffset.y > previousOffset })
            previousOffset = editor.contentOffset.y
            let selection = try #require(editor.selectedTextRange)
            #expect(selection.isEmpty && editor.compare(selection.end, to: editor.endOfDocument) == .orderedSame)
            let start = try #require(editor.position(from: selection.end, offset: -text.utf16.count))
            let lastLine = try #require(editor.textRange(from: start, to: selection.end))
            let lineRect = editor.firstRect(for: lastLine)
            let caretRect = editor.caretRect(for: selection.end)
            let visibleBounds = editor.bounds.insetBy(dx: -0.5, dy: -0.5)
            #expect(!lineRect.isEmpty && visibleBounds.contains(lineRect))
            #expect(!caretRect.isEmpty && visibleBounds.contains(caretRect))

            let inputFrame = composer.inputGlassView.convert(composer.inputGlassView.bounds, to: page.view)
            let sendFrame = composer.sendButton.convert(composer.sendButton.bounds, to: page.view)
            let lineFrame = editor.convert(lineRect, to: page.view)
            let keyboardFrame = page.view.keyboardLayoutGuide.layoutFrame
            #expect(inputFrame.maxY <= keyboardFrame.minY + 0.5)
            #expect(inputFrame.contains(lineFrame) && !lineFrame.intersects(sendFrame))
        }
        await keyboard.dismiss(in: fixture.window)
    }

    /// 根据当前字体构造略低于五行的可用高度，确保修复不依赖特定机型或屏幕宽度。
    @Test func plainDraftFitsFiveWholeLinesNearViewportLimit() throws {
        guard #available(iOS 26.0, *) else { return }
        let composer = ComposerView(frame: CGRect(x: 0, y: 0, width: 360, height: 60))
        composer.configure(strings: ConversationPreviewData.composerStrings)
        composer.layoutIfNeeded()
        let editor = composer.textView
        editor.text = (1...8).map { "Line \($0)" }.joined(separator: "\n")
        composer.textViewDidChange(editor)
        let fullHeight = composer.currentInputHeight
        let lineHeight = try #require(editor.font).lineHeight
        let height = (fullHeight - lineHeight / 4) / 0.42
        composer.updateAvailableViewportHeight(height)
        #expect(abs(composer.currentInputHeight - fullHeight) <= 0.5)
        #expect(editor.isScrollEnabled)
        // 更矮的窗口依然限制输入框高度，不能为了五行挤走消息列表。
        let compact = fullHeight + 80
        composer.updateAvailableViewportHeight(compact)
        #expect(composer.currentInputHeight <= compact - 96)
        #expect(editor.isScrollEnabled)
        composer.updateAvailableViewportHeight(height)
        #expect(abs(composer.currentInputHeight - fullHeight) <= 0.5)
    }

    @Test func wrappedDraftLeavesClearMarginsWhenTheKeyboardIsVisible() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: 0)
        defer { fixture.close() }
        let page = fixture.page
        let composer = page.composerView
        let keyboard = TestKeyboard()
        let editor = composer.textView
        try #require(editor.becomeFirstResponder())
        try #require(await eventually { page.view.keyboardLayoutGuide.layoutFrame.height > 100 })

        let paragraph = "The only way I could do that was if you wanted me to, but I don't know how much you can get me to pay you back. I just want you to know that you have a lot more than that."
        editor.insertText("\(paragraph) \(paragraph)")
        try #require(await eventually {
            editor.isScrollEnabled && editor.contentOffset.y > 0
                && abs(editor.contentOffset.y + editor.bounds.height - editor.contentSize.height) <= 1
        })

        let selection = try #require(editor.selectedTextRange)
        let caret = editor.caretRect(for: selection.end)
        let viewport = editor.convert(editor.bounds, to: composer.editorContainer)
        #expect(viewport.minY >= 7 && composer.editorContainer.bounds.maxY - viewport.maxY >= 7)
        #expect(editor.bounds.insetBy(dx: -0.5, dy: -0.5).contains(caret))

        var lastMeasuredLineY = -CGFloat.infinity
        var visibleLineCount = 0
        for offset in 0..<editor.text.utf16.count {
            let position = try #require(editor.position(from: editor.beginningOfDocument, offset: offset))
            let end = try #require(editor.position(from: position, offset: 1))
            let character = try #require(editor.textRange(from: position, to: end))
            let rect = editor.firstRect(for: character)
            guard !rect.isEmpty, rect.minY > lastMeasuredLineY + 1 else { continue }
            lastMeasuredLineY = rect.minY
            // 相邻行的系统选择矩形最多重叠约两点，字形保持在实际行高内。
            if rect.maxY > editor.bounds.minY + 2 && rect.minY < editor.bounds.maxY - 2 {
                #expect(rect.minY >= editor.bounds.minY - 0.5 && rect.maxY <= editor.bounds.maxY + 0.5,
                        "\(rect) crossed \(editor.bounds)")
                visibleLineCount += 1
            }
        }
        #expect(visibleLineCount == 5)
        await keyboard.dismiss(in: fixture.window)
    }

    /// 使用实际系统照片 Sheet，检查容器边界和输入框内部都没有重复安全区留白。
    @Test(arguments: [false, true])
    func photoPickerMeetsComposerAfterPresentation(fromKeyboard: Bool) async throws {
        guard #available(iOS 26.0, *) else { return }
        let tabs = AppTabBarController()
        let window = try makeVisibleTestWindow(rootViewController: tabs)
        tabs.select(.chat)
        let navigation = try #require(tabs.featureControllers[.chat] as? ChatSplitViewController)
        navigation.select(.alex)
        let page = try #require(navigation.selectedChat)
        defer {
            window.endEditing(true)
            page.bottomObstructionCoordinator.stop()
            window.isHidden = true
        }
        try await Task.sleep(for: .milliseconds(300))
        if fromKeyboard {
            page.composerView.textView.becomeFirstResponder()
            try await Task.sleep(for: .milliseconds(700))
        }
        page.photoController.present(from: page,
            keyboardHeight: page.bottomObstructionCoordinator.storedKeyboardContentHeight)
        let sheet = try #require(page.presentedViewController)
        #expect(await eventually {
            sheet.viewIfLoaded?.window === window && !sheet.isBeingPresented && sheet.transitionCoordinator == nil
        })
        let panel = try #require(sheet.presentationController?.presentedView)
        let input = page.composerView.inputGlassView
        // 系统可能在入场后的下一帧应用校准档位，等模型层与呈现层都到达落点。
        #expect(await eventually {
            guard let panelLayer = panel.layer.presentation(), let windowLayer = window.layer.presentation() else { return false }
            let modelTop = panel.convert(panel.bounds, to: window).minY
            let visibleTop = panelLayer.convert(panelLayer.bounds, to: windowLayer).minY
            let inputBottom = input.convert(input.bounds, to: window).maxY
            return abs(modelTop - visibleTop) <= 1
                && abs(modelTop - inputBottom - ComposerView.Metrics.verticalPadding) <= 1
        })
        let panelFrame = panel.convert(panel.bounds, to: window)
        let composer = page.composerView
        let composerFrame = composer.convert(composer.bounds, to: window)
        let safeFrame = page.view.convert(page.view.safeAreaLayoutGuide.layoutFrame, to: window)
        #expect(abs(composerFrame.minX - safeFrame.minX) < 1)
        #expect(abs(composerFrame.maxX - safeFrame.maxX) < 1)
        let inputFrame = composer.inputGlassView.convert(composer.inputGlassView.bounds, to: window)
        let diagnostic = "keyboard=\(fromKeyboard) panel=\(panelFrame) composer=\(composerFrame) input=\(inputFrame) safe=\(page.view.safeAreaInsets) obstruction=\(page.bottomObstruction) sheetView=\(sheet.view.convert(sheet.view.bounds, to: window))"
        #expect(abs(panelFrame.minY - inputFrame.maxY - ComposerView.Metrics.verticalPadding) <= 1, "\(diagnostic)")
        page.photoController.dismissPicker(animated: false)
        try await Task.sleep(for: .milliseconds(300))
    }

    @Test func directPhotoPickerMatchesCachedShortKeyboard() async throws {
        guard #available(iOS 26.0, *) else { return }
        let tabs = AppTabBarController()
        let window = try makeVisibleTestWindow(rootViewController: tabs)
        tabs.select(.chat)
        let nav = try #require(tabs.featureControllers[.chat] as? ChatSplitViewController)
        nav.select(.alex)
        let page = try #require(nav.selectedChat)
        defer {
            window.endEditing(true)
            page.bottomObstructionCoordinator.stop()
            window.isHidden = true
        }
        window.layoutIfNeeded()
        let host = page.view!
        let height = host.safeAreaInsets.bottom + 160
        let keyboard = CGRect(x: 0, y: host.bounds.maxY - height, width: host.bounds.width, height: height)
        let notification = Notification(name: UIResponder.keyboardWillShowNotification, object: window.screen,
            userInfo: [UIResponder.keyboardFrameEndUserInfoKey: host.convert(keyboard, to: window.screen.coordinateSpace)])
        let coordinator = page.bottomObstructionCoordinator
        coordinator.updateKeyboard(try #require(QuickLayoutKeyboardContext(notification: notification)))
        coordinator.updateKeyboard(.hidden)
        #expect(abs(coordinator.storedKeyboardContentHeight - 160) < 1)
        page.photoController.present(from: page, keyboardHeight: coordinator.storedKeyboardContentHeight)
        defer { page.photoController.dismissPicker(animated: false) }
        try #require(await eventually { page.presentedViewController?.presentationController?.presentedView?.window === window })
        let sheet = try #require(page.presentedViewController?.presentationController?.presentedView)
        let input = page.composerView.inputGlassView
        // 面板和输入栏可能相差一帧。两次采样都到达目标且位置稳定后再测间距，
        // 避免把动画末帧的位移和坐标取整误差一起计入下方的间距断言。
        var previous: (top: CGFloat, obstruction: CGFloat)?
        let settled = await eventually {
            guard let panel = sheet.layer.presentation(), let root = window.layer.presentation() else { return false }
            let top = panel.convert(panel.bounds, to: root).minY
            let obstruction = coordinator.currentHeight
            guard abs(top - sheet.convert(sheet.bounds, to: window).minY) <= 1,
                  abs(obstruction - 160) <= 1 else {
                previous = nil
                return false
            }
            defer { previous = (top, obstruction) }
            guard let previous else { return false }
            return abs(previous.top - top) <= 0.5 && abs(previous.obstruction - obstruction) <= 0.5
        }
        #expect(settled, "面板未稳定，最近一次到达目标的采样为 \(String(describing: previous))")
        let panelTop = sheet.convert(sheet.bounds, to: window).minY
        let gap = panelTop - input.convert(input.bounds, to: window).maxY
        #expect(abs(panelTop - host.convert(host.safeAreaLayoutGuide.layoutFrame, to: window).maxY + 160) <= 1)
        #expect(abs(gap - ComposerView.Metrics.verticalPadding) <= 1,
            "gap=\(gap), panelTop=\(panelTop), obstruction=\(coordinator.currentHeight), host=\(host.bounds), safe=\(host.safeAreaInsets), windowSafe=\(window.safeAreaInsets)")
    }

    /// 导航栏展开/收起只改变顶部遮挡，不能把刚离开底部的手势拉回，也不能移动历史消息。
    @Test(arguments: [false, true])
    func topInsetChangesPreserveScrollOffset(readingHistory: Bool) async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: 60)
        defer { fixture.close() }
        let page = fixture.page
        let conversation = page.conversationView
        let list = conversation.collectionView
        #expect(await eventually { conversation.initialPresentation.isPresented })
        if readingHistory {
            list.scrollToItem(at: IndexPath(item: 25, section: 0), at: .top, animated: false)
        } else {
            // 对应用户日志：离底部 32 点时，仍处于原来的 88 点自动跟随阈值内。
            list.contentOffset.y -= 32
        }
        list.layoutIfNeeded()
        let originalOffset = list.contentOffset
        let anchor = try #require(list.captureReadingAnchor())
        let originalFrame = try #require(list.layoutAttributesForItem(at: anchor.indexPath)?.frame)
        // 本用例只改变顶部遮挡，保留当前左右安全区边距。
        let horizontal = page.view.safeAreaInsets
        let bottom = list.contentInset.bottom
        for top: CGFloat in [24, 37, 24, 27.3333333333, 58, 82, 24] {
            // 模拟页面安全区回调先捕获位置，再提交顶部导航栏的中间高度。
            conversation.prepareForViewportChange()
            conversation.updateViewportInsets(UIEdgeInsets(top: top, left: horizontal.left,
                                                          bottom: bottom, right: horizontal.right))
            list.layoutIfNeeded()
            let frame = try #require(list.layoutAttributesForItem(at: anchor.indexPath)?.frame)
            // estimated 行在物化后会修正前方内容高度；UIKit 可同步补偿 contentOffset。
            // 要求同一消息在屏幕上保持原位，不能把合法的几何补偿误判成导航栏抢滚动。
            #expect(abs((frame.minY - list.contentOffset.y) - (originalFrame.minY - originalOffset.y)) < 0.5,
                    "top=\(top), before=\(originalOffset), after=\(list.contentOffset), rowDelta=\(frame.minY - originalFrame.minY)")
            #expect(abs(list.contentInset.top - top) < 0.5)
            #expect(abs(list.verticalScrollIndicatorInsets.top - top) < 0.5)
        }
    }

    /// 分栏切换中安全区短暂消失时不提交零宽布局。下一次有效更新仍要恢复消息宽度。
    @Test func emptySafeAreaKeepsLastUsableTimeline() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: 1)
        defer { fixture.close() }
        let conversation = fixture.page.conversationView
        let list = conversation.collectionView
        try #require(await eventually { conversation.initialPresentation.isPresented })
        let index = try #require(list.indexPathsForVisibleItems.first)
        let frame = try #require(list.layoutAttributesForItem(at: index)?.frame)
        let original = list.contentInset
        conversation.prepareForViewportChange()
        conversation.updateViewportInsets(.init(top: original.top + 10, left: 0, bottom: 0, right: list.bounds.width))
        list.layoutIfNeeded()
        #expect(list.contentInset == original)
        #expect(list.layoutAttributesForItem(at: index)?.frame == frame)
        conversation.updateViewportInsets(.init(top: original.top, left: 16, bottom: original.bottom, right: 32))
        list.layoutIfNeeded()
        let restored = try #require(list.layoutAttributesForItem(at: index)?.frame)
        #expect(abs(restored.width - (list.bounds.width - 48)) < 1)
        #expect(abs(list.contentOffset.x) < 1)
    }

    /// 折叠、旋转及不对称安全区变化不能给纵向时间线增加横向滚动范围。
    @Test(arguments: [false, true], [0, 1, 60])
    func horizontalRangeRemainsEmptyAcrossViewportChanges(rtl: Bool, messageCount: Int) async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: messageCount)
        defer { fixture.close() }
        let page = fixture.page
        let list = page.conversationView.collectionView
        page.conversationView.applyLayoutDirection(rtl ? .rightToLeft : .leftToRight)
        #expect(await eventually { page.conversationView.initialPresentation.isPresented })
        for size in [CGSize(width: 740, height: 420), CGSize(width: 390, height: 740),
                     CGSize(width: 653, height: 740)] {
            for sideInsets in [(CGFloat(0), CGFloat(90)), (60, 0), (30, 30), (0, 0)] {
                page.conversationView.prepareForViewportChange()
                page.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: sideInsets.0,
                                                            bottom: 0, right: sideInsets.1)
                fixture.window.frame.size = size
                fixture.window.setNeedsLayout()
                fixture.window.layoutIfNeeded()
                page.view.layoutIfNeeded()
                page.layoutChatContent()
                list.layoutIfNeeded()
                let inset = list.adjustedContentInset
                #expect(list.contentSize.width + inset.left + inset.right <= list.bounds.width + 1)
                #expect(abs(list.contentOffset.x + inset.left) < 1)
                let safeFrame = page.view.convert(page.view.safeAreaLayoutGuide.layoutFrame, to: list)
                let indicator = list.verticalScrollIndicatorInsets
                #expect(indicator.left == 0)
                #expect(indicator.right == 0)
                let composerFrame = page.composerView.convert(page.composerView.bounds, to: list)
                #expect(abs(composerFrame.minX - safeFrame.minX) < 1)
                #expect(abs(composerFrame.maxX - safeFrame.maxX) < 1)
                for index in list.indexPathsForVisibleItems {
                    let frame = try #require(list.layoutAttributesForItem(at: index)?.frame)
                    #expect(abs(frame.width - safeFrame.width) < 1)
                    #expect(frame.minX >= safeFrame.minX - 1,
                            "row=\(frame), safe=\(safeFrame), size=\(size), rtl=\(rtl), list=\(list.convert(list.bounds, to: page.view)), composer=\(page.composerView.convert(page.composerView.bounds, to: page.view)), page=\(page.view.bounds), obstruction=\(page.bottomObstruction)")
                    #expect(frame.maxX <= safeFrame.maxX + 1,
                            "row=\(frame), safe=\(safeFrame), size=\(size), rtl=\(rtl), list=\(list.convert(list.bounds, to: page.view)), composer=\(page.composerView.convert(page.composerView.bounds, to: page.view)), page=\(page.view.bounds), obstruction=\(page.bottomObstruction)")
                }
            }
        }
    }

    @Test(arguments: [0, 1, 60])
    func listFillsPageWhileComposerAndObstructionsChange(messageCount: Int) async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: messageCount)
        defer { fixture.close() }
        let page = fixture.page
        let list = page.conversationView.collectionView
        #expect(await eventually { page.conversationView.initialPresentation.isPresented })
        fixture.expectGeometry()
        for obstruction: CGFloat in [280, 340, 120, 0] {
            page.conversationView.prepareForViewportChange()
            page.bottomObstruction = obstruction
            page.view.setNeedsLayout()
            page.layoutChatContent()
            fixture.expectGeometry()
            #expect(abs(page.composerView.convert(page.composerView.bounds, to: page.view).maxY - (page.view.bounds.maxY
                - page.view.safeAreaInsets.bottom - obstruction)) < 1)
            #expect(page.conversationView.isNearBottom)
        }
        let originalHeight = page.composerView.bounds.height
        page.composerView.textView.text = "One\nTwo\nThree\nFour"
        UIView.performWithoutAnimation {
            page.composerView.textViewDidChange(page.composerView.textView)
        }
        fixture.expectGeometry()
        #expect(page.composerView.bounds.height > originalHeight)
        page.composerView.applyState(.recording(elapsed: 1, waveform: [0.2, 0.5]))
        fixture.expectGeometry()
        if messageCount > 0 {
            let last = try #require(list.layoutAttributesForItem(
                at: IndexPath(item: list.numberOfItems(inSection: 0) - 1, section: 0)))
            #expect(last.frame.maxY <= list.bounds.maxY - list.contentInset.bottom + 1)
        }
    }

    @Test func readingAnchorSurvivesInsetsAndWidthChanges() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: 60)
        defer { fixture.close() }
        let page = fixture.page
        let list = page.conversationView.collectionView
        #expect(await eventually { page.conversationView.initialPresentation.isPresented })
        list.scrollToItem(at: IndexPath(item: 25, section: 0), at: .top, animated: false)
        let anchor = try #require(list.captureReadingAnchor())
        for obstruction: CGFloat in [300, 100, 0] {
            page.conversationView.prepareForViewportChange()
            page.bottomObstruction = obstruction
            page.view.setNeedsLayout()
            page.layoutChatContent()
            let updated = try #require(list.captureReadingAnchor())
            #expect(updated.indexPath == anchor.indexPath)
            #expect(abs(updated.offsetFromViewportTop - anchor.offsetFromViewportTop) < 1)
            #expect(!page.conversationView.isNearBottom)
        }
        page.conversationView.prepareForViewportChange()
        page.additionalSafeAreaInsets = UIEdgeInsets(top: 18, left: 30, bottom: 0, right: 30)
        page.view.setNeedsLayout()
        page.view.layoutIfNeeded()
        page.layoutChatContent()
        fixture.expectGeometry()
        let resized = try #require(list.captureReadingAnchor())
        #expect(resized.indexPath == anchor.indexPath)
        #expect(abs(resized.offsetFromViewportTop - anchor.offsetFromViewportTop) < 1)
        #expect(list.contentInset.left == 0 && list.contentInset.right == 0)
        let cell = try #require(list.layoutAttributesForItem(at: resized.indexPath))
        let safeFrame = page.view.convert(page.view.safeAreaLayoutGuide.layoutFrame, to: list)
        #expect(cell.frame.minX >= safeFrame.minX - 1)
        #expect(cell.frame.maxX <= safeFrame.maxX + 1)
    }

    @Test func obscuredPreviewSourcesAndTransparentComposerMargins() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: 60)
        defer { fixture.close() }
        let page = fixture.page
        let conversation = page.conversationView
        let list = conversation.collectionView
        #expect(await eventually { conversation.initialPresentation.isPresented })
        // 将来源放在列表中央，分别验证导航栏和输入栏的纵向遮挡。
        let source = UIView(frame: CGRect(x: list.bounds.midX - 20, y: 0, width: 40, height: 40))
        list.addSubview(source)
        let visibleTop = list.bounds.minY + list.contentInset.top
        source.frame.origin.y = visibleTop + 10
        #expect(conversation.isUnobscuredPreviewSource(source))
        source.frame.origin.y = visibleTop - 20
        #expect(!conversation.isUnobscuredPreviewSource(source))
        source.frame.origin.y = list.bounds.maxY - list.contentInset.bottom - 20
        #expect(!conversation.isUnobscuredPreviewSource(source))
        let composer = page.composerView
        #expect(composer.hitTest(CGPoint(x: 1, y: 1), with: nil) == nil)
        let editorPoint = composer.textView.convert(CGPoint(x: 10, y: 10), to: composer)
        #expect(composer.hitTest(editorPoint, with: nil) != nil)
        let margin = composer.convert(CGPoint(x: 1, y: 1), to: page.view)
        let target = try #require(page.view.hitTest(margin, with: nil))
        #expect(target === list || target.isDescendant(of: list))
    }

    /// 遮挡变化已捕获历史位置，提交前的新定位和随后的拖动应按操作顺序生效。
    @Test func jumpAndDragBeforeViewportCommit() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: 60)
        defer { fixture.close() }
        let view = fixture.page.conversationView
        let list = view.collectionView
        try #require(await eventually { view.initialPresentation.isPresented && view.isNearBottom })
        var insets = list.contentInset
        list.scrollToItem(at: IndexPath(item: 20, section: 0), at: .top, animated: false)
        list.layoutIfNeeded()
        try #require(!view.isNearBottom)
        view.prepareForViewportChange()
        view.scrollToBottom(animated: false)
        try #require(view.isNearBottom)
        insets.bottom += 64
        view.updateViewportInsets(insets)
        list.layoutIfNeeded()
        #expect(view.isNearBottom)

        // 新手势在下一次视口提交之前接管，不能再恢复刚才的贴底意图。
        view.prepareForViewportChange()
        view.scrollViewWillBeginDragging(list)
        list.scrollToItem(at: IndexPath(item: 15, section: 0), at: .top, animated: false)
        list.layoutIfNeeded()
        let anchor = try #require(view.readingMessageID)
        try #require(!view.isNearBottom)
        insets.bottom -= 64
        view.updateViewportInsets(insets)
        #expect(view.readingMessageID == anchor)
        #expect(!view.isNearBottom)
    }

    @Test func containerResizePreservesBottomAndReadingPosition() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try Fixture(messageCount: 60)
        defer { fixture.close() }
        let page = fixture.page
        let conversation = page.conversationView
        let list = conversation.collectionView
        #expect(await eventually { conversation.initialPresentation.isPresented })
        for readingHistory in [false, true] {
            if readingHistory {
                list.scrollToItem(at: IndexPath(item: 25, section: 0), at: .top, animated: false)
            }
            let anchor = try #require(list.captureReadingAnchor())
            for size in [CGSize(width: 740, height: 420), CGSize(width: 420, height: 740)] {
                conversation.prepareForViewportChange()
                fixture.window.frame.size = size
                fixture.window.setNeedsLayout()
                fixture.window.layoutIfNeeded()
                page.view.layoutIfNeeded()
                page.layoutChatContent()
                fixture.expectGeometry()
                #expect(abs(page.view.bounds.width - size.width) < 1)
                #expect(abs(page.view.bounds.height - size.height) < 1)
                if readingHistory {
                    let resized = try #require(list.captureReadingAnchor())
                    #expect(resized.indexPath == anchor.indexPath, "size=\(size), old=\(anchor), new=\(resized)")
                    #expect(abs(resized.offsetFromViewportTop - anchor.offsetFromViewportTop) < 1,
                            "size=\(size), old=\(anchor), new=\(resized)")
                } else {
                    #expect(conversation.isNearBottom)
                }
            }
        }
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    @available(iOS 26.0, *)
    @MainActor
    private final class Fixture {
        let window: UIWindow
        let previous: UIWindow?
        let page: ChatViewController

        init(messageCount: Int) throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            previous = scene.windows.first(where: \.isKeyWindow)
            window = UIWindow(windowScene: scene)
            window.frame = scene.coordinateSpace.bounds
            let model = ChatTestViewModel()
            if messageCount > 0 {
                model.insertInitialHistory((0..<messageCount).map {
                    .init(direction: .incoming, content: .userText("Message \($0)\nA second line for measurement"))
                })
            }
            page = ChatViewController(viewModel: model)
            window.rootViewController = UINavigationController(rootViewController: page)
            window.makeKeyAndVisible()
            window.layoutIfNeeded()
            page.view.layoutIfNeeded()
        }

        func expectGeometry() {
            let list = page.conversationView.collectionView
            let frame = list.convert(list.bounds, to: page.view)
            #expect(abs(frame.minX - page.view.bounds.minX) < 0.5)
            #expect(abs(frame.minY - page.view.bounds.minY) < 0.5)
            #expect(abs(frame.width - page.view.bounds.width) < 0.5)
            #expect(abs(frame.height - page.view.bounds.height) < 0.5)
            #expect(list.contentInsetAdjustmentBehavior == .never)
            #expect(!list.automaticallyAdjustsScrollIndicatorInsets)
            #expect(list.verticalScrollIndicatorInsets.top == list.contentInset.top)
            #expect(list.verticalScrollIndicatorInsets.bottom == list.contentInset.bottom)
            #expect(abs(list.contentInset.top - page.view.safeAreaInsets.top) < 1)
            #expect(abs(list.contentInset.bottom - (page.view.bounds.maxY - page.composerView.convert(page.composerView.bounds, to: page.view).minY)) < 1)
        }

        func close() {
            window.endEditing(true)
            page.viewModel.cancelPendingReply()
            page.audioTranscription.cancelAll()
            page.audioController.stopAll()
            page.bottomObstructionCoordinator.stop()
            page.attachmentStore.removeAll()
            window.isHidden = true
            previous?.makeKeyAndVisible()
        }
    }
}

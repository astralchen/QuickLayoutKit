import XCTest
import UIKit

final class ChatAudioCardUITests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        guard #available(iOS 26.0, *) else {
            throw XCTSkip("Chat requires iOS 26 or later")
        }
    }

    @MainActor
    func testTypingAfterTwoLoadedLinkPreviews() throws {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history"]
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
        let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        for _ in 0..<8 where !route.exists { app.collectionViews.firstMatch.swipeUp() }
        route.tap()
        app.openAlexFromInbox()
        let text = app.textViews["imessage.composer.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap()
        let cards = app.buttons.matching(identifier: "imessage.attachment.link.card")
        for (url, title) in [("https://apple.com", "Apple"), ("https://baidu.com", "百度")] {
            app.buttons["imessage.composer.attachment"].tap()
            app.buttons["链接"].tap()
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            alert.textFields.firstMatch.typeText(url)
            alert.buttons.element(boundBy: 1).tap()
            let loadedCard = cards.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            XCTAssertTrue(loadedCard.waitForExistence(timeout: 25), "Link metadata did not finish loading: \(url)")
        }
        XCTAssertEqual(cards.count, 2)
        let labels = cards.allElementsBoundByIndex.map(\.label).sorted()
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        capture("两个网址预览加载完成")
        text.coordinate(withNormalizedOffset: .init(dx: 0.15, dy: 0.98)).tap()
        let sentence = "The only way I could do that was if you had to do a lot more work"
        text.typeText(sentence)
        XCTAssertEqual(cards.count, 2)
        XCTAssertEqual(cards.allElementsBoundByIndex.map(\.label).sorted(), labels)
        XCTAssertTrue((text.value as? String)?.contains(sentence) == true)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        capture("连续输入后保留两个已加载网址预览")
        text.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        XCTAssertEqual(cards.count, 2)
        XCTAssertTrue((text.value as? String)?.contains(String(sentence.dropLast(20))) == true)
        capture("删除文字后保留网址预览")
    }

    @MainActor
    func testNativeURLPasteAtCaretAndVisibleDeletePreservesBody() throws {
        try verifyNativePaste(language: "zh-Hans", largeText: false)
    }

    @MainActor
    func testNativeURLPasteAndDeleteInLargeRTL() throws {
        try verifyNativePaste(language: "ar", largeText: true)
    }

    @MainActor
    private func verifyNativePaste(language: String, largeText: Bool) throws {
        continueAfterFailure = false
        let pasteboard = UIPasteboard.general
        // UI 测试进程与宿主测试不共享粘贴权限。专用模拟器只写本地样例，不读外部内容。
        #if targetEnvironment(simulator)
        let env = ProcessInfo.processInfo.environment
        let device = env["QLK_CHAT_PASTE_DEVICE"]
        let isolated = device?.isEmpty == false && device == env["SIMULATOR_UDID"]
        #else
        let isolated = false
        #endif
        // 启动前准备样例，避免 UI 测试进程在后台写入时读到尚未更新的变更计数。
        let originalItems = isolated ? [] : pasteboard.items
        if isolated {
            pasteboard.setItems([["public.utf8-plain-text": "https://example.com"]], options: [.localOnly: true])
            print("已准备专用模拟器粘贴样例")
        } else {
            pasteboard.string = "https://example.com"
        }
        let fixtureChange = pasteboard.changeCount
        defer {
            if pasteboard.changeCount == fixtureChange { pasteboard.items = originalItems }
        }
        let app = XCUIApplication.chatRegression()
        if isolated { app.launchArguments += ["-chat-debug-logs", "true"] }
        app.launchArguments += ["-imessage-basic-history"]
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", language]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<8 where !route.exists { app.collectionViews.firstMatch.swipeUp() }
        route.tap()
        app.openAlexFromInbox()
        let text = app.textViews["imessage.composer.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap()
        text.typeText("Keep")
        if largeText {
            text.press(forDuration: 1.2)
        } else {
            text.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.8)).press(forDuration: 1.2)
        }
        func editAction(_ name: String) -> XCUIElement {
            let item = app.menuItems[name]
            for _ in 0..<4 where !item.exists && app.buttons["Back"].exists {
                app.buttons["Back"].tap()
            }
            for _ in 0..<4 where !item.exists && app.buttons["Forward"].exists {
                app.buttons["Forward"].tap()
            }
            return item
        }
        let paste = editAction("Paste")
        // 在原来的等待时限内确认菜单可点击。只核对版本，不读取外部剪贴板内容。
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            paste.exists && paste.isHittable
        }, object: paste)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed, "原生粘贴菜单尚不可点击")
        XCTAssertEqual(pasteboard.changeCount, fixtureChange, "点击前粘贴样例已变化")
        paste.tap()
        let card = app.buttons["imessage.attachment.link.card"]
        let appeared = card.waitForExistence(timeout: 10)
        XCTAssertTrue(appeared, "未生成链接卡片，粘贴样例版本 \(fixtureChange)，当前版本 \(pasteboard.changeCount)")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        let body = (text.value as? String)?.replacingOccurrences(of: "\u{FFFC}", with: "").replacingOccurrences(of: "\n", with: "")
        XCTAssertTrue(body?.contains("Keep") == true)
        // 链接从占位符变为完整卡片后宽度会改变。大字号下先把右上角滚入编辑器的可见范围。
        for _ in 0..<3 where card.frame.minY + 22 < text.frame.minY {
            text.swipeDown()
        }
        let before = XCTAttachment(screenshot: app.screenshot())
        before.name = "原生粘贴与右上角删除-\(language)"
        before.lifetime = .keepAlways
        add(before)
        let remove = card.coordinate(withNormalizedOffset: .init(dx: 1, dy: 0))
            .withOffset(.init(dx: -22, dy: 22))
        XCTAssertTrue(text.frame.contains(remove.screenPoint), "删除按钮应在编辑器可见区域")
        remove.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        XCTAssertTrue((text.value as? String)?.contains("Keep") == true)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = "删除卡片后保留正文和键盘-\(language)"
        after.lifetime = .keepAlways
        add(after)
    }

    @MainActor
    func testPhotosAudioAndTextReceiveThreeSeparatedReplies() throws {
        try verifyPhotoSelection(sendMixed: true)
    }

    @MainActor
    func testPhotoSelectionConvertsPreviewToDeletableTextAttachment() throws {
        try verifyPhotoSelection()
    }

    @MainActor
    func testPhotoSelectionWhileRecordingDiscardsRecording() throws {
        try verifyPhotoSelection(preview: false)
    }

    @MainActor
    func testAudioCardInRTLAtAccessibilityTextSize() throws {
        try verifyPhotoSelection(language: "ar", photosTitle: "الصور", audioTitle: "صوت", largeText: true)
    }

    @MainActor
    func testLinkCardAndTextSendAsSeparateMessages() throws {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history"]
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<8 where !route.exists { app.collectionViews.firstMatch.swipeUp() }
        route.tap()
        app.openAlexFromInbox()
        let text = app.textViews["imessage.composer.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        app.buttons["imessage.composer.attachment"].tap()
        app.buttons["链接"].tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText("https://developer.apple.com")
        alert.buttons.element(boundBy: 1).tap()
        let card = app.buttons["imessage.attachment.link.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        text.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.9)).tap()
        text.typeText("Link caption")
        let draft = XCTAttachment(screenshot: app.screenshot())
        draft.name = "网页附件与正文"
        draft.lifetime = .keepAlways
        add(draft)
        app.buttons["imessage.composer.send"].tap()
        XCTAssertTrue(app.otherElements["Link caption"].waitForExistence(timeout: 10))
        // 回复可能已带回同一链接；全屏列表会同时暴露收发两张卡片。
        let sentCard = app.collectionViews["imessage.timeline"].buttons
            .matching(identifier: "imessage.attachment.link.card").firstMatch
        XCTAssertTrue(sentCard.exists)
        XCTAssertLessThan(sentCard.frame.maxY, text.frame.minY)
        let sent = XCTAttachment(screenshot: app.screenshot())
        sent.name = "先网页附件后正文的独立消息"
        sent.lifetime = .keepAlways
        add(sent)
    }

    @MainActor
    func testInterleavedTextAndAttachmentsSendInEditorOrder() throws {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history"]
        app.launchArguments += ["-AppleLanguages", "(en)", "-quicklayoutkit.demo.locale.identifier", "zh-Hans"]
        app.launch()
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
        let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        for _ in 0..<8 where !route.exists { app.collectionViews.firstMatch.swipeUp() }
        route.tap()
        app.openAlexFromInbox()
        let text = app.textViews["imessage.composer.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap()
        text.typeText("Alpha")
        for (url, following, count) in [("https://first.invalid", "Beta", 1), ("https://second.invalid", "Gamma", 2)] {
            app.buttons["imessage.composer.attachment"].tap()
            app.buttons["链接"].tap()
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            alert.textFields.firstMatch.typeText(url)
            alert.buttons.element(boundBy: 1).tap()
            let cards = app.buttons.matching(identifier: "imessage.attachment.link.card")
            XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", count), object: cards)], timeout: 10) == .completed)
            // 卡片独立段落后的空行是新的插入位置，由用户点击恢复键盘。
            text.coordinate(withNormalizedOffset: .init(dx: 0.15, dy: 0.98)).tap()
            text.typeText(following)
        }
        let draft = XCTAttachment(screenshot: app.screenshot())
        draft.name = "文字与两个附件交错的草稿"
        draft.lifetime = .keepAlways
        add(draft)
        app.buttons["imessage.composer.send"].tap()
        XCTAssertTrue(app.otherElements["Gamma"].waitForExistence(timeout: 10))
        // 回复到达时列表会滚动，必须在同一个快照内比较这五条发出消息的位置。
        let timeline = try app.collectionViews["imessage.timeline"].snapshot()
        var messages: [String: CGRect] = [:]
        func collect(_ item: XCUIElementSnapshot) {
            if item.elementType == .other, ["Alpha", "Beta", "Gamma"].contains(item.label) {
                messages[item.label] = item.frame
            } else if item.identifier == "imessage.attachment.link.card", item.frame.midX > timeline.frame.midX {
                // 中文会话的发送卡片在右侧，左侧模拟回复可能带有相同链接。
                for host in ["first.invalid", "second.invalid"] where item.label.contains(host) {
                    messages[host] = item.frame
                }
            }
            item.children.forEach { collect($0) }
        }
        collect(timeline)
        let frames = try ["Alpha", "first.invalid", "Beta", "second.invalid", "Gamma"].map {
            try XCTUnwrap(messages[$0], $0)
        }
        for (before, after) in zip(frames, frames.dropFirst()) {
            XCTAssertLessThan(before.maxY, after.minY)
        }
        let sent = XCTAttachment(screenshot: app.screenshot())
        sent.name = "按位置发送五条独立消息"
        sent.lifetime = .keepAlways
        add(sent)
    }

    @MainActor
    private func verifyPhotoSelection(
        language: String = "zh-Hans", photosTitle: String = "照片", audioTitle: String = "音频",
        largeText: Bool = false, preview: Bool = true, sendMixed: Bool = false
    ) throws {
        continueAfterFailure = false
        let app = XCUIApplication.chatRegression()
        app.launchArguments += ["-imessage-basic-history"]
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-quicklayoutkit.demo.locale.identifier", language]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        let route = app.buttons.matching(identifier: "app.tab.chat").firstMatch
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<8 where !route.exists { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(route.exists)
        route.tap()
        app.openAlexFromInbox()
        let text = app.textViews["imessage.composer.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap()
        let attachmentButton = app.buttons["imessage.composer.attachment"]
        attachmentButton.tap()
        app.buttons[photosTitle].tap()
        XCTAssertTrue(app.scrollViews["photosView_content_scroll_view"].waitForExistence(timeout: 45))
        // 全新模拟器的首次说明会遮住网格。只关闭说明，不替用户选择相册授权范围。
        if app.textViews["私密访问照片"].exists {
            let grabber = app.buttons["表单控制柄"]
            XCTAssertTrue(grabber.waitForExistence(timeout: 5))
            guard photoPickerSheet(in: app, grabber: grabber) != nil else { return }
        }
        attachmentButton.tap()
        app.buttons[audioTitle].tap()
        let stop = waitForRecordingStop(in: app, timeout: 10)
        if preview {
            stop.tap()
            XCTAssertTrue(app.buttons["imessage.composer.audio.play"].waitForExistence(timeout: 10))
        }
        if !preview {
            let grabber = app.buttons["表单控制柄"]
            XCTAssertTrue(grabber.waitForExistence(timeout: 10))
            try XCTUnwrap(firstPhotoCoordinate(in: app, grabber: grabber)).tap()
        } else {
            let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
            XCTAssertTrue(photo.waitForExistence(timeout: 10))
            photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let card = app.buttons["imessage.attachment.file.card"]
        if !preview {
            XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
            XCTAssertFalse(card.exists)
            XCTAssertTrue(app.buttons["imessage.composer.send"].isEnabled)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "录音中选照片后取消录音"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            return
        }
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["imessage.composer.send"])], timeout: 15) == .completed)
        if sendMixed {
            let photos = app.images.matching(identifier: "PXGGridLayout-Info")
            XCTAssertGreaterThanOrEqual(photos.count, 3)
            for index in 1...2 {
                photos.element(boundBy: index).coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
            }
            app.focusTextBesideAttachment(text, card: card)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
            text.typeText("The only")
            app.buttons["imessage.composer.send"].tap()
            let reply = app.otherElements["好呀，一会儿见！"]
            let timeline = app.collectionViews["imessage.timeline"]
            // 交互式收键盘需将手势拖过键盘区域，普通列表内 swipeDown 不够。
            app.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.42))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.96)))
            // 外接键盘模式可能保留屏幕外 AX Keyboard 节点；检查实际屏幕遮挡。
            let keyboardHidden = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let keyboard = app.keyboards.firstMatch
                return !keyboard.exists || keyboard.frame.intersection(app.frame).height < 100
            }, object: app)
            XCTAssertEqual(XCTWaiter.wait(for: [keyboardHidden], timeout: 5), .completed)
            // 高图组可能覆盖列表中心，直接从中心滑动会命中可翻页的媒体。
            // 从收到的图片右侧留白向上拖动列表，仍在真实画面核对三条回复和间距。
            let start = timeline.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.76))
            let end = timeline.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.25))
            for _ in 0..<3 where !reply.isHittable {
                start.press(forDuration: 0.1, thenDragTo: end)
            }
            XCTAssertTrue(reply.waitForExistence(timeout: 15))
            let files = app.buttons.matching(identifier: "imessage.attachment.file.card")
                .allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
            let media = app.descendants(matching: .any).matching(identifier: "imessage.media.message")
                .allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
            let incomingFile = try XCTUnwrap(files.last)
            let incomingMedia = try XCTUnwrap(media.last)
            XCTAssertGreaterThanOrEqual(incomingFile.frame.minY - incomingMedia.frame.maxY, 6)
            XCTAssertGreaterThanOrEqual(reply.frame.minY - incomingFile.frame.maxY, 6)
            let evidence = XCTAttachment(screenshot: app.screenshot())
            evidence.name = "图片音频文字-三条回复保留间距"
            evidence.lifetime = .keepAlways
            add(evidence)
            return
        }
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "照片与文本音频附件-\(language)"
        picture.lifetime = .keepAlways
        add(picture)
        // 关闭照片面板后，通过真实键盘移动到附件后并删除附件字符。
        app.focusTextBesideAttachment(text, card: card, rtl: language == "ar")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        // 点按附件侧边时光标可能在卡片前，也可能在分隔符前。
        // 通过已聚焦的系统键盘移到卡片后的空行，验证真实插入位置。
        app.typeKey(.downArrow, modifierFlags: .command)
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeText("a")
        XCTAssertTrue(app.buttons["imessage.composer.send"].isEnabled)
        // 逐次按退格，区分光标落在附件前、键盘尚未提交文字和实际删除失败。
        // 音频附件后有一个段落分隔符，三个按键依次删除文字、分隔符和附件。
        XCTAssertEqual(text.value as? String, "\u{FFFC}\na")
        for expected in ["\u{FFFC}\n", "\u{FFFC}"] {
            text.typeText(XCUIKeyboardKey.delete.rawValue)
            let deleted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: text)
            XCTAssertEqual(XCTWaiter.wait(for: [deleted], timeout: 3), .completed, "退格后内容为 \(String(describing: text.value))")
        }
        text.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["imessage.composer.send"].isEnabled)
        let deleted = XCTAttachment(screenshot: app.screenshot())
        deleted.name = "键盘删除音频后保留照片-\(language)"
        deleted.lifetime = .keepAlways
        add(deleted)
    }
}

extension XCUIApplication {
    /// 高度受限时，附件可能占满可见文本行。点卡片末端与编辑器边界间的留白，避免进入附件预览。
    @MainActor func focusTextBesideAttachment(_ editor: XCUIElement, card: XCUIElement, rtl: Bool = false) {
        let frame = editor.frame
        let attachment = card.frame
        let x = rtl ? (frame.minX + attachment.minX) / 2 : (frame.maxX + attachment.maxX) / 2
        // RTL 大字号时发送按钮的命中区域延伸到左下角，使用同一侧上方留白。
        let send = buttons["imessage.composer.send"].frame.insetBy(dx: -6, dy: -6)
        var point = CGPoint(x: x, y: frame.maxY - 2)
        if send.contains(point) { point.y = frame.minY + 4 }
        XCTAssertTrue(frame.contains(point) && !attachment.contains(point) && !send.contains(point),
                      "须点击附件和发送按钮之外的编辑区域")
        editor.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x - frame.minX, dy: point.y - frame.minY)).tap()
    }
}

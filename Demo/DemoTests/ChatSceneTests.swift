#if targetEnvironment(simulator)
import Testing
import UIKit
@testable import Demo

/// 仅由隔离脚本启用。在宿主应用内请求真实的第二个系统场景，不用同一 Scene 上的两个 UIWindow 代替。
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["QLK_CHAT_SCENES"] == "1"), .serialized)
struct ChatSceneTests {
    private var application: UIApplication { .shared }

    private func waitUntil(_ ready: () -> Bool) async throws -> Bool {
        for _ in 0..<300 {
            if ready() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return ready()
    }

    private func root(_ scene: UIWindowScene) -> PadSplitViewController? {
        (scene.delegate as? SceneDelegate)?.window?.rootViewController as? PadSplitViewController
    }

    @available(iOS 26, *)
    private func openWindow(from first: UIWindowScene) async throws -> UIWindowScene {
        let existing = application.connectedScenes
        let options = UIScene.ActivationRequestOptions()
        options.requestingScene = first
        application.activateSceneSession(for: .init(options: options)) { error in
            Issue.record("无法创建第二个场景 \(error)")
        }
        // 新场景挂载根视图时，系统可能还在执行窗口出现转场。进入前台后再切换标签和列。
        func added() -> UIWindowScene? {
            application.connectedScenes.subtracting(existing).compactMap { $0 as? UIWindowScene }
                .first { scene in
                    guard scene.activationState == .foregroundActive, let host = root(scene) else { return false }
                    return host.viewIfLoaded?.window != nil && host.transitionCoordinator == nil
                }
        }
        let connected = try await waitUntil { added() != nil }
        try #require(connected)
        return try #require(added())
    }

    @Test func twoScenesHaveIndependentNavigation() async throws {
        guard #available(iOS 26, *) else { Issue.record("双窗口聊天需要 iPadOS 26 或以上版本"); return }
        try #require(application.supportsMultipleScenes)
        try #require(ChatEnvironment.current != nil)
        let first = try #require(application.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let primary = try #require(root(first))
        let second = try await openWindow(from: first)
        defer {
            if application.openSessions.contains(second.session) {
                application.requestSceneSessionDestruction(second.session, options: nil)
            }
        }
        let secondary = try #require(root(second))
        #expect(first.session.persistentIdentifier != second.session.persistentIdentifier)
        #expect(primary !== secondary)
        #expect(primary.tabs.selectedFeature == .examples)
        secondary.tabs.select(.chat)
        #expect(secondary.tabs.selectedFeature == .chat)
        #expect(primary.tabs.selectedFeature == .examples)
        secondary.tabs.select(.examples)
        #expect(secondary.tabs.selectedFeature == .examples)

        let left = try #require(primary.tabs.sections[.chat] as? ChatSection)
        let right = try #require(secondary.tabs.sections[.chat] as? ChatSection)
        let account = try #require(left.environment)
        let peer = try #require(right.environment)
        #expect(account === peer)
        let service = try await account.service.value
        let shared = try await peer.service.value
        #expect(service === shared)
        #expect(service.repository.database.pool === shared.repository.database.pool)
        #expect(left.directory !== right.directory)
        let loaded = try await waitUntil {
            left.directory.entries[.alex] != nil && right.directory.entries[.alex] != nil
        }
        try #require(loaded)
        primary.tabs.select(.chat)
        secondary.tabs.select(.chat)
        left.select(.alex)
        right.select(.alex)
        let a = try #require(left.selectedChat)
        let b = try #require(right.selectedChat)
        #expect(a !== b)
        let ready = try await waitUntil {
            a.viewModel.messages.count == 38 && b.viewModel.messages.count == 38 &&
                !a.isRestoringDraft && !b.isRestoringDraft
        }
        try #require(ready)

        // 一个窗口向前翻页，另一个窗口保持自己的首页和选中项。
        b.databaseTimeline?.observe(loadingEarlier: true)
        let expanded = try await waitUntil { b.viewModel.messages.count == 58 && b.conversationView.initialPresentation.isPresented }
        try #require(expanded)
        #expect(a.viewModel.messages.count == 38)
        let list = b.conversationView.collectionView
        list.layoutIfNeeded()
        list.scrollToItem(at: IndexPath(item: 18, section: 0), at: .centeredVertically, animated: false)
        list.layoutIfNeeded()
        let historyVisible = try await waitUntil { !b.conversationView.isNearBottom }
        try #require(historyVisible)
        let visible = try #require(b.viewModel.messages.first { b.conversationView.isMessageVisible($0.id) })
        left.select(.lin)
        #expect(left.directory.selected == .lin)
        #expect(right.directory.selected == .alex)
        #expect(b.conversationView.isMessageVisible(visible.id))
        left.select(.alex)
        #expect(left.selectedChat === a)
        #expect(a.viewModel.messages.count == 38)
        #expect(b.viewModel.messages.count == 58)
        let foreground = try await waitUntil { b.isChatWindowActive }
        try #require(foreground)
        try #require(b.composerView.textView.becomeFirstResponder())
        #expect(!a.composerView.textView.isFirstResponder)
        b.composerView.textView.resignFirstResponder()

        // 两个编辑器从同一修订开始。后提交的窗口不能静默覆盖，也不能用旧版本发送。
        let id = ChatContact.alex.rawValue
        let drafts = ChatDraftRepository(database: service.repository.database)
        let storeA = try #require(a.databaseTimeline?.drafts)
        let storeB = try #require(b.databaseTimeline?.drafts)
        try await storeA.save(.init(conversationID: id, segments: [.text("窗口一")])).value
        b.composerView.insertContents([.text("窗口二")])
        b.draftContentDidChange(immediately: true)
        await b.draftCoordinator?.operation?.value
        let observed = try #require(storeB.conflictingRevision)
        let alerted = try await waitUntil { b.presentedViewController is UIAlertController && b.transitionCoordinator == nil }
        try #require(alerted)
        #expect(a.presentedViewController == nil)
        #expect(b.makeDraftSnapshot().segments == [.text("窗口二")])
        b.dismiss(animated: false)
        do {
            try await b.databaseTimeline?.submit([.userText("过期发送")]).value
            Issue.record("旧版本不应发送成功")
        } catch IMFailure.identityConflict {}
        // 确认期间又有修改，事务仍要比较版本。新一轮明确确认才可写入。
        try await storeA.save(.init(conversationID: id, segments: [.text("窗口一更新")])).value
        try #require(storeB.confirmReplacement(of: observed))
        do {
            try await storeB.save(b.makeDraftSnapshot()).value
            Issue.record("过期确认不应生效")
        } catch IMFailure.identityConflict {}
        let saved = try await drafts.load(id, into: FileManager.default.temporaryDirectory)
        #expect(saved.0.snapshot?.segments == [.text("窗口一更新")])
        b.replaceConflictingDraft(expected: saved.1)
        await b.draftCoordinator?.operation?.value
        let replaced = try await drafts.load(id, into: FileManager.default.temporaryDirectory)
        #expect(replaced.0.snapshot?.segments == [.text("窗口二")])
        #expect(replaced.1 == saved.1 + 1)

        // 另一窗口发送时，历史阅读窗口仍需按消息身份保持位置。
        // 等键盘与草稿冲突提示的布局完成后记录第一条可见消息。
        let settled = try await waitUntil {
            b.presentedViewController == nil && b.transitionCoordinator == nil &&
                b.conversationView.collectionView.layer.animationKeys()?.isEmpty != false
        }
        try #require(settled)
        list.layoutIfNeeded()
        let reading = try #require(b.viewModel.messages.first { b.conversationView.isMessageVisible($0.id) })
        let before = list.bounds
        try #require(!b.conversationView.isNearBottom)
        _ = try await service.send([.text("跨窗口同步")], to: id)
        let replicated = try await waitUntil {
            [a, b].allSatisfy { chat in chat.viewModel.messages.contains { $0.content == .userText("跨窗口同步") } }
        }
        try #require(replicated)
        let sent = try #require(a.viewModel.messages.first { $0.content == .userText("跨窗口同步") })
        let received = try await waitUntil {
            [a, b].allSatisfy { chat in
                guard let last = chat.viewModel.messages.last else { return false }
                return last.direction == .incoming && last.id > sent.id
            }
        }
        try #require(received)
        #expect(b.hasNewMessages)
        // 数据模型先于列表差异提交更新。等待可见性恢复后仍须是原消息。
        let anchored = try await waitUntil { b.conversationView.isMessageVisible(reading.id) }
        #expect(anchored, "原消息 \(reading.id)，当前锚点 \(String(describing: b.conversationView.readingMessageID))，视口 \(before) → \(list.bounds)")
        #expect(!b.conversationView.isNearBottom)
        try await service.repository.delete(in: id, localID: sent.id)
        let deleted = try await waitUntil {
            [a, b].allSatisfy { !$0.viewModel.messages.contains { $0.id == sent.id } }
        }
        try #require(deleted)
        try await service.repository.delete(in: id)
        let cleared = try await waitUntil { a.viewModel.messages.isEmpty && b.viewModel.messages.isEmpty }
        try #require(cleared)
        #expect(!b.hasNewMessages)
        #expect(b.makeDraftSnapshot().segments == [.text("窗口二")])
        let afterClear = try await drafts.load(id, into: FileManager.default.temporaryDirectory)
        #expect(afterClear.0.snapshot?.segments == [.text("窗口二")])

        // 双方都在 Lin 页面时，一侧删除会话，另一侧旧页面和未提交的编辑必须同时失效。
        left.select(.lin)
        right.select(.lin)
        let lin = try #require(right.selectedChat)
        let linReady = try await waitUntil { lin.isViewLoaded && !lin.isRestoringDraft }
        try #require(linReady)
        lin.composerView.insertContents([.text("删除后不能复活")])
        left.remove(.lin)
        let removed = try await waitUntil {
            right.directory.selected == nil && right.directory.entries[.lin] == nil && lin.hasCleanedUpChat
        }
        try #require(removed)
        #expect(left.selectedChat == nil)
        left.select(.alex)
        right.select(.alex)
        #expect(left.selectedChat === a)
        #expect(right.selectedChat === b)

        // 关闭时保留尚在防抖中的编辑。等待系统断开并丢弃会话后再验证存活窗口。
        b.composerView.insertContents([.text("重开")])
        b.draftContentDidChange()
        let finalDraft = b.makeDraftSnapshot()
        try #require(finalDraft.segments != replaced.0.snapshot?.segments)
        application.requestSceneSessionDestruction(second.session, options: nil) { error in
            Issue.record("无法关闭第二个场景 \(error)")
        }
        let closed = try await waitUntil {
            !application.connectedScenes.contains(second) && !application.openSessions.contains(second.session)
                && b.hasCleanedUpChat && right.selectedChat == nil
        }
        try #require(closed)
        #expect(!a.hasCleanedUpChat)
        #expect(left.selectedChat === a)
        await b.draftCoordinator?.operation?.value
        _ = try await service.send([.text("关闭后仍可收发")], to: id)
        let continued = try await waitUntil {
            a.viewModel.messages.contains { $0.content == .userText("关闭后仍可收发") } &&
                a.viewModel.messages.last?.direction == .incoming
        }
        try #require(continued)
        #expect(b.viewModel.messages.isEmpty)

        // 重新创建的是独立场景。手动进入同一会话后，从主库恢复已提交的消息与草稿。
        let third = try await openWindow(from: first)
        defer {
            if application.openSessions.contains(third.session) {
                application.requestSceneSessionDestruction(third.session, options: nil)
            }
        }
        #expect(third.session.persistentIdentifier != second.session.persistentIdentifier)
        let reopened = try #require(root(third))
        #expect(reopened.tabs.selectedFeature == .examples)
        #expect(primary.tabs.selectedFeature == .chat)
        let previousTab = try #require(reopened.tabs.selectedViewController)
        reopened.tabs.select(.chat)
        let restored = try #require(reopened.tabs.sections[.chat] as? ChatSection)
        #expect(restored.environment === account)
        // 目录和草稿数据可能先于 UIKit 的列切换完成。等当前页面真正显示后再发起下一次导航。
        func hasFinishedTransition(_ page: UIViewController?) -> Bool {
            guard let page else { return false }
            return page.viewIfLoaded?.window != nil && page.transitionCoordinator == nil &&
                reopened.tabs.transitionCoordinator == nil &&
                restored.host?.transitionCoordinator == nil && restored.list.transitionCoordinator == nil &&
                restored.detail.transitionCoordinator == nil
        }
        let inboxReady = try await waitUntil {
            // 标签页交叉淡入时新列表已挂载，旧页仍在窗口中，等旧页离开后再打开详情。
            previousTab.viewIfLoaded?.window == nil && restored.directory.entries[.alex] != nil &&
                hasFinishedTransition(restored.list.topViewController)
        }
        try #require(inboxReady)
        #expect(restored.directory.entries[.lin] == nil)
        restored.select(.alex)
        let c = try #require(restored.selectedChat)
        #expect(c !== b)
        let recovered = try await waitUntil {
            hasFinishedTransition(c) && !c.isRestoringDraft && c.makeDraftSnapshot().segments == finalDraft.segments
                && c.viewModel.messages.map(\.id) == a.viewModel.messages.map(\.id)
        }
        try #require(recovered)
        #expect(a.makeDraftSnapshot().isEmpty)

        // 从恢复页走输入栏的实际发送动作，检查原窗口只收到一份，已关闭窗口不再更新。
        let text = c.composerView.textView.text ?? ""
        try #require(!text.isEmpty)
        c.composerView.sendButtonDidTap()
        let sentOnce = try await waitUntil {
            c.makeDraftSnapshot().isEmpty && [a, c].allSatisfy { chat in
                chat.viewModel.messages.filter { $0.content == .userText(text) }.count == 1
            }
        }
        try #require(sentOnce)
        await c.draftCoordinator?.operation?.value
        let consumed = try await drafts.load(id, into: FileManager.default.temporaryDirectory)
        #expect(consumed.0.snapshot == nil)
        #expect(b.viewModel.messages.isEmpty)

        // 两个存活窗口同时换号，已经关闭的窗口不能再次参与订阅。
        let session = ChatEnvironment.session
        c.composerView.insertContents([.text("切换前的编辑")])
        c.draftContentDidChange()
        let previous = c.makeDraftSnapshot()
        try #require(!previous.isEmpty)
        let other = try await session.login(account: UUID().uuidString)
        #expect(left.environment === other)
        #expect(restored.environment === other)
        #expect(right.environment !== other)
        #expect(a.hasCleanedUpChat && c.hasCleanedUpChat)
        #expect(left.selectedChat == nil && restored.selectedChat == nil)
        let empty = try await waitUntil {
            [left, restored].allSatisfy {
                $0.directory.entries[.alex] != nil && $0.directory.entries[.alex]?.lastMessage == nil
                    && $0.directory.entries[.alex]?.draft == nil
            }
        }
        try #require(empty)
        // 重开的场景位于前台，原场景此时可能已被系统移到后台。
        let listShown = try await waitUntil {
            hasFinishedTransition(restored.list.topViewController)
        }
        try #require(listShown, "列表窗口 \(restored.list.viewIfLoaded?.window != nil)，折叠 \(restored.isCollapsed)，场景 \(third.activationState.rawValue)")
        restored.select(.alex)
        let otherPage = try #require(restored.selectedChat)
        let otherReady = try await waitUntil {
            hasFinishedTransition(otherPage) && !otherPage.isRestoringDraft
        }
        try #require(otherReady, "折叠状态 \(restored.isCollapsed)，详情在窗口内 \(otherPage.viewIfLoaded?.window != nil)，草稿恢复中 \(otherPage.isRestoringDraft)")
        #expect(otherPage.makeDraftSnapshot().isEmpty)
        #expect(otherPage.viewModel.messages.isEmpty)
        await session.logout()
        #expect(otherPage.hasCleanedUpChat)
        #expect(left.environment == nil && restored.environment == nil)
        #expect(left.directory.entries.isEmpty && restored.directory.entries.isEmpty)
        left.select(.alex)
        #expect(left.selectedChat == nil)
        let returned = try await session.login(account: account.account)
        #expect(returned !== account)
        #expect(left.environment === returned && restored.environment === returned)
        let back = try await waitUntil {
            left.directory.entries[.alex]?.draft?.segments == previous.segments &&
                restored.directory.entries[.alex]?.draft?.segments == previous.segments
        }
        try #require(back)
        let returnedList = try await waitUntil {
            hasFinishedTransition(restored.list.topViewController)
        }
        try #require(returnedList)
        restored.select(.alex)
        let finalPage = try #require(restored.selectedChat)
        let editable = try await waitUntil {
            hasFinishedTransition(finalPage) && !finalPage.isRestoringDraft &&
                finalPage.makeDraftSnapshot().segments == previous.segments &&
                finalPage.viewModel.messages.filter { $0.content == .userText(text) }.count == 1
        }
        try #require(editable)

        // 断开后直接退出，不在测试里代替账号等待页面的保存任务。
        finalPage.composerView.insertContents([.text("断开后立即退出")])
        let pendingDraft = finalPage.makeDraftSnapshot()
        try #require(pendingDraft.segments != previous.segments)
        application.requestSceneSessionDestruction(third.session, options: nil) { error in
            Issue.record("无法关闭重建的场景 \(error)")
        }
        try #require(await waitUntil { finalPage.hasCleanedUpChat && restored.environment == nil })
        await session.logout()
        let next = try await session.login(account: account.account)
        let row = try await next.service.value.repository.inboxRow(id)
        #expect(row?.draft?.segments == pendingDraft.segments)
        #expect(restored.environment == nil)
        #expect(left.environment === next)
    }
}
#endif

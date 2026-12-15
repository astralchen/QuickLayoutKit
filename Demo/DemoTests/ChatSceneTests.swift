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
        func added() -> UIWindowScene? {
            application.connectedScenes.subtracting(existing).compactMap { $0 as? UIWindowScene }
                .first { root($0)?.viewIfLoaded?.window != nil }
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
        defer { application.requestSceneSessionDestruction(second.session, options: nil) }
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
    }
}
#endif

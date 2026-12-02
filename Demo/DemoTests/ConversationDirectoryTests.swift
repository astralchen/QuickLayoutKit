import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Demo

@MainActor
@Suite(.serialized, .enabled(if: ChatTestAvailability.isSupported))
struct ConversationDirectoryTests {
    /// 覆盖两个阈值的两侧，并验证辅助字号可独立触发单栏。
    @Test func layoutHysteresisAndDynamicType() {
        guard #available(iOS 26.0, *) else { return }
        for width in [320, 390, 600, 719, 720, 759, 760, 834, 1024] {
            #expect(ChatSplitViewController.expands(width: CGFloat(width), previous: nil, accessibilitySize: false) == (width >= 760))
            #expect(ChatSplitViewController.expands(width: CGFloat(width), previous: true, accessibilitySize: false) == (width >= 720))
            #expect(!ChatSplitViewController.expands(width: CGFloat(width), previous: true, accessibilitySize: true))
        }
    }

    /// 在同一个已挂载的分栏实例上连续变宽、变窄，检查 UIKit 的真实折叠状态和详情生命周期。
    @Test func resizingMountedSplitPreservesDetailAndDraft() async throws {
        guard #available(iOS 26.0, *) else { return }
        let split = ChatSplitViewController()
        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host, size: CGSize(width: 1024, height: 780))
        defer { window.isHidden = true }
        host.addChild(split)
        host.view.addSubview(split.view)
        split.didMove(toParent: host)
        for (width, collapsed) in [(390, true), (834, false), (750, false), (680, true), (750, true), (834, false)] {
            // 测试给出的是可读宽度。横向 Duo 的系统栏可能占用左缘，从宿主安全区起点放置容器。
            split.view.frame = CGRect(x: host.view.safeAreaLayoutGuide.layoutFrame.minX, y: 0, width: CGFloat(width), height: 720)
            split.view.setNeedsLayout()
            split.view.layoutIfNeeded()
            let reachedExpectedMode = await waitForCondition { split.isCollapsed == collapsed }
            #expect(reachedExpectedMode, "目标宽度 \(width)，实际安全区 \(split.view.safeAreaLayoutGuide.layoutFrame)，窗口 \(window.bounds)，水平尺寸类别 \(split.traitCollection.horizontalSizeClass.rawValue)，期望折叠 \(collapsed)")
            if split.selectedChat == nil {
                split.select(.lin)
                let detail = try #require(split.selectedChat)
                detail.loadViewIfNeeded()
                detail.composerView.textView.insertText("Resize with draft")
            } else {
                #expect(split.selectedChat?.composerView.plainDraftText == "Resize with draft")
                #expect(split.selectedChat?.hasCleanedUpChat == false)
            }
        }
    }

    /// A 的离屏回调只能更新 A；删除后重建同一联系人必须得到新的空会话。
    @Test func switchingAndDeletingIsolatesSessionResources() throws {
        guard #available(iOS 26.0, *) else { return }
        let split = ChatSplitViewController()
        split.select(.lin)
        let lin = try #require(split.selectedChat)
        lin.loadViewIfNeeded()
        lin.composerView.textView.insertText("unsent note")
        split.select(.maya)
        let maya = try #require(split.selectedChat)
        maya.loadViewIfNeeded()
        #expect(maya.viewModel.messages.isEmpty)
        #expect(maya.composerView.plainDraftText.isEmpty)
        lin.viewModel.appendSavePreviewAttachment(.link(.init(url: URL(string: "https://example.com")!)))
        #expect(split.directory.entries[.lin]?.unread == 1)
        #expect(split.directory.entries[.maya]?.unread == 0)
        split.select(.lin)
        #expect(split.selectedChat === lin)
        #expect(lin.composerView.plainDraftText == "unsent note")
        split.remove(.lin)
        #expect(lin.hasCleanedUpChat)
        split.select(.lin)
        #expect(split.selectedChat !== lin)
        #expect(split.selectedChat?.viewModel.messages.isEmpty == true)
    }

    /// 导入失败保留原槽位，重新提供可读文件后重试；期间切换会话不会消费或移动草稿。
    @Test func failedMediaCanRetryAfterSwitchingConversations() async throws {
        guard #available(iOS 26.0, *) else { return }
        let split = ChatSplitViewController()
        split.select(.maya)
        let chat = try #require(split.selectedChat)
        chat.loadViewIfNeeded()
        let picker = chat.photoController
        let entry = PhotoPickerController.DraftEntry(assetIdentifier: nil, waitsForDisplaySize: true)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        let provider = NSItemProvider()
        provider.registerFileRepresentation(forTypeIdentifier: UTType.png.identifier, fileOptions: [], visibility: .all) { completion in
            completion(file, false, nil)
            return Progress(totalUnitCount: 1)
        }
        picker.entries = [entry]
        picker.pendingImports.append(.init(provider: provider, entry: entry, generation: picker.generation))
        picker.drainImports()
        #expect(await waitForCondition { entry.content == .failed })
        #expect(picker.draft?.canSend == false)
        #expect(picker.draft?.visibleItems.first?.id == entry.id)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        try image.pngData()?.write(to: file)
        #expect(picker.retryImport(id: entry.id))
        split.select(.noor)
        #expect(await waitForCondition { picker.draft?.canSend == true })
        #expect(split.selectedChat?.photoController.draft == nil)
        split.select(.maya)
        #expect(split.selectedChat?.photoController.draft?.items.first?.id == entry.id)
    }

    /// 编辑草稿不改变排序；重启读取清单后，原本没有示例消息的联系人也可重新进入。
    @Test func pinningDraftsAndRestoration() async throws {
        guard #available(iOS 26.0, *) else { return }
        let directory = ConversationDirectory()
        directory.open(.maya)
        directory.open(.maya)
        let initial = directory.contacts(matching: "")
        var draft = ChatDraftSnapshot(conversationID: ChatContact.maya.rawValue)
        draft.segments = [.text("Keep this draft")]
        directory.update(.maya) { $0.draft = draft }
        #expect(directory.contacts(matching: "") == initial)
        directory.update(.maya) { $0.pinned = true }
        #expect(directory.contacts(matching: "").first == .maya)
        #expect(directory.contacts(matching: "aya") == [.maya])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ChatDraftStore(directory: root)
        try await store.save(draft).value
        let snapshots = try await store.summaries(ids: [draft.conversationID, ChatContact.alex.rawValue]).value
        let restored = ConversationDirectory()
        restored.restoreDraft(try #require(snapshots[draft.conversationID]), for: .maya)
        #expect(restored.entries[.maya]?.summary.contains("Keep this draft") == true)
        #expect(snapshots.count == 1)
    }
}

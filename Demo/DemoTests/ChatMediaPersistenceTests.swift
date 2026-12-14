import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatMediaPersistenceTests {
    /// 使用包内真实图片、实况照片、动画、视频、文档和录音，销毁页面副本后再从数据库读取。
    @MainActor @Test func bundledAttachmentsSurviveReopenAndDeletion() async throws {
        guard #available(iOS 26, *) else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let media = ChatMediaStorage(database: db)
        let store = PageAttachmentStore()
        let attachments = try await SampleChatHistory.load(store: store).compactMap { entry -> Demo.Attachment? in
            if case .attachment(let attachment) = entry.content, entry.direction == .outgoing { return attachment }
            return nil
        }
        #expect(attachments.contains { $0.mediaGroup?.items.first?.livePhotoVideoURL != nil })
        #expect(attachments.contains { $0.audio != nil })
        let items = attachments.flatMap { $0.mediaGroup?.items ?? [] }
        let batch = attachments + [.mediaGroup(.init(items: items))]
        let repo = ChatMessageRepository(database: db)
        try await media.prepare(batch.map(MessageContent.attachment)) { bodies in
            try await repo.enqueue(bodies, to: "alex")
        }
        store.removeAll()
        let reopened = ChatMessageRepository(database: try ChatDatabase(account: "me", root: root))
        let page = try await reopened.page("alex")
        #expect(page.messages.count == batch.count)
        for (message, original) in zip(page.messages, batch) {
            guard case .attachment(let value) = message.content else {
                Issue.record("恢复时附件类型丢失")
                continue
            }
            #expect(value.id == original.id)
            #expect(value.mediaGroup?.items.map(\.id) == original.mediaGroup?.items.map(\.id))
            #expect(value.audio?.waveform == original.audio?.waveform)
            for file in value.localFileURLs {
                #expect(FileManager.default.isReadableFile(atPath: file.path))
            }
        }
        let last = try #require(page.messages.last)
        guard case .attachment(let group) = last.content else { throw IMFailure.invalidContent }
        let shared = try #require(group.localFileURLs.first)
        try await reopened.delete(in: "alex", localID: last.id)
        try await media.sweepBeforeOpening(db)
        #expect(FileManager.default.fileExists(atPath: shared.path))
        try await reopened.delete(in: "alex")
        try await media.sweepBeforeOpening(db)
        #expect(!FileManager.default.fileExists(atPath: shared.path))
    }

    /// 拷贝到一半失败、路径越界或数据库拒绝提交时，不能留下已发布的半批次文件。
    @Test func failureDoesNotPublishPartialBatch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let storage = ChatMediaStorage(database: db)
        let source = root.appendingPathComponent("test.caf")
        try Data([1,2,3]).write(to: source)
        let audio = AudioAttachment(fileURL: source, duration: 1, waveform: [0.2])
        await #expect(throws: IMFailure.rejected) {
            try await storage.prepare([.attachment(.audio(audio))]) { _ in throw IMFailure.rejected }
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: storage.root.path)
        #expect(files.isEmpty)
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(throws: IMFailure.invalidContent) { try storage.resolve(source) }
    }
}

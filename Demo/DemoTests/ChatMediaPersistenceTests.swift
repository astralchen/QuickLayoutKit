@testable import ChatCore
@testable import ChatStorage
import Foundation
import CryptoKit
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
        let attachments = try await SampleChatHistory.load(store: store).compactMap { entry -> ChatCore.Attachment? in
            if case .attachment(let attachment) = entry.content, entry.direction == .outgoing { return attachment }
            return nil
        }
        #expect(attachments.contains { $0.mediaGroup?.items.first?.livePhotoVideoURL != nil })
        #expect(attachments.contains { $0.audio != nil })
        let items = attachments.flatMap { $0.mediaGroup?.items ?? [] }
        let batch = attachments + [.mediaGroup(.init(items: items))]
        // 同一组资源同时出现在单条和多图消息中。按原始字节核对顺序、封面和实况配对关系。
        func digest(_ url: URL) throws -> Data {
            Data(SHA256.hash(data: try Data(contentsOf: url, options: .mappedIfSafe)))
        }
        let expected = try batch.map { try $0.localFileURLs.map(digest) }
        let repo = ChatMessageRepository(database: db)
        let rich = MessageText(runs: [.init("第一段\n", style: [.bold, .italic]),
                                      .init("مرحبا 👋", style: [.underline, .strikethrough])])
        let contents: [MessageContent] = [.userText("开头"), .richText(rich)] + batch.map(MessageContent.attachment) + [.userText("末尾")]
        try await media.prepare(contents) { bodies in
            try await repo.enqueue(bodies, to: "alex")
        }
        store.removeAll()
        try db.pool.close()
        let next = try ChatDatabase(account: "me", root: root)
        let reopened = ChatMessageRepository(database: next)
        try await media.sweepBeforeOpening(next)
        // 每页只读三条，确保跨页时前后正文、富文本属性和附件顺序都没有变化。
        var page = try await reopened.page("alex", limit: 3)
        var messages = page.messages
        while let before = page.older {
            try #require(messages.count < contents.count)
            page = try await reopened.page("alex", before: before, limit: 3)
            messages.insert(contentsOf: page.messages, at: 0)
        }
        try #require(messages.count == contents.count)
        #expect(Set(messages.map(\.id)).count == contents.count)
        #expect(messages[0].content == .userText("开头"))
        #expect(messages[1].content == .richText(rich))
        #expect(messages.last?.content == .userText("末尾"))
        for (index, original) in batch.enumerated() {
            let message = messages[index + 2]
            guard case .attachment(let value) = message.content else {
                Issue.record("恢复时附件类型丢失")
                continue
            }
            #expect(value.id == original.id)
            #expect(value.mediaGroup?.items.map(\.id) == original.mediaGroup?.items.map(\.id))
            #expect(try value.localFileURLs.map(digest) == expected[index])
            // 只有页面目录变为账号目录，其他语义（标题、时长、转写、播放信息等）必须完全相同。
            let paths = Dictionary(zip(original.localFileURLs, value.localFileURLs), uniquingKeysWith: { first, _ in first })
            let mapped = try original.mappingDraftFiles { url in try #require(paths[url]) }
            #expect(mapped == value)
        }
        let last = messages[messages.count - 2]
        guard case .attachment(let group) = last.content else { throw IMFailure.invalidContent }
        let shared = try #require(group.localFileURLs.first)
        try await reopened.delete(in: "alex", localID: last.id)
        try await media.sweepBeforeOpening(next)
        #expect(FileManager.default.fileExists(atPath: shared.path))
        try await reopened.delete(in: "alex")
        try await media.sweepBeforeOpening(next)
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

import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatMediaRecoveryTests {
    enum FailurePoint: CaseIterable, Hashable, Sendable {
        case partialCopy, fullDisk, move, transaction
    }

    /// 在实况配对视频上注入错误，确保前面已写好的 PDF、照片和封面也一起回滚。
    @Test(arguments: FailurePoint.allCases)
    func failedMixedSendPreservesDraftAndCanRetry(point: FailurePoint) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let manager = FileManager.default
        defer { try? manager.removeItem(at: root) }
        let database = try ChatDatabase(account: "me", root: root)
        let repository = ChatMessageRepository(database: database)
        let bundle = try #require(Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
        let pdf = bundle.appendingPathComponent("preview-document-01.pdf")
        let size = try #require(pdf.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let file = FileAttachment(id: UUID(), fileURL: pdf, displayName: "说明.pdf",
                                  typeIdentifier: "com.adobe.pdf", byteCount: Int64(size))
        let item = MediaItem(assetIdentifier: nil, originalFileURL: bundle.appendingPathComponent("live-photo.jpg"),
                             thumbnailFileURL: bundle.appendingPathComponent("History/preview-image-01.jpg"),
                             pixelSize: CGSize(width: 480, height: 640), kind: .image,
                             livePhotoVideoURL: bundle.appendingPathComponent("live-photo.mov"))
        let group = MediaGroupAttachment(items: [item])
        let draft = ChatDraftSnapshot(conversationID: "a", segments: [.text("说明"), .attachment(file.id)],
                                      documents: [.file(file)], media: group)
        let saved = try await ChatDraftRepository(database: database).persist(draft, expected: 0, reusing: [:])
        let contents: [MessageContent] = [.userText("说明"), .attachment(.file(file)), .attachment(.mediaGroup(group))]
        let storage = ChatMediaStorage(database: database)
        let names = try Set(manager.contentsOfDirectory(atPath: storage.root.path))
        try #require(names.count == 4)
        let sources = try draft.localFileURLs.map { try Data(contentsOf: $0) }
        let failure = ChatMediaStorage(database: database, copy: { source, temporary in
            if source.pathExtension == "mov", point == .partialCopy || point == .fullDisk {
                try Data([1]).write(to: temporary)
                throw CocoaError(point == .fullDisk ? .fileWriteOutOfSpace : .fileWriteUnknown)
            }
            try FileManager.default.copyItem(at: source, to: temporary)
        }, move: { temporary, target in
            if target.pathExtension == "mov", point == .move { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.moveItem(at: temporary, to: target)
        })
        if point == .transaction {
            // 在最后一步更新会话摘要时拒绝写入，覆盖消息、任务、草稿消费均已执行的时点。
            try await database.pool.write { db in
                try db.execute(sql: """
                    CREATE TRIGGER reject_summary BEFORE UPDATE OF last_message_id ON conversation
                    BEGIN SELECT RAISE(ABORT,'拒绝摘要提交'); END
                    """)
            }
        }
        let send: @Sendable ([IMBody]) async throws -> Void = { bodies in
            _ = try await repository.enqueue(bodies, to: "a", draftRevision: saved.revision)
        }
        do {
            try await failure.prepare(contents, send: send)
            Issue.record("注入故障后仍然发送成功")
        } catch let error as CocoaError {
            let codes: [FailurePoint: CocoaError.Code] = [.partialCopy: .fileWriteUnknown, .fullDisk: .fileWriteOutOfSpace,
                                                        .move: .fileWriteNoPermission]
            #expect(codes[point] == error.code)
        } catch let error as DatabaseError {
            #expect(point == .transaction)
            #expect(error.message == "拒绝摘要提交")
        }
        try await database.verifyRecoveryIntegrity()
        let after = try Set(manager.contentsOfDirectory(atPath: storage.root.path))
        #expect(after == names)
        for (url, expected) in zip(draft.localFileURLs, sources) {
            let content = try Data(contentsOf: url)
            #expect(content == expected)
        }
        try await database.pool.write { db in
            try db.execute(sql: "DROP TRIGGER IF EXISTS reject_summary")
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM message") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM conversation WHERE last_message_id IS NULL") == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT revision FROM draft") == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM draft_attachment") == 4)
        }
        try await storage.prepare(contents, send: send)
        let reopened = try ChatDatabase(account: "me", root: root)
        try await storage.sweepBeforeOpening(reopened)
        try await reopened.verifyRecoveryIntegrity()
        let page = try await ChatMessageRepository(database: reopened).page("a")
        try #require(page.messages.count == 3)
        guard case .attachment(.mediaGroup(let restored)) = page.messages[2].content else {
            Issue.record("重试后实况丢失"); return
        }
        #expect(restored.items.first?.isLivePhoto == true)
        #expect(restored.localFileURLs.allSatisfy { manager.isReadableFile(atPath: $0.path) })
        try await reopened.pool.read { db in
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 3)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM draft") == 0)
            try db.checkForeignKeys()
        }
    }

    /// 在临时账号内留下两种崩溃现场，不调用 discard。数据库重新打开后只允许删除未提交的副本。
    @Test func relaunchReclaimsOnlyUncommittedCopies() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let manager = FileManager.default
        defer { try? manager.removeItem(at: root) }
        let source = try #require(Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
            .appendingPathComponent("default-message.caf")
        let audio = AudioAttachment(fileURL: source, duration: 5.347, waveform: [0.5])
        let committed: URL
        let orphan: URL
        let partial: URL
        do {
            let database = try ChatDatabase(account: "me", root: root)
            let storage = ChatMediaStorage(database: database)
            let repository = ChatMessageRepository(database: database)
            try await storage.prepare([.attachment(.audio(audio))]) { bodies in
                try await repository.enqueue(bodies, to: "a")
            }
            let messages = try await repository.page("a").messages
            guard case .attachment(.audio(let saved)) = messages.first?.content else {
                Issue.record("已提交的语音不存在"); return
            }
            committed = saved.fileURL
            var batch = ChatMediaStorage.Batch(storage: storage)
            orphan = try storage.resolve(batch.stage(source))
            partial = storage.root.appendingPathComponent(UUID().uuidString + ".caf.part")
            try Data([1, 2]).write(to: partial)
        }
        let database = try ChatDatabase(account: "me", root: root)
        let storage = ChatMediaStorage(database: database)
        for _ in 0..<2 { try await storage.sweepBeforeOpening(database) }
        try await database.verifyRecoveryIntegrity()
        let names = try manager.contentsOfDirectory(atPath: storage.root.path)
        #expect(names == [committed.lastPathComponent])
        #expect(!manager.fileExists(atPath: orphan.path))
        #expect(!manager.fileExists(atPath: partial.path))
        let data = try Data(contentsOf: committed)
        let original = try Data(contentsOf: source)
        #expect(data == original)
        let pending = try await database.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") }
        #expect(pending == 1)
    }
}

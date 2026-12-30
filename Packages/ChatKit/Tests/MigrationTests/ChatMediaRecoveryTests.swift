@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


struct ChatMediaRecoveryTests {
    /// 展示读取设置快照，文件回收还要保护仅由快照引用、关联路径缺失的共享壁纸。
    @MainActor @Test func wallpaperSnapshotSurvivesMissingPath() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root)
        defer { await environment.close(after: []) }
        let repo = try await environment.service.value.repository
        let store = ChatWallpaperStore(photoDirectory: environment.wallpapers)
        let photo = try store.storePhoto(Data([7]))
        let image = try #require(store.photoURL(photo))
        for id in ["a", "b"] { try await repo.update(id, preferences: .init(wallpaper: photo), manualUnread: nil) }
        try await repo.database.pool.write { db in
            try db.execute(sql: "UPDATE chat_background SET local_path=NULL WHERE conversation_id='b'")
        }
        try await repo.delete(in: "a", removeConversation: true)
        #expect(try await repo.inboxRow("b")?.preferences.wallpaper == photo)
        #expect(FileManager.default.fileExists(atPath: image.path))
    }

    /// 旧客户端不认识新载荷时不能判定封面无引用。恢复可识别版本后再区分原件和孤立副本。
    @Test func unknownPayloadDefersSweep() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let storage = ChatMediaStorage(database: db)
        let repo = ChatMessageRepository(database: db)
        try files.createDirectory(at: storage.root, withIntermediateDirectories: true)
        let token = try #require(URL(string: UUID().uuidString + ".jpg"))
        let cover = try storage.resolve(token)
        let extra = storage.root.appendingPathComponent(UUID().uuidString + ".jpg")
        for file in [cover, extra] { try Data([1]).write(to: file) }
        let link = LinkAttachment(url: try #require(URL(string: "https://example.com")), imageURL: token)
        try await repo.enqueue([IMAttachmentCodec.encode(.link(link))], to: "a")
        try await db.pool.write { try $0.execute(sql: "UPDATE message_payload SET schema_version=99") }
        try await storage.sweepBeforeOpening(db)
        #expect(files.fileExists(atPath: cover.path))
        #expect(files.fileExists(atPath: extra.path))
        try await db.pool.write { try $0.execute(sql: "UPDATE message_payload SET schema_version=2") }
        try await storage.sweepBeforeOpening(db)
        #expect(files.fileExists(atPath: cover.path))
        #expect(!files.fileExists(atPath: extra.path))
    }

    /// 模拟原图落盘后、设置事务开始前进程退出。重启只允许回收本账号已确认无引用的原图。
    @MainActor @Test(arguments: [false, true])
    func interruptedWallpaperImportOnReopen(injected: Bool) async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        func openAccount() throws -> ChatSession {
            let provider = injected ? try MockIMProvider(autoReply: false) : nil
            return ChatSession(fixture: "me", root: root, transport: provider)
        }
        let first = try openAccount()
        let repo = try await first.service.value.repository
        let store = ChatWallpaperStore(photoDirectory: first.wallpapers)
        let shared = try store.storePhoto(Data([1]))
        let image = try #require(store.photoURL(shared))
        for id in ["a", "b"] {
            try await repo.update(id, preferences: .init(wallpaper: shared), manualUnread: nil)
        }
        func marker(_ url: URL) -> URL { url.appendingPathExtension("pending") }
        #expect(!files.fileExists(atPath: marker(image).path))
        let orphan = try #require(store.photoURL(try store.storePhoto(Data([2]))))
        let folder = first.wallpapers.appendingPathComponent(UUID().uuidString + ".jpg")
        let foreign = first.wallpapers.appendingPathComponent(UUID().uuidString + ".jpg")
        let link = first.wallpapers.appendingPathComponent(UUID().uuidString + ".jpg")
        let missing = first.wallpapers.appendingPathComponent(UUID().uuidString + ".jpg")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([3]).write(to: foreign)
        try files.createSymbolicLink(at: link, withDestinationURL: foreign)
        // 模拟写入原图之前和提交设置之后的中断。即使标记存在也不能删除目录和符号链接。
        for url in [folder, link, missing, image] {
            try Data(url.deletingPathExtension().lastPathComponent.utf8).write(to: marker(url))
        }
        await first.close(after: [])
        let reopened = try openAccount()
        defer { await reopened.close(after: []) }
        let current = try await reopened.service.value.repository
        #expect(!files.fileExists(atPath: orphan.path))
        for file in [orphan, missing, image] { #expect(!files.fileExists(atPath: marker(file).path)) }
        #expect(try Data(contentsOf: image) == Data([1]))
        #expect(files.fileExists(atPath: folder.path))
        #expect(try Data(contentsOf: link) == Data([3]))
        #expect(try await current.inboxRow("b")?.preferences.wallpaper == shared)
    }

    /// 无法读取设置快照时不回收。修好后仍需跳过本次启动中已经登记的窗口导入。
    @MainActor @Test func pendingWallpaperWaitsForValidReferencesAndIdleImport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ChatSession(fixture: "me", root: root)
        defer { await environment.close(after: []) }
        let repo = try await environment.service.value.repository
        let store = ChatWallpaperStore(photoDirectory: environment.wallpapers)
        let imports = environment.wallpaperImports
        let photo = try store.storePhoto(Data([4]))
        let active = try #require(store.photoURL(photo))
        let stale = try #require(store.photoURL(try store.storePhoto(Data([5]))))
        let id = try #require(imports.reserve(photo, created: true))
        try await repo.update("a", preferences: .init(wallpaper: .system), manualUnread: nil)
        try await repo.database.pool.write { try $0.execute(sql: "UPDATE chat_background SET color_value='{'") }
        await repo.recoverWallpaperImports(imports)
        #expect(try Data(contentsOf: stale) == Data([5]))
        try await repo.update("a", preferences: .init(wallpaper: .mist), manualUnread: nil)
        for _ in 0..<2 { await repo.recoverWallpaperImports(imports) }
        #expect(!FileManager.default.fileExists(atPath: stale.path))
        #expect(try Data(contentsOf: active) == Data([4]))
        await imports.failed(id, repository: repo)
        #expect(!FileManager.default.fileExists(atPath: active.path))
        #expect(!FileManager.default.fileExists(atPath: active.appendingPathExtension("pending").path))
    }

    /// 已入库的链接封面仅通过载荷引用。模拟单条记录损坏，重开时不能误删原件或阻断其他消息。
    @MainActor @Test func damagedStoredLinkIsIsolatedOnReopen() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let id = "chat.lin"
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        let storage = ChatMediaStorage(database: db)
        try files.createDirectory(at: storage.root, withIntermediateDirectories: true)
        let token = try #require(URL(string: UUID().uuidString + ".jpg"))
        let cover = try storage.resolve(token)
        let bytes = Data([1, 2, 3])
        try bytes.write(to: cover)
        let link = LinkAttachment(url: try #require(URL(string: "https://example.com")), imageURL: token)
        let body = try IMAttachmentCodec.encode(.link(link))
        func incoming(_ body: IMBody, _ sequence: Int64) -> IMEnvelope {
            let request = IMSendRequest(conversation: id, sender: id, clientID: "c\(sequence)", body: body, time: sequence)
            return IMEnvelope(request: request, serverID: "s\(sequence)", sequence: sequence, time: sequence)
        }
        try await repo.merge([incoming(.text("正常消息"), 1), incoming(body, 2)])
        let original = try await repo.page(id).messages
        try #require(original.count == 2)
        try await db.pool.write { db in
            try db.execute(sql: "UPDATE message_payload SET payload_json='{' WHERE schema_version=2")
            try #require(db.changesCount == 1)
        }
        try db.pool.close()

        let environment = ChatSession(fixture: "me", root: root)
        let service = try await environment.service.value
        let reopened = service.repository
        let row = try #require(try await reopened.inboxRow(id))
        #expect(row.unread == 2)
        #expect(row.last?.content == .localized(key: "imessage.preview.unavailable"))
        let messages = try await reopened.page(id).messages
        #expect(messages.map(\.id) == original.map(\.id))
        #expect(messages.first?.content == .userText("正常消息"))
        #expect(messages.last?.content == row.last?.content)
        let hits = try await service.index.matching("正常消息", conversation: id)
        #expect(hits == [Int64(original[0].id)])
        #expect(try Data(contentsOf: cover) == bytes)
        let raw = try await reopened.database.pool.read { try String.fetchOne($0, sql: "SELECT payload_json FROM message_payload") }
        #expect(raw == "{")
        try await reopened.delete(in: id, localID: original[1].id)
        await environment.close(after: [])

        // 用户明确删除损坏的记录后，下一次启动恢复正常回收。
        let next = ChatSession(fixture: "me", root: root)
        let restored = try await next.service.value.repository
        #expect(try await restored.page(id).messages.map(\.id) == [original[0].id])
        #expect(!files.fileExists(atPath: cover.path))
        await next.close(after: [])
    }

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
        let bundle = try #require(Bundle.module.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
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
        let source = try #require(Bundle.module.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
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

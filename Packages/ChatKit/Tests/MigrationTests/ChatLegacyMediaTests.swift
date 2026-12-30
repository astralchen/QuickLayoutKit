@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


struct ChatLegacyMediaTests {
    /// 独立媒体表仅凭关联表和资源路径定位文件，媒体编号与文件名无关。第五条消息共享第一张图。
    private struct Fixture {
        let root: URL
        let originals: [URL]
        let thumbnail: URL

        init(root: URL) throws {
            self.root = root
            let directory = ChatDatabase.directory(for: "me", root: root)
            let media = directory.appendingPathComponent("Media")
            let database = directory.appendingPathComponent("Database")
            try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: database, withIntermediateDirectories: true)
            let bundle = try #require(Bundle.module.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
            func copy(_ file: String) throws -> URL {
                let url = bundle.appendingPathComponent(file)
                let target = media.appendingPathComponent(UUID().uuidString).appendingPathExtension(url.pathExtension)
                try FileManager.default.copyItem(at: url, to: target)
                return target
            }
            originals = try ["preview-image-03.jpg", "default-message.caf", "preview-video-01.mp4",
                             "preview-document-01.pdf"].map(copy)
            thumbnail = try copy("History/preview-video-01.jpg")
            let queue = try DatabaseQueue(path: database.appendingPathComponent("main.db").path)
            try queue.write { db in
                try db.execute(sql: ChatSchema.main)
                try db.execute(sql: """
                    PRAGMA user_version=5;
                    INSERT INTO user(user_id) VALUES('me');
                    INSERT INTO conversation(conversation_id,user_id,biz_type,target_id,sort_ts,last_message_id)
                    VALUES('c','me',1,'c',5,'shared');
                    """)
                for (index, type) in ["image", "voice", "video", "file"].enumerated() {
                    let url = originals[index]
                    try db.execute(sql: """
                        INSERT INTO media_resource(media_id,kind,local_path,thumb_path,width,height,duration_ms)
                        VALUES(?,?,?,?,?,?,?)
                        """, arguments: [type, index + 1, url.lastPathComponent,
                                         type == "video" ? thumbnail.lastPathComponent : nil,
                                         type == "video" ? 1560 : 1049, type == "video" ? 720 : 655,
                                         type == "video" ? 20662 : 5347])
                    try db.execute(sql: """
                        INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,local_time)
                        VALUES(?,'c','c',?,2,2,?)
                        """, arguments: [type, index + 2, index + 1])
                    try db.execute(sql: "INSERT INTO message_\(type)(message_id,media_id) VALUES(?,?)",
                                   arguments: [type, type])
                }
                try db.execute(sql: """
                    UPDATE message_file SET file_name='说明.pdf';
                    UPDATE message_voice SET transcript='旧语音';
                    INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,local_time)
                    VALUES('shared','c','c',2,2,2,5);
                    INSERT INTO message_image VALUES('shared','image');
                    """)
            }
        }

        func open() throws -> ChatDatabase { try ChatDatabase(account: "me", root: root) }
    }

    /// 验证同一数据库首次读取与重复打开。先执行启动回收，再打开列表和时间线。
    @Test(arguments: [false, true])
    func oldFilesSurviveSweepAndRemainReadable(reopened: Bool) async throws {
        try await Task(priority: .userInitiated) { try await Self.verifyReopen(reopened) }.value
    }

    private static func verifyReopen(_ reopened: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try Fixture(root: root)
        if reopened { try fixture.open().pool.close() }
        let db = try fixture.open()
        let repository = ChatMessageRepository(database: db)
        let storage = ChatMediaStorage(database: db)
        let files = fixture.originals + [fixture.thumbnail]
        let before = try files.map { try Data(contentsOf: $0) }
        try await storage.sweepBeforeOpening(db)
        for (url, data) in zip(files, before) {
            let intact = (try? Data(contentsOf: url)) == data
            #expect(intact)
        }
        let page = try await repository.page("c")
        #expect(page.messages.map(\.id) == [1, 2, 3, 4, 5])
        let attachments = page.messages.compactMap { message -> ChatCore.Attachment? in
            guard case .attachment(let value) = message.content else { return nil }
            return value
        }
        try #require(attachments.count == 5)
        #expect(attachments[0].mediaGroup?.items.first?.originalFileURL == files[0])
        #expect(attachments[1].audio?.fileURL == files[1])
        #expect(attachments[1].audio?.transcript == "旧语音")
        #expect(attachments[2].mediaGroup?.items.first?.thumbnailFileURL == fixture.thumbnail)
        #expect(attachments[2].mediaGroup?.items.first?.kind == .video(duration: 20.662))
        guard case .file(let file) = attachments[3] else { Issue.record("旧文档类型丢失"); return }
        #expect(file.displayName == "说明.pdf" && file.fileURL == files[3])
        #expect(attachments[0].id != attachments[4].id)
        let context = try await repository.context(3, in: "c")
        #expect(context == page.messages)
        let session = ChatSnapshotSession()
        var inbox = repository.inbox(session: session).makeAsyncIterator()
        let list = try await inbox.next()
        #expect(list?.first?.last == page.messages.last)
        // 先撤销观察并关闭原连接池，防止第二个读池仍借助原连接验证“重开”。
        session.stop()
        try db.pool.close()
        try await verifyAfterClose(fixture, page: page, files: files)
    }

    private static func verifyAfterClose(_ fixture: Fixture, page: ChatHistoryPage, files: [URL]) async throws {
        let db = try fixture.open()
        defer { try? db.pool.close() }
        let repository = ChatMessageRepository(database: db)
        let storage = ChatMediaStorage(database: db)
        let reopenedPage = try await repository.page("c")
        #expect(reopenedPage == page)
        try await repository.delete(in: "c", localID: 1)
        try await storage.sweepBeforeOpening(db)
        #expect(FileManager.default.fileExists(atPath: files[0].path))
        try await repository.delete(in: "c")
        try await storage.sweepBeforeOpening(db)
        #expect(files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        try await db.pool.read { try $0.checkForeignKeys() }
    }

    /// 合法子目录继续可读，越界、软链接及缺件只影响本条消息。文件恢复后无需重建数据库。
    @Test func unsafeAndMissingPathsDoNotBlockOtherMessages() async throws {
        // 连续借用读连接，与账号切换样本保持相同的任务优先级。生产连接池配置不变。
        try await Task(priority: .userInitiated) { try await Self.verifyPaths() }.value
    }

    private static func verifyPaths() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try Fixture(root: root)
        let db = try fixture.open()
        defer { try? db.pool.close() }
        let repository = ChatMessageRepository(database: db)
        let storage = ChatMediaStorage(database: db)
        let manager = FileManager.default
        let folder = storage.root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let nested = folder.appendingPathComponent("photo.jpg")
        try manager.moveItem(at: fixture.originals[0], to: nested)
        let outside = db.directory.appendingPathComponent("outside.pdf")
        try manager.moveItem(at: fixture.originals[3], to: outside)
        let link = storage.root.appendingPathComponent("shortcut")
        try manager.createSymbolicLink(at: link, withDestinationURL: db.directory)
        try await db.pool.write { db in
            try db.execute(sql: "UPDATE media_resource SET local_path=? WHERE media_id='image'",
                           arguments: [folder.lastPathComponent + "/photo.jpg"])
            try db.execute(sql: "UPDATE message_voice SET transcript=NULL")
        }
        for path in ["../outside.pdf", outside.path, "shortcut/outside.pdf", "missing.pdf"] {
            try await db.pool.write { db in
                try db.execute(sql: "UPDATE media_resource SET local_path=? WHERE media_id='file'", arguments: [path])
            }
            try await storage.sweepBeforeOpening(db)
            let messages = try await repository.page("c").messages
            try #require(messages.count == 5)
            #expect(messages[3].content == .localized(key: "imessage.preview.unavailable"))
            guard case .attachment(let image) = messages[4].content else { Issue.record("子目录图片丢失"); return }
            #expect(image.mediaGroup?.items.first?.originalFileURL == nested)
        }
        try manager.moveItem(at: outside, to: storage.root.appendingPathComponent("missing.pdf"))
        let restored = try await repository.page("c").messages
        guard case .attachment(.file) = restored[3].content,
              case .attachment(.audio(let audio)) = restored[1].content else { Issue.record("缺件恢复失败"); return }
        try await repository.transcribe(2, conversation: "c", attachmentID: UUID(), text: "过期结果")
        try await repository.transcribe(2, conversation: "c", attachmentID: audio.id, text: "新转写")
        let latest = try await repository.page("c").messages
        guard case .attachment(.audio(let voice)) = latest[1].content else { Issue.record("语音丢失"); return }
        #expect(voice.transcript == "新转写")
    }
}

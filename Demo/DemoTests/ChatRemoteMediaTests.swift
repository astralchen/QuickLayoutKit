import Foundation
import GRDB
import Testing
@testable import Demo

/// 客户端只持有各自的数据库和媒体目录，测试不读取系统相册或麦克风。
struct ChatRemoteMediaTests {
    private func withClient(_ body: (URL, ChatDatabase, MockRemoteIMProvider, ChatService) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root.appendingPathComponent("sender"))
        defer { try? db.pool.close() }
        let remote = try MockRemoteIMProvider(account: "me", root: root.appendingPathComponent("server"))
        let service = ChatService(database: db, provider: remote)
        do {
            try await service.start()
            try await body(root, db, remote, service)
            await service.stop()
            try await db.verifyRecoveryIntegrity()
        } catch {
            await service.stop()
            throw error
        }
    }

    private func livePhoto() throws -> Demo.Attachment {
        let bundle = try #require(Bundle.main.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
        let item = MediaItem(assetIdentifier: nil, originalFileURL: bundle.appendingPathComponent("live-photo.jpg"),
                             thumbnailFileURL: bundle.appendingPathComponent("History/preview-image-01.jpg"),
                             pixelSize: CGSize(width: 480, height: 640), kind: .image,
                             livePhotoVideoURL: bundle.appendingPathComponent("live-photo.mov"))
        return .mediaGroup(.init(items: [item]))
    }

    private func enqueue(_ attachment: Demo.Attachment, service: ChatService, client: String = "one") async throws {
        let storage = ChatMediaStorage(database: service.repository.database)
        try await storage.prepare([.attachment(attachment)]) { bodies in
            try await service.repository.enqueue(bodies, to: "peer", lastClientID: client)
        }
    }

    private func document(_ root: URL) throws -> Demo.Attachment {
        let pdf = root.appendingPathComponent("doc.pdf")
        let cover = root.appendingPathComponent("cover.jpg")
        try Data([1, 2, 3]).write(to: pdf)
        try Data([4]).write(to: cover)
        return .file(FileAttachment(id: UUID(), fileURL: pdf, displayName: "示例.pdf",
                                    typeIdentifier: "com.adobe.pdf", byteCount: 3, thumbnailURL: cover))
    }

    private func receiver(_ root: URL, provider: MockRemoteIMProvider) throws -> ChatService {
        let db = try ChatDatabase(account: "me", root: root.appendingPathComponent("receiver"))
        return ChatService(database: db, provider: provider)
    }

    /// 等长损坏不能靠长度检查发现。远端损坏时保留游标，重试还应修复已落盘的坏缓存。
    @Test func repairsCacheOnlyAfterVerifiedDownload() async throws {
        try await withClient { root, _, _, service async throws in
            try await enqueue(document(root), service: service)
            try await service.drain()
            let server = root.appendingPathComponent("server")
            let provider = try MockRemoteIMProvider(account: "me", root: server)
            let client = try receiver(root, provider: provider)
            let db = client.repository.database
            defer { try? db.pool.close() }
            await provider.connect()
            let store = try DatabaseQueue(path: ChatDatabase.directory(for: "me", root: server)
                .appendingPathComponent("Remote/media.db").path)
            defer { try? store.close() }
            func changeCover(_ byte: UInt8) async throws {
                try await store.write { db in
                    try db.execute(sql: "UPDATE chunk SET bytes=? WHERE remote IN (SELECT remote FROM asset WHERE size=1)",
                                   arguments: [Data([byte])])
                    #expect(db.changesCount == 1)
                }
            }
            try await changeCover(9)
            await #expect(throws: IMFailure.invalidContent) { try await client.synchronize() }
            let cursor = try await db.pool.read { try String.fetchOne($0, sql: "SELECT cursor FROM sync_checkpoint WHERE biz_key='message'") }
            #expect(cursor == nil)
            #expect(try await client.repository.page("peer").messages.isEmpty)
            let directory = ChatMediaStorage(database: db).root
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            #expect(files.count == 1)
            let cached = try #require(files.first)
            #expect(cached.pathExtension == "pdf")
            try Data([3, 2, 1]).write(to: cached)
            try await changeCover(4)
            try await client.synchronize()
            let page = try await client.repository.page("peer")
            #expect(page.messages.count == 1)
            guard case .attachment(.file(let file)) = page.messages.first?.content else { throw IMFailure.invalidContent }
            #expect(try Data(contentsOf: file.fileURL) == Data([1, 2, 3]))
            let cover = try #require(file.thumbnailURL)
            #expect(try Data(contentsOf: cover) == Data([4]))
            await client.stop()
            try await db.verifyRecoveryIntegrity()
        }
    }

    @Test func uploadsPairedMediaAndReplaysOnce() async throws {
        try await withClient { root, db, remote, service async throws in
            #expect(service.capabilities.contains(.mediaTransfer))
            #expect(!service.capabilities.contains(.localMedia))
            try await enqueue(livePhoto(), service: service)
            try await service.drain()
            let message = try #require(try await remote.lookup(clientID: "one"))
            let references = try #require(message.request.remoteResources)
            #expect(references.count == 3)
            #expect(Set(references.values).count == 3)
            let storage = ChatMediaStorage(database: db)
            for (key, value) in references {
                let token = try #require(URL(string: key))
                let file = try storage.resolve(token)
                #expect(try await remote.upload(file: file, resourceID: key) == value)
                let copy = root.appendingPathComponent(UUID().uuidString)
                try await remote.download(remoteID: value, to: copy)
                #expect(try Data(contentsOf: copy) == Data(contentsOf: file))
            }
            #expect(try await remote.send(message.request) == message)
            #expect(try await remote.changes(after: nil, limit: 10).messages == [message])
            try await db.pool.read { db throws in
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM media_resource WHERE upload_status=2 AND remote_media_id IS NOT NULL") == 3)
                #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM pending_job WHERE job_type=1") == 0)
            }
        }
    }

    @Test func refusesChangedBytesAndIncompleteResourceMap() async throws {
        try await withClient { root, _, remote, _ async throws in
            let key = UUID().uuidString + ".pdf"
            let file = root.appendingPathComponent(key)
            try Data([1, 2, 3]).write(to: file)
            let value = try await remote.upload(file: file, resourceID: key)
            try Data([3, 2, 1]).write(to: file)
            await #expect(throws: IMFailure.identityConflict) { try await remote.upload(file: file, resourceID: key) }
            let token = try #require(URL(string: key))
            let fileBody = FileAttachment(id: UUID(), fileURL: token, displayName: "示例.pdf",
                                          typeIdentifier: "com.adobe.pdf", byteCount: 3)
            let request = IMSendRequest(conversation: "peer", sender: "me", clientID: "bad",
                                        body: try ChatMediaStorage.encode(.file(fileBody)), time: 1)
            await #expect(throws: IMFailure.invalidContent) { try await remote.send(request) }
            var wrong = request
            wrong.remoteResources = [key: value + "-other"]
            await #expect(throws: IMFailure.identityConflict) { try await remote.send(wrong) }
            #expect(try await remote.lookup(clientID: "bad") == nil)
        }
    }
}

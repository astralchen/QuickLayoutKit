import Foundation
import GRDB
import Testing
@testable import Demo

/// 在第二个上传开始前模拟断网或阻塞，第一份资源必须已写入模拟库和客户端进度。
private actor InterruptedMediaProvider: IMProvider, IMVerifiedMediaTransport {
    let server: MockRemoteIMProvider
    let pause: Bool
    private(set) var attempts: [String] = []
    nonisolated var capabilities: IMCapabilities { server.capabilities }
    nonisolated var events: AsyncStream<IMEvent> { server.events }

    init(_ server: MockRemoteIMProvider, pause: Bool) {
        self.server = server
        self.pause = pause
    }

    func connect() async { await server.connect() }
    func disconnect() async { await server.disconnect() }
    func send(_ request: IMSendRequest) async throws -> IMEnvelope { try await server.send(request) }
    func lookup(clientID: String) async throws -> IMEnvelope? { try await server.lookup(clientID: clientID) }
    func changes(after cursor: String?, limit: Int) async throws -> IMBatch {
        try await server.changes(after: cursor, limit: limit)
    }
    func fingerprint(remoteID: String) async throws -> IMMediaFingerprint {
        try await server.fingerprint(remoteID: remoteID)
    }
    func download(remoteID: String, to destination: URL) async throws {
        try await server.download(remoteID: remoteID, to: destination)
    }
    func upload(file: URL, resourceID: String) async throws -> String {
        attempts.append(resourceID)
        if attempts.count == 2 {
            if pause { try await Task.sleep(for: .seconds(30)) }
            throw IMFailure.offline
        }
        return try await server.upload(file: file, resourceID: resourceID)
    }
}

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

    @Test(arguments: ["offline", "cancel", "restart", "changed"])
    func resumesOnlyUnfinishedResources(mode: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let server = root.appendingPathComponent("server")
        let sender = root.appendingPathComponent("sender")
        let db = try ChatDatabase(account: "me", root: sender)
        let remote = try MockRemoteIMProvider(account: "me", root: server)
        let gate = InterruptedMediaProvider(remote, pause: mode == "cancel" || mode == "restart")
        let service = ChatService(database: db, provider: gate)
        try await service.start()
        try await enqueue(document(root), service: service)
        let drain = Task { try await service.drain() }
        for _ in 0..<500 where await gate.attempts.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        let initial = await gate.attempts
        try #require(initial.count == 2)
        #expect(try await remote.lookup(clientID: "one") == nil)
        if mode == "cancel" {
            await service.transfers.cancel(.init(direction: .upload, clientID: "one"))
        } else if mode == "restart" {
            await service.stop()
        }
        try await drain.value
        let page = try await service.repository.page("peer")
        let id = try #require(page.messages.first?.id)
        let first = try await db.pool.read { db in
            try String.fetchOne(db, sql: "SELECT remote_media_id FROM media_resource WHERE local_path=?",
                                arguments: [initial[0]])
        }
        let saved = try #require(first)
        let active: ChatService
        let backend: MockRemoteIMProvider
        if mode == "restart" {
            try db.pool.close()
            backend = try MockRemoteIMProvider(account: "me", root: server)
            let reopened = try ChatDatabase(account: "me", root: sender)
            active = ChatService(database: reopened, provider: backend)
            try await active.start(reclaimMedia: true)
        } else {
            active = service
            backend = remote
            if mode == "changed" {
                let file = ChatMediaStorage(database: db).root.appendingPathComponent(initial[0])
                try Data([3, 2, 1]).write(to: file)
                try await service.drain()
                #expect(try await remote.lookup(clientID: "one") == nil)
                #expect(await gate.attempts == initial)
                try Data([1, 2, 3]).write(to: file)
            }
            if mode == "offline" { try await service.drain() }
            else { try await service.retry(id, in: "peer") }
            #expect(await gate.attempts == initial + [initial[1]])
        }
        let message = try #require(try await backend.lookup(clientID: "one"))
        #expect(message.request.remoteResources?[initial[0]] == saved)
        #expect(try await backend.changes(after: nil, limit: 10).messages.count == 1)
        #expect(try await active.repository.page("peer").messages.map(\.id) == [id])
        await active.stop()
        try await active.repository.database.verifyRecoveryIntegrity()
        try active.repository.database.pool.close()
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

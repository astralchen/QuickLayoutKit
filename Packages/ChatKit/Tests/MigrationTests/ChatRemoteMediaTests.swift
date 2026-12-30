@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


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

    private func livePhoto() throws -> ChatCore.Attachment {
        let bundle = try #require(Bundle.module.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
        let item = MediaItem(assetIdentifier: nil, originalFileURL: bundle.appendingPathComponent("live-photo.jpg"),
                             thumbnailFileURL: bundle.appendingPathComponent("History/preview-image-01.jpg"),
                             pixelSize: CGSize(width: 480, height: 640), kind: .image,
                             livePhotoVideoURL: bundle.appendingPathComponent("live-photo.mov"))
        return .mediaGroup(.init(items: [item]))
    }

    private func enqueue(_ attachment: ChatCore.Attachment, service: ChatService, client: String = "one") async throws {
        let storage = ChatMediaStorage(database: service.repository.database)
        try await storage.prepare([.attachment(attachment)]) { bodies in
            try await service.repository.enqueue(bodies, to: "peer", lastClientID: client)
        }
    }

    private func document(_ root: URL) throws -> ChatCore.Attachment {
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

    @Test(arguments: ["offline", "cancel", "restart", "changed", "expired"])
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
            if mode == "expired" {
                try await remote.expire(remoteID: saved)
                try await service.drain()
                #expect(await gate.attempts == initial + initial)
            } else {
                if mode == "offline" { try await service.drain() }
                else { try await service.retry(id, in: "peer") }
                #expect(await gate.attempts == initial + [initial[1]])
            }
        }
        let message = try #require(try await backend.lookup(clientID: "one"))
        #expect(message.request.remoteResources?[initial[0]] == saved)
        #expect(try await backend.changes(after: nil, limit: 10).messages.count == 1)
        #expect(try await active.repository.page("peer").messages.map(\.id) == [id])
        await active.stop()
        try await active.repository.database.verifyRecoveryIntegrity()
        try active.repository.database.pool.close()
    }

    /// 远端过期不删除已落盘的原件，另一客户端补拉失败时也不消耗检查点。
    @Test func expirationAndAccountIsolation() async throws {
        try await withClient { root, db, remote, service async throws in
            try await enqueue(livePhoto(), service: service)
            try await service.drain()
            let sent = try #require(try await remote.lookup(clientID: "one"))
            let resources = try #require(sent.request.remoteResources)
            let key = try #require(resources.keys.first { $0.hasSuffix(".mov") })
            let token = try #require(URL(string: key))
            let movie = try ChatMediaStorage(database: db).resolve(token)
            let id = try #require(resources[key])
            let server = root.appendingPathComponent("server")
            let other = try MockRemoteIMProvider(account: "other", root: server)
            await other.connect()
            #expect(try await other.lookup(clientID: "one") == nil)
            let target = root.appendingPathComponent("foreign.mov")
            await #expect(throws: IMFailure.invalidContent) { try await other.download(remoteID: id, to: target) }
            #expect(!FileManager.default.fileExists(atPath: target.path))
            let secondCopy = root.appendingPathComponent("other").appendingPathComponent(key)
            try FileManager.default.createDirectory(at: secondCopy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: movie, to: secondCopy)
            let otherID = try await other.upload(file: secondCopy, resourceID: key)
            #expect(otherID != id)
            await #expect(throws: IMFailure.invalidContent) { try await other.expire(remoteID: id) }
            try await remote.expire(remoteID: id)
            await #expect(throws: IMMediaFailure.expired) { try await remote.download(remoteID: id, to: target) }
            #expect(try await other.fingerprint(remoteID: otherID) == IMMediaFingerprint.read(movie))
            await other.disconnect()

            let provider = try MockRemoteIMProvider(account: "me", root: server)
            let client = try receiver(root, provider: provider)
            defer { try? client.repository.database.pool.close() }
            await provider.connect()
            await #expect(throws: IMMediaFailure.expired) { try await client.synchronize() }
            #expect(try await client.repository.messageCursor() == nil)
            #expect(try await client.repository.page("peer").messages.isEmpty)
            let fake = root.appendingPathComponent(key)
            try Data([9]).write(to: fake)
            await #expect(throws: IMFailure.identityConflict) { try await remote.upload(file: fake, resourceID: key) }
            await #expect(throws: IMMediaFailure.expired) { try await remote.fingerprint(remoteID: id) }
            #expect(try await remote.upload(file: movie, resourceID: key) == id)
            try await client.synchronize()
            let page = try await client.repository.page("peer")
            #expect(page.messages.count == 1)
            guard case .attachment(let received) = page.messages.first?.content else { throw IMFailure.invalidContent }
            let originals = try livePhoto().localFileURLs
            #expect(received.localFileURLs.count == 3)
            for (file, source) in zip(received.localFileURLs, originals) {
                #expect(try IMMediaFingerprint.read(file) == IMMediaFingerprint.read(source))
            }
            await client.stop()
            try await client.repository.database.verifyRecoveryIntegrity()
        }
    }

    @Test func reclaimsOnlyLastLocalReference() async throws {
        try await withClient { root, db, remote, service async throws in
            let storage = ChatMediaStorage(database: db)
            try await storage.prepare([.attachment(try document(root))]) { bodies in
                try await service.repository.enqueue(bodies + bodies, to: "peer", lastClientID: "shared")
            }
            try await service.drain()
            let page = try await service.repository.page("peer")
            try #require(page.messages.count == 2)
            guard case .attachment(let item) = page.messages[0].content else { throw IMFailure.invalidContent }
            let files = item.localFileURLs
            #expect(files.count == 2)
            let sent = try #require(try await remote.lookup(clientID: "shared"))
            let references = try #require(sent.request.remoteResources)
            await service.stop()
            try await service.repository.delete(in: "peer", localID: page.messages[0].id)
            try await storage.sweepBeforeOpening(db)
            #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
            try await service.repository.delete(in: "peer", localID: page.messages[1].id)
            try await storage.sweepBeforeOpening(db)
            #expect(files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
            let reopened = try MockRemoteIMProvider(account: "me", root: root.appendingPathComponent("server"))
            let resumed = ChatService(database: db, provider: reopened)
            try await resumed.start(reclaimMedia: true)
            #expect(try await resumed.repository.page("peer").messages.isEmpty)
            for id in references.values { _ = try await reopened.fingerprint(remoteID: id) }
            #expect(try FileManager.default.contentsOfDirectory(atPath: storage.root.path).isEmpty)
            await resumed.stop()
        }
    }

    /// 用包内素材跨两个客户端传输混合消息，按编辑顺序核对正文、配对关系和每份文件。
    @Test func mixedMessagesRoundTripWithBundledResources() async throws {
        try await withClient { root, db, _, service async throws in
            let bundle = try #require(Bundle.module.url(forResource: "AttachmentPreviewResources", withExtension: "bundle"))
            let image = bundle.appendingPathComponent("History/preview-image-01.jpg")
            let video = MediaItem(assetIdentifier: nil, originalFileURL: bundle.appendingPathComponent("preview-video-01.mp4"),
                                  thumbnailFileURL: image, pixelSize: CGSize(width: 640, height: 480),
                                  kind: .video(duration: 20.662))
            let voice = AudioAttachment(fileURL: bundle.appendingPathComponent("default-message.caf"),
                                        duration: 5.347, waveform: [0.5])
            let pdf = bundle.appendingPathComponent("preview-document-01.pdf")
            let size = try #require(try pdf.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            let file = FileAttachment(id: UUID(), fileURL: pdf, displayName: "附件.pdf",
                                      typeIdentifier: "com.adobe.pdf", byteCount: Int64(size))
            let contents: [MessageContent] = [.attachment(try livePhoto()), .userText("视频和语音"),
                                              .attachment(.mediaGroup(.init(items: [video]))),
                                              .attachment(.audio(voice)), .attachment(.file(file))]
            try await ChatMediaStorage(database: db).prepare(contents) { bodies in
                try await service.repository.enqueue(bodies, to: "peer", lastClientID: "mixed")
            }
            try await service.drain()
            let provider = try MockRemoteIMProvider(account: "me", root: root.appendingPathComponent("server"))
            let client = try receiver(root, provider: provider)
            defer { try? client.repository.database.pool.close() }
            try await client.start(reclaimMedia: true)
            try await client.synchronize()
            let page = try await client.repository.page("peer")
            #expect(page.messages.count == contents.count)
            for (message, original) in zip(page.messages, contents) {
                switch (message.content, original) {
                case (.userText(let received), .userText(let expected)):
                    #expect(received == expected)
                case (.attachment(let received), .attachment(let expected)):
                    #expect(received.localFileURLs.count == expected.localFileURLs.count)
                    let normalized = received.mappingDraftFiles { _ in image }
                    #expect(normalized == expected.mappingDraftFiles { _ in image })
                    for (copy, source) in zip(received.localFileURLs, expected.localFileURLs) {
                        #expect(copy.path != source.path)
                        #expect(try IMMediaFingerprint.read(copy) == IMMediaFingerprint.read(source))
                    }
                default: Issue.record("混合消息顺序或类型有误")
                }
            }
            await client.stop()
            try await client.repository.database.verifyRecoveryIntegrity()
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
                                        body: try IMAttachmentCodec.encode(.file(fileBody)), time: 1)
            await #expect(throws: IMFailure.invalidContent) { try await remote.send(request) }
            var wrong = request
            wrong.remoteResources = [key: value + "-other"]
            await #expect(throws: IMFailure.identityConflict) { try await remote.send(wrong) }
            #expect(try await remote.lookup(clientID: "bad") == nil)
        }
    }
}

extension ChatRemoteMediaTests {
    /// 清空时只到达下一条文本。补拉前面的文件时，不能把已清空的原件和缩略图重新下载到本机。
    @Test func clearedGapSkipsMediaDownload() async throws {
        try await withClient { root, _, remote, service async throws in
            try await enqueue(document(root), service: service)
            try await service.repository.enqueue([.text("后续")], to: "peer", lastClientID: "later")
            try await service.drain()
            let confirmed = try await remote.lookup(clientID: "later")
            let later = try #require(confirmed)
            #expect(later.sequence == 2)
            let provider = try MockRemoteIMProvider(account: "me", root: root.appendingPathComponent("server"))
            let client = try receiver(root, provider: provider)
            let db = client.repository.database
            defer { try? db.pool.close() }
            try await client.repository.merge([later])
            try await client.repository.delete(in: "peer")
            try await client.start()
            #expect(try await client.repository.page("peer").messages.isEmpty)
            #expect(try await client.repository.receiptCursor() != nil)
            let folder = ChatMediaStorage(database: db).root
            if FileManager.default.fileExists(atPath: folder.path) {
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
            }
            await client.stop()
        }
    }
}

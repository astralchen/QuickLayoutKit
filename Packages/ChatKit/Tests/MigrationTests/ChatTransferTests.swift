@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


/// 只使用独立目录和内存队列。远端文件名与本机已有文件冲突，用来验证下载不会覆盖本地内容。
private actor DownloadProvider: IMProvider, IMMediaTransport {
    nonisolated let capabilities: IMCapabilities = []
    nonisolated let events: AsyncStream<IMEvent>
    nonisolated let output: AsyncStream<IMEvent>.Continuation
    private var item: IMEnvelope?
    private(set) var downloads = [String]()
    private var pause: Bool

    init(pause: Bool) {
        self.pause = pause
        (events, output) = AsyncStream.makeStream(of: IMEvent.self)
    }

    func connect() {}
    func disconnect() {}
    func send(_ request: IMSendRequest) throws -> IMEnvelope { throw IMFailure.unsupported }
    func lookup(clientID: String) throws -> IMEnvelope? { throw IMFailure.unsupported }
    func upload(file: URL, resourceID: String) throws -> String { throw IMFailure.unsupported }
    func provide(_ value: IMEnvelope) { item = value }
    func changes(after cursor: String?, limit: Int) -> IMBatch {
        guard let item, cursor == nil else { return .init(messages: [], cursor: cursor) }
        return .init(messages: [item, item], cursor: "next")
    }

    func download(remoteID: String, to destination: URL) async throws {
        downloads.append(remoteID)
        try Data([1, 2, 3]).write(to: destination)
        if downloads.count == 2 {
            if pause { try await Task.sleep(for: .seconds(30)) }
            else { throw IMFailure.offline }
        }
    }
}

struct ChatTransferTests {
    private func envelope(_ name: URL, remote: String = "original") throws -> IMEnvelope {
        let thumbnail = try #require(URL(string: UUID().uuidString + ".jpg"))
        let file = FileAttachment(id: UUID(), fileURL: name, displayName: "示例.pdf",
                                  typeIdentifier: "com.adobe.pdf", byteCount: 3, thumbnailURL: thumbnail)
        let body = try IMAttachmentCodec.encode(.file(file))
        let request = IMSendRequest(conversation: "a", sender: "a", clientID: "received", body: body, time: 2,
                                    remoteResources: [name.lastPathComponent: remote, thumbnail.lastPathComponent: "thumb"])
        return .init(request: request, serverID: "server", sequence: nil, time: 2)
    }

    /// 下载第二个文件时取消或断网。第一次不推进游标，重试只拉取未完成资源，重复推送不增加未读。
    @Test(arguments: [true, false]) func resumeDownload(cancel: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let storage = ChatMediaStorage(database: db)
        try FileManager.default.createDirectory(at: storage.root, withIntermediateDirectories: true)
        let name = try #require(URL(string: UUID().uuidString + ".pdf"))
        let existing = try storage.resolve(name)
        try Data([9]).write(to: existing)
        let provider = DownloadProvider(pause: cancel)
        let service = ChatService(database: db, provider: provider)
        let updates = await service.transfers.updates()
        try await service.start()
        #expect(service.capabilities == [.mediaTransfer])
        let item = try envelope(name)
        await provider.provide(item)
        let sync = Task { try await service.synchronize() }
        if cancel {
            for _ in 0..<300 where await provider.downloads.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
            await service.transfers.cancel(.init(direction: .download, clientID: "received"))
        }
        do {
            try await sync.value
            Issue.record("下载中断不能推进同步游标")
        } catch is CancellationError { #expect(cancel) }
        catch IMFailure.offline { #expect(!cancel) }
        let cursor = try await db.pool.read { try String.fetchOne($0, sql: "SELECT cursor FROM sync_checkpoint WHERE biz_key='message'") }
        #expect(cursor == nil)
        #expect(await service.syncState == .failed)
        let files = try FileManager.default.contentsOfDirectory(atPath: storage.root.path)
        #expect(!files.contains { $0.hasSuffix(".part") })
        let before = try await service.repository.page("a")
        #expect(before.messages.isEmpty)

        try await service.synchronize()
        provider.output.yield(.message(item))
        provider.output.yield(.typing(conversation: "a", active: true))
        for _ in 0..<300 where await service.typing.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await service.typing == ["a"])
        #expect(await provider.downloads == ["original", "thumb", "thumb"])
        let page = try await service.repository.page("a")
        try #require(page.messages.count == 1)
        guard case .attachment(.file(let value)) = page.messages[0].content else { throw IMFailure.invalidContent }
        #expect(try Data(contentsOf: value.fileURL) == Data([1, 2, 3]))
        #expect(try Data(contentsOf: existing) == Data([9]))
        let rows = try await db.pool.read { try service.repository.loadInbox($0) }
        #expect(rows.first?.unread == 1 && rows.first?.last == page.messages.first)
        let next = try await db.pool.read { try String.fetchOne($0, sql: "SELECT cursor FROM sync_checkpoint WHERE biz_key='message'") }
        #expect(next == "next")
        #expect(await service.syncState == .idle)
        let identities = try await db.pool.read { db in
            try String.fetchAll(db, sql: "SELECT remote_media_id FROM media_resource WHERE download_status=2 ORDER BY remote_media_id")
        }
        #expect(identities == ["original", "thumb"])
        await service.stop()
        var events: [ChatMediaTransfers.Update] = []
        for await event in updates { events.append(event) }
        #expect(events.contains { $0.completed == 1 && $0.state == (cancel ? .cancelled : .failed) })
        #expect(events.last?.state == .completed && events.last?.completed == 2)
    }

    /// 过期事件必须打断实时收件中的下载，不能等慢请求完成后再结束会话。
    @Test func expirationDuringLiveDownload() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = DownloadProvider(pause: true)
        let service = ChatService(database: db, provider: provider)
        try await service.start()
        let name = try #require(URL(string: UUID().uuidString + ".pdf"))
        provider.output.yield(.message(try envelope(name)))
        for _ in 0..<300 where await provider.downloads.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(await provider.downloads.count == 2)
        provider.output.yield(.authorizationExpired)
        for _ in 0..<300 where await service.connection != .expired { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await service.connection == .expired)
        await service.stop()
        let page = try await service.repository.page("a")
        #expect(page.messages.isEmpty)
    }

    /// 连接变化广播给所有窗口，授权过期后必须结束旧订阅。非法远端标识不能传入适配器。
    @Test func connectionAndInvalidReference() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let provider = DownloadProvider(pause: false)
        let service = ChatService(database: db, provider: provider)
        let first = await service.connectionUpdates()
        try await service.start()
        let second = await service.connectionUpdates()
        await service.disconnect()
        try await service.reconnect()
        let name = try #require(URL(string: UUID().uuidString + ".pdf"))
        await provider.provide(try envelope(name, remote: "file:///tmp/private"))
        do {
            try await service.synchronize()
            Issue.record("不能接收沙盒路径")
        } catch IMFailure.invalidContent {}
        #expect(await provider.downloads.isEmpty)
        provider.output.yield(.authorizationExpired)
        for _ in 0..<300 where await service.connection != .expired { try await Task.sleep(for: .milliseconds(10)) }
        await service.stop()
        var states: [ChatService.Connection] = []
        for await state in first { states.append(state) }
        #expect(states == [.offline, .connecting, .online, .offline, .connecting, .online, .expired])
        var later: [ChatService.Connection] = []
        for await state in second { later.append(state) }
        #expect(later == Array(states.dropFirst(2)))
    }
}

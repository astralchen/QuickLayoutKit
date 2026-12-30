import ChatCore
import ChatMock
@testable import ChatRuntime
import ChatStorage
import Darwin
import Foundation
import GRDB
import Testing

/// 只使用本次生成的隔离目录。保留旧会话引用，避免把对象析构误当成显式关库。
@MainActor
@Suite(.serialized)
struct AccountClosureTests {
    private let backend = LocalChatMock.backend(autoReply: false)

    @Test(arguments: [true, false])
    func emptyRestorePreservesDraftMedia(marked: Bool) async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let session = ChatSession(account: "alice", root: root, backend: backend)
        try await session.ready()
        let file = root.appendingPathComponent("录音.m4a")
        let bytes = Data([1, 2, 3])
        try bytes.write(to: file)
        try await ChatDraftEditor(environment: session).save(.init(conversationID: "bob",
            audio: .init(fileURL: file, duration: 1, waveform: []))).value
        await session.close()

        let dir = ChatDatabase.directory(for: "alice", root: root)
        let marker = dir.appendingPathComponent(".nfc-" + dir.lastPathComponent)
        try #require(files.fileExists(atPath: marker.path))
        if !marked { try files.removeItem(at: marker) }
        let media = try #require(try files.contentsOfDirectory(at: dir.appendingPathComponent("Media"),
            includingPropertiesForKeys: nil).first)
        try #require(try Data(contentsOf: media) == bytes)
        let log = dir.appendingPathComponent("mock.db")
        let originalLog = try Data(contentsOf: log)
        // 模拟不完整恢复。生成合法 SQLite 文件头，但没有任何业务表。
        let folder = dir.appendingPathComponent("Database")
        try files.moveItem(at: folder, to: root.appendingPathComponent("原主库备份"))
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        let main = folder.appendingPathComponent("main.db")
        let empty = try DatabaseQueue(path: main.path)
        try await empty.writeWithoutTransaction { try $0.execute(sql: "VACUUM") }
        try empty.close()
        let before = try Data(contentsOf: main)
        try #require(before.count >= 100)
        do {
            let client = try await ChatClient.open(account: "alice", root: root, backend: backend)
            await client.close()
            Issue.record("已有账号不能用空库覆盖恢复现场")
        } catch ChatClientError.storage {}
        #expect((try? Data(contentsOf: media)) == bytes)
        #expect(try Data(contentsOf: main) == before)
        #expect(try Data(contentsOf: log) == originalLog)
    }

    @Test(arguments: [false, true])
    func closeFromSettingsCallback(rejected: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let session = ChatSession(account: "alice", root: root, backend: backend, contacts: ["bob"], visible: ["bob"])
        try await session.ready()
        var callbacks: [Bool] = []
        var closed = false
        let first = session.enqueueSettings(for: "bob", after: nil, deletionRevision: rejected ? 1 : 0,
            preferences: .init(alias: "新名字"), unread: nil, createdPhoto: false) { _, failed in
            callbacks.append(failed)
            await session.close()
            closed = true
        }
        // 回调返回前已经接受的下一笔窗口编辑，也必须随关库一起落盘。
        let second = session.enqueueSettings(for: "bob", after: first.task, deletionRevision: 0,
            preferences: .init(pinned: true), unread: nil, createdPhoto: false) { _, failed in
            callbacks.append(failed)
        }
        session.trackDisconnectedWrites([second.task])
        // 若发生循环等待，应报告失败，不让整个测试进程一直等待旧任务。
        for _ in 0..<150 {
            if closed && callbacks.count == 2 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        try #require(closed && callbacks.count == 2)
        defer { try? FileManager.default.removeItem(at: root) }
        await second.task.value
        #expect(callbacks == [rejected, false])
        let next = ChatSession(account: "alice", root: root, backend: backend)
        let row = try #require(try await next.inboxRow("bob"))
        await next.close()
        #expect(row.preferences.alias == (rejected ? "" : "新名字"))
        #expect(row.preferences.pinned)
    }

    // 按文件身份核对，避免模拟器沙盒路径别名和其他测试账号干扰。
    private func isOpen(_ file: URL) throws -> Bool {
        var target = stat()
        try #require(stat(file.path, &target) == 0)
        for fd in 0..<getdtablesize() {
            var info = stat()
            if fstat(fd, &info) == 0, info.st_dev == target.st_dev, info.st_ino == target.st_ino { return true }
        }
        return false
    }

    @Test func finalCloseReleasesLogAndReconnectKeepsIt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let session = ChatSession(account: "alice", root: root, backend: backend)
        let service = try await session.service.value
        let log = ChatDatabase.directory(for: "alice", root: root).appendingPathComponent("mock.db")
        let request = IMSendRequest(conversation: "bob", sender: "alice", clientID: UUID().uuidString,
                                    body: .text("重连对照"), time: 1)
        let message = try await service.provider.send(request)
        try #require(try isOpen(log))
        await service.disconnect()
        try await service.reconnect()
        #expect(try await service.provider.lookup(clientID: request.clientID) == message)
        await session.close()
        try withExtendedLifetime(session) { try #require(try !isOpen(log)) }
        defer { try? FileManager.default.removeItem(at: root) }
        let next = ChatSession(account: "alice", root: root, backend: backend)
        let reopened = try await next.service.value
        #expect(try await reopened.provider.lookup(clientID: request.clientID) == message)
        await next.close()
        #expect(try !isOpen(log))
    }
}

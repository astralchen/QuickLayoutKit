@testable import ChatCore
@testable import ChatRuntime
@testable import ChatStorage
import Foundation
import GRDB
import Testing
@testable import Demo

@MainActor
struct ChatBootstrapTests {
    /// 旧开发目录中即使有同名账号、草稿和无法打开的数据库，正式入口也只读写自己的新目录。
    @Test func startsFreshAndKeepsNewEdits() async throws {
        guard #available(iOS 26, *) else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let old = ChatDatabase.directory(for: "local-demo", root: root.appendingPathComponent("Chat/Accounts"))
            .appendingPathComponent("Database")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let oldFile = old.appendingPathComponent("main.db")
        try Data([1, 2]).write(to: oldFile)
        let id = ChatContact.alex.rawValue
        let first = ChatSession.localDemo(support: root)
        let service = try await first.service.value
        let repo = service.repository
        #expect(repo.database.directory != old.deletingLastPathComponent())
        #expect(try await repo.page(id).messages.count == 38)
        try await repo.delete(in: id)
        let draft = ChatDraftSnapshot(conversationID: id, segments: [.text("新草稿")])
        let store = ChatDraftRepository(database: repo.database)
        let (_, revision) = try await store.load(id, into: root)
        _ = try await store.save(draft, expected: revision)
        await first.close(after: [])

        let second = ChatSession.localDemo(support: root)
        let reopened = try await second.service.value.repository
        #expect(try await reopened.page(id).messages.isEmpty)
        let restored = try await ChatDraftRepository(database: reopened.database).load(id, into: root)
        #expect(restored.0.snapshot?.segments == draft.segments)
        #expect(try Data(contentsOf: oldFile) == Data([1, 2]))
        await second.close(after: [])
    }

    /// 损坏的正式库应让开库失败，不自动抹掉文件或退回示例会话。
    @Test func damagedLocalFileRemainsIntact() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = ChatDatabase.directory(for: "local-demo", root: root.appendingPathComponent("Chat/Local"))
            .appendingPathComponent("Database")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("main.db")
        let invalid = Data(repeating: 42, count: 4096)
        try invalid.write(to: url)
        let environment = ChatSession.localDemo(support: root)
        await #expect(throws: DatabaseError.self) { try await environment.service.value }
        #expect(try Data(contentsOf: url) == invalid)
        await environment.close(after: [])
    }
}

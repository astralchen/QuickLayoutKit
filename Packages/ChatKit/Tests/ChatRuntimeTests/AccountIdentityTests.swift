import ChatMock
import ChatRuntime
import ChatStorage
import Foundation
import GRDB
import Testing

/// 只用临时根目录。通过存储层按旧字节写入真实 v5 样本，避免新版客户端先校验输入。
@Suite(.serialized)
struct AccountIdentityTests {
    private let composed = "\u{00E9}"
    private let decomposed = "e\u{0301}"

    private func open(_ account: String, in root: URL) async throws -> ChatClient {
        try await ChatClient.open(account: account, root: root, backend: LocalChatMock.backend(autoReply: false))
    }

    private func seed(_ account: String, in root: URL) async throws -> String {
        let database = try ChatDatabase(account: account, root: root)
        defer { try? database.pool.close() }
        let repository = ChatMessageRepository(database: database)
        let ids = try await repository.enqueue([.text("历史")], to: "peer")
        return try #require(ids.first)
    }

    private func firstPage(_ client: ChatClient) async throws -> [ChatMessageSnapshot] {
        var frames = try await client.messages(in: "peer").makeAsyncIterator()
        let page = try await frames.next()
        return try #require(page)
    }

    @Test func newAccountRequiresCanonicalKey() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(composed == decomposed)
        await #expect(throws: ChatClientError.invalidInput) { try await open(decomposed, in: root) }
        #expect(!FileManager.default.fileExists(atPath: ChatDatabase.directory(for: decomposed, root: root).path))
        let first = try await open(composed, in: root)
        let id = try await first.send(text: "原记录", to: "peer")
        await #expect(throws: ChatClientError.accountInUse) { try await open(composed, in: root) }
        await #expect(throws: ChatClientError.invalidInput) { try await open(decomposed, in: root) }
        let other = try await open("B", in: root)
        #expect(try await firstPage(other).isEmpty)
        await other.close()
        await first.close()
        let back = try await open(composed, in: root)
        #expect(try await firstPage(back).map(\.id) == [id])
        await back.close()
    }

    @Test func legacyKeepsItsExactSpelling() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        // 混排形式既不是完整 NFC，也不是完整 NFD。
        let legacy = composed + decomposed
        let canonical = composed + composed
        let id = try await seed(legacy, in: root)
        await #expect(throws: ChatClientError.storage) { try await open(canonical, in: root) }
        #expect(!FileManager.default.fileExists(atPath: ChatDatabase.directory(for: canonical, root: root).path))
        let client = try await open(legacy, in: root)
        #expect(try await firstPage(client).map(\.id) == [id])
        await #expect(throws: ChatClientError.accountInUse) { try await open(legacy, in: root) }
        await client.close()
    }

    @Test func conflictingDirectoriesStayUntouched() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let keys = [composed, decomposed]
        for key in keys { _ = try await seed(key, in: root) }
        let files = keys.map { ChatDatabase.directory(for: $0, root: root).appendingPathComponent("Database/main.db") }
        let before = try files.map { try Data(contentsOf: $0) }
        for key in keys {
            await #expect(throws: ChatClientError.storage) { try await open(key, in: root) }
            let folder = ChatDatabase.directory(for: key, root: root)
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("mock.db").path))
        }
        #expect(try files.map { try Data(contentsOf: $0) } == before)
    }

    @Test func verifiedAccountsDoNotDependOnOtherDatabases() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = try await open("A", in: root)
        await original.close()
        let file = ChatDatabase.directory(for: "A", root: root).appendingPathComponent("Database/main.db")
        // 在隔离样本中模拟已核实账号的文件损坏。打开 B 不应读写 A 的数据库。
        let broken = Data("损坏样本".utf8)
        try broken.write(to: file)
        let other = try await open("B", in: root)
        #expect(try await firstPage(other).isEmpty)
        await other.close()
        await #expect(throws: ChatClientError.storage) { try await open("A", in: root) }
        #expect(try Data(contentsOf: file) == broken)
        try FileManager.default.moveItem(at: file, to: root.appendingPathComponent("damaged.db"))
        await #expect(throws: ChatClientError.storage) { try await open("A", in: root) }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func truncatedLegacyFileIsNotBootstrapped() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = ChatDatabase.directory(for: "A", root: root)
        let folder = directory.appendingPathComponent("Database")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("main.db")
        let broken = Data("旧文件".utf8)
        try broken.write(to: file)
        await #expect(throws: ChatClientError.storage) { try await open("A", in: root) }
        #expect(try Data(contentsOf: file) == broken)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("mock.db").path))
    }

    @Test func equivalentButWrongOwnerIsRejected() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await seed(decomposed, in: root)
        let folder = ChatDatabase.directory(for: composed, root: root)
        try FileManager.default.moveItem(at: ChatDatabase.directory(for: decomposed, root: root), to: folder)
        await #expect(throws: ChatClientError.storage) { try await open(composed, in: root) }
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("mock.db").path))
    }
}

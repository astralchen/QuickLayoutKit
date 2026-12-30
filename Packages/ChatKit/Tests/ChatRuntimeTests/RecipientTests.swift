import ChatMock
import ChatRuntime
import ChatStorage
import Foundation
import GRDB
import Testing

/// 无效输入必须在进入仓储前被拒绝。关库后检查持久化结果，避免把没有显示误判成没有写入。
@Test(.timeLimit(.minutes(1)))
func invalidRecipientDoesNotEnqueue() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let account = "\u{00E9}"
    let backend = LocalChatMock.backend(autoReply: false)
    let client = try await ChatClient.open(account: account, root: root, backend: backend)
    for recipient in [account, "e\u{0301}", " \n", ""] {
        await #expect(throws: ChatClientError.invalidInput) { try await client.messages(in: recipient) }
        await #expect(throws: ChatClientError.invalidInput) { try await client.send(text: "无效", to: recipient) }
    }
    await #expect(throws: ChatClientError.invalidInput) { try await client.send(text: " \n", to: "peer") }
    await #expect(throws: ChatClientError.invalidInput) { try await client.messages(in: "peer", limit: 10_001) }
    await client.close()
    await #expect(throws: ChatClientError.closed) { try await client.send(text: "关闭后", to: account) }
    await #expect(throws: ChatClientError.closed) { try await client.messages(in: account) }

    var config = Configuration()
    config.readonly = true
    let directory = ChatDatabase.directory(for: account, root: root)
    let queue = try DatabaseQueue(path: directory.appendingPathComponent("Database/main.db").path, configuration: config)
    let counts = try await queue.read { db in
        try [
            Int.fetchOne(db, sql: "SELECT COUNT(*) FROM conversation"),
            Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message"),
            Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pending_job WHERE job_type = 1")
        ]
    }
    #expect(counts == [0, 0, 0])
}

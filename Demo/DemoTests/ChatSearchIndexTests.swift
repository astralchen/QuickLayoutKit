import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatSearchIndexTests {
    /// 旧派生库补齐会话映射后必须继续处理升级前排队的新增、删除，不能让其他会话占用结果名额。
    @Test(arguments: [false, true])
    func upgradeKeepsPendingChangesAndConversationRanking(afterDowngrade: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("同词"), .text("同词")], to: "a")
        try await repo.enqueue([.text("同词")], to: "b")
        let original = try await repo.page("a").messages
        let path = db.directory.appendingPathComponent("Database/search.db").path
        try #require(original.count == 2)
        do {
            let index = ChatSearchIndex(database: db)
            let hits = try await index.matching("同词", conversation: "a")
            #expect(hits == original.reversed().map { Int64($0.id) })
        }
        // 原始 v1 只有全文表，降级运行过的 v1 还可能保留已过期的会话映射。
        try await DatabaseQueue(path: path).write { db in
            if afterDowngrade {
                try db.execute(sql: "UPDATE message_scope SET conversation_id='过期'")
            } else {
                try db.execute(sql: "DROP TABLE message_scope")
            }
            try db.execute(sql: "PRAGMA user_version=1")
        }
        try await repo.delete(in: "a", localID: original[0].id)
        try await repo.enqueue([.text("同词")], to: "b")
        let upgraded = ChatSearchIndex(database: db)
        let a = try await upgraded.matching("同词", conversation: "a", limit: 1)
        let b = try await upgraded.matching("同词", conversation: "b")
        #expect(a == [Int64(original[1].id)])
        #expect(b.count == 2)
        let rows = try await DatabaseQueue(path: path).read { db in
            try Int64.fetchSet(db, sql: "SELECT local_id FROM message_scope")
        }
        #expect(rows == Set(a + b))
    }

    /// 模拟上次全量扫描尚未完成时退出。再次打开应丢弃半成品，并保留正常的发送任务。
    @Test func unfinishedRebuildRestartsWithoutConsumingSendJobs() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("重新扫描")], to: "a")
        let path = db.directory.appendingPathComponent("Database/search.db").path
        try await DatabaseQueue(path: path).write { db in
            try db.execute(sql: ChatSchema.search)
            try db.execute(sql: "CREATE TABLE message_scope(local_id INTEGER PRIMARY KEY)")
        }
        let index = ChatSearchIndex(database: db)
        let hits = try await index.matching("扫描", conversation: "a")
        #expect(hits.count == 1)
        let jobs = try await db.pool.read { try Int.fetchAll($0, sql: "SELECT job_type FROM pending_job") }
        #expect(jobs == [1])
    }

    /// 首次建库、增量更新、清空和删除派生库后重开，命中行必须始终属于当前会话。
    @Test func chineseSearchAndContextSurviveRebuild() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("之前"), .text("今天下雨了"), .text("之后")], to: "a")
        try await repo.enqueue([.text("下雨")], to: "b")
        let page = try await repo.page("a")
        let target = Int64(page.messages[1].id)
        do {
            let index = ChatSearchIndex(database: db)
            let results = try await index.matching("下雨", conversation: "a")
            #expect(results == [target])
            let context = try await repo.context(target, in: "a", radius: 1)
            #expect(context == page.messages)
            try await repo.enqueue([.rich(.init(runs: [.init("明天下雨", style: .bold)]))], to: "a")
            let updated = try await index.matching("下雨", conversation: "a")
            #expect(updated.count == 2)
            try await repo.delete(in: "a", localID: Int(target))
            let remaining = try await index.matching("下雨", conversation: "a")
            #expect(remaining.count == 1)
            #expect(!remaining.contains(target))
            let removed = try await repo.context(target, in: "a")
            #expect(removed.isEmpty)
        }
        try FileManager.default.removeItem(at: db.directory.appendingPathComponent("Database/search.db"))
        let rebuilt = ChatSearchIndex(database: db)
        let hits = try await rebuilt.matching("明天", conversation: "a")
        #expect(hits.count == 1)
        try await repo.delete(in: "a")
        let empty = try await rebuilt.matching("下雨", conversation: "a")
        #expect(empty.isEmpty)
        let other = try await rebuilt.matching("下雨", conversation: "b")
        #expect(other.count == 1)
    }

    /// 语音转写独立更新索引，文件反查同时校验当前账号磁盘上的实际资源。
    @Test func transcriptLinksFilenamesAndResourceLookup() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        let index = ChatSearchIndex(database: db)
        let source = root.appendingPathComponent("voice.m4a")
        try Data([1, 2, 3]).write(to: source)
        let audio = AudioAttachment(fileURL: source, duration: 1, waveform: [0.2])
        let url = try #require(URL(string: "https://example.com/guide"))
        try await ChatMediaStorage(database: db).prepare([
            .attachment(.audio(audio)), .attachment(.link(.init(url: url, title: "示例网站"))),
            .attachment(.file(.init(id: UUID(), fileURL: source, displayName: "录音附件.m4a",
                                    typeIdentifier: "public.audio", byteCount: 3)))
        ]) { bodies in
            try await repo.enqueue(bodies, to: "a")
        }
        let page = try await repo.page("a")
        for query in ["示例", "example", "录音"] {
            let hits = try await index.matching(query, conversation: "a")
            #expect(hits.count == 1)
        }
        let first = try #require(page.messages.first)
        try await repo.transcribe(first.id, conversation: "a", attachmentID: audio.id, text: "下午开会")
        let hit = try await index.matching("开会", conversation: "a")
        #expect(hit == [Int64(first.id)])
        guard case .attachment(.audio(let stored)) = first.content else { Issue.record("未读到录音"); return }
        let name = stored.fileURL.lastPathComponent
        let resources = try await index.resources(at: name)
        #expect(resources == [name])
        try FileManager.default.removeItem(at: stored.fileURL)
        let missing = try await index.resources(at: name)
        #expect(missing.isEmpty)
    }
}

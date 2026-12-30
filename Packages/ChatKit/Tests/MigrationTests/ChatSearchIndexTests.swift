@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB
import Testing


struct ChatSearchIndexTests {
    /// 正常取消最后一批之后，仅移除一条全文记录，保留合法检查点与会话映射。
    @Test func missingCheckpointRow() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("first"), .text("second")], to: "a")
        let first = ChatSearchIndex(database: db)
        let task = first.prepareInBackground { progress in
            if case .building(through: 2, upperBound: 2) = progress { withUnsafeCurrentTask { $0?.cancel() } }
        }
        do { try await task.value; Issue.record("应在清除检查点前取消") } catch is CancellationError {}
        await first.close()
        let path = db.directory.appendingPathComponent("Database/search.db").path
        let queue = try DatabaseQueue(path: path)
        let cursor = try await queue.read { try Int.fetchOne($0, sql: "SELECT last_id FROM build_progress WHERE upper_id=2") }
        try #require(cursor == 2)
        try await queue.write { try $0.execute(sql: "DELETE FROM fts_message WHERE rowid=2") }
        let index = ChatSearchIndex(database: db)
        let hits = try await index.matching("second", conversation: "a")
        let version = try await queue.read { try Int.fetchOne($0, sql: "PRAGMA user_version") }
        #expect(version == 2)
        #expect(hits == [2])
        try await index.prepareInBackground(rebuild: true).value
        let repaired = try await index.matching("second", conversation: "a")
        #expect(repaired == [2])
        await index.close()
    }

    /// 模拟连接复用期间丢失增量、派生正文漂移，以及旧副本挤占唯一的返回名额。
    @Test(arguments: ["missing", "content", "scope", "duplicate", "trigger", "replacement", "job"])
    func damagedSearchState(damage: String) async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("original")], to: "a")
        try await repo.enqueue([.text("untouched")], to: "b")
        let index = ChatSearchIndex(database: db)
        try await index.prepareInBackground().value
        let path = db.directory.appendingPathComponent("Database/search.db").path
        let edited = ["trigger", "replacement", "job"].contains(damage)
        if edited {
            try await db.pool.write { db in
                if damage != "job" { try db.execute(sql: "DROP TRIGGER chat_search_text") }
                if damage == "replacement" {
                    try db.execute(sql: "CREATE TRIGGER chat_search_text AFTER UPDATE ON message_text BEGIN SELECT 1; END")
                }
                try db.execute(sql: "UPDATE message_text SET text='revised' WHERE text='original'")
                if damage == "job" { try db.execute(sql: "UPDATE pending_job SET payload_json='2' WHERE job_type=6") }
            }
        } else {
            try await DatabaseQueue(path: path).write { db in
                switch damage {
                case "missing": try db.execute(sql: "DELETE FROM fts_message WHERE rowid=1")
                case "content": try db.execute(sql: "UPDATE fts_message SET content='stale' WHERE rowid=1")
                case "scope": try db.execute(sql: "UPDATE message_scope SET conversation_id='b' WHERE local_id=1")
                default:
                    try db.execute(sql: """
                        INSERT INTO fts_message(rowid,message_id,conversation_id,content)
                        SELECT 99,message_id,conversation_id,content FROM fts_message WHERE rowid=1;
                        INSERT INTO message_scope VALUES(99,'a');
                        """)
                }
            }
        }
        let hits = try await index.matching(edited ? "revised" : "original", conversation: "a", limit: 1)
        #expect(hits == [1])
        let obsolete = try await index.matching(edited ? "original" : "stale", conversation: "a")
        #expect(obsolete.isEmpty)
        #expect(try await index.matching("untouched", conversation: "b") == [2])
        let jobs = try await db.pool.read { try Int.fetchAll($0, sql: "SELECT job_type FROM pending_job") }
        #expect(jobs == [1, 1])
        await index.close()
    }

    /// 预建、首次检索和同一批增量只能由一个消费者写入。等待中的请求不能在关库后重新打开连接。
    @Test func concurrentFirstSearchAndPreparation() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("共同关键词")], to: "a")
        try await repo.enqueue([.text("共同关键词")], to: "b")
        let index = ChatSearchIndex(database: db)
        let build = index.prepareInBackground()
        async let first = index.matching("关键词", conversation: "a")
        async let second = index.matching("关键词", conversation: "b")
        let results = try await (first, second, build.value)
        #expect(results.0 == [1])
        #expect(results.1 == [2])
        try await repo.delete(in: "a")
        async let refresh = index.matching("关键词", conversation: "a")
        async let retained = index.matching("关键词", conversation: "b")
        let updated = try await (refresh, retained)
        #expect(updated.0.isEmpty)
        #expect(updated.1 == [2])
        await index.close()
        await #expect(throws: CancellationError.self) {
            try await index.matching("关键词", conversation: "b")
        }
    }

    /// 保留同一个主库连接池，从后台预建切回前台检索。分别覆盖增量消费和触发器丢失后的重建。
    @Test(arguments: [false, true])
    func foregroundSearchAfterBackgroundBuild(rebuild: Bool) async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("旧关键词"), .text("保留")], to: "a")
        let initial = ChatSearchIndex(database: db)
        try await initial.prepareInBackground().value
        if rebuild { await initial.close() }
        try await db.pool.write { db in
            if rebuild { try db.execute(sql: "DROP TRIGGER chat_search_text") }
            try db.execute(sql: "UPDATE message_text SET text='新关键词' WHERE text='旧关键词'")
        }
        let index = rebuild ? ChatSearchIndex(database: db) : initial
        let hits = try await Task(priority: .userInitiated) {
            try await index.matching("新关键词", conversation: "a")
        }.value
        #expect(hits == [1])
        #expect(try await index.matching("旧关键词", conversation: "a").isEmpty)
        #expect(try await index.matching("保留", conversation: "a") == [2])
        await index.close()
    }

    /// 模拟停机期间派生表、进度或主库索引触发器缺失。修复时不能确认发送任务。
    @Test(arguments: ["trigger", "visibility", "scope", "fts", "progress", "content", "columns"])
    func recoverIncompleteIndex(damage: String) async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        // 按账号退出顺序释放索引和主库。重开时只依赖磁盘数据，不复用预建阶段的连接。
        do {
            let initial = try ChatDatabase(account: "me", root: root)
            let repo = ChatMessageRepository(database: initial)
            try await repo.enqueue([.text("旧内容"), .text("保留")], to: "a")
            if damage == "visibility" { try await repo.enqueue([.text("已移除")], to: "b") }
            let index = ChatSearchIndex(database: initial)
            try await index.prepareInBackground().value
            await index.close()
            try initial.pool.close()
        }
        let db = try ChatDatabase(account: "me", root: root)
        defer { try? db.pool.close() }
        let repo = ChatMessageRepository(database: db)
        let path = db.directory.appendingPathComponent("Database/search.db").path
        if damage == "trigger" {
            try await db.pool.write { try $0.execute(sql: "DROP TRIGGER chat_search_text") }
        } else if damage == "visibility" {
            try await db.pool.write { try $0.execute(sql: "DROP TRIGGER chat_search_visible") }
            try await repo.delete(in: "b")
        } else {
            try await DatabaseQueue(path: path).write { db in
                switch damage {
                case "scope": try db.execute(sql: "DROP TABLE message_scope")
                case "fts": try db.execute(sql: "DROP TABLE fts_message")
                case "content": try db.execute(sql: "UPDATE fts_message SET content='stale' WHERE rowid=2")
                case "columns": try db.execute(sql: "ALTER TABLE message_scope RENAME COLUMN conversation_id TO obsolete")
                default:
                    try db.execute(sql: """
                        PRAGMA user_version=0;
                        DELETE FROM message_scope;
                        DELETE FROM fts_message;
                        CREATE TABLE build_progress(upper_id INTEGER, last_id INTEGER);
                        INSERT INTO build_progress VALUES(2,3);
                        """)
                }
            }
        }
        try await db.pool.write { try $0.execute(sql: "UPDATE message_text SET text='修订' WHERE text='旧内容'") }
        let reopened = ChatSearchIndex(database: db)
        #expect(try await reopened.matching("旧内容", conversation: "a").isEmpty)
        #expect(try await reopened.matching("保留", conversation: "a") == [2])
        #expect(try await reopened.matching("修订", conversation: "a") == [1])
        try await db.pool.write { try $0.execute(sql: "UPDATE message_text SET text='再次更新' WHERE text='修订'") }
        #expect(try await reopened.matching("再次更新", conversation: "a") == [1])
        let jobs = try await db.pool.read { try Int.fetchAll($0, sql: "SELECT job_type FROM pending_job") }
        #expect(jobs == [1, 1])
        try await repo.delete(in: "a", removeConversation: true)
        try await reopened.prepareInBackground().value
        await reopened.close()
        let counts = try await DatabaseQueue(path: path).read { db in
            try [Int.fetchOne(db, sql: "SELECT count(*) FROM fts_message"),
                 Int.fetchOne(db, sql: "SELECT count(*) FROM message_scope")]
        }
        #expect(counts == [0, 0])
    }

    /// 不认识的派生库格式不能按缺表处理，更不能覆盖新版本数据。
    @Test func unknownIndexVersionIsPreserved() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let queue = try DatabaseQueue(path: db.directory.appendingPathComponent("Database/search.db").path)
        try await queue.write { try $0.execute(sql: "CREATE TABLE future(id INTEGER); PRAGMA user_version=99") }
        let index = ChatSearchIndex(database: db)
        await #expect(throws: ChatDatabase.Failure.unsupportedSchema) {
            try await index.prepareInBackground().value
        }
        await #expect(throws: ChatDatabase.Failure.unsupportedSchema) {
            try await index.prepareInBackground(rebuild: true).value
        }
        let preserved = try await queue.read { db in
            try db.tableExists("future") && Int.fetchOne(db, sql: "PRAGMA user_version") == 99
        }
        #expect(preserved)
    }

    /// 搜索定位时跳过已撤回的前后邻居，补齐半径，并再次核对目标的会话和可见性。
    @Test func contextSkipsRevokedNeighbors() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: db)
        try await repo.enqueue([.text("前"), .text("撤回"), .text("目标"), .text("撤回"), .text("后")], to: "a")
        let index = ChatSearchIndex(database: db)
        let target = try #require(try await index.matching("目标", conversation: "a").first)
        try await db.pool.write { try $0.execute(sql: "UPDATE message SET revoke_status=1 WHERE local_id IN (2,4)") }
        #expect(try await index.matching("撤回", conversation: "a").isEmpty)
        let context = try await repo.context(target, in: "a", radius: 1)
        #expect(context.map(\.id) == [1, 3, 5])
        #expect(try await repo.context(target, in: "b").isEmpty)
        #expect(try await repo.context(2, in: "a").isEmpty)
        await index.close()
    }

    /// 关闭后即使旧页面再次提交后台预建，也不能重新打开连接。
    @Test func closedIndexRejectsPreparation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ChatDatabase(account: "me", root: root)
        let index = ChatSearchIndex(database: database)
        try await index.prepareInBackground().value
        await index.close()
        do {
            try await index.prepareInBackground().value
            Issue.record("已关闭的索引不应重新打开")
        } catch is CancellationError {}
        try database.pool.close()
    }

    /// 在已有批次落盘后取消真实的构建任务。重开主库后，续建与并发收信共用触发器补齐增量。
    @Test func cancelDuringBuildThenReopenAndReceive() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = ChatDatabase.directory(for: "me", root: root).appendingPathComponent("Database/search.db").path
        do {
            let database = try ChatDatabase(account: "me", root: root)
            try await database.pool.write { db in
                try ChatMessageRepository.ensureConversation(db, account: "me", id: "a", time: 1)
                try db.execute(sql: """
                    WITH RECURSIVE series(n) AS (VALUES(1) UNION ALL SELECT n+1 FROM series WHERE n<30000)
                    INSERT INTO message(message_id,conversation_id,sender_id,msg_type,direction,send_status,
                                        local_time,seq,sort_bucket,sort_seq)
                    SELECT 'item-'||n,'a','a',1,2,2,n,n,0,n FROM series;
                    INSERT INTO message_text(message_id,text) SELECT message_id,'聊天记录' FROM message;
                    """)
                try ChatMessageRepository.refresh(db, conversation: "a")
            }
            let repo = ChatMessageRepository(database: database)
            try await repo.enqueue([.text("待发送")], to: "b")
            let index = ChatSearchIndex(database: database)
            let build = index.prepareInBackground { progress in
                if case .building(let through, let upper) = progress, through > 0, through < upper {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
            do {
                _ = try await build.value
                Issue.record("已取消的构建不应返回部分命中")
            } catch is CancellationError {}
            let partial = try await DatabaseQueue(path: path).read { db in
                try [Int.fetchOne(db, sql: "PRAGMA user_version"), Int.fetchOne(db, sql: "SELECT count(*) FROM message_scope")]
            }
            #expect(partial == [0, 2000])
            // 已扫过的消息也可能在暂停期间被修改。恢复后须重放增量，不能只扫描后半段。
            try await database.pool.write { db in
                try db.execute(sql: "UPDATE message_text SET text='已更正' WHERE message_id='item-1'")
            }
            try await repo.delete(in: "a", localID: 2)
            try await repo.delete(in: "a", localID: 29_999)
            await index.close()
            try database.pool.close()
        }

        let reopened = try ChatDatabase(account: "me", root: root)
        let repo = ChatMessageRepository(database: reopened)
        let index = ChatSearchIndex(database: reopened)
        let (events, output) = AsyncStream<ChatSearchIndex.Progress>.makeStream()
        let search = Task {
            defer { output.finish() }
            return try await index.matching("聊天", conversation: "a") { output.yield($0) }
        }
        var reports: [ChatSearchIndex.Progress] = []
        var received = false
        for await progress in events {
            reports.append(progress)
            guard !received, case .building(let through, _) = progress, through > 0 else { continue }
            let request = IMSendRequest(conversation: "a", sender: "a", clientID: "remote",
                                        body: .text("聊天记录"), time: 30_002)
            let item = IMEnvelope(request: request, serverID: "remote", sequence: 30_002, time: request.time)
            try await repo.merge([item, item])
            received = true
        }
        let hits = try await search.value
        let newest = try await repo.page("a", limit: 1)
        let last = try #require(newest.messages.first?.id)
        #expect(received && hits.count == 50 && hits.first == Int64(last))
        #expect(Set(hits).count == 50 && !hits.contains(29_999))
        #expect(reports.first == .building(through: 2_000, upperBound: 30_001))
        #expect(reports.suffix(2) == [.updating, .ready])
        let pending = try await reopened.pool.read { db in
            try Int.fetchAll(db, sql: "SELECT job_type FROM pending_job WHERE job_type IN (1,6)")
        }
        #expect(pending == [1])
        let warm = try await index.matching("聊天", conversation: "a")
        #expect(warm == hits)
        let corrected = try await index.matching("已更正", conversation: "a")
        #expect(corrected == [1])
        let deleted = try await DatabaseQueue(path: path).read { db in
            try Int.fetchOne(db, sql: "SELECT count(*) FROM message_scope WHERE local_id IN (2,29999)")
        }
        #expect(deleted == 0)
        await index.close()

        // 沿用同一个样本，模拟停机期间旧记录漂移，超出重开时的尾部抽查范围。
        try await DatabaseQueue(path: path).write { db in
            try db.execute(sql: "DELETE FROM fts_message WHERE rowid=1")
        }
        let repair = ChatSearchIndex(database: reopened)
        let (batches, reporter) = AsyncStream<ChatSearchIndex.Progress>.makeStream()
        let build = repair.prepareInBackground(rebuild: true) { reporter.yield($0) }
        let completion = Task {
            defer { reporter.finish() }
            try await build.value
        }
        var foreground: [Int64]?
        for await progress in batches {
            guard foreground == nil, case .building(let through, let upper) = progress,
                  through > 0, through < upper else { continue }
            try await repo.delete(in: "b")
            try await repo.enqueue([.text("清空后新消息")], to: "b")
            let start = ContinuousClock.now
            foreground = try await Task(priority: .userInitiated) {
                try await repair.matching("已更正", conversation: "a")
            }.value
            let ready = ContinuousClock.now
            let repeated = try await repair.matching("已更正", conversation: "a") { event in
                if case .building = event { Issue.record("预热后不应重复重建") }
            }
            print("前台查词含后台重建等待", start.duration(to: ready), "预热查词", ready.duration(to: .now))
            #expect(repeated == foreground)
        }
        try await completion.value
        #expect(foreground == [1])
        #expect(try await repair.matching("待发送", conversation: "b").isEmpty)
        #expect(try await repair.matching("新消息", conversation: "b").count == 1)
        await repair.close()
    }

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

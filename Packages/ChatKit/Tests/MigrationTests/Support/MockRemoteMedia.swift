@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import GRDB

/// 可注入的隔离模拟后台。只共享模拟端消息和媒体库，不依赖客户端的 Media 目录。
actor MockRemoteIMProvider: IMProvider, IMHistoryTransport, IMReceiptTransport, IMReceiptHistoryTransport, IMVerifiedMediaTransport {
    private let backend: MockIMProvider
    private let account: String
    private let media: DatabaseQueue
    private var connected = false
    nonisolated var events: AsyncStream<IMEvent> { backend.events }
    nonisolated var capabilities: IMCapabilities { backend.capabilities.subtracting(.localMedia) }

    init(account: String, root: URL, autoReply: Bool = false) throws {
        guard !account.isEmpty else { throw IMFailure.invalidContent }
        self.account = account
        let folder = ChatAccountDirectory.url(for: account, root: root).appendingPathComponent("Remote")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        backend = try MockIMProvider(logURL: folder.appendingPathComponent("events.db"), autoReply: autoReply)
        media = try DatabaseQueue(path: folder.appendingPathComponent("media.db").path)
        try media.write { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS asset(
                    resource TEXT PRIMARY KEY NOT NULL, remote TEXT UNIQUE NOT NULL,
                    size INTEGER NOT NULL, digest BLOB NOT NULL
                );
                CREATE TABLE IF NOT EXISTS expired(
                    remote TEXT PRIMARY KEY NOT NULL REFERENCES asset(remote) ON DELETE CASCADE
                );
                CREATE TABLE IF NOT EXISTS chunk(
                    remote TEXT NOT NULL REFERENCES asset(remote) ON DELETE CASCADE,
                    position INTEGER NOT NULL, bytes BLOB NOT NULL, PRIMARY KEY(remote,position)
                );
                """)
        }
    }

    func connect() async {
        await backend.connect()
        connected = true
    }

    func disconnect() async {
        connected = false
        await backend.disconnect()
    }

    func lookup(clientID: String) async throws -> IMEnvelope? { try await backend.lookup(clientID: clientID) }
    func changes(after cursor: String?, limit: Int) async throws -> IMBatch {
        try await backend.changes(after: cursor, limit: limit)
    }
    func history(conversation: String, before cursor: String?, limit: Int) async throws -> IMBatch {
        try await backend.history(conversation: conversation, before: cursor, limit: limit)
    }
    func receipts(after cursor: String?, limit: Int) async throws -> IMReceiptPage {
        try await backend.receipts(after: cursor, limit: limit)
    }
    func markRead(conversation: String, through serverID: String) async throws {
        try await backend.markRead(conversation: conversation, through: serverID)
    }

    func send(_ request: IMSendRequest) async throws -> IMEnvelope {
        guard connected else { throw IMFailure.offline }
        guard request.sender == account else { throw IMFailure.rejected }
        var resources = Set<String>()
        if case .custom = request.body {
            resources = Set(try IMAttachmentCodec.decode(request.body).localFileURLs.map(\.lastPathComponent))
        }
        let references = request.remoteResources ?? [:]
        guard resources == Set(references.keys) else { throw IMFailure.invalidContent }
        if !references.isEmpty {
            try await media.read { db in
                for (name, remote) in references {
                    guard try Int.fetchOne(db, sql: "SELECT 1 FROM asset WHERE resource=? AND remote=?",
                                           arguments: [name, remote]) == 1 else { throw IMFailure.identityConflict }
                    try Self.requireAsset(db, remote)
                }
            }
        }
        try Task.checkCancellation()
        return try await backend.send(request)
    }

    /// 同名资源必须字节一致。分块只用于限制内存，取消或写入失败时整份资源回滚。
    func upload(file: URL, resourceID: String) async throws -> String {
        guard connected else { throw IMFailure.offline }
        guard let token = URL(string: resourceID), file.isFileURL, file.lastPathComponent == resourceID else {
            throw IMFailure.invalidContent
        }
        try IMAttachmentCodec.validate(token)
        return try await media.write { db in
            let previous = try Row.fetchOne(db, sql: "SELECT remote,digest FROM asset WHERE resource=?", arguments: [resourceID])
            let remote = previous?["remote"] as String? ?? UUID().uuidString
            try db.execute(sql: "DELETE FROM expired WHERE remote=?", arguments: [remote])
            let restoring = db.changesCount == 1
            if previous == nil {
                try db.execute(sql: "INSERT INTO asset(resource,remote,size,digest) VALUES(?,?,0,X'')",
                               arguments: [resourceID, remote])
            }
            var position = 0
            let fingerprint = try IMMediaFingerprint.read(file) { bytes in
                if previous == nil || restoring {
                    try db.execute(sql: "INSERT INTO chunk(remote,position,bytes) VALUES(?,?,?)",
                                   arguments: [remote, position, bytes])
                    position += 1
                }
            }
            if let previous {
                guard previous["digest"] as Data == fingerprint.digest else { throw IMFailure.identityConflict }
            } else {
                try db.execute(sql: "UPDATE asset SET size=?,digest=? WHERE remote=?",
                               arguments: [fingerprint.size, fingerprint.digest, remote])
            }
            try Task.checkCancellation()
            return remote
        }
    }

    /// 模拟远端过期。删除内容，保留不可变身份与摘要，防止原标识被复用为其他内容。
    func expire(remoteID: String) async throws {
        guard connected else { throw IMFailure.offline }
        try await media.write { db in
            try Self.requireAsset(db, remoteID)
            try db.execute(sql: "DELETE FROM chunk WHERE remote=?", arguments: [remoteID])
            try db.execute(sql: "INSERT INTO expired(remote) VALUES(?)", arguments: [remoteID])
        }
    }

    private static func requireAsset(_ db: Database, _ remoteID: String) throws {
        guard try Int.fetchOne(db, sql: "SELECT 1 FROM asset WHERE remote=?", arguments: [remoteID]) == 1 else {
            throw IMFailure.invalidContent
        }
        if try Int.fetchOne(db, sql: "SELECT 1 FROM expired WHERE remote=?", arguments: [remoteID]) == 1 {
            throw IMMediaFailure.expired
        }
    }

    func fingerprint(remoteID: String) async throws -> IMMediaFingerprint {
        guard connected else { throw IMFailure.offline }
        return try await media.read { db in
            try Self.requireAsset(db, remoteID)
            guard let row = try Row.fetchOne(db, sql: "SELECT size,digest FROM asset WHERE remote=?",
                                             arguments: [remoteID]) else { throw IMFailure.invalidContent }
            return IMMediaFingerprint(size: row["size"], digest: row["digest"])
        }
    }

    /// 只向调用者提供的新临时文件写入。远端 ID 仅参与参数化查询。
    func download(remoteID: String, to destination: URL) async throws {
        guard connected else { throw IMFailure.offline }
        try await media.read { db in
            try Self.requireAsset(db, remoteID)
            try Data().write(to: destination, options: .withoutOverwriting)
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            let parts = try Data.fetchCursor(db, sql: "SELECT bytes FROM chunk WHERE remote=? ORDER BY position",
                                             arguments: [remoteID])
            while let bytes = try parts.next() {
                try Task.checkCancellation()
                try output.write(contentsOf: bytes)
            }
        }
    }
}

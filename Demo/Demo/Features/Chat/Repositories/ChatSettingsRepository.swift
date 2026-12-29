import Foundation
import GRDB

/// 仅跟踪本次导入的新图。目录在主线程登记，清理在数据库写队列执行，共享计数由锁保护。
final class ChatWallpaperImports: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [UUID: Int] = [:]

    func reserve(_ wallpaper: ChatWallpaper?, created: Bool) -> UUID? {
        guard case .photo(let id) = wallpaper else { return nil }
        return lock.withLock {
            guard created || pending[id] != nil else { return nil }
            pending[id, default: 0] += 1
            return id
        }
    }

    /// 任一编辑成功后由数据库管理生命周期。全部失败才进入最后一次引用检查。
    func committed(_ id: UUID) {
        lock.withLock { pending[id] = nil }
    }

    /// 目录在主线程连续完成落盘与登记。先枚举候选，再回主线程核对，避免误收正在等待开库的导入。
    @MainActor func activeIDs() -> Set<UUID> {
        lock.withLock { Set(pending.keys) }
    }

    func failed(_ id: UUID, repository: ChatMessageRepository?) async {
        guard let repository else {
            release(id)
            return
        }
        await repository.discardFailedWallpaper(id, imports: self)
    }

    /// 等待写队列时其他窗口仍可登记。同一笔失败只释放一次，最后一次释放与文件回收互斥。
    fileprivate func release(_ id: UUID, remove: () -> Void = {}) {
        lock.withLock {
            guard let count = pending[id] else { return }
            guard count == 1 else {
                pending[id] = count - 1
                return
            }
            pending[id] = nil
            remove()
        }
    }
}

/// 只携带本次编辑的字段。未修改的字段为 nil，清除备注、关闭开关和恢复系统壁纸都有明确取值。
struct ChatPreferenceChanges: Sendable {
    var alias: String?
    var muted: Bool?
    var pinned: Bool?
    var wallpaper: ChatWallpaper?
}

extension ChatPreferenceChanges {
    init?(from previous: ChatPreferences, to next: ChatPreferences) {
        if previous.alias != next.alias { alias = next.alias }
        if previous.muted != next.muted { muted = next.muted }
        if previous.pinned != next.pinned { pinned = next.pinned }
        if previous.wallpaper != next.wallpaper { wallpaper = next.wallpaper }
        guard alias != nil || muted != nil || pinned != nil || wallpaper != nil else { return nil }
    }
}

extension ChatMessageRepository {
    /// 直接更新本次变更的列，保留另一窗口已经提交的值。清空历史的边界仅由删除事务维护。
    private func writePreferences(_ changes: ChatPreferenceChanges, conversation: String, db: Database) throws {
        try Self.ensureConversation(db, account: database.account, id: conversation, time: Self.now)
        if changes.pinned != nil || changes.muted != nil {
            try db.execute(sql: """
                UPDATE conversation SET is_pinned=coalesce(?,is_pinned),is_muted=coalesce(?,is_muted)
                WHERE conversation_id=?
                """, arguments: [changes.pinned, changes.muted, conversation])
        }
        if let alias = changes.alias {
            try db.execute(sql: """
                INSERT INTO conversation_setting(conversation_id,user_id,alias) VALUES(?,?,?)
                ON CONFLICT(conversation_id) DO UPDATE SET alias=excluded.alias
                """, arguments: [conversation, database.account, alias])
        }
        guard let wallpaper = changes.wallpaper else { return }
        var filename: String?
        if case .photo(let id) = wallpaper {
            let name = id.uuidString + ".jpg"
            // 旧窗口可能仍持有已回收的照片。失效路径不能替换当前壁纸或触发原图回收。
            guard Self.isWallpaperFile(name, in: database.directory.appendingPathComponent("Wallpapers")) else {
                throw IMFailure.invalidContent
            }
            filename = name
            let folder = database.directory.appendingPathComponent("Wallpapers")
            db.afterNextTransaction { _ in
                Self.finishWallpaperImport(id, in: folder, removeImage: false)
            }
        }
        let encoded = String(decoding: try JSONEncoder().encode(wallpaper), as: UTF8.self)
        try db.execute(sql: """
            INSERT INTO chat_background(id,user_id,scope_type,conversation_id,background_type,local_path,color_value)
            VALUES(?,?,2,?,?,?,?) ON CONFLICT(id) DO UPDATE SET background_type=excluded.background_type,
            local_path=excluded.local_path,color_value=excluded.color_value
            """, arguments: ["chat." + conversation, database.account, conversation, filename == nil ? 1 : 2, filename, encoded])
    }

    private static func isWallpaperFile(_ name: String, in folder: URL) -> Bool {
        let files = FileManager.default
        return (try? files.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType) == .typeDirectory
            && (try? files.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.type] as? FileAttributeType) == .typeRegular
    }

    /// 详情按设置快照展示图像。路径或快照任一处引用都要保留，无法解释的记录推迟本轮清理。
    private static func wallpaperReferences(_ db: Database) throws -> Set<String>? {
        var names = Set<String>()
        let rows = try Row.fetchCursor(db, sql: "SELECT local_path,color_value FROM chat_background")
        while let row = try rows.next() {
            guard let json: String = row["color_value"],
                  let value = try? JSONDecoder().decode(ChatWallpaper.self, from: Data(json.utf8)) else { return nil }
            if case .photo(let id) = value { names.insert(id.uuidString + ".jpg") }
            if let path: String = row["local_path"] {
                guard let id = UUID(uuidString: String(path.dropLast(4))), path == id.uuidString + ".jpg" else { return nil }
                names.insert(path)
            }
        }
        return names
    }

    /// 标记必须来自本次导入。删除失败保留标记，下次启动可重试，绝不递归删除目录。
    private static func finishWallpaperImport(_ id: UUID, in folder: URL, removeImage: Bool) {
        let files = FileManager.default
        let name = id.uuidString + ".jpg"
        let image = folder.appendingPathComponent(name)
        let marker = image.appendingPathExtension("pending")
        guard isWallpaperFile(marker.lastPathComponent, in: folder),
              (try? marker.resourceValues(forKeys: [.fileSizeKey]).fileSize) == id.uuidString.utf8.count,
              (try? Data(contentsOf: marker)) == Data(id.uuidString.utf8) else { return }
        if removeImage {
            do {
                let attributes = try files.attributesOfItem(atPath: image.path)
                guard attributes[.type] as? FileAttributeType == .typeRegular else { return }
                try files.removeItem(at: image)
            } catch CocoaError.fileReadNoSuchFile {
                // 可能只写出了标记，尚未生成原图。
            } catch { return }
        }
        try? files.removeItem(at: marker)
    }

    /// 在当前账号的服务对页面可用之前核对未完成导入。回收失败不影响打开聊天。
    func recoverWallpaperImports(_ imports: ChatWallpaperImports) async {
        let folder = database.directory.appendingPathComponent("Wallpapers")
        let files = FileManager.default
        guard (try? files.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType) == .typeDirectory,
              let names = try? files.contentsOfDirectory(atPath: folder.path) else { return }
        let suffix = ".jpg.pending"
        let candidates = names.compactMap { name -> UUID? in
            guard name.hasSuffix(suffix), let id = UUID(uuidString: String(name.dropLast(suffix.count))),
                  name == id.uuidString + suffix else { return nil }
            return id
        }
        guard !candidates.isEmpty else { return }
        let active = await imports.activeIDs()
        try? await database.pool.writeWithoutTransaction { db in
            guard let live = try Self.wallpaperReferences(db) else { return }
            for id in candidates where !active.contains(id) {
                guard !Task.isCancelled else { return }
                Self.finishWallpaperImport(id, in: folder, removeImage: !live.contains(id.uuidString + ".jpg"))
            }
        }
    }

    /// 失败事务已经回滚。只检查刚创建的 UUID 原图，引用不明或路径异常时保留文件。
    fileprivate func discardFailedWallpaper(_ id: UUID, imports: ChatWallpaperImports) async {
        let name = id.uuidString + ".jpg"
        let folder = database.directory.appendingPathComponent("Wallpapers")
        do {
            try await database.pool.writeWithoutTransaction { db in
                let live = try Self.wallpaperReferences(db)
                imports.release(id) {
                    guard let live else { return }
                    Self.finishWallpaperImport(id, in: folder, removeImage: !live.contains(name))
                }
            }
        } catch {
            // 无法确认引用时只释放本次登记，绝不删除文件。
            imports.release(id)
        }
    }

    func update(_ id: String, preferences: ChatPreferenceChanges?, manualUnread: Bool?, report: Bool = false,
                expectedDeletionRevision: Int64? = nil) async throws {
        try await writeReclaimingWallpaper(for: preferences?.wallpaper == nil ? nil : id) { db in
            try Self.checkDeletionRevision(expectedDeletionRevision, in: id, db: db)
            if let preferences {
                try writePreferences(preferences, conversation: id, db: db)
            }
            if let manualUnread {
                if manualUnread {
                    try db.execute(sql: "UPDATE conversation_local_state SET manual_unread=1 WHERE conversation_id=?",
                                   arguments: [id])
                } else {
                    try Self.applyLocalRead(db, conversation: id, latest: nil, report: report)
                }
            }
        }
    }

    /// 更换壁纸或移除会话时只检查原图。传入 nil 的操作不读写壁纸文件。
    func writeReclaimingWallpaper(for conversation: String?, _ changes: @Sendable (Database) throws -> Void) async throws {
        try await database.pool.write { db in
            let previous = try conversation.flatMap { id in
                try Row.fetchOne(db, sql: "SELECT local_path,color_value FROM chat_background WHERE id=?", arguments: ["chat." + id])
            }
            try changes(db)
            // 原记录的路径与快照必须指向同一张照片。剩余会话即使只保留其中一种引用也要保护。
            guard let previous, let name: String = previous["local_path"], let json: String = previous["color_value"],
                  case .photo(let photo) = try? JSONDecoder().decode(ChatWallpaper.self, from: Data(json.utf8)),
                  name == photo.uuidString + ".jpg", let live = try Self.wallpaperReferences(db),
                  !live.contains(name) else { return }

            // 在写队列上等事务提交后再删，回滚时保留原图。只处理账号壁纸目录下的普通文件。
            let folder = database.directory.appendingPathComponent("Wallpapers")
            db.afterNextTransaction { _ in
                guard Self.isWallpaperFile(name, in: folder) else { return }
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }
}

import ChatCore
import ChatStorage
import Foundation

/// 宿主按需准备的首批消息。时间是 Unix 毫秒，顺序与内容一一对应。
/// 只在尚无历史的会话调用。所有临时附件在复制结束后统一释放。
public struct ChatSeed: Sendable {
    let history: [MessageHistoryEntry]
    let times: [Int64]
    let markRead: Bool
    let release: @MainActor @Sendable () -> Void

    #if DEBUG && targetEnvironment(simulator)
    /// 仅供隔离测试模拟首批文件丢失，不接受外部路径。
    @_spi(ChatSimulator) public var simulateMissingFile = false
    #endif

    public init(history: [MessageHistoryEntry], times: [Int64], markRead: Bool,
                release: @escaping @MainActor @Sendable () -> Void = {}) {
        self.history = history
        self.times = times
        self.markRead = markRead
        self.release = release
    }
}

extension ChatSession {
    /// 初始化只发起准备工作。调用 ready 等待可用。登录失败或退出时须等待 close 后再开同一目录。
    public convenience init(account: String, root: URL, backend: ChatBackend,
                            reusableForLogin: Bool = true, contacts: [String] = [], visible: [String] = [],
                            seed: (@MainActor @Sendable (String) async throws -> ChatSeed?)? = nil) {
        self.init(account: account, root: root, backend: .local { directory, floor, media in
            var reply: ChatBackend.AudioReply?
            if let voice = backend.voice {
                reply = { try await Self.persist(voice(), in: media) }
            }
            return try backend.create(directory, floor, reply)
        }, reusableForLogin: reusableForLogin) { repository in
            guard !contacts.isEmpty || !visible.isEmpty else { return }
            // Swift 字符串等价不保证 SQLite 主键字节相同。写入首批联系人前先核对可见列表。
            let keys = Set(contacts.map { Data($0.utf8) })
            guard Set(contacts).count == contacts.count, Set(visible).count == visible.count,
                  visible.allSatisfy({ keys.contains(Data($0.utf8)) }),
                  contacts.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0 != account })
            else { throw ChatClientError.invalidInput }
            try await repository.bootstrapContacts(contacts, visible: visible)
            guard let seed else { return }
            try await Self.importSamples(visible, into: repository, seed: seed)
        }
    }

    /// 宿主和样本恢复测试共用同一导入流程，保证冲突处理与临时文件释放顺序一致。
    nonisolated static func importSamples(_ visible: [String], into repository: ChatMessageRepository,
                                          seed: @MainActor @Sendable (String) async throws -> ChatSeed?) async throws {
        let pending = try await repository.conversationsNeedingSamples(visible)
        for id in visible where pending.contains(id) {
            guard let value = try await seed(id) else { continue }
            do {
                try await Self.insert(value, in: id, repository: repository)
            } catch ChatMessageRepository.SampleImportError.superseded {
                // 准备期间收到了新消息，保留新消息及其未读数。
            } catch {
                await value.release()
                throw error
            }
            await value.release()
        }
    }

    private nonisolated static func insert(_ value: ChatSeed, in id: String,
                                           repository: ChatMessageRepository) async throws {
        guard value.history.count == value.times.count else { throw ChatClientError.invalidInput }
        let storage = ChatMediaStorage(database: repository.database)
        try await storage.prepare(value.history.map(\.content)) { bodies in
            #if DEBUG && targetEnvironment(simulator)
            // 为本批文件模拟无效引用。原件和已入库媒体均不删除。
            let bodies = try bodies.map { body -> IMBody in
                guard value.simulateMissingFile, case .custom = body,
                      case .file(let file) = try IMAttachmentCodec.decode(body),
                      let missing = URL(string: UUID().uuidString + ".pdf") else { return body }
                return try IMAttachmentCodec.encode(Attachment.file(file).mappingDraftFiles { _ in missing })
            }
            #endif
            let entries = bodies.enumerated().map { index, body in
                ChatMessageRepository.SampleEntry(direction: value.history[index].direction,
                                                  body: body, time: value.times[index])
            }
            try await repository.insertSamples(entries, in: id, markRead: value.markRead)
        }
    }

    /// 无论合成文件是否复制成功，都向宿主交还本次临时资源。
    nonisolated static func persist(_ clip: ChatVoiceClip, in media: ChatMediaStorage) async throws -> IMBody {
        var batch = ChatMediaStorage.Batch(storage: media)
        do {
            let stored = try clip.audio.mappingDraftFiles { try batch.stage($0) }
            let body = try IMAttachmentCodec.encode(.audio(stored))
            _ = try IMAttachmentCodec.decode(body)
            try Task.checkCancellation()
            await clip.release()
            return body
        } catch {
            batch.discard()
            await clip.release()
            throw error
        }
    }
}

/// 壁纸按账号管理。传递资源标识和单张照片地址，不提供列举或删除账号文件的接口。
@available(iOS 16, *)
@MainActor public struct ChatWallpapers {
    private weak var session: ChatSession?

    public init(session: ChatSession?) { self.session = session }

    public func photoURL(_ wallpaper: ChatWallpaper) -> URL? {
        guard let session, session.closing == nil else { return nil }
        return ChatWallpaperStore(photoDirectory: session.wallpapers).photoURL(wallpaper)
    }

    public func storePhoto(_ data: Data) throws -> ChatWallpaper {
        guard let session, session.closing == nil else { throw ChatClientError.closed }
        guard session.isReady else { throw ChatClientError.backendUnavailable }
        do { return try ChatWallpaperStore(photoDirectory: session.wallpapers).storePhoto(data) }
        catch { throw ChatSession.failure(error) }
    }
}

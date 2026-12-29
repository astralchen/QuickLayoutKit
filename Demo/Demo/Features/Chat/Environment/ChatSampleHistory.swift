import Foundation

/// 宿主决定联系人、示例资源和未读展示。仓库只接收会话标识与准备好的消息值。
extension ChatMessageRepository {
    @available(iOS 16, *)
    func importSamples() async throws {
        let contacts: [ChatContact] = [.alex, .lin, .chen]
        let pending = try await conversationsNeedingSamples(contacts.map(\.rawValue))
        // 正常重开不切换到主线程，不创建页面资源。
        guard !pending.isEmpty else { return }
        try await prepareSamples(for: contacts.filter { pending.contains($0.rawValue) })
    }

    @available(iOS 16, *)
    @MainActor private func prepareSamples(for contacts: [ChatContact]) async throws {
        let time = Self.now
        for contact in contacts {
            let id = contact.rawValue
            let store = PageAttachmentStore()
            defer { store.removeAll() }
            let history: [MessageHistoryEntry]
            let age: Int64
            let earlier: [HistoryMessage]
            switch contact {
            case .alex:
                age = 0
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                let fixture = !SampleChatHistory.isEnabled(arguments: args) || args.contains("preview-video-file")
                if fixture {
                    history = try await AttachmentSavePreviewFixtures.committedHistory(store: store)
                    earlier = []
                    break
                }
                #endif
                let latest = try await SampleChatHistory.load(store: store)
                earlier = SampleHistoryLoader.earlier(0..<60, referenceDate: Date(timeIntervalSince1970: Double(time) / 1000))
                history = earlier.map { MessageHistoryEntry(direction: $0.direction, content: $0.content) } + latest
            case .lin:
                history = [.init(direction: .incoming, content: .localized(key: "chats.hello"))]
                earlier = []
                age = 240_000
            case .chen:
                history = ["chats.meet", "chats.arrived"].map { .init(direction: .incoming, content: .localized(key: $0)) }
                earlier = []
                age = 1_200_000
            default: continue
            }
            let storage = ChatMediaStorage(database: database)
            do {
                try await storage.prepare(history.map(\.content)) { bodies in
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("preview-unavailable") {
                        for body in bodies {
                            guard case .custom = body, case .file(let file) = try IMAttachmentCodec.decode(body) else { continue }
                            try FileManager.default.removeItem(at: storage.resolve(file.fileURL))
                        }
                    }
                    #endif
                    let entries = bodies.enumerated().map { index, body in
                        let stamp = earlier.indices.contains(index)
                            ? Int64(earlier[index].sentAt.timeIntervalSince1970 * 1000)
                            : time - age - Int64(bodies.count - index - 1) * 1000
                        return SampleEntry(direction: history[index].direction, body: body, time: stamp)
                    }
                    try await insertSamples(entries, in: id, markRead: contact != .chen)
                }
            } catch SampleImportError.superseded {
                // 资源准备期间会话已变化。prepare 已回滚这批副本，继续检查下一会话。
                continue
            }
        }
    }
}

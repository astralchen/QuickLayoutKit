import ChatCore
import ChatRuntime
import Foundation

extension ChatSession {
    @available(iOS 16, *)
    @MainActor static func prepareSample(_ id: String) async throws -> ChatSeed? {
        guard let contact = ChatContact(rawValue: id) else { return nil }
        let time = Int64(Date().timeIntervalSince1970 * 1000)
        let store = PageAttachmentStore()
        var transferred = false
        defer { if !transferred { store.removeAll() } }
        do {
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
            default: return nil
            }
            let times: [Int64] = history.indices.map { index in
                if earlier.indices.contains(index) { return Int64(earlier[index].sentAt.timeIntervalSince1970 * 1000) }
                return time - age - Int64(history.count - index - 1) * 1000
            }
            transferred = true
            return ChatSeed(history: history, times: times, markRead: contact != .chen) { store.removeAll() }
        }
    }
}

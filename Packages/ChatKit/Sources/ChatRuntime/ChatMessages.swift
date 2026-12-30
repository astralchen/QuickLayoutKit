import ChatCore
import ChatStorage
import Foundation

/// 只读快照。时间为自 Unix 纪元起的毫秒数，附件只提供类别。
public struct ChatMessageSnapshot: Sendable, Equatable, Identifiable {
    public enum Direction: Sendable { case incoming, outgoing }
    public enum Delivery: Sendable { case sending, delivered, read, failed }
    public enum AttachmentKind: Sendable { case audio, media, file, link }
    public enum Content: Sendable, Equatable {
        case text(String), richText(String), localized(String), attachment(AttachmentKind)
    }
    public let id: String
    public let conversation: String
    public let direction: Direction
    public let time: Int64
    public let content: Content
    public let delivery: Delivery?

    fileprivate init(id: String, conversation: String, message: Message) {
        self.id = id
        self.conversation = conversation
        direction = message.direction == .incoming ? .incoming : .outgoing
        time = Int64((message.sentAt.timeIntervalSince1970 * 1000).rounded())
        delivery = switch message.deliveryState {
        case .sending: .sending
        case .delivered: .delivered
        case .read: .read
        case .failed: .failed
        case nil: nil
        }
        switch message.content {
        case .userText(let text): content = .text(text)
        case .richText(let value): content = .richText(value.text)
        case .localized(let key): content = .localized(key)
        case .attachment(let item):
            switch item {
            case .audio: content = .attachment(.audio)
            case .mediaGroup: content = .attachment(.media)
            case .file: content = .attachment(.file)
            case .link: content = .attachment(.link)
            }
        }
    }
}

/// 直接映射底层有界观察，不引入转发任务或额外缓冲。
public struct ChatMessages: AsyncSequence, Sendable {
    let conversation: String
    let source: ChatSnapshots<ChatTimeline>

    public struct Iterator: AsyncIteratorProtocol {
        let conversation: String
        var base: ChatSnapshots<ChatTimeline>.Iterator

        @concurrent public mutating func next() async throws -> [ChatMessageSnapshot]? {
            do {
                guard let page = try await base.next() else { return nil }
                guard page.messageIDs.count == page.messages.count else { throw ChatClientError.storage }
                return zip(page.messageIDs, page.messages).map {
                    ChatMessageSnapshot(id: $0, conversation: conversation, message: $1)
                }
            } catch { throw ChatClient.failure(error) }
        }
    }

    public func makeAsyncIterator() -> Iterator {
        Iterator(conversation: conversation, base: source.makeAsyncIterator())
    }
}

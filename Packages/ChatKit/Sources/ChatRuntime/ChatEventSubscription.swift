import ChatCore
import ChatStorage
import Foundation

/// 一次订阅只读取一次后台事件流。服务停止或释放时同时取消读取和分发，不等待可能迟到的网络回调。
final class ChatEventSubscription: Sendable {
    private let listener: Task<Void, Never>
    private let worker: Task<Void, Never>

    init(_ stream: AsyncStream<IMEvent>, receive: @escaping @Sendable (IMEvent) async -> Void,
         ended: @escaping @Sendable () async -> Void) {
        let (events, input) = AsyncStream.makeStream(of: IMEvent.self)
        worker = Task {
            for await event in events {
                guard !Task.isCancelled else { return }
                await receive(event)
            }
            // 自然断流时处理完所有已接收事件，才能通知服务下次重连需重新订阅。
            if !Task.isCancelled { await ended() }
        }
        listener = Task {
            defer { input.finish() }
            for await event in stream {
                guard !Task.isCancelled else { return }
                // 授权过期优先停服，不能排在慢下载或历史补拉之后。
                if case .authorizationExpired = event {
                    await receive(event)
                    return
                }
                input.yield(event)
            }
        }
    }

    deinit {
        listener.cancel()
        worker.cancel()
    }
}

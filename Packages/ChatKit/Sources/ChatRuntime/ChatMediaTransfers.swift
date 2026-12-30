import ChatCore
import ChatStorage
import Foundation

/// 每个账号一个传输管理器。按已完成的独立资源计数，原件、缩略图和配对视频各算一个资源。
actor ChatMediaTransfers {
    enum Direction: Hashable, Sendable { case upload, download }
    struct ID: Hashable, Sendable {
        let direction: Direction
        let clientID: String
    }

    struct Update: Equatable, Sendable {
        enum State: Sendable { case running, completed, cancelled, failed }
        let id: ID
        let completed: Int
        let total: Int
        let state: State
    }

    typealias Report = @Sendable (Int) async -> Void
    private struct Active {
        let request: IMSendRequest
        let task: Task<[String: String], Error>
        var update: Update
    }
    private var active: [ID: Active] = [:]
    private var observers: [UUID: AsyncStream<Update>.Continuation] = [:]
    private var closed = false

    /// 新窗口先收到进行中的传输。慢消费者只保留最近事件，持久状态仍以主库为准。
    func updates() -> AsyncStream<Update> {
        let (stream, output) = AsyncStream.makeStream(of: Update.self, bufferingPolicy: .bufferingNewest(64))
        guard !closed else { output.finish(); return stream }
        let token = UUID()
        observers[token] = output
        output.onTermination = { [weak self] _ in Task { await self?.remove(token) } }
        for value in active.values { output.yield(value.update) }
        return stream
    }

    private func remove(_ token: UUID) { observers[token] = nil }

    private func publish(_ update: Update) {
        active[update.id]?.update = update
        for output in observers.values { output.yield(update) }
    }

    /// 实时推送与补拉可能同时命中同一条消息。只有完整请求一致时才共享在途任务。
    func perform(_ direction: Direction, request: IMSendRequest, completed: Int, total: Int,
                 operation: @escaping @Sendable (@escaping Report) async throws -> [String: String]) async throws -> [String: String] {
        guard !closed else { throw CancellationError() }
        let id = ID(direction: direction, clientID: request.clientID)
        if let current = active[id] {
            guard current.request == request else { throw IMFailure.identityConflict }
            return try await current.task.value
        }
        let initial = Update(id: id, completed: completed, total: total, state: .running)
        let task = Task {
            try Task.checkCancellation()
            let result = try await operation { count in
                await self.publish(.init(id: id, completed: count, total: total, state: .running))
            }
            try Task.checkCancellation()
            return result
        }
        active[id] = Active(request: request, task: task, update: initial)
        publish(initial)
        defer { active[id] = nil }
        do {
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: { task.cancel() }
            publish(.init(id: id, completed: total, total: total, state: .completed))
            return result
        } catch {
            let cancelled = task.isCancelled || error is CancellationError
            publish(.init(id: id, completed: active[id]?.update.completed ?? completed, total: total,
                          state: cancelled ? .cancelled : .failed))
            if cancelled { throw CancellationError() }
            throw error
        }
    }

    /// 只取消媒体传输，不能撤销已交给服务器的消息。
    func cancel(_ id: ID) { active[id]?.task.cancel() }

    func close() {
        closed = true
        for item in active.values { item.task.cancel() }
        for output in observers.values { output.finish() }
        observers.removeAll()
    }
}

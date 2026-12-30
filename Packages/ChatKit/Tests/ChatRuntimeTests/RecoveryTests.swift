import ChatCore
import ChatRuntime
import Foundation
import Testing

/// 只在测试目标模拟断线及确认丢失。服务收到一次后，客户端必须查询结果，不能再次提交。
private actor InterruptedBackend: IMAccountMediaProvider {
    nonisolated let capabilities: IMCapabilities = [.idempotentSend, .lookup]
    nonisolated let events: AsyncStream<IMEvent>
    private let output: AsyncStream<IMEvent>.Continuation
    private var accepted: IMEnvelope?
    private(set) var attempts: [String] = []
    private(set) var confirmations = 0

    init() {
        (events, output) = AsyncStream.makeStream()
    }

    func connect() {}
    func disconnect() { output.finish() }
    func finishAccount() {} // 此替身没有独立日志。
    func changes(after cursor: String?, limit: Int) -> IMBatch { IMBatch(messages: [], cursor: cursor) }

    func send(_ request: IMSendRequest) throws -> IMEnvelope {
        attempts.append(request.clientID)
        if attempts.count == 1 {
            output.yield(.connection(false))
            output.yield(.connection(true))
            throw IMFailure.offline
        }
        accepted = IMEnvelope(request: request, serverID: "accepted", sequence: 1, time: request.time)
        throw IMFailure.unknownResult
    }

    func lookup(clientID: String) -> IMEnvelope? {
        guard accepted?.request.clientID == clientID else { return nil }
        confirmations += 1
        return accepted
    }
}

@Test(.timeLimit(.minutes(1)))
func reconnectThenLoseConfirmation() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let server = InterruptedBackend()
    let backend = ChatBackend { _, _ in server }
    let client = try await ChatClient.open(account: "trial", root: root, backend: backend)
    let id = try await client.send(text: "恢复", to: "peer")
    var confirmed = false
    for try await page in try await client.messages(in: "peer") {
        #expect(page.map(\.id) == [id])
        // 服务确认只清除发送中，尚无送达或已读回执。
        if page.count == 1, page[0].delivery == nil {
            confirmed = true
            break
        }
    }
    await client.close()
    #expect(confirmed)
    let attempts = await server.attempts
    #expect(attempts.count == 2 && Set(attempts).count == 1)
    #expect(await server.confirmations == 1)
}

import ChatCore
import ChatMock
import ChatRuntime
import Foundation
import Testing

/// 在无应用宿主的测试进程中，仅用公开产品操作空目录。
@Suite(.serialized)
struct ChatClientTests {
    private enum Failure: Error { case timeout }

    private func isolated(_ run: @escaping @Sendable (URL) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await run(root) }
            group.addTask {
                try await Task.sleep(nanoseconds: 15_000_000_000)
                throw Failure.timeout
            }
            try await group.next()
        }
    }

    @Test func roundTrip() async throws {
        try await isolated { root in
            let backend = LocalChatMock.backend()
            let client = try await ChatClient.open(account: "A", root: root, backend: backend)
            var frames = try await client.messages(in: "peer").makeAsyncIterator()
            let initial = try await frames.next()
            #expect(initial == [])
            let id = try await client.send(text: "第一次收发", to: "peer")
            var ids: [String] = []
            while let page = try await frames.next() {
                guard page.count >= 2 else { continue }
                ids = page.map(\.id)
                #expect(ids.count == 2 && Set(ids).count == 2 && ids.first == id)
                #expect(page.map(\.direction) == [.outgoing, .incoming])
                #expect(page.first?.content == .text("第一次收发"))
                #expect(page.last?.content == .localized("imessage.reply.1"))
                #expect(page.allSatisfy { $0.conversation == "peer" })
                break
            }
            try #require(ids.count == 2)
            await client.close()
            let reopened = try await ChatClient.open(account: "A", root: root, backend: backend)
            var history = try await reopened.messages(in: "peer").makeAsyncIterator()
            let restored = try await history.next()
            #expect(restored?.map(\.id) == ids)
            var tail = try await reopened.messages(in: "peer", limit: 1).makeAsyncIterator()
            let last = try await tail.next()
            #expect(last?.map(\.id) == [ids[1]])
            await reopened.close()
        }
    }

    @Test func windowsAndAccounts() async throws {
        try await isolated { root in
            let backend = LocalChatMock.backend(autoReply: false)
            let client = try await ChatClient.open(account: "A", root: root, backend: backend)
            await #expect(throws: ChatClientError.accountInUse) {
                try await ChatClient.open(account: "A", root: root, backend: backend)
            }
            await #expect(throws: ChatClientError.invalidInput) { try await client.send(text: " ", to: "peer") }
            await #expect(throws: ChatClientError.invalidInput) { try await client.messages(in: "peer", limit: 0) }
            let source = try await client.messages(in: "peer")
            // 首帧已被窗口消费后再取消。不向另一个任务转交迭代器。
            let (ready, signal) = AsyncStream<Bool>.makeStream()
            let window = Task {
                var first = source.makeAsyncIterator()
                defer { signal.finish() }
                signal.yield(try await first.next() == [])
                return try await first.next()
            }
            defer { window.cancel() }
            var second = try await client.messages(in: "peer").makeAsyncIterator()
            var started = ready.makeAsyncIterator()
            let a = await started.next()
            let b = try await second.next()
            #expect(a == true && b == [])
            window.cancel()
            await #expect(throws: CancellationError.self) { try await window.value }
            let id = try await client.send(text: "只属于 A", to: "peer")
            let received = try await second.next()
            #expect(received?.map(\.id) == [id])
            async let close: Void = client.close()
            await client.close()
            await close
            await #expect(throws: ChatClientError.closed) { try await client.send(text: "旧登录", to: "peer") }
            let other = try await ChatClient.open(account: "B", root: root, backend: backend)
            var current = try await other.messages(in: "peer").makeAsyncIterator()
            let empty = try await current.next()
            #expect(empty == [])
            let bid = try await other.send(text: "只属于 B", to: "peer")
            let own = try await current.next()
            #expect(own?.map(\.id) == [bid])
            await other.close()
            let back = try await ChatClient.open(account: "A", root: root, backend: backend)
            var old = source.makeAsyncIterator()
            let stale = try await old.next()
            let ended = try await second.next()
            #expect(stale == nil && ended == nil)
            var active = try await back.messages(in: "peer").makeAsyncIterator()
            let restored = try await active.next()
            #expect(restored?.map(\.id) == [id])
            await back.close()
        }
    }
}

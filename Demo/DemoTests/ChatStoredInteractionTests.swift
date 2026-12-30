@testable import ChatCore
@testable import ChatMock
@testable import ChatRuntime
@testable import ChatStorage
import Foundation
import GRDB
import Testing
@testable import Demo

struct ChatStoredInteractionTests {
    /// 合成和回退都产生独立附件身份，成功时复制合成文件，失败时沿用不可变原件。
    @Test(arguments: [true, false]) func storedVoiceReply(succeeds: Bool) async throws {
        guard #available(iOS 26, *) else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let media = ChatMediaStorage(database: db)
        let source = root.appendingPathComponent("voice.m4a")
        try Data([1, 2]).write(to: source)
        let voice = AudioAttachment(fileURL: source, duration: 1, waveform: [0.4])
        let synth = await TestVoice(url: root.appendingPathComponent("reply.caf"), succeeds: succeeds)
        let server = try MockIMProvider(audioReply: {
            try await ChatSession.persist(MockVoiceReply.generate(synthesizer: synth), in: media)
        }, delay: { _ in })
        let service = ChatService(database: db, provider: server)
        let repo = service.repository
        try await media.prepare([.attachment(.audio(voice)), .userText("后续消息")]) { bodies in
            try await repo.enqueue(bodies, to: "a")
        }
        try await service.start()
        for _ in 0..<150 {
            if try await repo.page("a").messages.count == 4 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        await service.stop()
        let calls = await synth.calls
        #expect(calls == 1)
        try FileManager.default.removeItem(at: source)
        if succeeds { try FileManager.default.removeItem(at: root.appendingPathComponent("reply.caf")) }
        try await media.sweepBeforeOpening(db)
        let reopened = ChatMessageRepository(database: try ChatDatabase(account: "me", root: root))
        let messages = try await reopened.page("a").messages
        let incoming = messages.filter { $0.direction == .incoming }
        #expect(messages.count == 4)
        #expect(incoming.count == 2)
        guard case .attachment(.audio(let reply)) = incoming.first?.content,
              case .attachment(.audio(let outgoing)) = messages.first?.content else {
            Issue.record("回复顺序或语音类型错误")
            return
        }
        #expect(reply.id != outgoing.id)
        #expect((reply.fileURL != outgoing.fileURL) == succeeds)
        #expect(try Data(contentsOf: reply.fileURL) == (succeeds ? Data([3, 4]) : Data([1, 2])))
        #expect(incoming.last?.content == .localized(key: "imessage.reply.1"))
    }

    /// 当服务端已经生成回复而客户端尚未入库，重启后需先补拉，防止清理时误删音频。
    @Test func reconcileBeforeResourceSweep() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try ChatDatabase(account: "me", root: root)
        let media = ChatMediaStorage(database: db)
        let source = root.appendingPathComponent("pending.m4a")
        try Data([1, 2]).write(to: source)
        var batch = ChatMediaStorage.Batch(storage: media)
        let token = try batch.stage(source)
        let body = try IMAttachmentCodec.encode(.audio(.init(fileURL: token, duration: 1, waveform: [0.3])))
        let mock = try MockIMProvider(autoReply: false, delay: { _ in })
        await mock.connect()
        _ = try await mock.send(.init(conversation: "a", sender: "a", clientID: "voice", body: body, time: 1))
        await mock.disconnect()
        let service = ChatService(database: db, provider: mock)
        try await service.start(reclaimMedia: true)
        let page = try await service.repository.page("a")
        #expect(page.messages.count == 1)
        #expect(try Data(contentsOf: media.resolve(token)) == Data([1, 2]))
        await service.stop()
    }

    @MainActor @Test func mixedContentNormalizationMatchesComposer() throws {
        guard #available(iOS 26, *) else { return }
        let model = ChatViewModel()
        let url = try #require(URL(string: "https://example.com"))
        let link = MessageContent.attachment(.link(.init(url: url)))
        let text = MessageContent.userText("  说明  ")
        let mixed = model.validatedContents([.userText("  "), link, .userText("\n"), text])
        #expect(mixed == [link, text])
        #expect(model.validatedContents([link, link]) == nil)
        #expect(model.messages.isEmpty)
    }
}

/// 可控合成器只生成用于校验存储与回退的测试字节，不依赖模拟器上安装的声线。
@MainActor
private final class TestVoice: ReplyAudioSynthesizing {
    let url: URL
    let succeeds: Bool
    var calls = 0

    init(url: URL, succeeds: Bool) {
        self.url = url
        self.succeeds = succeeds
    }

    func synthesizeReplyAudio(text: String, locale: Locale) async throws -> AudioAttachment {
        calls += 1
        #expect(!text.isEmpty)
        guard succeeds else { throw ReplyAudioSynthesisError.voiceUnavailable }
        try Data([3, 4]).write(to: url)
        return .init(fileURL: url, duration: 2, waveform: [0.2, 0.6])
    }
}

@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation
import Testing


/// 使用固定的旧版 JSON 检查编码兼容性，避免读写两端同时改变时往返测试仍然通过。
struct ChatSemanticContractTests {
    private func canonical<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    @Test func messageAndDraftV1() throws {
        let rich = MessageText(runs: [.init(" 甲\n", style: [.bold, .underline]), .init("乙 ")])
        let request = IMSendRequest(conversation: "a", sender: "me", clientID: "c", body: .rich(rich), time: 123)
        let message = #"{"body":{"rich":{"_0":{"runs":[{"style":5,"text":" 甲\n"},{"style":0,"text":"乙 "}]}}},"clientID":"c","conversation":"a","sender":"me","time":123}"#
        #expect(try canonical(request) == message)
        #expect(try JSONDecoder().decode(IMSendRequest.self, from: Data(message.utf8)) == request)

        let draft = #"{"conversationID":"a","documents":[],"revision":7,"segments":[{"text":{"_0":" "}},{"richText":{"_0":{"runs":[{"style":5,"text":" 甲\n"},{"style":0,"text":"乙 "}]}}},{"attachment":{"_0":"FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"}}],"version":1}"#
        let value = try ChatDraftRepository.decode(draft, for: "a")
        let id = try #require(UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"))
        #expect(value.segments == [.text(" "), .richText(rich), .attachment(id)])
        #expect(try canonical(value) == draft)
        let unknown = draft.replacingOccurrences(of: #""version":1"#, with: #""version":2"#)
        #expect(throws: IMFailure.invalidContent) { try ChatDraftRepository.decode(unknown, for: "a") }
    }

    @Test func attachmentV1() throws {
        let json = #"{"file":{"_0":{"byteCount":3,"displayName":"文档","fileURL":"AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA.pdf","id":"FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF","typeIdentifier":"com.adobe.pdf"}}}"#
        let bytes = Data(json.utf8)
        let body = IMBody.custom(type: "demo.attachment", version: 1, payload: bytes)
        let attachment = try IMAttachmentCodec.decode(body)
        #expect(attachment.localFileURLs.map(\.relativeString) == ["AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA.pdf"])
        #expect(try IMAttachmentCodec.encode(attachment) == body)
        #expect(IMAttachmentCodec.storedBody(json) == body)
        #expect(IMAttachmentCodec.storedAttachment(json) == attachment)
        #expect(IMAttachmentCodec.storedAttachment("{") == nil)
        #expect(IMAttachmentCodec.validRemoteID("remote-1"))
        #expect(!IMAttachmentCodec.validRemoteID(""))
        #expect(!IMAttachmentCodec.validRemoteID("/tmp/image"))
        #expect(!IMAttachmentCodec.validRemoteID("FILE:///tmp/image"))
        #expect(throws: IMFailure.unsupported) {
            try IMAttachmentCodec.decode(.custom(type: "demo.attachment", version: 2, payload: bytes))
        }
        #expect(throws: IMFailure.invalidContent) {
            try IMAttachmentCodec.validate(#require(URL(string: "../AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA.pdf")))
        }
    }
}

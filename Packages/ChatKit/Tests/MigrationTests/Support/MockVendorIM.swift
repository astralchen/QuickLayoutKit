@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation

/// 受限的第三方 SDK 模拟。仅承诺增量补拉和媒体传输，不把模拟库内部的幂等、查询及序号暴露给业务层。
typealias MockVendorIM = MockIMAdapter<MockVendorSDK>

enum MockVendorSDK: MockIMEndpoint {
    static let namespace = "Vendor"
    static let capabilities: IMCapabilities = []

    enum Fault: Sendable {
        case disconnected, forbidden, invalidMessage, unsupportedType, tokenRevoked, ackTimeout
    }

    static func outcome(_ fault: Fault) -> MockIMSendOutcome {
        switch fault {
        case .disconnected: .beforeCommit(.offline)
        case .forbidden: .beforeCommit(.rejected)
        case .invalidMessage: .beforeCommit(.invalidContent)
        case .unsupportedType: .beforeCommit(.unsupported)
        case .tokenRevoked: .expired
        case .ackTimeout: .lostConfirmation
        }
    }

    /// 模拟 SDK 的原生文本与自定义二进制扩展。保留客户端标识及资源映射，禁止把本地化键直接发给外部。
    private enum Content {
        case text(String)
        case custom(Data)

        init(_ body: IMBody) throws {
            switch body {
            case .text(let text): self = .text(text)
            case .localized: throw IMFailure.unsupported
            case .custom, .rich: self = .custom(try JSONEncoder().encode(body))
            }
        }

        func decode() throws -> IMBody {
            switch self {
            case .text(let text): .text(text)
            case .custom(let bytes): try JSONDecoder().decode(IMBody.self, from: bytes)
            }
        }
    }

    static func submit(_ request: IMSendRequest, to remote: MockRemoteIMProvider) async throws -> IMEnvelope {
        let content = try Content(request.body)
        let message = IMSendRequest(conversation: request.conversation, sender: request.sender,
                                    clientID: request.clientID, body: try content.decode(), time: request.time,
                                    remoteResources: request.remoteResources)
        return try await remote.send(message)
    }
}

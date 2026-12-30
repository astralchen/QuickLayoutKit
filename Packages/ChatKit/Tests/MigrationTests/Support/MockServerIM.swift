@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation

/// 只在隔离测试中注入。通过 JSON 请求和确认验证自建服务边界，不建立真实网络连接。
typealias MockServerIM = MockIMAdapter<MockServerAPI>

enum MockServerAPI: MockIMEndpoint {
    static let namespace = "SelfHosted"
    static let capabilities: IMCapabilities = [.idempotentSend, .lookup, .continuousSequence, .receipts]

    /// 模拟明确的服务端响应与链路故障，超时发生在服务端提交之后。
    enum Fault: Sendable {
        case offline, unauthorized, forbidden, conflict, malformed, responseTimeout
    }

    static func outcome(_ fault: Fault) -> MockIMSendOutcome {
        switch fault {
        case .offline: .beforeCommit(.offline)
        case .unauthorized: .expired
        case .forbidden: .beforeCommit(.rejected)
        case .conflict: .beforeCommit(.identityConflict)
        case .malformed: .beforeCommit(.invalidContent)
        case .responseTimeout: .lostConfirmation
        }
    }

    struct Submission: Codable {
        let idempotencyKey: String
        let message: IMSendRequest
    }

    /// 模拟服务端校验身份和幂等键，最终由账号独立事件库在同一写事务中查重和分配序号。
    static func receive(_ data: Data, remote: MockRemoteIMProvider) async throws -> Data {
        guard let body = try? JSONDecoder().decode(Submission.self, from: data),
              !body.idempotencyKey.isEmpty else { throw IMFailure.invalidContent }
        guard body.idempotencyKey == body.message.clientID else { throw IMFailure.identityConflict }
        let item = try await remote.send(body.message)
        return try JSONEncoder().encode(item)
    }

    static func submit(_ request: IMSendRequest, to remote: MockRemoteIMProvider) async throws -> IMEnvelope {
        let data = try JSONEncoder().encode(Submission(idempotencyKey: request.clientID, message: request))
        let response = try await receive(data, remote: remote)
        guard let item = try? JSONDecoder().decode(IMEnvelope.self, from: response),
              item.request == request, (item.sequence ?? 0) > 0 else { throw IMFailure.unknownResult }
        return item
    }
}

/// 只有自建模拟端支持有序历史和双向回执。不要让能力受限的 SDK 通过协议推导出这些能力。
extension MockIMAdapter: IMHistoryTransport, IMReceiptTransport, IMReceiptHistoryTransport where Endpoint == MockServerAPI {
    func history(conversation: String, before cursor: String?, limit: Int) async throws -> IMBatch {
        let peer = try directory.peer(conversation)
        let page = try await perform { try await $0.history(conversation: peer, before: cursor, limit: limit) }
        return IMBatch(messages: try page.messages.map(local), cursor: page.cursor)
    }

    func markRead(conversation: String, through serverID: String) async throws {
        let peer = try directory.peer(conversation)
        try await perform { try await $0.markRead(conversation: peer, through: serverID) }
    }

    func receipts(after cursor: String?, limit: Int) async throws -> IMReceiptPage {
        let page = try await perform { try await $0.receipts(after: cursor, limit: limit) }
        let receipts = try page.receipts.map { value in
            IMReceipt(conversation: try directory.contact(value.conversation), clientID: value.clientID,
                      serverID: value.serverID, kind: value.kind)
        }
        return IMReceiptPage(receipts: receipts, cursor: page.cursor)
    }
}

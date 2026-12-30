import Foundation

/// 网络层只接收可传输的语义，不暴露 GRDB 行、页面对象或本机文件路径。
package enum IMBody: Codable, Equatable, Sendable {
    case text(String)
    case rich(MessageText)
    case localized(String)
    case custom(type: String, version: Int, payload: Data)

    package var summary: String {
        switch self {
        case .text(let value), .localized(let value): value
        case .rich(let value): value.text
        case .custom(let type, _, _): type
        }
    }
}

package struct IMSendRequest: Codable, Equatable, Sendable {
    package init(conversation: String, sender: String, clientID: String, body: IMBody, time: Int64, automaticReplyTo: String? = nil, remoteResources: [String: String]? = nil) {
        self.conversation = conversation
        self.sender = sender
        self.clientID = clientID
        self.body = body
        self.time = time
        self.automaticReplyTo = automaticReplyTo
        self.remoteResources = remoteResources
    }

    package let conversation: String
    package let sender: String
    package let clientID: String
    package let body: IMBody
    package let time: Int64
    /// 模拟自动回复可以关联原发送请求，删除后不展示迟到的合成内容。
    package var automaticReplyTo: String? = nil
    /// 可选上传适配器将载荷中的资源名映射到远端标识。只在传输时携带，禁止使用沙盒路径。
    package var remoteResources: [String: String]? = nil
}

/// 后台确认只代表服务端接受。设备送达和阅读由独立事件推进。
package struct IMEnvelope: Codable, Equatable, Sendable {
    package init(request: IMSendRequest, serverID: String, sequence: Int64?, time: Int64) {
        self.request = request
        self.serverID = serverID
        self.sequence = sequence
        self.time = time
    }

    package let request: IMSendRequest
    package let serverID: String
    package let sequence: Int64?
    package let time: Int64
}

package enum IMEvent: Sendable, Equatable {
    case message(IMEnvelope)
    case delivered(conversation: String, clientID: String)
    case read(conversation: String, clientID: String)
    case typing(conversation: String, active: Bool)
    case connection(Bool)
    case syncRequired
    /// 凭证已失效，必须结束本次登录。普通断线仍可重连。
    case authorizationExpired
}

/// 仅增量接口可以报告检查点失效。网络、内容或身份错误不得触发从头补拉。
package enum IMSyncFailure: Error, Equatable {
    case cursorExpired
}

package enum IMFailure: Error, Equatable {
    case offline, rejected, unknownResult, identityConflict, unsupported, invalidContent
}

package struct IMCapabilities: OptionSet, Sendable {
    package init(rawValue: Int) {
        self.rawValue = rawValue
    }

    package let rawValue: Int
    package static let idempotentSend = Self(rawValue: 1)
    package static let continuousSequence = Self(rawValue: 2)
    package static let receipts = Self(rawValue: 4)
    package static let lookup = Self(rawValue: 8)
    /// 只用于与本机账号共用媒体目录的模拟服务。外部服务不得将远端文件名作为本机引用。
    package static let localMedia = Self(rawValue: 16)
    package static let mediaTransfer = Self(rawValue: 32)
    package static let history = Self(rawValue: 64)
    package static let authentication = Self(rawValue: 128)
}

package struct IMBatch: Sendable {
    package init(messages: [IMEnvelope], cursor: String?) {
        self.messages = messages
        self.cursor = cursor
    }

    package let messages: [IMEnvelope]
    package let cursor: String?
}

/// 一个账号只有一个事件消费者。适配器负责将厂商回调或 WebSocket 数据包转为业务事件。
package protocol IMProvider: Sendable {
    var capabilities: IMCapabilities { get }
    /// 连接中断可保留原流。流已结束时，下次读取必须提供可在建连前订阅的新流。
    var events: AsyncStream<IMEvent> { get }
    func connect() async throws
    func disconnect() async
    func send(_ request: IMSendRequest) async throws -> IMEnvelope
    func lookup(clientID: String) async throws -> IMEnvelope?
    func changes(after cursor: String?, limit: Int) async throws -> IMBatch
}

/// 仅限模块内与当前账号共用媒体目录的模拟端。此协议不随外部适配器接口公开。
/// 远端模拟端即使复用本机日志，也不能继承本机文件的访问权限。
package protocol IMAccountMediaProvider: IMProvider, Actor {
    /// 仅由创建本地后台的会话在归还账号目录前调用。普通断线仍允许重连。
    func finishAccount() async
}

/// 可选能力直接由协议实现推导，避免适配器声明的能力与实际可调用的接口不一致。
extension IMProvider {
    package var availableCapabilities: IMCapabilities {
        var result = capabilities.subtracting([.localMedia, .mediaTransfer, .history, .authentication])
        if self is any IMAccountMediaProvider { result.insert(.localMedia) }
        if self is any IMMediaTransport { result.insert(.mediaTransfer) }
        if self is any IMHistoryTransport { result.insert(.history) }
        if self is any IMAuthentication { result.insert(.authentication) }
        return result
    }
}

/// 同一业务账号接入多个后台时，使用稳定的后台、租户和远端账号身份隔离主库及资源。
/// 不能使用会轮换的访问令牌或临时连接 ID。未声明该协议的存量适配器保持原目录。
package protocol IMAccountBinding: Sendable {
    var boundAccount: String { get }
    var storageScope: String { get }
}

/// 凭证交给适配器，业务库不持有厂商密钥。
package protocol IMAuthentication: Sendable {
    func login(account: String, credential: Data) async throws
    /// 主动续期。仅在原登录已无法继续时返回 rejected，临时网络故障返回 offline。
    func refreshCredential() async throws
    func logout() async
}

package protocol IMHistoryTransport: Sendable {
    func history(conversation: String, before cursor: String?, limit: Int) async throws -> IMBatch
}

/// 上报当前账号本人已读。服务端必须按会话幂等取较新的位置，不能按服务端 ID 的字典序比较。
package protocol IMReceiptTransport: Sendable {
    func markRead(conversation: String, through serverID: String) async throws
}

/// 按账号补拉回执，与消息增量使用独立的游标。回执必须同时匹配会话和消息身份。
package struct IMReceipt: Sendable {
    package init(conversation: String, clientID: String, serverID: String, kind: Kind) {
        self.conversation = conversation
        self.clientID = clientID
        self.serverID = serverID
        self.kind = kind
    }

    /// 前两种描述对方对发件的处理。本人在其他端的阅读位置只能指向有序入站消息。
    package enum Kind: Int, Sendable { case delivered = 1, read = 2, ownRead = 3 }
    package let conversation: String
    package let clientID: String
    package let serverID: String
    package let kind: Kind
}

package struct IMReceiptPage: Sendable {
    package init(receipts: [IMReceipt], cursor: String?) {
        self.receipts = receipts
        self.cursor = cursor
    }

    package let receipts: [IMReceipt]
    package let cursor: String?
}

package protocol IMReceiptHistoryTransport: Sendable {
    func receipts(after cursor: String?, limit: Int) async throws -> IMReceiptPage
}

package protocol IMMediaTransport: Sendable {
    /// 同一账号下相同 resourceID 可重复提交。实现应返回稳定的远端标识。
    func upload(file: URL, resourceID: String) async throws -> String
    /// 实现须响应任务取消，完整写入指定的新文件后才能返回。远端标识由适配器解释。
    func download(remoteID: String, to destination: URL) async throws
}

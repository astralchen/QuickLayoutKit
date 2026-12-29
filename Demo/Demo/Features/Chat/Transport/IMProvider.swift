import Foundation

/// 网络层只接收可传输的语义，不暴露 GRDB 行、页面对象或本机文件路径。
enum IMBody: Codable, Equatable, Sendable {
    case text(String)
    case rich(MessageText)
    case localized(String)
    case custom(type: String, version: Int, payload: Data)

    var summary: String {
        switch self {
        case .text(let value), .localized(let value): value
        case .rich(let value): value.text
        case .custom(let type, _, _): type
        }
    }
}

struct IMSendRequest: Codable, Equatable, Sendable {
    let conversation: String
    let sender: String
    let clientID: String
    let body: IMBody
    let time: Int64
    /// 模拟自动回复可以关联原发送请求，删除后不展示迟到的合成内容。
    var automaticReplyTo: String? = nil
    /// 可选上传适配器将载荷中的资源名映射到远端标识。只在传输时携带，禁止使用沙盒路径。
    var remoteResources: [String: String]? = nil
}

/// 后台确认只代表服务端接受。设备送达和阅读由独立事件推进。
struct IMEnvelope: Codable, Equatable, Sendable {
    let request: IMSendRequest
    let serverID: String
    let sequence: Int64?
    let time: Int64
}

enum IMEvent: Sendable, Equatable {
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
enum IMSyncFailure: Error, Equatable {
    case cursorExpired
}

enum IMFailure: Error, Equatable {
    case offline, rejected, unknownResult, identityConflict, unsupported, invalidContent
}

struct IMCapabilities: OptionSet, Sendable {
    let rawValue: Int
    static let idempotentSend = Self(rawValue: 1)
    static let continuousSequence = Self(rawValue: 2)
    static let receipts = Self(rawValue: 4)
    static let lookup = Self(rawValue: 8)
    /// 只用于与本机账号共用媒体目录的模拟服务。外部服务不得将远端文件名作为本机引用。
    static let localMedia = Self(rawValue: 16)
    static let mediaTransfer = Self(rawValue: 32)
    static let history = Self(rawValue: 64)
    static let authentication = Self(rawValue: 128)
}

struct IMBatch: Sendable {
    let messages: [IMEnvelope]
    let cursor: String?
}

/// 一个账号只有一个事件消费者。适配器负责将厂商回调或 WebSocket 数据包转为业务事件。
protocol IMProvider: Sendable {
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
protocol IMAccountMediaProvider: IMProvider, Actor {}

/// 可选能力直接由协议实现推导，避免适配器声明的能力与实际可调用的接口不一致。
extension IMProvider {
    var availableCapabilities: IMCapabilities {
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
protocol IMAccountBinding: Sendable {
    var boundAccount: String { get }
    var storageScope: String { get }
}

/// 凭证交给适配器，业务库不持有厂商密钥。
protocol IMAuthentication: Sendable {
    func login(account: String, credential: Data) async throws
    /// 主动续期。仅在原登录已无法继续时返回 rejected，临时网络故障返回 offline。
    func refreshCredential() async throws
    func logout() async
}

protocol IMHistoryTransport: Sendable {
    func history(conversation: String, before cursor: String?, limit: Int) async throws -> IMBatch
}

/// 上报当前账号本人已读。服务端必须按会话幂等取较新的位置，不能按服务端 ID 的字典序比较。
protocol IMReceiptTransport: Sendable {
    func markRead(conversation: String, through serverID: String) async throws
}

/// 按账号补拉回执，与消息增量使用独立的游标。回执必须同时匹配会话和消息身份。
struct IMReceipt: Sendable {
    /// 前两种描述对方对发件的处理。本人在其他端的阅读位置只能指向有序入站消息。
    enum Kind: Int, Sendable { case delivered = 1, read = 2, ownRead = 3 }
    let conversation: String
    let clientID: String
    let serverID: String
    let kind: Kind
}

struct IMReceiptPage: Sendable {
    let receipts: [IMReceipt]
    let cursor: String?
}

protocol IMReceiptHistoryTransport: Sendable {
    func receipts(after cursor: String?, limit: Int) async throws -> IMReceiptPage
}

protocol IMMediaTransport: Sendable {
    /// 同一账号下相同 resourceID 可重复提交。实现应返回稳定的远端标识。
    func upload(file: URL, resourceID: String) async throws -> String
    /// 实现须响应任务取消，完整写入指定的新文件后才能返回。远端标识由适配器解释。
    func download(remoteID: String, to destination: URL) async throws
}

@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
import Foundation

/// 模拟接入层只接受预先登记的一对一联系人，双向映射必须唯一，不能把未知发送者归入当前会话。
struct MockIMDirectory: Sendable {
    let account: String
    let user: String
    private let peers: [String: String]
    private let contacts: [String: String]

    init(account: String, user: String, peers: [String: String]) throws {
        guard !account.isEmpty, !user.isEmpty, peers[account] == nil, peers[""] == nil,
              !peers.values.contains(user), !peers.values.contains(""),
              Set(peers.values).count == peers.count else { throw IMFailure.invalidContent }
        self.account = account
        self.user = user
        self.peers = peers
        contacts = Dictionary(uniqueKeysWithValues: peers.map { ($1, $0) })
    }

    func peer(_ conversation: String) throws -> String {
        guard let id = peers[conversation] else { throw IMFailure.rejected }
        return id
    }

    func contact(_ peer: String) throws -> String {
        guard let id = contacts[peer] else { throw IMFailure.identityConflict }
        return id
    }

    func outgoing(_ request: IMSendRequest) throws -> IMSendRequest {
        guard request.sender == account, !request.clientID.isEmpty, request.automaticReplyTo == nil else {
            throw IMFailure.rejected
        }
        return IMSendRequest(conversation: try peer(request.conversation), sender: user, clientID: request.clientID,
                             body: request.body, time: request.time, remoteResources: request.remoteResources)
    }

    func incoming(_ item: IMEnvelope, ordered: Bool) throws -> IMEnvelope {
        let request = item.request
        let id = try contact(request.conversation)
        guard request.sender == user || request.sender == request.conversation,
              !request.clientID.isEmpty, !item.serverID.isEmpty else { throw IMFailure.identityConflict }
        let local = IMSendRequest(conversation: id, sender: request.sender == user ? account : id,
                                  clientID: request.clientID, body: request.body, time: request.time,
                                  automaticReplyTo: request.automaticReplyTo, remoteResources: request.remoteResources)
        return IMEnvelope(request: local, serverID: item.serverID, sequence: ordered ? item.sequence : nil, time: item.time)
    }
}

/// 明确区分提交前失败和已落库但丢失确认，避免误把超时当成可以重发的离线错误。
enum MockIMSendOutcome: Sendable {
    case beforeCommit(IMFailure)
    case lostConfirmation
    case expired
}

protocol MockIMEndpoint: Sendable {
    associatedtype Fault: Sendable
    static var namespace: String { get }
    static var capabilities: IMCapabilities { get }
    static func outcome(_ fault: Fault) -> MockIMSendOutcome
    static func submit(_ request: IMSendRequest, to remote: MockRemoteIMProvider) async throws -> IMEnvelope
}

/// 一次登录对应一个实例，底层媒体和事件按后台及远端账号分开。凭证只在内存中使用。
actor MockIMAdapter<Endpoint: MockIMEndpoint>: IMProvider, IMAuthentication, IMVerifiedMediaTransport, IMAccountBinding {
    nonisolated var boundAccount: String { directory.account }
    nonisolated var storageScope: String { Endpoint.namespace + "/" + directory.user }
    nonisolated var capabilities: IMCapabilities { Endpoint.capabilities }
    nonisolated let events: AsyncStream<IMEvent>
    private let output: AsyncStream<IMEvent>.Continuation
    let directory: MockIMDirectory
    private let remote: MockRemoteIMProvider
    private var initialCredential: Data?
    private var credential: Data?
    private let renew: @Sendable (Data) async throws -> Data
    private var bridge: Task<Void, Never>?
    private var online = false
    private var closed = false
    private var generation = UUID()
    private var fault: Endpoint.Fault?

    init(root: URL, directory: MockIMDirectory, credential: Data, autoReply: Bool = false,
         renew: @escaping @Sendable (Data) async throws -> Data = { _ in Data(UUID().uuidString.utf8) }) throws {
        guard !credential.isEmpty else { throw IMFailure.rejected }
        self.directory = directory
        initialCredential = credential
        self.renew = renew
        remote = try MockRemoteIMProvider(account: directory.user, root: root.appendingPathComponent(Endpoint.namespace),
                                          autoReply: autoReply)
        (events, output) = AsyncStream.makeStream(of: IMEvent.self)
    }

    deinit { bridge?.cancel() }

    func login(account: String, credential: Data) throws {
        guard !closed, account == directory.account, credential == initialCredential else { throw IMFailure.rejected }
        initialCredential = nil
        self.credential = credential
    }

    func refreshCredential() async throws {
        guard let credential, !closed else { throw IMFailure.rejected }
        let next = try await renew(credential)
        guard !closed, self.credential == credential else { throw CancellationError() }
        guard !next.isEmpty else { throw IMFailure.rejected }
        self.credential = next
    }

    func logout() async {
        guard !closed else { return }
        closed = true
        initialCredential = nil
        credential = nil
        bridge?.cancel()
        output.finish()
        if online { await disconnect() }
    }

    func connect() async throws {
        guard credential != nil, !closed else { throw IMFailure.rejected }
        guard !online else { return }
        if bridge == nil {
            let stream = remote.events
            bridge = Task { [weak self] in
                for await event in stream {
                    guard !Task.isCancelled, let self else { break }
                    await self.forward(event)
                }
            }
        }
        let token = generation
        await remote.connect()
        guard token == generation, !closed else {
            await remote.disconnect()
            throw CancellationError()
        }
        online = true
    }

    func disconnect() async {
        online = false
        generation = UUID()
        await remote.disconnect()
    }

    /// 过期通知独立于普通补拉，不能等待下一次发送才撤销权限。
    func expire() {
        guard credential != nil, !closed else { return }
        credential = nil
        generation = UUID()
        output.yield(.authorizationExpired)
    }

    func failNextSend(_ fault: Endpoint.Fault) { self.fault = fault }

    private func forward(_ event: IMEvent) {
        guard credential != nil, !closed else { return }
        do {
            switch event {
            case .message(let item): output.yield(.message(try local(item)))
            case .typing(let peer, let active): output.yield(.typing(conversation: try directory.contact(peer), active: active))
            case .delivered(let peer, let id):
                if capabilities.contains(.receipts) { output.yield(.delivered(conversation: try directory.contact(peer), clientID: id)) }
            case .read(let peer, let id):
                if capabilities.contains(.receipts) { output.yield(.read(conversation: try directory.contact(peer), clientID: id)) }
            case .authorizationExpired: expire()
            case .connection, .syncRequired: output.yield(event)
            }
        } catch {
            // 回调无法映射时改由持久增量核对，不能跳过该页推进游标。
            output.yield(.syncRequired)
        }
    }

    func local(_ item: IMEnvelope) throws -> IMEnvelope {
        try directory.incoming(item, ordered: capabilities.contains(.continuousSequence))
    }

    /// 所有远端操作共用本次连接的身份检查，断线或登出后忽略迟到结果。
    func perform<Value: Sendable>(_ operation: (MockRemoteIMProvider) async throws -> Value) async throws -> Value {
        guard credential != nil, !closed else { throw IMFailure.rejected }
        guard online else { throw IMFailure.offline }
        let token = generation
        let result = try await operation(remote)
        guard token == generation, !closed else { throw CancellationError() }
        return result
    }

    func send(_ request: IMSendRequest) async throws -> IMEnvelope {
        let outgoing = try directory.outgoing(request)
        let result = try await perform { remote in
            let outcome = fault.map(Endpoint.outcome)
            fault = nil
            switch outcome {
            case .expired:
                expire()
                throw IMFailure.rejected
            case .beforeCommit(let failure): throw failure
            case .lostConfirmation, nil: break
            }
            let item = try await Endpoint.submit(outgoing, to: remote)
            if case .lostConfirmation = outcome { throw IMFailure.unknownResult }
            return item
        }
        let confirmed = try local(result)
        guard confirmed.request == request else { throw IMFailure.identityConflict }
        return confirmed
    }

    func lookup(clientID: String) async throws -> IMEnvelope? {
        guard capabilities.contains(.lookup) else { throw IMFailure.unsupported }
        let item = try await perform { try await $0.lookup(clientID: clientID) }
        return try item.map(local)
    }

    func changes(after cursor: String?, limit: Int) async throws -> IMBatch {
        let page = try await perform { try await $0.changes(after: cursor, limit: limit) }
        return IMBatch(messages: try page.messages.map(local), cursor: page.cursor)
    }

    func upload(file: URL, resourceID: String) async throws -> String {
        try await perform { try await $0.upload(file: file, resourceID: resourceID) }
    }

    func download(remoteID: String, to destination: URL) async throws {
        try await perform { try await $0.download(remoteID: remoteID, to: destination) }
    }

    func fingerprint(remoteID: String) async throws -> IMMediaFingerprint {
        try await perform { try await $0.fingerprint(remoteID: remoteID) }
    }
}

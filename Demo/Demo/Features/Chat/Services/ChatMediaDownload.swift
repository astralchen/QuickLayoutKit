import CryptoKit
import Foundation

extension ChatMediaStorage {
    /// 远端 ID 永远不拼入路径。对消息和资源身份做稳定映射，重试时可以复用已完整落盘的文件。
    private func downloadName(request: IMSendRequest, token: URL, remote: String) throws -> URL {
        let key = [request.conversation, request.sender, request.clientID, token.lastPathComponent, remote]
        let bytes = SHA256.hash(data: try JSONEncoder().encode(key))
        let id = bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
        let suffix = token.pathExtension.isEmpty ? "" : "." + token.pathExtension
        guard let name = URL(string: id.uuidString + suffix) else { throw IMFailure.invalidContent }
        return name
    }

    /// 先在同卷临时文件中下载，校验通过后才发布。中断只清理本次临时文件，已完成部分可供补拉复用。
    func download(request: IMSendRequest, tokens: [URL], transport: any IMMediaTransport,
                  report: ChatMediaTransfers.Report) async throws -> [String: String] {
        let manager = FileManager.default
        let attachment = try Self.decode(request.body)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw IMFailure.invalidContent
        }
        var mapping: [String: String] = [:]
        for token in tokens {
            try Task.checkCancellation()
            let key = token.lastPathComponent
            guard let remote = request.remoteResources?[key], Self.validRemoteID(remote) else {
                throw IMFailure.invalidContent
            }
            let name = try downloadName(request: request, token: token, remote: remote)
            let target = try resolve(name)
            let expected = try await (transport as? any IMVerifiedMediaTransport)?.fingerprint(remoteID: remote)
            func matches(_ url: URL) throws -> Bool {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isRegularFile == true, values.isSymbolicLink == false, let size = values.fileSize else {
                    throw IMFailure.invalidContent
                }
                if case .file(let file) = attachment, file.fileURL == token {
                    guard file.byteCount == Int64(size) else { return false }
                } else if size == 0 { return false }
                guard let expected else { return true }
                guard expected.size == Int64(size) else { return false }
                return try IMMediaFingerprint.read(url) == expected
            }
            let cached = manager.fileExists(atPath: target.path)
            if try !cached || !matches(target) {
                let temporary = root.appendingPathComponent(UUID().uuidString + ".part")
                defer { try? manager.removeItem(at: temporary) }
                try await transport.download(remoteID: remote, to: temporary)
                try Task.checkCancellation()
                guard try matches(temporary) else { throw IMFailure.invalidContent }
                try Task.checkCancellation()
                // 损坏缓存保留到新副本校验成功，替换失败时不能先删原件。
                if cached {
                    _ = try manager.replaceItemAt(target, withItemAt: temporary)
                } else {
                    try manager.moveItem(at: temporary, to: target)
                }
            }
            mapping[key] = name.lastPathComponent
            await report(mapping.count)
        }
        return mapping
    }

    static func validRemoteID(_ value: String) -> Bool {
        !value.isEmpty && !value.hasPrefix("/") && !value.lowercased().hasPrefix("file:")
    }
}

extension ChatService {
    /// 推送、增量与缺口补拉共用收件入口。下载未完成时不提交消息、未读和游标。
    func localEnvelope(_ item: IMEnvelope) async throws -> IMEnvelope {
        let request = item.request
        guard case .custom = request.body else { return item }
        if capabilities.contains(.localMedia), request.remoteResources == nil { return item }
        let database = repository.database
        // 已发送、已删除和重复推送都由仓库检查身份。已存在的消息不替换正文，也不重新下载。
        let known = try await repository.containsMessage(clientID: request.clientID)
        guard !known else { return item }
        let attachment = try ChatMediaStorage.decode(request.body)
        var seen = Set<URL>()
        let tokens = attachment.localFileURLs.filter { seen.insert($0).inserted }
        guard !tokens.isEmpty else { return item }
        guard let transport = provider as? any IMMediaTransport else { throw IMFailure.unsupported }
        guard let references = request.remoteResources, references.count == tokens.count,
              tokens.allSatisfy({ references[$0.lastPathComponent].map(ChatMediaStorage.validRemoteID) == true })
        else { throw IMFailure.invalidContent }
        let storage = ChatMediaStorage(database: database)
        let names = try await transfers.perform(.download, request: request, completed: 0, total: tokens.count) { report in
            try await storage.download(request: request, tokens: tokens, transport: transport, report: report)
        }
        let local = try attachment.mappingDraftFiles { token in
            guard let name = names[token.lastPathComponent], let url = URL(string: name) else {
                throw IMFailure.invalidContent
            }
            return url
        }
        let remote = Dictionary(uniqueKeysWithValues: names.compactMap { source, target in
            references[source].map { (target, $0) }
        })
        let mapped = IMSendRequest(conversation: request.conversation, sender: request.sender,
                                   clientID: request.clientID, body: try ChatMediaStorage.encode(local),
                                   time: request.time, automaticReplyTo: request.automaticReplyTo, remoteResources: remote)
        return IMEnvelope(request: mapped, serverID: item.serverID, sequence: item.sequence, time: item.time)
    }
}

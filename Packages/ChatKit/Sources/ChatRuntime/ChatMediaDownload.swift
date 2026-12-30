import ChatCore
import ChatStorage
import Foundation

extension ChatService {
    /// 推送、增量与缺口补拉共用收件入口。下载未完成时不提交消息、未读和游标。
    func localEnvelope(_ item: IMEnvelope) async throws -> IMEnvelope {
        let request = item.request
        guard case .custom = request.body else { return item }
        if capabilities.contains(.localMedia), request.remoteResources == nil { return item }
        let database = repository.database
        // 已发送、已删除和重复推送都由仓库检查身份。已存在的消息不替换正文，也不重新下载。
        if try await repository.skipsMediaDownload(item) { return item }
        let attachment = try IMAttachmentCodec.decode(request.body)
        var seen = Set<URL>()
        let tokens = attachment.localFileURLs.filter { seen.insert($0).inserted }
        guard !tokens.isEmpty else { return item }
        guard let transport = provider as? any IMMediaTransport else { throw IMFailure.unsupported }
        guard let references = request.remoteResources, references.count == tokens.count,
              tokens.allSatisfy({ references[$0.lastPathComponent].map(IMAttachmentCodec.validRemoteID) == true })
        else { throw IMFailure.invalidContent }
        let storage = ChatMediaStorage(database: database)
        let names = try await transfers.perform(.download, request: request, completed: 0, total: tokens.count) { report in
            try storage.prepareDownloadDirectory()
            var mapping: [String: String] = [:]
            for token in tokens {
                try Task.checkCancellation()
                let key = token.lastPathComponent
                guard let remote = references[key] else { throw IMFailure.invalidContent }
                let expected = try await (transport as? any IMVerifiedMediaTransport)?.fingerprint(remoteID: remote)
                let size: Int64?
                if case .file(let file) = attachment, file.fileURL == token {
                    size = file.byteCount
                } else {
                    size = nil
                }
                mapping[key] = try await storage.cacheResource(request: request, token: token, remote: remote,
                                                               byteCount: size, expected: expected) { temporary in
                    try await transport.download(remoteID: remote, to: temporary)
                }
                await report(mapping.count)
            }
            return mapping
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
                                   clientID: request.clientID, body: try IMAttachmentCodec.encode(local),
                                   time: request.time, automaticReplyTo: request.automaticReplyTo, remoteResources: remote)
        return IMEnvelope(request: mapped, serverID: item.serverID, sequence: item.sequence, time: item.time)
    }
}

import ChatCore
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

    /// 一批资源共用同一账号目录。下载前先排除被替换为符号链接的目录。
    package func prepareDownloadDirectory() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw IMFailure.invalidContent
        }
    }

    /// 命中已校验的缓存时不请求下载。仅在新副本完整写入并通过校验后替换原文件。
    package func cacheResource(request: IMSendRequest, token: URL, remote: String, byteCount: Int64?,
                       expected: IMMediaFingerprint?, receive: @Sendable (URL) async throws -> Void) async throws -> String {
        let manager = FileManager.default
        let name = try downloadName(request: request, token: token, remote: remote)
        let target = try resolve(name)
        func matches(_ url: URL) throws -> Bool {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink == false, let size = values.fileSize else {
                throw IMFailure.invalidContent
            }
            if let byteCount {
                guard byteCount == Int64(size) else { return false }
            } else if size == 0 { return false }
            guard let expected else { return true }
            guard expected.size == Int64(size) else { return false }
            return try IMMediaFingerprint.read(url) == expected
        }
        let cached = manager.fileExists(atPath: target.path)
        if try !cached || !matches(target) {
            let temporary = root.appendingPathComponent(UUID().uuidString + ".part")
            defer { try? manager.removeItem(at: temporary) }
            try await receive(temporary)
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
        return name.lastPathComponent
    }
}

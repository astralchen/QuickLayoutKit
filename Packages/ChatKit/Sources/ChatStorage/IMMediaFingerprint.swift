import ChatCore
import CryptoKit
import Foundation

/// 明确过期与网络失败分开处理，只有仍持有原件的发送方可以恢复远端内容。
package enum IMMediaFailure: Error, Equatable { case expired }

/// 适配器可提供远端固定内容的长度与 SHA-256。指纹必须来自上传时保存的元数据。
package protocol IMVerifiedMediaTransport: IMMediaTransport {
    func fingerprint(remoteID: String) async throws -> IMMediaFingerprint
}

/// 使用流式摘要校验不可变媒体，不将整段视频载入内存。
package struct IMMediaFingerprint: Equatable, Sendable {
    package let size: Int64
    package let digest: Data

    package static func read(_ file: URL, consume: (Data) throws -> Void = { _ in }) throws -> Self {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false else { throw IMFailure.invalidContent }
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var hash = SHA256()
        var count: Int64 = 0
        while true {
            try Task.checkCancellation()
            guard let bytes = try input.read(upToCount: 256 * 1024), !bytes.isEmpty else { break }
            try consume(bytes)
            hash.update(data: bytes)
            count += Int64(bytes.count)
        }
        return Self(size: count, digest: Data(hash.finalize()))
    }
}

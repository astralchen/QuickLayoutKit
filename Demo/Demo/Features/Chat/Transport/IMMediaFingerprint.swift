import CryptoKit
import Foundation

/// 使用流式摘要校验不可变媒体，不将整段视频载入内存。
struct IMMediaFingerprint: Equatable, Sendable {
    let size: Int64
    let digest: Data

    static func read(_ file: URL, consume: (Data) throws -> Void = { _ in }) throws -> Self {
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

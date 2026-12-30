import ChatCore
import CryptoKit
import Foundation

/// 客户端和隔离模拟端共用原有的账号目录命名规则，各自传入独立的根目录。
/// 这里只计算 URL，不创建目录，也不打开数据库。
package nonisolated enum ChatAccountDirectory {
    package static func url(for account: String, root: URL) -> URL {
        let key = SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(key, isDirectory: true)
    }
}

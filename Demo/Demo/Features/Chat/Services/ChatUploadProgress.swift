import Foundation

/// 只记录不透明的资源标识，不保存本机绝对路径。随发送任务一起删除。
struct ChatUploadProgress: Codable, Sendable {
    var resources: [String: String] = [:]
    var submitted = false

    static func decode(_ json: String?) throws -> Self? {
        guard let json else { return nil }
        return try JSONDecoder().decode(Self.self, from: Data(json.utf8))
    }
}

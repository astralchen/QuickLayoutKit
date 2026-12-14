import Foundation

/// 将页面副本转换为账号内不可变的资源。数据库及模拟服务只保存资源名，不保存沙盒绝对路径。
struct ChatMediaStorage: Sendable {
    let root: URL

    init(database: ChatDatabase) {
        root = database.directory.appendingPathComponent("Media", isDirectory: true)
    }

    /// 媒体引用只允许本模块生成的单段文件名，不能从消息载荷指定任意文件路径。
    static func validate(_ name: URL) throws {
        guard name.scheme == nil, name.baseURL == nil, name.relativeString == name.lastPathComponent,
              UUID(uuidString: name.deletingPathExtension().lastPathComponent) != nil,
              name.pathExtension.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) }) else {
            throw IMFailure.invalidContent
        }
    }

    func resolve(_ name: URL) throws -> URL {
        try Self.validate(name)
        return root.appendingPathComponent(name.lastPathComponent)
    }

    /// 暂存目录和目标目录在同一卷，传输前先复制和校验全部资源。调用方负责提交失败时的回收。
    struct Batch {
        let storage: ChatMediaStorage
        private(set) var created: [URL: URL] = [:]

        mutating func stage(_ source: URL) throws -> URL {
            if let existing = created[source] { return existing }
            let manager = FileManager.default
            guard source.isFileURL, try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw IMFailure.invalidContent
            }
            let ext = source.pathExtension.lowercased()
            let suffix = ext.isEmpty || ext.count > 12 || !ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) ? "bin" : ext
            let name = UUID().uuidString + "." + suffix
            guard let token = URL(string: name) else { throw IMFailure.invalidContent }
            let destination = try storage.resolve(token)
            try manager.createDirectory(at: storage.root, withIntermediateDirectories: true)
            let temporary = storage.root.appendingPathComponent(name + ".part")
            defer { try? manager.removeItem(at: temporary) }
            try manager.copyItem(at: source, to: temporary)
            try manager.moveItem(at: temporary, to: destination)
            created[source] = token
            return token
        }

        func discard() {
            for name in created.values {
                if let url = try? storage.resolve(name) { try? FileManager.default.removeItem(at: url) }
            }
        }
    }
}

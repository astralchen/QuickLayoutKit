import ChatCore
import Foundation

/// 将页面副本转换为账号内不可变的资源。数据库及模拟服务只保存资源名，不保存沙盒绝对路径。
package struct ChatMediaStorage: Sendable {
    package let root: URL

    // 将复制和同卷移动限制在当前存储实例，测试可精确复现写入中断，无需耗尽整台设备的空间。
    package typealias FileOperation = @Sendable (URL, URL) throws -> Void
    private let copy: FileOperation
    private let move: FileOperation

    package init(database: ChatDatabase,
         copy: @escaping FileOperation = { try FileManager.default.copyItem(at: $0, to: $1) },
         move: @escaping FileOperation = { try FileManager.default.moveItem(at: $0, to: $1) }) {
        root = database.directory.appendingPathComponent("Media", isDirectory: true)
        self.copy = copy
        self.move = move
    }

    package func resolve(_ name: URL) throws -> URL {
        try IMAttachmentCodec.validate(name)
        return root.appendingPathComponent(name.lastPathComponent)
    }

    /// 暂存目录和目标目录在同一卷，传输前先复制和校验全部资源。调用方负责提交失败时的回收。
    package struct Batch {
        package let storage: ChatMediaStorage
        package init(storage: ChatMediaStorage) { self.storage = storage }
        private(set) var created: [URL: URL] = [:]

        package mutating func stage(_ source: URL) throws -> URL {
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
            try storage.copy(source, temporary)
            try storage.move(temporary, destination)
            created[source] = token
            return token
        }

        package func discard() {
            for name in created.values {
                if let url = try? storage.resolve(name) { try? FileManager.default.removeItem(at: url) }
            }
        }
    }
}

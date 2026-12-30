import Foundation

/// 附件载荷只描述语义和资源标识。编码与校验不打开文件，也不访问账号数据库。
package nonisolated enum IMAttachmentCodec {
    private static let payloadType = "demo.attachment"
    private static let version = 1

    /// 数据表只保存附件 JSON，重建消息时使用与发送端相同的载荷头。
    package static func storedBody(_ json: String) -> IMBody {
        .custom(type: payloadType, version: version, payload: Data(json.utf8))
    }

    package static func encode(_ attachment: Attachment) throws -> IMBody {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return .custom(type: payloadType, version: version, payload: try encoder.encode(attachment))
    }

    package static func decode(_ body: IMBody) throws -> Attachment {
        guard case .custom(payloadType, version, let data) = body else { throw IMFailure.unsupported }
        let value = try JSONDecoder().decode(Attachment.self, from: data)
        for token in value.localFileURLs { try validate(token) }
        switch value {
        case .mediaGroup(let group):
            guard (1...MediaGroupAttachment.selectionLimit).contains(group.items.count),
                  group.items.allSatisfy({ $0.pixelSize.width > 0 && $0.pixelSize.height > 0 && ($0.kind.duration ?? 1) > 0 })
            else { throw IMFailure.invalidContent }
        case .link(let link): guard LinkAttachment.accepts(link.url) else { throw IMFailure.invalidContent }
        case .file(let file): guard !file.displayName.isEmpty else { throw IMFailure.invalidContent }
        case .audio(let audio): guard audio.duration > 0 else { throw IMFailure.invalidContent }
        }
        return value
    }

    /// 仅用于读取已入库的附件。损坏或无法识别时交给读取方处理，收发与写入仍须严格校验。
    package static func storedAttachment(_ json: String) -> Attachment? {
        try? decode(storedBody(json))
    }

    /// 媒体引用只允许本模块生成的单段文件名，不能从消息载荷指定任意文件路径。
    package static func validate(_ name: URL) throws {
        guard name.scheme == nil, name.baseURL == nil, name.relativeString == name.lastPathComponent,
              UUID(uuidString: name.deletingPathExtension().lastPathComponent) != nil,
              name.pathExtension.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) }) else {
            throw IMFailure.invalidContent
        }
    }

    /// 远端标识只用于传输映射，不能视为本地路径。
    package static func validRemoteID(_ value: String) -> Bool {
        !value.isEmpty && !value.hasPrefix("/") && !value.lowercased().hasPrefix("file:")
    }
}

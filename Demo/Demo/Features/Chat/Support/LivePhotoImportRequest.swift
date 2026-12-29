import Photos
import PhotosUI
import UniformTypeIdentifiers

/// 单项实况导入持有取消状态；取消后等待系统回调或资源写入退出，才允许调用方释放导入槽位。
@MainActor
final class LivePhotoImportRequest {
    struct Resources: Sendable {
        let photo: URL
        let video: URL
    }

    // PHPicker 可同时提供实况资源包和静态 JPEG。资源包没有声明遵循 UTType.livePhoto。
    nonisolated static let bundleIdentifier = "com.apple.live-photo-bundle"

    static func supports(_ provider: NSItemProvider) -> Bool {
        provider.registeredTypeIdentifiers.contains(bundleIdentifier)
            || provider.hasItemConformingToTypeIdentifier(UTType.livePhoto.identifier)
    }

    private var cancelled = false
    private let authorizeOriginal: @MainActor () async -> PHAuthorizationStatus

    init(authorizeOriginal: @escaping @MainActor () async -> PHAuthorizationStatus = ChatMediaPermissions.readOriginal) {
        self.authorizeOriginal = authorizeOriginal
    }

    func cancel() {
        cancelled = true
    }

    /// 使用提供者返回的同一个 PHLivePhoto 导出照片与视频，避免混用调整前后的资源。
    func load(provider: NSItemProvider, makeURL: (String) -> URL) async throws -> Resources {
        try checkCancellation()
        if provider.registeredTypeIdentifiers.contains(Self.bundleIdentifier) {
            let target = makeURL("pvt").deletingPathExtension()
            let pair = try await Self.copyBundle(provider, target: target)
            do {
                try checkCancellation()
                try await validate(pair)
                try checkCancellation()
                return pair
            } catch {
                await Self.remove([pair.photo, pair.video])
                throw error
            }
        }
        let livePhoto: PHLivePhoto = try await withCheckedThrowingContinuation { continuation in
            // iOS 27.1 的类加载也会调用异常的 readableTypeIdentifiersForItemProvider。
            // 使用明确类型的兼容接口绕过该查询；接口不返回 Progress，取消后等待回调再丢弃结果。
            provider.loadItem(forTypeIdentifier: UTType.livePhoto.identifier, options: nil) { object, error in
                if let photo = object as? PHLivePhoto { continuation.resume(returning: photo) }
                else { continuation.resume(throwing: error ?? CocoaError(.fileReadCorruptFile)) }
            }
        }
        try checkCancellation()
        return try await export(livePhoto, makeURL: makeURL)
    }

    /// 系统临时目录只在回调内有效。复制在提供者回调内完成，保留文件原始格式。
    private static func copyBundle(_ provider: NSItemProvider, target: URL) async throws -> Resources {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: bundleIdentifier) { @Sendable directory, error in
                guard let directory else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadCorruptFile))
                    return
                }
                continuation.resume(with: Result { try copyPair(in: directory, target: target) })
            }
        }
    }

    /// 只接受同一资源包中唯一的一组普通文件，不跟随符号链接，不混用多组照片或视频。
    nonisolated static func copyPair(in directory: URL, target: URL) throws -> Resources {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys),
                                                    options: .skipsHiddenFiles).filter { url in
            let values = try url.resourceValues(forKeys: keys)
            return values.isRegularFile == true && values.isSymbolicLink != true
        }
        func source(_ type: UTType) throws -> URL {
            let candidates = files.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: type) == true }
            guard candidates.count == 1, let match = candidates.first else { throw CocoaError(.fileReadCorruptFile) }
            return match
        }
        let photo = try source(.image)
        let video = try source(.movie)
        let pair = Resources(photo: target.appendingPathExtension(photo.pathExtension.lowercased()),
                             video: target.appendingPathExtension(video.pathExtension.lowercased()))
        try manager.copyItem(at: photo, to: pair.photo)
        do {
            try manager.copyItem(at: video, to: pair.video)
            return pair
        } catch {
            try? manager.removeItem(at: pair.photo)
            throw error
        }
    }

    /// 在交给草稿前让 PhotoKit 重建实况，避免把不匹配或损坏的两个文件标记为实况。
    private func validate(_ pair: Resources) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHLivePhoto.request(withResourceFileURLs: [pair.photo, pair.video], placeholderImage: nil,
                                targetSize: CGSize(width: 160, height: 160), contentMode: .aspectFit) { photo, info in
                guard info[PHLivePhotoInfoIsDegradedKey] as? Bool != true else { return }
                if photo != nil { continuation.resume() }
                else { continuation.resume(throwing: info[PHLivePhotoInfoErrorKey] as? Error ?? CocoaError(.fileReadCorruptFile)) }
            }
        }
    }

    /// 循环等效果可能只交付 GIF/MOV；经授权读取所选资源的真实类型和原始配对。
    /// 标识仅用于定位所选资源，必须由 PhotoKit 确认 photoLive 才导出实况。
    func loadOriginalIfAvailable(assetIdentifier: String, makeURL: (String) -> URL) async throws -> Resources? {
        try checkCancellation()
        let status = await authorizeOriginal()
        try checkCancellation()
        guard status == .authorized || status == .limited,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetIdentifier], options: nil).firstObject,
              asset.mediaType == .image, asset.mediaSubtypes.contains(.photoLive) else { return nil }
        // .photo 与 .pairedVideo 是同一资源的原始配对，不混用编辑后的 fullSize 资源。
        return try await export(PHAssetResource.assetResources(for: asset), makeURL: makeURL)
    }

    /// 导出同一系统实况对象的配对资源，也供真实资源的回归测试复用。
    func export(_ livePhoto: PHLivePhoto, makeURL: (String) -> URL) async throws -> Resources {
        try await export(PHAssetResource.assetResources(for: livePhoto), makeURL: makeURL)
    }

    private func export(_ resources: [PHAssetResource], makeURL: (String) -> URL) async throws -> Resources {
        try checkCancellation()
        guard let photo = resources.first(where: { $0.type == .photo }),
              let video = resources.first(where: { $0.type == .pairedVideo }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let result = Resources(
            photo: makeURL(UTType(photo.uniformTypeIdentifier)?.preferredFilenameExtension ?? "heic"),
            video: makeURL(UTType(video.uniformTypeIdentifier)?.preferredFilenameExtension ?? "mov"))
        do {
            try await write(photo, to: result.photo)
            try checkCancellation()
            try await write(video, to: result.video)
            try checkCancellation()
            return result
        } catch {
            await Self.remove([result.photo, result.video])
            throw error
        }
    }

    /// writeData 没有取消接口；完成回调之前不得删除目标或归还导入槽位。
    private func write(_ resource: PHAssetResource, to url: URL) async throws {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
    }

    private func checkCancellation() throws {
        try Task.checkCancellation()
        if cancelled { throw CancellationError() }
    }

    @concurrent static func remove(_ urls: [URL]) async {
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }
}

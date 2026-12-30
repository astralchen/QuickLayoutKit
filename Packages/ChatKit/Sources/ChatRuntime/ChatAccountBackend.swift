import ChatCore
import ChatStorage
import Foundation

/// 只有内置后台能在账号准备好后取得本地目录、序号下限和媒体存储。注入端沿用自己的资源范围。
enum ChatAccountBackend: Sendable {
    typealias LocalFactory = @Sendable (URL, [String: Int64], ChatMediaStorage) throws -> any IMAccountMediaProvider
    case local(LocalFactory)
    case injected(any IMProvider, credential: Data?)

    var binding: (any IMAccountBinding)? {
        guard case let .injected(provider, _) = self else { return nil }
        return provider as? any IMAccountBinding
    }

    /// 先在切换前拒绝错绑，直接创建账号环境时也执行同一校验。
    static func validate(account: String, binding: (any IMAccountBinding)?) throws {
        guard !account.isEmpty else { throw ChatDatabase.Failure.wrongAccount }
        if let binding, binding.boundAccount != account || binding.storageScope.isEmpty {
            throw IMFailure.rejected
        }
    }

    /// 显式注入的后台自行管理媒体，即使它有读取当前账号资源的能力也不改变启动清理策略。
    var ownsMedia: Bool {
        if case .local = self { return true }
        return false
    }

    func makeProvider(in repository: ChatMessageRepository) async throws -> any IMProvider {
        switch self {
        case .injected(let provider, _):
            return provider
        case .local(let make):
            let database = repository.database
            let floor = try await repository.sampleSequenceFloor()
            return try make(database.directory, floor, ChatMediaStorage(database: database))
        }
    }
}

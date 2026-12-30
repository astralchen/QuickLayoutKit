@testable import ChatRuntime
@testable import ChatStorage
@testable import Demo

extension ChatMessageRepository {
    /// 在旧库样本上直接复用正式装配的资源准备和包内导入流程。
    @available(iOS 16, *)
    @MainActor func importSamples() async throws {
        let contacts = [ChatContact.alex, .lin, .chen].map(\.rawValue)
        try await ChatSession.importSamples(contacts, into: self, seed: ChatSession.prepareSample)
    }
}

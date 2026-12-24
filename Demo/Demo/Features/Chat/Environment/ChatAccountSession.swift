import Foundation

/// 窗口只拥有页面和订阅。退出时先撤下旧内容，返回各窗口已入队的设置和草稿任务。
@MainActor
protocol ChatAccountWindow: AnyObject {
    func leaveAccount() -> [Task<Void, Never>]
    func enterAccount(_ environment: ChatEnvironment)
}

/// 宿主按账号切换，所有场景共享同一次登录。退出后保持未登录，不能退回旧 Demo 数据源。
@MainActor
final class ChatAccountSession {
    private let root: URL
    private(set) var current: ChatEnvironment?
    private var opening: ChatEnvironment?
    private var closing: Task<Void, Never>?
    private var request = UUID()
    private let windows = NSHashTable<AnyObject>.weakObjects()

    init(root: URL, initial: ChatEnvironment? = nil) {
        self.root = root
        current = initial
        if let initial { observeExpiration(initial) }
    }

    func attach(_ window: any ChatAccountWindow) { windows.add(window) }
    func detach(_ window: any ChatAccountWindow) { windows.remove(window) }

    private func observeExpiration(_ environment: ChatEnvironment) {
        environment.expiration.handler = { [weak self, weak environment] in
            guard let self, let environment,
                  current === environment || opening === environment else { return }
            await logout()
        }
    }

    /// 新的登录意图优先。先等旧库关闭，再打开新库，即使两次使用相同账号也不复用旧服务。
    @discardableResult
    func login(account: String, transport: (any IMProvider)? = nil, credential: Data? = nil) async throws -> ChatEnvironment {
        guard !account.isEmpty else { throw ChatDatabase.Failure.wrongAccount }
        let binding = transport as? any IMAccountBinding
        if let binding {
            guard binding.boundAccount == account, !binding.storageScope.isEmpty else { throw IMFailure.rejected }
        }
        // 未指定新后台时继续复用当前登录。显式切换后台必须先退出，禁止复用旧库和检查点。
        if let current, !current.isLocalDemo, current.account == account,
           transport == nil || current.storageScope == binding?.storageScope {
            _ = try await current.service.value
            guard self.current === current else { throw CancellationError() }
            return current
        }
        let token = UUID()
        request = token
        await leave()
        guard request == token else { throw CancellationError() }
        try Task.checkCancellation()
        let next = ChatEnvironment(account: account, root: root, transport: transport, credential: credential)
        opening = next
        observeExpiration(next)
        do {
            _ = try await next.service.value
            try Task.checkCancellation()
            guard request == token, opening === next else { throw CancellationError() }
        } catch {
            if opening === next { await leave() }
            throw error
        }
        opening = nil
        current = next
        for case let window as any ChatAccountWindow in windows.allObjects { window.enterAccount(next) }
        return next
    }

    /// 仅刷新当前登录，不能通过重复登录替换已绑定的适配器或凭证。
    func refreshCredential() async throws {
        guard let current else { throw CancellationError() }
        let service = try await current.service.value
        guard self.current === current else { throw CancellationError() }
        try await service.refreshCredential()
        guard self.current === current else { throw CancellationError() }
    }

    func logout() async {
        request = UUID()
        await leave()
    }

    private func leave() async {
        if let closing { await closing.value; return }
        let old = current ?? opening
        current = nil
        opening = nil
        old?.expiration.handler = nil
        let saves = windows.allObjects.compactMap { $0 as? any ChatAccountWindow }.flatMap { $0.leaveAccount() }
        let task = Task {
            await old?.close(after: saves)
            self.closing = nil
        }
        closing = task
        await task.value
    }
}

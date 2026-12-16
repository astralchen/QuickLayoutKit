#if targetEnvironment(simulator)
import UIKit

/// 只在模拟器基准启动参数和准备标识同时匹配时启用。必须匹配宿主测试准备的随机目录，不能回退到本机账号。
@MainActor
enum ChatLaunchBenchmark {
    /// 与 UI 测试使用同一单调时钟。账号准备在后台与建窗重叠，单独记录，不相加。
    static var didLaunch: TimeInterval = 0
    private static var accountReady: Task<TimeInterval, Error>?
    static let environment: ChatEnvironment? = {
        guard let id = ProcessInfo.processInfo.environment["QLK_CHAT_LAUNCH_ACCOUNT"],
              let token = UUID(uuidString: id) else { return nil }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chat/Performance").appendingPathComponent(token.uuidString)
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("prepared").path) else { return nil }
        let environment = ChatEnvironment(account: "benchmark", root: root)
        let service = environment.service
        accountReady = Task.detached {
            _ = try await service.value
            return ProcessInfo.processInfo.systemUptime
        }
        return environment
    }()

    /// 记录场景就绪、目录加载、消息到达和可操作四个时刻，不主动调用布局或滚动。
    @available(iOS 26, *)
    static func measure(_ window: UIWindow, connecting: TimeInterval) {
        guard environment != nil, let tabs = window.rootViewController as? AppTabBarController,
              let section = tabs.sections[.chat] as? ChatSection else { return }
        let scene = ProcessInfo.processInfo.systemUptime
        tabs.select(.chat)
        Task {
            let end = scene + 25
            while section.directory.entries[.alex]?.lastMessage == nil {
                guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < end else { return }
                try? await Task.sleep(for: .milliseconds(5))
            }
            let inbox = ProcessInfo.processInfo.systemUptime
            section.select(.alex)
            let selected = ProcessInfo.processInfo.systemUptime
            guard let chat = section.selectedChat else { return }
            while chat.viewModel.messages.count != 38 {
                guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < end else { return }
                try? await Task.sleep(for: .milliseconds(5))
            }
            let data = ProcessInfo.processInfo.systemUptime
            let view = chat.conversationView
            let editor = chat.composerView.textView
            while !view.initialPresentation.isPresented || chat.isRestoringDraft ||
                    editor.window == nil || !chat.composerView.isUserInteractionEnabled ||
                    chat.transitionCoordinator != nil || !view.isMessageVisible(100_000) {
                guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < end else { return }
                try? await Task.sleep(for: .milliseconds(5))
            }
            let ready = ProcessInfo.processInfo.systemUptime
            // 由 UI 测试读取进程内采样时间，不将辅助功能轮询、点按和键盘等待计入就绪时间。
            guard let account = try? await accountReady?.value else { return }
            let marks = [didLaunch, connecting, scene, inbox, selected, data, ready, account]
            editor.accessibilityIdentifier = "chat.benchmark." + marks.map { String($0) }.joined(separator: ",")
        }
    }
}
#endif

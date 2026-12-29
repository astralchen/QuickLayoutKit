import UIKit

/// 录音与消息播放各持有一份活动，宿主根据发起页面所属的窗口协调其他媒体。
@MainActor
protocol ChatMediaActivity: AnyObject {
    func update(active: Bool, from page: UIViewController)
}

extension RoomFloatingWindowCoordinator.MediaActivity: ChatMediaActivity {}

/// 窗口相关判断在调用时读取，避免缓存选中标签、前台场景或跨窗口的语音房状态。
@MainActor
struct ChatWindowHost {
    let supportsMultipleScenes: Bool
    let isActiveTab: (UIViewController) -> Bool
    let isActiveWindow: (UIWindow, Bool) -> Bool
    let makeMediaActivity: () -> any ChatMediaActivity

    static var demo: Self {
        Self(
            supportsMultipleScenes: UIApplication.shared.supportsMultipleScenes,
            isActiveTab: { page in
                if let tabs = page.appTabs { return tabs.selectedFeature == .chat }
                guard let tabs = page.tabBarController else { return true }
                return tabs.selectedViewController === page.splitViewController ||
                    tabs.selectedViewController === page.navigationController
            },
            isActiveWindow: { window, usesScenes in
                if usesScenes { return window.windowScene?.activationState == .foregroundActive }
                return UIApplication.shared.applicationState == .active
            },
            makeMediaActivity: { RoomFloatingWindowCoordinator.MediaActivity() }
        )
    }
}

/// 标签切换由宿主通知页面，页面仅负责保存和退出自身正在进行的交互。
@available(iOS 26, *)
extension ChatViewController: AppTabActivity {}

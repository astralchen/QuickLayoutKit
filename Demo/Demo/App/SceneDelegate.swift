//
//  SceneDelegate.swift
//  Demo
//
//  Created by Sondra on 2025/12/26.
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    /// 只从当前场景的根控制器取聊天分区，避免误操作同账号的其他窗口。
    @available(iOS 26, *)
    private var chatSection: ChatSection? {
        let root = window?.rootViewController
        let tabs = (root as? PadSplitViewController)?.tabs ?? (root as? AppTabBarController)
        return tabs?.sections[.chat] as? ChatSection
    }


    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        #if DEBUG && compiler(>=6.4)
        if #available(iOS 17.0, *), ProcessInfo.processInfo.arguments.contains("-duo-sheet-gestures") {
            let window = DuoSheetGestureWindow(windowScene: windowScene)
            window.rootViewController = DuoSheetGestureProbe()
            self.window = window
            window.makeKeyAndVisible()
            return
        }
        #endif
        #if targetEnvironment(simulator)
        let connecting = ProcessInfo.processInfo.systemUptime
        #endif
        let window = UIWindow(windowScene: windowScene)
        #if DEBUG && targetEnvironment(simulator)
        // 系统识别对照专用。使用独立根控制器，排除聊天气泡、菜单代理和数据库的影响。
        let phoneControl = ProcessInfo.processInfo.arguments.contains("-chat-native-phone-control")
        if #available(iOS 16, *), phoneControl || ProcessInfo.processInfo.arguments.contains("-chat-native-money-control") {
            let controller = UIViewController()
            controller.view.backgroundColor = .systemBackground
            let text = UITextView()
            text.accessibilityIdentifier = phoneControl ? "chat.control.phone" : "chat.control.money"
            text.isEditable = false
            text.isSelectable = true
            text.isScrollEnabled = false
            text.font = .preferredFont(forTextStyle: .body)
            text.dataDetectorTypes = [.phoneNumber, .link, .address, .calendarEvent, .flightNumber,
                                      .shipmentTrackingNumber, .money, .physicalValue]
            text.text = phoneControl ? "+1 (202) 555-0147" : "€18.50"
            controller.view.addSubview(text)
            text.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                text.centerXAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.centerXAnchor),
                text.centerYAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.centerYAnchor)
            ])
            window.rootViewController = controller
            self.window = window
            window.makeKeyAndVisible()
            return
        }
        #endif
        if windowScene.traitCollection.userInterfaceIdiom == .pad {
            let split = PadSplitViewController()
            if #available(iOS 17, *) { window.rootViewController = split }
            else { window.rootViewController = NavigationHost(content: split) }
        } else {
            window.rootViewController = AppTabBarController()
        }
        self.window = window
        Localization.register(window: window)
        window.makeKeyAndVisible()
        #if targetEnvironment(simulator)
        if #available(iOS 26, *) { ChatLaunchBenchmark.measure(window, connecting: connecting) }
        #endif
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        // 系统释放场景后，清理下次连接时可以重新创建的场景资源。
        // 场景可能在进入后台后断开并再次连接；断开并不表示会话已经被丢弃。
        if let window {
            if #available(iOS 26, *), UIApplication.shared.supportsMultipleScenes {
                chatSection?.disconnectWindow()
            }
            Localization.unregister(window: window)
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // 场景进入活跃状态后，恢复非活跃期间暂停或尚未启动的任务。
        if let window {
            Localization.synchronize(window: window)
        }
        if #available(iOS 26, *), UIApplication.shared.supportsMultipleScenes {
            chatSection?.windowDidActivate()
        }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        // iPad 切换窗口时进程可能始终在前台，只保存失去活动状态的场景。
        if #available(iOS 26, *), UIApplication.shared.supportsMultipleScenes {
            chatSection?.windowWillDeactivate()
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        Localization.refreshSystemLocaleIfNeeded()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // 场景进入后台时保存数据、释放共享资源，并记录恢复当前界面所需的场景状态。
    }


}

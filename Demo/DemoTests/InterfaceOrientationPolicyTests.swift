import QuickLayoutKit
import Testing
import UIKit
@testable import Demo
@testable import QuickLayoutKitUIKit

@MainActor
@Suite(.serialized)
struct InterfaceOrientationPolicyTests {
    private final class Page: UIViewController, InterfaceOrientationPolicyProviding {
        var interfaceOrientationPolicy: UIInterfaceOrientationMask?
    }

    private final class PlayerPage: UIViewController, InterfaceOrientationPolicyContainer {
        var fullscreenPolicy = PlayerFullscreenOrientationPolicy.landscapeOnly
        lazy var player = VideoPlayerViewController(session: VideoPlayerSession()) { [weak self] _, _ in
            self?.fullscreenPolicy ?? .automatic
        }
        var childForInterfaceOrientationPolicy: UIViewController? { player }

        override func viewDidLoad() {
            super.viewDidLoad()
            player.setInlineContainer(view, in: self)
        }
    }

    private final class Tabs: UITabBarController, InterfaceOrientationPolicyProviding {
        var interfaceOrientationPolicy: UIInterfaceOrientationMask? = .portrait
        override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
            resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
        }
    }

    private final class Navigation: UINavigationController, InterfaceOrientationPolicyProviding {
        var interfaceOrientationPolicy: UIInterfaceOrientationMask? = .portrait
        override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
            resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
        }
    }

    private func foregroundWindow() throws -> UIWindow {
        try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?.keyWindow)
    }

    // iPad 多任务场景可拒绝程序化转向。保留真实 UIKit 请求与错误，以区分系统拒绝和解析失败。
    @MainActor
    private final class SceneRequests {
        var rejection: NSError?
        init(player: VideoPlayerViewController) {
            guard UIDevice.current.userInterfaceIdiom == .pad else { return }
            player.requestSceneOrientation = { window, mask, denied in
                guard let scene = window.windowScene else { Issue.record("缺少来源场景"); denied(); return }
                if mask != .all {
                    #expect(window.rootViewController?.supportedInterfaceOrientations.intersection(mask).isEmpty == false)
                }
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
                    if mask != .all {
                        self.rejection = error as NSError
                        print("iPad scene geometry: \(error)")
                    }
                    denied()
                }
            }
        }

        func verifyRejection() throws {
            let error = try #require(rejection)
            #expect(error.domain == UISceneErrorDomain)
            #expect(error.code == UISceneError.Code.geometryRequestDenied.rawValue)
        }
    }

    @Test func selectedPathDistinguishesInheritanceFromAll() {
        let tabs = Tabs()
        let page = Page()
        let navigation = UINavigationController(rootViewController: page)
        let other = Page()
        other.interfaceOrientationPolicy = .landscapeLeft
        tabs.viewControllers = [navigation, other]
        #expect(tabs.supportedInterfaceOrientations == .portrait)
        page.interfaceOrientationPolicy = .all
        #expect(tabs.supportedInterfaceOrientations == .all)
        navigation.pushViewController(UIViewController(), animated: false)
        #expect(tabs.supportedInterfaceOrientations == .portrait)
        navigation.popViewController(animated: false)
        #expect(tabs.supportedInterfaceOrientations == .all)
        tabs.selectedIndex = 1
        #expect(tabs.supportedInterfaceOrientations == .landscapeLeft)
    }

    @Test func splitUsesItsCompactStackAndInheritsWhenExpanded() async throws {
        let compact = Page()
        compact.interfaceOrientationPolicy = .portrait
        let secondary = Page()
        secondary.interfaceOrientationPolicy = .landscape
        let split = UISplitViewController(style: .doubleColumn)
        split.setViewController(UIViewController(), for: .primary)
        split.setViewController(secondary, for: .secondary)
        split.setViewController(UINavigationController(rootViewController: compact), for: .compact)
        split.traitOverrides.horizontalSizeClass = .compact
        let window = try makeVisibleTestWindow(rootViewController: split)
        defer { window.isHidden = true }
        try #require(await waitForCondition { split.isCollapsed && compact.viewIfLoaded?.window === window })
        #expect(split.resolvedInterfaceOrientationPolicy == .portrait)
        split.traitOverrides.horizontalSizeClass = .regular
        try #require(await waitForCondition { !split.isCollapsed })
        #expect(split.resolvedInterfaceOrientationPolicy == nil)
    }

    @Test func demoSplitPlayerRestoresInheritedPolicy() async throws {
        let window = try foregroundWindow()
        let original = window.rootViewController
        let tabs = AppTabBarController()
        window.rootViewController = tabs
        defer {
            window.rootViewController = original
            original?.invalidateInterfaceOrientationPolicy()
        }
        tabs.select(.examples)
        let split = try #require(tabs.selectedViewController as? CatalogSplitViewController)
        split.select(.customTransition)
        let program = try #require(split.detailNavigationController.topViewController as? FilmProgramViewController)
        try #require(await waitForCondition { program.viewIfLoaded?.window === window })
        let page = FilmPlaybackViewController(film: Demo.VideoItem.titles[0])
        try #require(program.navigationController).pushViewController(page, animated: false)
        try #require(await waitForCondition { page.viewIfLoaded?.window === window })
        let player = try #require(page.children.compactMap { $0 as? VideoPlayerViewController }.first)
        defer { player.session.stop(); player.detach() }
        let requests = SceneRequests(player: player)
        let initial = player.currentInterfaceOrientation
        let normal = tabs.supportedInterfaceOrientations
        #expect(tabs.resolvedInterfaceOrientationPolicy == nil)
        try await player.enterFullscreen(animated: false)
        // iPad 的 Demo 策略跟随窗口，主动切向才会请求另一种几何。
        var target = PlayerFullscreenOrientation.landscape
        if player.effectiveFullscreenOrientationPolicy == .automatic {
            target = initial.isPortrait ? .landscape : .portrait
            do {
                try await player.setFullscreenOrientation(target)
            } catch VideoPresentationError.fullscreenOrientationUnsupported {
                try requests.verifyRejection()
                #expect(player.currentInterfaceOrientation == initial)
            }
        }
        try #require(await waitForCondition {
            (requests.rejection != nil || player.currentInterfaceOrientation.isLandscape == (target == .landscape))
                && tabs.resolvedInterfaceOrientationPolicy == page.interfaceOrientationPolicy
                && page.interfaceOrientationPolicy != nil
        })
        try await player.exitFullscreen(animated: false)
        try #require(await waitForCondition { player.currentInterfaceOrientation == initial })
        #expect(tabs.resolvedInterfaceOrientationPolicy == nil)
        #expect(tabs.supportedInterfaceOrientations == normal)
    }

    // 核对发给场景的恢复请求。全屏模态与底层窗口可有不同常态，宿主也可能在播放中改变策略。
    @Test(arguments: [false, true])
    func exitUsesCurrentHostPolicy(inModal: Bool) async throws {
        let root = Tabs()
        let page = PlayerPage()
        root.viewControllers = [inModal ? UIViewController() : page]
        let window = try makeVisibleTestWindow(rootViewController: root)
        defer { page.player.detach(); page.player.session.stop(); window.isHidden = true }
        if inModal {
            let modal = Navigation(rootViewController: page)
            modal.interfaceOrientationPolicy = .all
            modal.modalPresentationStyle = .fullScreen
            await withCheckedContinuation { done in root.present(modal, animated: false) { done.resume() } }
        }
        try #require(await waitForCondition { page.viewIfLoaded?.window === window })
        let initial = page.player.currentInterfaceOrientation
        try #require(initial != .unknown)
        let source = UIInterfaceOrientationMask(rawValue: 1 << initial.rawValue)
        root.interfaceOrientationPolicy = source
        let url = try #require(Demo.VideoItem.titles[0].url)
        page.player.session.load(.init(id: "restore", url: url), autoplay: false)
        var requests: [UIInterfaceOrientationMask] = []
        page.player.requestSceneOrientation = { _, mask, _ in requests.append(mask) }
        try await page.player.enterFullscreen(animated: false)
        #expect(requests == [.landscape])
        if !inModal {
            root.interfaceOrientationPolicy = initial.isPortrait ? .landscape : .portrait
        }
        try await page.player.exitFullscreen(animated: false)
        #expect(requests == [.landscape, inModal ? source : .all])
    }

    enum Hierarchy: CaseIterable {
        case tabNavigation, navigationTab, tabSplitNavigation
    }

    // 使用正在前台显示的 Demo 窗口，让 UIKit 查询真正的根控制器并提交 scene geometry。
    // 从播放器、根控制器、场景三个层次分别检查全屏和返回结果。
    @Test(arguments: Hierarchy.allCases)
    func fullscreenRestoresSceneAndHost(_ hierarchy: Hierarchy) async throws {
        let window = try foregroundWindow()
        let original = window.rootViewController
        let page = PlayerPage()
        let tabs = Tabs()
        let scene = try #require(window.windowScene)
        let initial: UIInterfaceOrientation
        if #available(iOS 26, *) { initial = scene.effectiveGeometry.interfaceOrientation }
        else { initial = scene.interfaceOrientation }
        try #require(initial != .unknown)
        let inlineMask = UIInterfaceOrientationMask(rawValue: 1 << initial.rawValue)
        tabs.interfaceOrientationPolicy = inlineMask
        page.fullscreenPolicy = initial.isPortrait ? .landscapeOnly : .portraitOnly
        let fullscreenMask: UIInterfaceOrientationMask = initial.isPortrait ? .landscape : [.portrait, .portraitUpsideDown]
        let root: UIViewController
        switch hierarchy {
        case .tabNavigation:
            tabs.viewControllers = [UINavigationController(rootViewController: page)]
            root = tabs
        case .navigationTab:
            tabs.viewControllers = [page]
            let navigation = Navigation(rootViewController: tabs)
            navigation.interfaceOrientationPolicy = inlineMask
            root = navigation
        case .tabSplitNavigation:
            let split = CatalogSplitViewController()
            split.select(.customTransition)
            split.detailNavigationController.setViewControllers([page], animated: false)
            tabs.viewControllers = [split]
            root = tabs
        }
        defer {
            page.player.session.stop()
            page.player.detach()
            window.rootViewController = original
            original?.invalidateInterfaceOrientationPolicy()
        }
        window.rootViewController = root
        window.layoutIfNeeded()
        if let split = tabs.selectedViewController as? CatalogSplitViewController { split.show(.secondary) }
        root.invalidateInterfaceOrientationPolicy()
        try #require(await waitForCondition { page.viewIfLoaded?.window === window })
        #expect(root.supportedInterfaceOrientations == inlineMask)
        try #require(await waitForCondition { page.player.currentInterfaceOrientation == initial })
        let url = try #require(Demo.VideoItem.titles[0].url)
        page.player.session.load(.init(id: "round-trip", url: url), autoplay: false)
        let requests = SceneRequests(player: page.player)
        try await page.player.enterFullscreen(animated: false)
        try #require(await waitForCondition {
            requests.rejection != nil || (root.supportedInterfaceOrientations == fullscreenMask
                && page.player.currentInterfaceOrientation.isLandscape == initial.isPortrait)
        })
        if requests.rejection != nil {
            try requests.verifyRejection()
            #expect(page.player.currentInterfaceOrientation == initial)
            #expect(root.supportedInterfaceOrientations == page.player.interfaceOrientationPolicy)
        }
        #expect(page.player.displayMode == .fullscreen)
        try await page.player.exitFullscreen(animated: false)
        try #require(await waitForCondition {
            root.supportedInterfaceOrientations == inlineMask && page.player.currentInterfaceOrientation == initial
        })
        #expect(page.player.displayMode == .inline)
        #expect(page.player.interfaceOrientationPolicy == nil)
    }
}

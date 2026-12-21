import QuickLayoutKit
import Testing
import UIKit
@testable import Demo

@MainActor
@Suite(.serialized)
struct NavigationToolbarTests {
    @Test func visiblePageControlsToolbarAsItemsChange() async throws {
        let page = LocalizedQuickLayoutHostingController()
        let navigation = AppNavigationController(rootViewController: page)
        let window = try await makeAppearedTestWindow(rootViewController: navigation)
        defer { window.isHidden = true }
        try #require(await waitForCondition { page.viewIfLoaded?.window === window })
        #expect(navigation.isToolbarHidden)

        page.toolbarItems = [UIBarButtonItem(systemItem: .add)]
        #expect(await waitForCondition { !navigation.isToolbarHidden })
        page.toolbarItems = []
        #expect(await waitForCondition { navigation.isToolbarHidden })
        // 先完成上一次布局，避免挂起的布局回调掩盖更新遗漏。
        window.layoutIfNeeded()
        page.setToolbarItems { UIBarButtonItem(systemItem: .edit) }
        #expect(await waitForCondition { !navigation.isToolbarHidden })
        window.layoutIfNeeded()
        page.setToolbarItems(nil, animated: false)
        #expect(await waitForCondition { navigation.isToolbarHidden })
    }

    @Test func onlyCurrentPageControlsToolbarAcrossPushAndPop() async throws {
        let root = UIViewController()
        root.toolbarItems = [UIBarButtonItem(systemItem: .play)]
        let navigation = AppNavigationController(rootViewController: root)
        let window = try await makeAppearedTestWindow(rootViewController: navigation)
        defer { window.isHidden = true }
        try #require(await waitForCondition { !navigation.isToolbarHidden })
        root.toolbarItems = nil
        #expect(await waitForCondition { navigation.isToolbarHidden })
        root.toolbarItems = [UIBarButtonItem(systemItem: .play)]
        #expect(await waitForCondition { !navigation.isToolbarHidden })
        navigation.enableCustomPreferredTransitions()
        let next = UIViewController()
        next.toolbarItems = []
        navigation.pushViewController(next, animated: false)
        try #require(await waitForCondition { next.viewIfLoaded?.window === window && navigation.isToolbarHidden })
        root.toolbarItems = [UIBarButtonItem(systemItem: .pause)]
        #expect(navigation.isToolbarHidden)
        navigation.popViewController(animated: false)
        #expect(await waitForCondition { root.viewIfLoaded?.window === window && !navigation.isToolbarHidden })
    }
}

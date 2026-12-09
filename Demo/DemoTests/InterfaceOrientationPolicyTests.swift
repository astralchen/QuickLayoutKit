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

    private final class Tabs: UITabBarController, InterfaceOrientationPolicyProviding {
        var interfaceOrientationPolicy: UIInterfaceOrientationMask? = .portrait
        override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
            resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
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
}

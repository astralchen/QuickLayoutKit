import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct NavigationToolbarTests {
    @Test func changingOneTopBarPlacementPreservesItsNeighbors() {
        let page = UIViewController()
        let item = page.navigationItem
        let titleView = UISegmentedControl()
        let leading = UIBarButtonItem()
        let first = UIBarButtonItem()
        let second = UIBarButtonItem()
        item.title = "Editor"
        item.leftItemsSupplementBackButton = true
        item.titleView = titleView
        page.setBarButtonItems(for: .topBarLeading) { leading }
        page.setBarButtonItems(for: .topBarTrailing) {
            first
            second
        }
        #expect(item.rightBarButtonItems == [first, second])
        page.setBarButtonItems(for: .topBarTrailing) { second }
        #expect(item.rightBarButtonItems == [second])
        page.setBarButtonItems(for: .topBarTrailing) {}
        #expect(item.rightBarButtonItems?.isEmpty != false)
        #expect(item.leftBarButtonItem === leading)
        #expect(item.leftItemsSupplementBackButton)
        #expect(item.titleView === titleView)
        let replacement = UILabel()
        item.titleView = replacement
        #expect(item.titleView === replacement)
        item.titleView = nil
        #expect(item.titleView == nil)
        #expect(item.title == "Editor")
        item.leftItemsSupplementBackButton = false
        #expect(!item.leftItemsSupplementBackButton)
        #expect(item.leftBarButtonItem === leading)
    }

    @available(iOS 16.0, *)
    @Test func titleMenuReceivesSuggestedActionsAndCanBeRemoved() throws {
        let item = UINavigationItem()
        let suggested = UIAction(title: "Rename") { _ in }
        let extra = UIAction(title: "Share") { _ in }
        item.titleMenuProvider = { actions in UIMenu(children: actions + [extra]) }
        let menu = try #require(item.titleMenuProvider?([suggested]))
        #expect(menu.children.map(\.title) == ["Rename", "Share"])
        item.titleMenuProvider = nil
        #expect(item.titleMenuProvider == nil)
    }

    @available(iOS 16.0, *)
    @Test func toolbarRolesUseNativeNavigationItemStyles() {
        let item = UINavigationItem()
        item.style = .editor
        #expect(item.style == .editor)
        item.style = .browser
        #expect(item.style == .browser)
        item.style = .navigator
        #expect(item.style == .navigator)
    }

    @available(iOS 26.0, *)
    @Test func subtitleCanBeChangedAndClearedIndependentlyOfTitle() {
        let item = UINavigationItem(title: "Library")
        item.subtitle = "Favorites"
        #expect(item.subtitle == "Favorites")
        item.subtitle = nil
        #expect(item.subtitle == nil)
        #expect(item.title == "Library")
    }

    @Test func backButtonTitleBelongsToThePreviousNavigationItem() {
        let root = UIViewController()
        let detail = UIViewController()
        let navigation = UINavigationController(rootViewController: root)
        root.navigationItem.backButtonTitle = "Library"
        root.navigationItem.backButtonDisplayMode = .minimal
        navigation.pushViewController(detail, animated: false)
        #expect(navigation.navigationBar.backItem === root.navigationItem)
        #expect(root.navigationItem.backButtonTitle == "Library")
        #expect(root.navigationItem.backButtonDisplayMode == .minimal)
        #expect(!detail.navigationItem.hidesBackButton)
        root.navigationItem.backButtonTitle = nil
        root.navigationItem.backButtonDisplayMode = .default
        #expect(root.navigationItem.backButtonTitle == nil)
        #expect(root.navigationItem.backButtonDisplayMode == .default)
    }

    @Test func navigationAppearanceCanBeAppliedAndClearedAcrossAllMetrics() {
        let item = UINavigationItem()
        let appearance = UINavigationBarAppearance()
        appearance.backgroundColor = .systemRed
        item.setNavigationBarAppearance(appearance)
        #expect(item.standardAppearance?.backgroundColor == .systemRed)
        #expect(item.compactAppearance?.backgroundColor == .systemRed)
        #expect(item.scrollEdgeAppearance?.backgroundColor == .systemRed)
        #expect(item.compactScrollEdgeAppearance?.backgroundColor == .systemRed)
        item.setNavigationBarAppearance(nil)
        #expect(item.standardAppearance == nil)
        #expect(item.compactAppearance == nil)
        #expect(item.scrollEdgeAppearance == nil)
        #expect(item.compactScrollEdgeAppearance == nil)
    }

    @Test func emptyExpressionsAndOptionalItemsContributeOnlyPresentButtons() {
        let bar = UIToolbar()
        let first = UIBarButtonItem()
        let last: UIBarButtonItem? = UIBarButtonItem()
        let missing: UIBarButtonItem? = nil
        bar.setItems {
            ()
            first
            nil
            missing
            first.isEnabled = false
            last
        }
        #expect(bar.items == [first] + [last].compactMap { $0 })
        #expect(!first.isEnabled)
        bar.setItems { () }
        #expect(bar.items?.isEmpty != false)
    }

    @Test func bottomItemsBelongToEachPageAndPreserveToolbarVisibility() {
        let root = UIViewController()
        let detail = UIViewController()
        let navigation = UINavigationController(rootViewController: root)
        let rootAction = UIBarButtonItem()
        let detailAction = UIBarButtonItem()
        root.setBarButtonItems(for: .bottomBar) { rootAction }
        detail.setBarButtonItems(for: .bottomBar) { detailAction }
        #expect(navigation.isToolbarHidden)
        navigation.setToolbarHidden(false, animated: false)
        navigation.pushViewController(detail, animated: false)
        #expect(navigation.topViewController?.toolbarItems == [detailAction])
        detail.setBarButtonItems(for: .bottomBar) {}
        #expect(detail.toolbarItems?.isEmpty != false)
        #expect(!navigation.isToolbarHidden)
        navigation.popViewController(animated: false)
        #expect(navigation.topViewController?.toolbarItems == [rootAction])
    }

    @Test func pageToolbarItemsForwardAnimationBeforeJoiningAStack() {
        final class Page: UIViewController {
            var animations: [Bool] = []
            override func setToolbarItems(_ toolbarItems: [UIBarButtonItem]?, animated: Bool) {
                animations.append(animated)
                super.setToolbarItems(toolbarItems, animated: animated)
            }
        }
        let page = Page()
        let item = UIBarButtonItem()
        let missing: UIBarButtonItem? = nil
        page.setToolbarItems(animated: true) {
            missing
            item
        }
        #expect(page.toolbarItems == [item])
        page.setToolbarItems {}
        #expect(page.toolbarItems?.isEmpty != false)
        #expect(page.animations == [true, false])
        page.setToolbarItems(nil, animated: false)
        #expect(page.toolbarItems == nil)
    }

    @Test func containerToolbarConfiguresOnlyTheTopPage() {
        let navigation = UINavigationController()
        var evaluated = false
        navigation.setTopViewControllerToolbarItems { evaluated = true }
        #expect(!evaluated)
        let root = UIViewController()
        let detail = UIViewController()
        let first = UIBarButtonItem()
        let second = UIBarButtonItem()
        navigation.setViewControllers([root], animated: false)
        navigation.setTopViewControllerToolbarItems { first }
        navigation.setToolbarHidden(false, animated: false)
        #expect(!navigation.isToolbarHidden)
        navigation.pushViewController(detail, animated: false)
        navigation.setTopViewControllerToolbarItems(animated: true) { second }
        #expect(root.toolbarItems == [first])
        #expect(detail.toolbarItems == [second])
        navigation.setTopViewControllerToolbarItems {}
        #expect(detail.toolbarItems?.isEmpty != false)
        #expect(!navigation.isToolbarHidden)
        navigation.popViewController(animated: false)
        #expect(navigation.topViewController?.toolbarItems == [first])
        navigation.setNavigationBarHidden(true, animated: false)
        #expect(navigation.isNavigationBarHidden)
        #expect(!navigation.isToolbarHidden)
        navigation.setNavigationBarHidden(false, animated: false)
        navigation.setToolbarHidden(true, animated: false)
        #expect(navigation.isToolbarHidden)
        #expect(!navigation.isNavigationBarHidden)
    }

    @Test func managedToolbarAppearanceAppliesAcrossAllMetrics() {
        let navigation = UINavigationController(rootViewController: UIViewController())
        let appearance = UIToolbarAppearance()
        appearance.backgroundColor = .red
        navigation.setToolbarAppearance(appearance)
        let bar = navigation.toolbar!
        #expect(bar.standardAppearance.backgroundColor == .red)
        #expect(bar.compactAppearance?.backgroundColor == .red)
        #expect(bar.scrollEdgeAppearance?.backgroundColor == .red)
        #expect(bar.compactScrollEdgeAppearance?.backgroundColor == .red)
    }

    @Test func standaloneToolbarEvaluatesConditionsAndLoopsInOrder() {
        let bar = UIToolbar()
        let previous = UIBarButtonItem()
        let next = UIBarButtonItem()
        let space = UIBarButtonItem.flexibleSpace()
        let actions = [UIBarButtonItem(), UIBarButtonItem()]
        for includePrevious in [true, false] {
            let optional = includePrevious ? space : nil
            bar.setItems(animated: false) {
                if includePrevious {
                    previous
                } else {
                    next
                }
                if let optional { optional }
                for item in actions { item }
            }
            let expected = (includePrevious ? [previous, space] : [next]) + actions
            #expect(bar.items == expected)
        }
        bar.setItems {}
        #expect(bar.items?.isEmpty != false)
    }
}

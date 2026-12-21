import AppLocalization
import QuickLayoutKit
import Testing
import UIKit
@testable import Demo

@MainActor
@Suite(.serialized)
struct AppNavigationTests {
    init() {
        Localization.setLocale(identifier: "en")
    }

    @Test func catalogClearActionPreservesFirstResponderAndSearchPresentation() async throws {
        let tabs = AppTabBarController(viewModel: AppNavigationViewModel(chatAvailable: false))
        let window = try await makeAppearedTestWindow(rootViewController: tabs, size: CGSize(width: 1024, height: 768))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let split = try #require(tabs.featureControllers[.examples] as? CatalogSplitViewController)
        split.select(.frame)
        let detail = try #require(split.detailNavigationController.viewControllers.first)
        split.show(.primary)
        let search = try #require(split.menuController.navigationItem.searchController)
        let field = search.searchBar.searchTextField
        search.isActive = true
        field.becomeFirstResponder()
        try #require(await waitForCondition { field.isFirstResponder && search.isActive })
        let clear = try #require(field.rightView as? UIButton)
        for query in ["Frame", "Counter", "Geometry"] {
            field.insertText(query)
            #expect(await waitForCondition { search.searchBar.text == query && field.rightViewMode == .always })
            clear.sendActions(for: .touchUpInside)
            #expect(await waitForCondition {
                (search.searchBar.text ?? "").isEmpty && field.rightViewMode == .never
            })
            #expect(field.isFirstResponder)
            #expect(search.isActive)
            #expect(field.clearButtonMode == .never)
            #expect(split.selectedRoute == .frame)
            #expect(split.detailNavigationController.viewControllers.first === detail)
            // 下一轮直接输入，不再次 becomeFirstResponder；也不重建搜索宿主。
        }
    }

    @Test func tabsExcludeUnavailableChatAndIgnoreRepeatedSelections() {
        let model = AppNavigationViewModel(chatAvailable: false)
        var changes = 0
        model.bind { _ in changes += 1 }
        #expect(model.state.items.map(\.id) == [.examples, .voiceRoom, .video])
        model.select(.chat)
        model.select(.examples)
        #expect(changes == 1)
        model.select(.voiceRoom)
        #expect(changes == 2)
        model.reloadLocalizedContent()
        #expect(model.state.selectedTab == .voiceRoom)
    }

    @Test func nativeTabSelectionCommitsBeforeUpdatingViewModel() throws {
        let tabs = AppTabBarController(viewModel: AppNavigationViewModel(chatAvailable: false))
        tabs.loadViewIfNeeded()
        let room = try #require(tabs.featureControllers[.voiceRoom])
        #expect(tabs.tabBarController(tabs, shouldSelect: room))
        #expect(tabs.selectedFeature == .examples)
        // 模拟 UIKit 在 shouldSelect 返回 true 后提交选择，再通知 didSelect。
        tabs.selectedViewController = room
        tabs.tabBarController(tabs, didSelect: room)
        #expect(tabs.selectedFeature == .voiceRoom)
        #expect(tabs.selectedViewController === room)
        #expect(tabs.tabBarController(tabs, shouldSelect: room))
        tabs.tabBarController(tabs, didSelect: room)
        #expect(tabs.selectedViewController === room)
        tabs.select(.examples)
        #expect(tabs.selectedViewController === tabs.featureControllers[.examples])
    }

    @Test func catalogContainsEachExampleExactlyOnce() {
        let catalog = MainViewModel().state.sections
        let routes = catalog.flatMap(\.routes).map(\.route)
        #expect(catalog.count == 6)
        #expect(routes.count == Set(routes).count)
        #expect(catalog.first { $0.id == "main.section.layout" }?.routes.contains { $0.route == .arrangement } == true)
        #expect(Set(routes) == Set(MainRoute.allCases.filter { $0.isAvailable && AppTab(route: $0) == nil }))
    }

    @Test func selectionRejectsRootFeaturesAndKeepsIdentity() {
        let model = CatalogNavigationViewModel()
        #expect(!model.select(.chat))
        #expect(!model.select(.voiceRoom))
        #expect(model.selectedRoute == nil)
        #expect(model.select(.frame))
        #expect(!model.select(.frame))
        #expect(model.selectedRoute == .frame)
    }

    @Test func expandedPrimaryColumnUsesPhoneOrPadMinimum() async throws {
        let split = CatalogSplitViewController()
        let window = try await makeAppearedTestWindow(rootViewController: split, size: CGSize(width: 951, height: 669))
        defer { window.isHidden = true }
        try #require(await waitForCondition { !split.isCollapsed && split.primaryColumnWidth > 0 })
        let minimum: CGFloat = window.traitCollection.userInterfaceIdiom == .phone ? 350 : 260
        #expect(split.minimumPrimaryColumnWidth == minimum)
        #expect(split.primaryColumnWidth >= minimum)
    }

    private func tabsHidden(_ tabs: AppTabBarController) -> Bool {
        if #available(iOS 18, *) { return tabs.isTabBarHidden }
        return tabs.tabBar.isHidden
    }

    @Test func compactChatSearchHidesTabsUntilDismissed() async throws {
        guard #available(iOS 26, *) else { return }
        let tabs = AppTabBarController()
        let window = try await makeAppearedTestWindow(rootViewController: tabs, size: CGSize(width: 390, height: 844))
        defer { window.isHidden = true }
        tabs.select(.chat)
        let section = try #require(tabs.sections[.chat] as? ChatSection)
        let inbox = try #require(section.list.viewControllers.first as? ConversationListController)
        try #require(await waitForCondition {
            section.isCollapsed && inbox.viewIfLoaded?.window === window
                && tabs.sections[.examples]?.list.viewIfLoaded?.window == nil && tabs.transitionCoordinator == nil
        })
        let search = try #require(inbox.navigationItem.searchController)
        #expect(!tabs.isTabBarHidden)
        inbox.willPresentSearchController(search)
        #expect(tabs.isTabBarHidden)
        inbox.didDismissSearchController(search)
        #expect(!tabs.isTabBarHidden)
    }

    @Test func compactCatalogRestoresTabsAfterBackAndReopensRetainedSelection() async throws {
        let tabs = AppTabBarController(viewModel: AppNavigationViewModel(chatAvailable: false))
        let window = try await makeAppearedTestWindow(rootViewController: tabs, size: CGSize(width: 390, height: 844))
        defer { window.isHidden = true }
        let split = try #require(tabs.featureControllers[.examples] as? CatalogSplitViewController)
        let catalog = split.catalog
        try #require(await waitForCondition { split.isCollapsed && split.menuController.viewIfLoaded?.window === window })
        split.select(.counter)
        let page = try #require(catalog.detail.topViewController)
        try #require(await waitForCondition { page.viewIfLoaded?.window === window && split.menuController.viewIfLoaded?.window == nil })
        if #unavailable(iOS 18) { #expect(catalog.detail.hidesBottomBarWhenPushed) }
        #expect(tabsHidden(tabs))
        tabs.select(.voiceRoom)
        try #require(await waitForCondition {
            !tabsHidden(tabs) && tabs.sections[.voiceRoom]?.list.viewIfLoaded?.window === window && page.viewIfLoaded?.window == nil
        })
        catalog.updateTabBarVisibility()
        #expect(!tabsHidden(tabs))
        tabs.select(.examples)
        try #require(await waitForCondition {
            tabsHidden(tabs) && page.viewIfLoaded?.window === window && tabs.transitionCoordinator == nil
        })

        split.show(.primary)
        try #require(await waitForCondition { split.menuController.viewIfLoaded?.window === window && page.viewIfLoaded?.window == nil })
        #expect(split.selectedRoute == .counter)
        #expect(await waitForCondition { !tabsHidden(tabs) })
        split.select(.counter)
        #expect(catalog.detail.topViewController === page)
        #expect(await waitForCondition { page.viewIfLoaded?.window === window && split.menuController.viewIfLoaded?.window == nil })
        #expect(tabsHidden(tabs))
    }

    // 导航栈先完成迁移，UIKit 随后才完成新列的外观转场。
    private final class MediaPage: UIViewController {
        weak var appearedIn: UINavigationController?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            appearedIn = navigationController
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            appearedIn = nil
        }
    }

    @Test func compactMediaReturnsDirectlyToItsOriginalDirectory() async throws {
        for tab in [AppTab.voiceRoom, .video] {
            let directory = MediaPage()
            let section = MediaSection(tab: tab, list: FeatureNavigationController { directory })
            let split = AdaptiveSplitViewController(section: section)
            split.install(primary: section.list)
            let window = try await makeAppearedTestWindow(rootViewController: split, size: CGSize(width: 390, height: 844))
            defer { window.isHidden = true }
            try #require(await waitForCondition { split.isCollapsed && directory.viewIfLoaded?.window === window })
            let page = MediaPage()
            section.open(page, animated: false)
            try #require(await waitForCondition { page.appearedIn === section.list })
            #expect(page.navigationController === section.list)
            #expect(section.list.viewControllers == [directory, page])
            #expect(section.hasDetail)
            section.list.popViewController(animated: false)
            #expect(!section.hasDetail)
            #expect(section.list.topViewController === directory)
            #expect(await waitForCondition {
                directory.appearedIn === section.list && directory.viewIfLoaded?.window === window
            })
        }
    }

    @Test func mediaColumnChangesPreserveTheDetailPathAndItsReturnDestination() async throws {
        let host = PadSplitViewController()
        let window = try await makeAppearedTestWindow(rootViewController: host, size: CGSize(width: 390, height: 844))
        defer { window.isHidden = true }
        host.tabs.select(.voiceRoom)
        let section = try #require(host.section as? MediaSection)
        try #require(await waitForCondition {
            host.isCollapsed && section.list.topViewController?.viewIfLoaded?.window === window
                && host.tabs.sections[.examples]?.list.viewIfLoaded?.window == nil && host.tabs.transitionCoordinator == nil
        })
        let directory = try #require(section.list.topViewController)
        let room = MediaPage()
        let info = MediaPage()
        section.open(room, animated: false)
        try #require(await waitForCondition { room.appearedIn === section.list })
        section.list.pushViewController(info, animated: false)
        try #require(await waitForCondition { info.appearedIn === section.list })
        #expect(tabsHidden(host.tabs))
        if #unavailable(iOS 18) { #expect(room.hidesBottomBarWhenPushed) }

        window.frame.size = CGSize(width: 951, height: 669)
        window.layoutIfNeeded()
        try #require(await waitForCondition {
            !host.isCollapsed && info.appearedIn === section.detail && info.viewIfLoaded?.window === window
        })
        #expect(section.list.viewControllers == [directory])
        #expect(section.detail.viewControllers.suffix(2).elementsEqual([room, info]))
        #expect(!room.hidesBottomBarWhenPushed)
        #expect(await waitForCondition { !tabsHidden(host.tabs) })

        window.frame.size = CGSize(width: 390, height: 844)
        window.layoutIfNeeded()
        try #require(await waitForCondition {
            host.isCollapsed && info.appearedIn === section.list && section.list.topViewController === info
        })
        #expect(section.list.viewControllers == [directory, room, info])
        section.list.popViewController(animated: false)
        try #require(await waitForCondition { room.appearedIn === section.list })
        #expect(section.list.topViewController === room)
        #expect(tabsHidden(host.tabs))
        if #unavailable(iOS 18) { #expect(room.hidesBottomBarWhenPushed) }
        section.list.popViewController(animated: false)
        #expect(section.list.topViewController === directory)
        #expect(await waitForCondition {
            !tabsHidden(host.tabs) && directory.viewIfLoaded?.window === window && room.viewIfLoaded?.window == nil
        })
        #expect(!section.hasDetail)
    }

    @Test func expandedMediaSelectionsAppearWithoutPushAnimation() async throws {
        final class Page: UIViewController {
            var animatedAppearance: Bool?
            override func viewWillAppear(_ animated: Bool) {
                super.viewWillAppear(animated)
                animatedAppearance = animated
            }
        }
        let section = MediaSection(tab: .video, list: FeatureNavigationController { UIViewController() })
        let split = AdaptiveSplitViewController(section: section)
        split.install(primary: section.list)
        let window = try await makeAppearedTestWindow(rootViewController: split, size: CGSize(width: 951, height: 669))
        defer { window.isHidden = true }
        try #require(await waitForCondition { !split.isCollapsed && section.detail.visibleViewController?.viewIfLoaded?.window === window })
        let placeholder = try #require(section.detail.topViewController)
        for _ in 0..<2 {
            let page = Page()
            section.open(page)
            try #require(await waitForCondition { page.animatedAppearance != nil })
            #expect(page.animatedAppearance == false)
            #expect(section.detail.viewControllers == [placeholder, page])
        }
    }

    @Test func splitPreservesDetailAndSearchAcrossTabChanges() async throws {
        let tabs = AppTabBarController(viewModel: AppNavigationViewModel(chatAvailable: false))
        let window = try await makeAppearedTestWindow(rootViewController: tabs, size: CGSize(width: 1024, height: 768))
        defer { window.isHidden = true }
        let split = try #require(tabs.featureControllers[.examples] as? CatalogSplitViewController)
        split.select(.frame)
        let detail = try #require(split.detailNavigationController.viewControllers.first)
        let search = try #require(split.menuController.navigationItem.searchController)
        search.searchBar.text = "frame"
        split.menuController.updateSearchResults(for: search)
        split.select(.frame)
        #expect(split.detailNavigationController.viewControllers.first === detail)
        tabs.select(.voiceRoom)
        try #require(await waitForCondition {
            tabs.sections[.voiceRoom]?.list.viewIfLoaded?.window === window
                && detail.viewIfLoaded?.window == nil && tabs.transitionCoordinator == nil
        })
        tabs.select(.examples)
        try #require(await waitForCondition {
            detail.viewIfLoaded?.window === window && tabs.transitionCoordinator == nil
        })
        #expect(split.detailNavigationController.viewControllers.first === detail)
        #expect(search.searchBar.text == "frame")
        #expect(split.splitViewController(split, topColumnForCollapsingToProposedTopColumn: .primary) == .secondary)
        split.select(.counter)
        #expect(split.detailNavigationController.viewControllers.count == 1)
        #expect(split.selectedRoute == .counter)
    }

    @Test(.enabled("Expanded split-view transitions require iPad") {
        await MainActor.run { UIDevice.current.userInterfaceIdiom == .pad }
    })
    func splitCollapseAndExpansionPreserveSelectedController() async throws {
        guard #available(iOS 17.0, *) else { return }
        let tabs = AppTabBarController(viewModel: AppNavigationViewModel(chatAvailable: false))
        tabs.traitOverrides.horizontalSizeClass = .regular
        let window = try await makeAppearedTestWindow(rootViewController: tabs, size: CGSize(width: 1024, height: 768))
        defer { window.isHidden = true }
        let split = try #require(tabs.featureControllers[.examples] as? CatalogSplitViewController)
        #expect(await waitForCondition { !split.isCollapsed })
        #expect(split.menuController.navigationItem.largeTitleDisplayMode == .never)
        let menu = split.menuController
        let search = try #require(menu.navigationItem.searchController)
        let counterQuery = Localization.text(MainRoute.counter.titleKey)
        search.searchBar.text = counterQuery
        menu.updateSearchResults(for: search)
        let collection = menu.collectionView
        let first = IndexPath(item: 0, section: 0)
        #expect(await waitForCondition {
            (collection.cellForItem(at: first) as? UICollectionViewListCell)?.accessories.isEmpty == true
        })
        split.select(.counter)
        #expect(await waitForCondition { collection.indexPathsForSelectedItems == [first] })
        let detail = try #require(split.detailNavigationController.viewControllers.first)
        tabs.traitOverrides.horizontalSizeClass = .compact
        window.frame.size = CGSize(width: 390, height: 768)
        window.layoutIfNeeded()
        #expect(await waitForCondition { split.isCollapsed && detail.view.window === window })
        #expect(split.selectedRoute == .counter)
        #expect(await waitForCondition { tabsHidden(tabs) })
        #expect(collection.indexPathsForSelectedItems?.isEmpty == true)
        split.show(.primary)
        #expect(await waitForCondition { split.menuController.view.window === window })
        #expect(split.menuController.navigationItem.largeTitleDisplayMode == .always)
        #expect(await waitForCondition {
            (collection.cellForItem(at: first) as? UICollectionViewListCell)?.accessories.count == 1
        })
        #expect(collection.indexPathsForSelectedItems?.isEmpty == true)
        split.select(.counter)
        #expect(await waitForCondition { detail.view.window === window })
        tabs.traitOverrides.horizontalSizeClass = .regular
        window.frame.size = CGSize(width: 1024, height: 768)
        window.layoutIfNeeded()
        #expect(await waitForCondition {
            !split.isCollapsed && split.menuController.view.window === window && detail.view.window === window
        })
        #expect(split.detailNavigationController.viewControllers.first === detail)
        #expect(await waitForCondition { !tabsHidden(tabs) })
        #expect(split.selectedRoute == .counter)
        #expect(split.menuController.navigationItem.largeTitleDisplayMode == .never)
        #expect(await waitForCondition {
            (collection.cellForItem(at: first) as? UICollectionViewListCell)?.accessories.isEmpty == true
                && collection.indexPathsForSelectedItems == [first]
        })
        #expect(menu.collectionView === collection)
        #expect(search.searchBar.text == counterQuery)

        // 筛选掉当前选择再恢复：新配置/复用的 cell 也必须遵循展开状态。
        search.searchBar.text = Localization.text(MainRoute.geometry.titleKey)
        menu.updateSearchResults(for: search)
        #expect(await waitForCondition {
            collection.indexPathsForSelectedItems?.isEmpty == true
                && (collection.cellForItem(at: first) as? UICollectionViewListCell)?.accessories.isEmpty == true
        })
        search.searchBar.text = counterQuery
        menu.updateSearchResults(for: search)
        #expect(await waitForCondition { collection.indexPathsForSelectedItems == [first] })
        #expect(split.detailNavigationController.viewControllers.first === detail)
    }

    @Test func standaloneMenuKeepsDisclosureWithoutSidebarSelection() async throws {
        let menu = MainViewController()
        let navigation = UINavigationController(rootViewController: menu)
        let window = try await makeAppearedTestWindow(rootViewController: navigation, size: CGSize(width: 390, height: 844))
        defer { window.isHidden = true }
        menu.selectedRoute = .safeAreaPadding
        #expect(await waitForCondition {
            let cells = menu.collectionView.visibleCells.compactMap { $0 as? UICollectionViewListCell }
            return !cells.isEmpty && cells.allSatisfy { $0.accessories.count == 1 }
        })
        #expect(menu.collectionView.indexPathsForSelectedItems?.isEmpty == true)
        #expect(menu.navigationItem.largeTitleDisplayMode == .always)
    }

    @Test func composerReflowsAgainstContentViewportInsteadOfWindow() {
        guard #available(iOS 26.0, *) else { return }
        let composer = ComposerView(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        composer.textView.text = String(repeating: "Long draft line\n", count: 30)
        composer.updateAvailableViewportHeight(700)
        let expanded = composer.currentInputHeight
        composer.updateAvailableViewportHeight(200)
        #expect(composer.currentInputHeight <= 84)
        #expect(composer.currentInputHeight < expanded)
        #expect(composer.textView.isScrollEnabled)
        composer.updateAvailableViewportHeight(700)
        #expect(composer.currentInputHeight == expanded)
    }

    @Test func detachedSheetDoesNotCountAsBottomObstruction() {
        let safe = CGRect(x: 0, y: 24, width: 1024, height: 720)
        #expect(!BottomObstructionCoordinator.isBottomAttached(
            CGRect(x: 240, y: 180, width: 540, height: 500), to: safe))
        #expect(BottomObstructionCoordinator.isBottomAttached(
            CGRect(x: 16, y: 440, width: 992, height: 320), to: safe))
        #expect(!BottomObstructionCoordinator.isBottomAttached(
            CGRect(x: 0, y: 200, width: 1024, height: 240), to: safe))
    }

    @Test func rootChatSurvivesSwitchWithoutPermanentCleanup() async throws {
        guard #available(iOS 26.0, *) else { return }
        let tabs = AppTabBarController()
        let window = try await makeAppearedTestWindow(rootViewController: tabs, size: CGSize(width: 768, height: 1024))
        defer { window.isHidden = true }
        tabs.select(.chat)
        let nav = try #require(tabs.featureControllers[.chat] as? ChatSplitViewController)
        nav.loadViewIfNeeded()
        nav.select(.alex)
        let chat = try #require(nav.selectedChat)
        chat.loadViewIfNeeded()
        #expect(await waitForCondition { !chat.isRestoringDraft })
        chat.composerView.textView.text = "Draft preserved"
        tabs.select(.examples)
        #expect(!chat.hasCleanedUpChat)
        tabs.select(.chat)
        #expect(nav.selectedChat === chat)
        #expect(chat.composerView.textView.text == "Draft preserved")
    }
}

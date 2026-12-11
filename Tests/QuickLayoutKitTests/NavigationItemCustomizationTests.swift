import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct NavigationItemCustomizationTests {
    @available(iOS 16.0, *)
    @Test func renamingReplacesAndReleasesOnlyItsOwnHandler() {
        let item = UINavigationItem()
        var edits: [String] = []
        item.setTitle("First") { edits.append($0) }
        weak var previousHandler = item.renameDelegate
        item.renameDelegate?.navigationItem(item, didEndRenamingWith: "Second")
        item.setTitle("Updated") { edits.append("Updated " + $0) }
        #expect(previousHandler == nil)
        item.renameDelegate?.navigationItem(item, didEndRenamingWith: "Third")
        #expect(edits == ["Second", "Updated Third"])
        item.setTitle("Read only", onRename: nil)
        #expect(item.renameDelegate == nil)
        final class AppDelegate: UINavigationItemRenameDelegate {
            func navigationItem(_ navigationItem: UINavigationItem, didEndRenamingWith title: String) {}
        }
        let external = AppDelegate()
        item.setTitle("Editable") { _ in }
        previousHandler = item.renameDelegate
        item.renameDelegate = external
        item.setTitle("Externally managed", onRename: nil)
        #expect(item.renameDelegate === external)
        #expect(previousHandler == nil)
    }

    @available(iOS 16.0, *)
    @Test func documentAndBackActionCanBeInstalledAndRemoved() {
        let item = UINavigationItem()
        let url = URL(fileURLWithPath: "/tmp/Example.txt")
        let properties = UIDocumentProperties(url: url)
        let action = UIAction(title: "Back") { _ in }
        item.documentProperties = UIDocumentProperties(url: url)
        #expect(item.documentProperties != nil)
        item.documentProperties = properties
        item.backAction = action
        #expect(item.documentProperties === properties)
        #expect(item.backAction?.identifier == action.identifier)
        item.documentProperties = nil
        item.backAction = nil
        #expect(item.documentProperties == nil)
        #expect(item.backAction == nil)
    }

    @available(iOS 16.0, *)
    @Test func groupsReplaceTheirOwnPositionAndOverflowCanBeCleared() {
        let page = UIViewController()
        let item = page.navigationItem
        func group() -> UIBarButtonItemGroup {
            UIBarButtonItemGroup(barButtonItems: [UIBarButtonItem()], representativeItem: nil)
        }
        let leading = group(), center = group(), trailing = group(), pinned = group()
        let oldButton = UIBarButtonItem()
        page.setBarButtonItems(for: .topBarLeading) { oldButton }
        item.style = .editor
        item.customizationIdentifier = "editor"
        item.setBarButtonItemGroups(for: .topBarLeading) { leading }
        item.setBarButtonItemGroups(for: .center) { center }
        item.setBarButtonItemGroups(for: .topBarTrailing) { trailing }
        item.pinnedTrailingGroup = pinned
        #expect(item.customizationIdentifier == "editor")
        #expect(item.leadingItemGroups == [leading])
        #expect(item.leftBarButtonItem !== oldButton)
        #expect(item.centerItemGroups == [center])
        #expect(item.trailingItemGroups == [trailing])
        #expect(item.pinnedTrailingGroup === pinned)
        item.setAdditionalOverflowItems { UIAction(title: "Share") { _ in } }
        #expect(item.additionalOverflowItems != nil)
        item.setAdditionalOverflowItems {}
        #expect(item.additionalOverflowItems == nil)
        item.setBarButtonItemGroups(for: .topBarTrailing) {}
        item.pinnedTrailingGroup = nil
        #expect(item.trailingItemGroups.isEmpty)
        #expect(item.pinnedTrailingGroup == nil)
        #expect(item.centerItemGroups == [center])
    }

    @available(iOS 26.0, *)
    @Test func largeAndAttributedTitlesAndSubtitleViewsUseTheirNativeSlots() {
        let item = UINavigationItem()
        let rich = AttributedString("Attributed")
        item.attributedTitle = rich
        item.attributedSubtitle = rich
        item.largeAttributedSubtitle = rich
        #expect(item.attributedTitle == rich)
        #expect(item.attributedSubtitle == rich)
        #expect(item.largeAttributedSubtitle == rich)
        let subtitle = UILabel(), largeSubtitle = UILabel()
        item.subtitleView = subtitle
        item.largeSubtitleView = largeSubtitle
        item.largeTitle = "Expanded"
        #expect(item.subtitleView === subtitle)
        #expect(item.largeSubtitleView === largeSubtitle)
        #expect(item.largeTitle == "Expanded")
        item.largeTitle = nil
        item.subtitleView = nil
        item.largeSubtitleView = nil
        item.largeAttributedSubtitle = nil
        item.largeSubtitle = "Detail"
        #expect(item.largeTitle == nil)
        #expect(item.subtitleView == nil)
        #expect(item.largeSubtitleView == nil)
        #expect(item.largeSubtitle == "Detail")
    }

    @available(iOS 26.0, *)
    @Test func bottomBarAcceptsNativeSearchBarItem() {
        let page = UIViewController()
        let item = page.navigationItem
        let search = UISearchController(searchResultsController: nil)
        item.preferredSearchBarPlacement = .integratedButton
        item.searchController = search
        item.searchBarPlacementAllowsToolbarIntegration = true
        item.searchBarPlacementAllowsExternalIntegration = true
        page.setBarButtonItems(for: .bottomBar) { item.searchBarPlacementBarButtonItem }
        #expect(page.toolbarItems?.first === item.searchBarPlacementBarButtonItem)
        #expect(item.searchController === search)
    }

    #if compiler(>=6.4)
    @available(iOS 27.0, *)
    @Test func minimizationSettingsAreIndependent() {
        let item = UINavigationItem()
        item.navigationBarMinimization.minimizationBehavior = .onScrollDown
        item.navigationBarMinimization.restorationBehavior = .atScrollEdge
        item.navigationBarMinimization.safeAreaAdjustment = .disabled
        #expect(item.navigationBarMinimization.minimizationBehavior == .onScrollDown)
        #expect(item.navigationBarMinimization.restorationBehavior == .atScrollEdge)
        #expect(item.navigationBarMinimization.safeAreaAdjustment == .disabled)
    }
    #endif

    #if compiler(>=6.4.1)
    @available(iOS 27.1, *)
    @Test func verticalCompressionCanPreferBarItems() {
        let item = UINavigationItem()
        item.verticalBarCompressionBehavior = .prefersBarItems
        #expect(item.verticalBarCompressionBehavior == .prefersBarItems)
    }
    #endif

    #if compiler(>=6.4.2)
    @available(iOS 27.2, *)
    @Test func titleAlignmentCanReturnToAutomatic() {
        let item = UINavigationItem()
        item.titleAlignment = .center
        #expect(item.titleAlignment == .center)
        item.titleAlignment = .automatic
        #expect(item.titleAlignment == .automatic)
    }
    #endif
}

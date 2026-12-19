import AppLocalization
import QuickLayoutKit
import Testing
import UIKit
@testable import Demo

@MainActor
@Suite(.serialized)
struct EmptyStateTests {
    @Test func returningToPlaceholderHidesDetailToolbar() async throws {
        let placeholder = DetailPlaceholderViewController(tab: .video)
        let detail = UIViewController()
        detail.toolbarItems = [UIBarButtonItem(systemItem: .action)]
        let navigation = AppNavigationController()
        navigation.setViewControllers([placeholder, detail], animated: false)
        let window = try await makeAppearedTestWindow(rootViewController: navigation)
        defer { window.isHidden = true }
        try #require(await waitForCondition { detail.viewIfLoaded?.window === window })
        #expect(!navigation.isToolbarHidden)
        navigation.popViewController(animated: false)
        #expect(await waitForCondition { placeholder.viewIfLoaded?.window === window && navigation.isToolbarHidden })
    }

    @Test func detailPlaceholdersRefreshWhenLanguageChanges() throws {
        defer { Localization.setLocale(identifier: "en") }
        let tabs = AppTabBarController()
        let keys: [AppTab: String] = [.examples: "app.examples.select", .voiceRoom: "app.voiceRoom.select",
                                      .video: "app.video.select", .chat: "chats.select"]
        for (tab, section) in tabs.sections {
            let page = try #require(section.detail.viewControllers.first as? DetailPlaceholderViewController)
            let key = try #require(keys[tab])
            page.loadViewIfNeeded()
            for locale in ["zh-Hans", "ar", "en"] {
                Localization.setLocale(identifier: locale)
                page.reloadLocalizedContent()
                let state = try #require(page.contentUnavailableConfiguration as? UIContentUnavailableConfiguration)
                #expect(state.text == Localization.text(key))
                #expect(state.text != key)
                #expect(state.image != nil)
                #expect(state.secondaryText == (tab == .chat ? Localization.text("chats.selectHint") : nil))
            }
        }
    }

    @Test func videoShelfClearsItsBackgroundWhenResultsReturn() throws {
        let model = VideoLibraryViewModel(library: VideoLibraryStore(defaults: nil))
        let page = VideoChannelViewController(viewModel: model, channel: .saved) { _ in }
        page.view.frame = CGRect(x: 0, y: 0, width: 320, height: 640)
        page.view.layoutIfNeeded()
        let list = try #require(page.view.allSubviews(of: VideoCollectionView.self).first)
        func message() -> String? {
            let empty = list.backgroundView as? UIContentUnavailableView
            return (empty?.configuration as? UIContentUnavailableConfiguration)?.text
        }
        #expect(message() == Localization.text("video.empty.saved"))
        model.search("no-match-12345")
        page.refresh()
        #expect(message() == Localization.text("video.empty.search"))
        model.library.toggle(VideoItem.titles[0])
        model.search("  ")
        page.refresh()
        #expect(list.backgroundView == nil)
    }

    @Test func sidebarSearchKeepsControlsAndClearsEmptyResults() throws {
        let page = WorkspaceThreadListViewController(threads: WorkspaceThread.samples, selectedID: "release",
                                                     onSelect: { _ in }, onCreate: {})
        page.view.frame = CGRect(x: 0, y: 0, width: 320, height: 640)
        page.view.layoutIfNeeded()
        let table = try #require(page.view.allSubviews(of: UITableView.self).first)
        let search = try #require(page.view.allSubviews(of: UISearchBar.self).first)
        page.searchBar(search, textDidChange: "no-match-12345")
        #expect(table.backgroundView is UIContentUnavailableView)
        #expect(!search.isHidden)
        page.searchBar(search, textDidChange: "")
        #expect(table.backgroundView == nil)
    }

    @Test func inlineStatesHaveHeightAndDisappearWithContent() throws {
        let frame = CGRect(x: 0, y: 0, width: 320, height: 640)
        let photos = JournalPhoto.collection
        let selected = try #require(photos.first)
        let routes = NavigationRouteList(photos: photos) { _ in }
        routes.frame = frame
        routes.configure(selected: selected, saved: [], query: "no-match-12345")
        routes.layoutIfNeeded()
        let empty = try #require(routes.allSubviews(of: UIContentUnavailableView.self).first)
        #expect(empty.bounds.height > 40 && empty.bounds.height < frame.height)
        routes.configure(selected: selected, saved: [], query: "")
        routes.layoutIfNeeded()
        #expect(routes.allSubviews(of: UIContentUnavailableView.self).isEmpty)

        let sheet = DailyRecordSheetViewController(date: .distantPast)
        sheet.view.frame = frame
        sheet.view.layoutIfNeeded()
        let record = try #require(sheet.view.allSubviews(of: UIContentUnavailableView.self).first)
        #expect(record.bounds.height > 40 && record.bounds.height < frame.height)
        #expect(sheet.view.allSubviews(of: UILabel.self).contains { $0.accessibilityIdentifier == "dailyRecord.date" })
    }

    @Test func legacyLayoutFitsMultilineContent() {
        let text = String(repeating: "Select a video ", count: 5)
        let legacy = EmptyState(text: text, symbol: "play.rectangle").makeFallbackView()
        legacy.frame = CGRect(x: 0, y: 0, width: 280, height: 560)
        legacy.layoutIfNeeded()
        #expect(legacy.allSubviews(of: UILabel.self).contains { $0.text == text && $0.bounds.height > 40 })
        #expect(legacy.allSubviews(of: UIImageView.self).contains { $0.image != nil })
    }
}

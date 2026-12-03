import AVKit
import QuickLayoutKit
import StickyPagerKit
import Testing
import UIKit
@testable import Demo

@MainActor
struct VideoFeatureTests {
    /// 同排可同时出现一行和两行简介，直接测量封面在网格坐标系里的上下边缘。
    @Test func coverEdgesAlignAcrossDifferentCaptionHeights() async throws {
        for width: CGFloat in [393, 536, 733, 870] {
            let grid = VideoCollectionView()
            grid.frame = CGRect(x: 0, y: 0, width: width, height: 1400)
            grid.display(videos: VideoItem.titles)
            let columns = VideoCollectionView.columns(width: width - 28, accessibility: false)
            try #require(await waitForCondition {
                grid.layoutIfNeeded()
                return grid.visibleCells.count == VideoItem.titles.count
            })
            let frames = try VideoItem.titles.indices.map { index in
                let cell = try #require(grid.cellForItem(at: IndexPath(item: index, section: 0)))
                cell.layoutIfNeeded()
                let cover = try #require(cell.allSubviews(of: UIImageView.self).first { $0.image != nil })
                #expect(abs(cover.bounds.width - cell.bounds.width) <= 0.5)
                return cover.convert(cover.bounds, to: grid)
            }
            let summaryBottoms = try VideoItem.titles.indices.map { index in
                let cell = try #require(grid.cellForItem(at: IndexPath(item: index, section: 0)))
                let summary = try #require(cell.allSubviews(of: UILabel.self).first { $0.text == VideoItem.titles[index].summary })
                return summary.convert(summary.bounds, to: grid).maxY
            }
            for index in frames.indices {
                let first = frames[index / columns * columns]
                let frame = frames[index]
                #expect(frame.height > 0)
                #expect(abs(frame.minY - first.minY) < 0.5)
                #expect(abs(frame.maxY - first.maxY) < 0.5)
                if index >= columns { #expect(frame.minY > frames[index - columns].maxY) }
                if index >= columns && index.isMultiple(of: columns) {
                    let previousBottom = try #require(summaryBottoms[(index - columns)..<index].max())
                    #expect(abs(frame.minY - previousBottom - 10) <= 1)
                }
            }
        }
    }

    /// 复用时 UIKit 可以先给出上一张卡片的高度，封面仍须占满列宽并贴齐顶边。
    @Test func reusedCardKeepsCoverAtColumnWidth() throws {
        let cell = VideoCardCell(frame: CGRect(x: 0, y: 0, width: 167.5, height: 160))
        for (index, height) in [(4, 190.0), (3, 142.0)] {
            cell.bounds.size.height = height
            cell.configure(VideoItem.titles[index], resume: 5)
            cell.layoutIfNeeded()
            let cover = try #require(cell.allSubviews(of: UIImageView.self).first { $0.image != nil })
            let frame = cover.convert(cover.bounds, to: cell)
            #expect(abs(frame.minY) <= 0.5)
            #expect(abs(frame.width - cell.bounds.width) <= 0.5)
            #expect(abs(frame.height - cell.bounds.width * 9 / 16) <= 0.5)
        }
    }

    /// 长讨论与推荐共用一个滚动视口，跳到远处时只挂载附近的单元格。
    @Test func longDiscussionRendersOnlyViewportCells() async throws {
        let list = VideoCollectionView()
        list.frame = CGRect(x: 0, y: 0, width: 375, height: 280)
        let comments = (0..<300).map {
            VideoComment(id: UUID(), text: "Comment " + String($0), date: .distantPast)
        }
        list.display(videos: VideoItem.titles, comments: comments)
        try #require(await waitForCondition {
            list.layoutIfNeeded()
            return list.numberOfSections == 2 && !list.visibleCells.isEmpty
        })
        #expect(list.visibleCells.count < VideoItem.titles.count)
        let target = IndexPath(item: 240, section: 1)
        list.scrollToItem(at: target, at: .centeredVertically, animated: false)
        try #require(await waitForCondition {
            list.layoutIfNeeded()
            return list.cellForItem(at: target) is VideoCommentCell
        })
        #expect(list.numberOfItems(inSection: 1) == comments.count)
        #expect(list.visibleCells.count < 20)
        #expect(list.cellForItem(at: IndexPath(item: 0, section: 0)) == nil)
    }

    @Test func detailHeaderExpandsAndLongCommentsWrapAtTheProposedWidth() async throws {
        let model = VideoPlayerViewModel(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil))
        let panel = VideoDetailView(viewModel: model)
        let controller = UIViewController()
        controller.view = panel
        let window = try makeVisibleTestWindow(rootViewController: controller, size: CGSize(width: 350, height: 650))
        defer { window.isHidden = true }
        panel.render()
        panel.layoutIfNeeded()
        let list = try #require(panel.allSubviews(of: VideoCollectionView.self).first)
        let path = IndexPath(item: 0, section: 0)
        try #require(await waitForCondition {
            list.layoutIfNeeded()
            return list.cellForItem(at: path) != nil
        })
        let initial = try #require(list.layoutAttributesForItem(at: path)?.size)
        let disclosure = try #require(list.allSubviews(of: UIButton.self).first { $0.accessibilityIdentifier == "video.details.expand" })
        disclosure.sendActions(for: .touchUpInside)
        try #require(await waitForCondition {
            list.layoutIfNeeded()
            return (list.layoutAttributesForItem(at: path)?.size.height ?? 0) > initial.height + 10
        })
        let comment = VideoCommentCell(frame: .zero)
        comment.configure(VideoComment(id: UUID(), text: String(repeating: "A longer comment. ", count: 16), date: .now))
        let attributes = UICollectionViewLayoutAttributes(forCellWith: path)
        attributes.size = CGSize(width: 180, height: 60)
        let narrow = comment.preferredLayoutAttributesFitting(attributes).size
        attributes.size.width = 340
        let wide = comment.preferredLayoutAttributesFitting(attributes).size
        #expect(narrow.width == 180 && wide.width == 340)
        #expect(narrow.height > wide.height)
    }

    /// 栏目往返复用同一列表，长视频列表和长讨论各自保留位置，短资料页从顶部开始。
    @Test func detailSectionsKeepIndependentListsAndScrollPositions() async throws {
        let library = VideoLibraryStore(defaults: nil)
        let video = VideoItem.titles[0]
        for index in 0..<40 { library.comment("Comment \(index): " + String(repeating: "A longer comment. ", count: 4), on: video) }
        let model = VideoPlayerViewModel(video: video, library: library)
        let panel = VideoDetailView(viewModel: model)
        model.didChange = { [weak panel] in panel?.render() }
        let controller = UIViewController()
        controller.view = panel
        let window = try makeVisibleTestWindow(rootViewController: controller, size: CGSize(width: 350, height: 600))
        defer { window.isHidden = true; model.pause() }

        var originalEdgeInteraction: (any UIInteraction)?
        func checkBottomEdgeTracks(_ list: VideoCollectionView) throws {
            if #available(iOS 26.0, *) {
                let dock = try #require(panel.allSubviews(of: VideoActionBarView.self).first)
                let interactions = dock.interactions.compactMap { $0 as? UIScrollEdgeElementContainerInteraction }
                #expect(interactions.count == 1)
                let interaction = try #require(interactions.first)
                #expect(interaction.scrollView === list)
                #expect(interaction.edge == .bottom)
                #expect(list.bottomEdgeEffect.style == .soft)
                if let originalEdgeInteraction {
                    #expect(interaction === originalEdgeInteraction)
                } else {
                    originalEdgeInteraction = interaction
                }
            }
        }

        func show(_ section: VideoPlayerViewModel.Section) async throws -> VideoCollectionView {
            model.select(section)
            panel.layoutIfNeeded()
            let pager = try #require(controller.children.first as? VideoDetailPageViewController)
            #expect(pager.parent === controller)
            let page = try #require(pager.selectedViewController as? VideoDetailSectionViewController)
            let list = page.content.collection
            try #require(await waitForCondition {
                panel.layoutIfNeeded()
                list.layoutIfNeeded()
                return !list.visibleCells.isEmpty
            })
            try checkBottomEdgeTracks(list)
            return list
        }

        let overview = try await show(.overview)
        let pager = try #require(controller.children.first as? VideoDetailPageViewController)
        let overviewController = pager.selectedViewController
        overview.setContentOffset(CGPoint(x: 0, y: 180), animated: false)
        overview.layoutIfNeeded()
        let overviewOffset = overview.contentOffset
        #expect(overviewOffset.y > 100)
        let anchor = try #require(overview.captureReadingAnchor())
        let anchorFrame = try #require(overview.layoutAttributesForItem(at: anchor.indexPath)?.frame)
        let anchorY = overview.convert(anchorFrame, to: panel).minY
        let shareButton = panel.shareButton

        let discussion = try await show(.discussion)
        #expect(discussion !== overview)
        #expect(abs(discussion.contentOffset.y) < 1)
        discussion.setContentOffset(CGPoint(x: 0, y: 350), animated: false)
        discussion.layoutIfNeeded()
        let discussionOffset = discussion.contentOffset
        let info = try await show(.info)
        #expect(info !== overview && info !== discussion)
        #expect(abs(info.contentOffset.y) < 1)

        for _ in 0..<3 {
            let restoredOverview = try await show(.overview)
            #expect(restoredOverview === overview)
            #expect(pager.selectedViewController === overviewController)
            #expect(overview.contentOffset.approximatelyEquals(overviewOffset))
            let frame = try #require(overview.layoutAttributesForItem(at: anchor.indexPath)?.frame)
            #expect(abs(overview.convert(frame, to: panel).minY - anchorY) < 1)
            #expect(panel.shareButton === shareButton)
            #expect(try await show(.discussion) === discussion)
            #expect(discussion.contentOffset.approximatelyEquals(discussionOffset))
            #expect(try await show(.info) === info)
            #expect(abs(info.contentOffset.y) < 1)
        }

        // 同一轮主线程快速往返也不会将别的栏目位置带回视频列表。
        model.select(.discussion)
        model.select(.overview)
        panel.layoutIfNeeded()
        #expect(overview.contentOffset.approximatelyEquals(overviewOffset))

        // 分页器提交的切页（包括横滑结束）会同步模型和外部分段控件。
        pager.setSelectedIndex(1, animated: false)
        panel.layoutIfNeeded()
        #expect(model.section == .discussion)
        let segments = try #require(panel.allSubviews(of: UISegmentedControl.self).first)
        #expect(segments.selectedSegmentIndex == 1)
        #expect(discussion.contentOffset.approximatelyEquals(discussionOffset))
        try checkBottomEdgeTracks(discussion)
        pager.setSelectedIndex(0, animated: false)
        panel.layoutIfNeeded()
        #expect(model.section == .overview)
        #expect(segments.selectedSegmentIndex == 0)
        #expect(overview.contentOffset.approximatelyEquals(overviewOffset))
        try checkBottomEdgeTracks(overview)

        model.play(VideoItem.titles[1])
        model.pause()
        let nextOverview = try await show(.overview)
        #expect(nextOverview !== overview)
        #expect(abs(nextOverview.contentOffset.y) < 1)
        let nextDiscussion = try await show(.discussion)
        #expect(nextDiscussion !== discussion)
        #expect(abs(nextDiscussion.contentOffset.y) < 1)
    }

    @Test func catalogContainsDecodableOfflineMediaAndMatchingCovers() async throws {
        for video in VideoItem.titles {
            let asset = AVURLAsset(url: try #require(video.url))
            let duration = try await asset.load(.duration)
            #expect(abs(duration.seconds - Double(video.seconds)) < 1)
            #expect(try await !asset.loadTracks(withMediaType: .video).isEmpty)
            #expect(video.cover != nil)
        }
    }

    /// 首排从频道栏下方起步；同一个滚动视口贯穿搜索行、频道栏和底部系统栏。
    @Test func libraryScrollsBehindNavigationAndTabBars() async throws {
        let library = VideoLibraryViewController(viewModel: VideoLibraryViewModel(library: VideoLibraryStore(defaults: nil)))
        let window = try makeVisibleTestWindow(rootViewController: library, size: CGSize(width: 390, height: 600))
        defer { window.isHidden = true }
        library.additionalSafeAreaInsets = UIEdgeInsets(top: 30, left: 12, bottom: 70, right: 18)
        window.layoutIfNeeded()
        try #require(await waitForCondition {
            library.view.layoutIfNeeded()
            return library.view.allSubviews(of: VideoCollectionView.self).contains { !$0.visibleCells.isEmpty }
        })
        let list = try #require(library.view.allSubviews(of: VideoCollectionView.self).first { !$0.visibleCells.isEmpty })
        let header = try #require(library.view.allSubviews(of: VideoLibraryHeaderView.self).first)
        let channels = try #require(library.view.allSubviews(of: StickyPagerKit.TabBar.self).first)
        try #require(await waitForCondition {
            library.view.layoutIfNeeded()
            return list.adjustedContentInset.top >= header.bounds.height + channels.bounds.height - 1
        })
        let frame = list.convert(list.bounds, to: library.view)
        let headerFrame = header.convert(header.bounds, to: library.view)
        let channelsFrame = channels.convert(channels.bounds, to: library.view)
        let search = try #require(header.allSubviews(of: UISearchTextField.self).first)
        let searchFrame = search.convert(search.bounds, to: library.view)
        #expect(frame == library.view.bounds)
        #expect(headerFrame.minY == frame.minY)
        #expect(library.view.safeAreaLayoutGuide.layoutFrame.contains(searchFrame))
        #expect(abs(headerFrame.maxY - channelsFrame.minY) < 1)
        let first = try #require(list.layoutAttributesForItem(at: IndexPath(item: 0, section: 0)))
        #expect(list.convert(first.frame, to: library.view).minY >= channelsFrame.maxY)
        // 侧边系统栏会改变可用列宽，但纵向片库不应因此多出可横向拖动的距离。
        let insets = list.adjustedContentInset
        let scrollableWidth = list.contentSize.width + insets.left + insets.right
        #expect(scrollableWidth <= list.bounds.width + 0.5,
                "content \(list.contentSize), adjusted \(insets), bounds \(list.bounds)")
        let safeFrame = library.view.safeAreaLayoutGuide.layoutFrame
        let firstFrame = list.convert(first.frame, to: library.view)
        #expect(abs(firstFrame.minX - safeFrame.minX - 14) <= 1)
        let columns = VideoCollectionView.columns(width: safeFrame.width - 28, accessibility: false)
        let end = try #require(list.layoutAttributesForItem(at: IndexPath(item: columns - 1, section: 0)))
        #expect(abs(safeFrame.maxX - list.convert(end.frame, to: library.view).maxX - 14) <= 1)
        list.setContentOffset(CGPoint(x: 0, y: first.frame.minY), animated: false)
        #expect(list.convert(first.frame, to: library.view).intersects(headerFrame))
        #expect(list.convert(first.frame, to: library.view).intersects(channelsFrame))
        #expect(abs(frame.maxY - library.view.bounds.maxY) < 1)
        #expect(list.adjustedContentInset.bottom >= 70)
        let path = IndexPath(item: VideoItem.titles.count - 1, section: 0)
        list.setContentOffset(CGPoint(x: 0, y: list.contentSize.height - list.bounds.height + list.adjustedContentInset.bottom), animated: false)
        let last = try #require(list.layoutAttributesForItem(at: path))
        #expect(list.convert(last.frame, to: library.view).maxY <= library.view.safeAreaLayoutGuide.layoutFrame.maxY + 1)

        // 同一窗口增加、移除顶部附加安全区后，材质头栏须重新测高并继续紧贴频道栏。
        for top: CGFloat in [0, 54, 30] {
            library.additionalSafeAreaInsets.top = top
            window.layoutIfNeeded()
            library.view.layoutIfNeeded()
            let updatedSafeFrame = library.view.safeAreaLayoutGuide.layoutFrame
            let updatedSearchFrame = search.convert(search.bounds, to: library.view)
            let updatedHeaderFrame = header.convert(header.bounds, to: library.view)
            let updatedChannelsFrame = channels.convert(channels.bounds, to: library.view)
            #expect(updatedSafeFrame.contains(updatedSearchFrame))
            #expect(abs(updatedHeaderFrame.maxY - updatedChannelsFrame.minY) < 1)
            #expect(list.convert(list.bounds, to: library.view) == library.view.bounds)
        }
    }

    /// 浮层下保留列表视口，胶囊边缘透传，四个实际按钮仍可命中。
    @Test func floatingToolbarOverlapsListAndLetsLastCardClearIt() async throws {
        let model = VideoPlayerViewModel(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil))
        let panel = VideoDetailView(viewModel: model)
        let controller = UIViewController()
        controller.view = panel
        let window = try makeVisibleTestWindow(rootViewController: controller, size: CGSize(width: 350, height: 380))
        defer { window.isHidden = true }
        panel.render()
        for width: CGFloat in [350, 640] {
            panel.frame = CGRect(x: 0, y: 0, width: width, height: 380)
            panel.layoutIfNeeded()
            let list = try #require(panel.allSubviews(of: VideoCollectionView.self).first)
            let bar = try #require(panel.allSubviews(of: VideoActionBarView.self).first)
            if #available(iOS 26.0, *) { #expect(bar.effect is UIGlassEffect) }
            else { #expect(bar.effect is UIBlurEffect) }
            let barFrame = bar.convert(bar.bounds, to: panel)
            let listFrame = list.convert(list.bounds, to: panel)
            #expect(listFrame.contains(barFrame))
            let corner = CGPoint(x: barFrame.minX + 1, y: barFrame.minY + 1)
            #expect(panel.hitTest(corner, with: nil)?.isDescendant(of: list) == true)
            let button = bar.share
            let buttonCenter = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: panel)
            #expect(panel.hitTest(buttonCenter, with: nil)?.isDescendant(of: button) == true)
            let last = IndexPath(item: model.recommendations.count - 1, section: 1)
            try #require(await waitForCondition {
                list.layoutIfNeeded()
                return list.numberOfSections == 2 && list.layoutAttributesForItem(at: last) != nil
            })
            let offset = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height
            list.setContentOffset(CGPoint(x: 0, y: max(0, offset)), animated: false)
            let attributes = try #require(list.layoutAttributesForItem(at: last))
            #expect(list.convert(attributes.frame, to: panel).maxY < barFrame.minY)
        }
    }

    @Test func watchlistHistoryCommentsAndResumeSurviveReopening() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = VideoLibraryStore(defaults: defaults)
        let first = VideoItem.titles[0], second = VideoItem.titles[1]
        library.toggle(first)
        library.didOpen(first)
        library.didOpen(second)
        library.didOpen(first)
        library.savePosition(14, for: first)
        library.comment("   ", on: first)
        library.comment("  Wonderful  ", on: first)
        let restored = VideoLibraryStore(defaults: defaults)
        #expect(restored.videos(in: .history) == [first, second])
        #expect(restored.videos(in: .saved) == [first])
        #expect(restored.position(first) == 14)
        #expect(restored.comments(first).map(\.text) == ["Wonderful"])
        #expect(restored.videos(in: .cinema, query: "sintel") == [first])
        #expect(restored.videos(in: .games, query: "sintel").isEmpty)
        restored.toggle(first)
        #expect(restored.videos(in: .saved).isEmpty)
    }

    /// 视频和导航按钮从顶部安全区开始，按钮以外的区域允许触摸穿透。
    @Test func inlinePlayerStartsAtSafeAreaTop() async throws {
        let controller = VideoPlayerViewController(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil))
        let navigation = UINavigationController(rootViewController: UIViewController())
        let window = try makeVisibleTestWindow(rootViewController: navigation)
        defer { controller.resignActiveTab(); window.isHidden = true }
        navigation.pushViewController(controller, animated: false)
        window.layoutIfNeeded()
        let player = try #require(controller.view.allSubviews(of: QuickLayoutViewControllerRepresentable.self).first)
        let details = try #require(controller.view.allSubviews(of: VideoDetailView.self).first)
        let sections = try #require(details.allSubviews(of: UISegmentedControl.self).first)
        try #require(await waitForCondition {
            window.layoutIfNeeded()
            return player.bounds.height > 0 && sections.bounds.width > 0
        })
        let picture = player.convert(player.bounds, to: window)
        let target = sections.convert(sections.bounds, to: window)
        let overlay = try #require(controller.view.allSubviews(of: VideoPlayerNavigationView.self).first)
        #expect(navigation.isNavigationBarHidden)
        let safeFrame = overlay.convert(overlay.safeAreaLayoutGuide.layoutFrame, to: window)
        let buttons = overlay.allSubviews(of: UIButton.self)
        #expect(buttons.count == 2)
        for button in buttons {
            let frame = button.convert(button.bounds, to: window)
            #expect(abs(frame.minY - picture.minY) <= 0.5)
            #expect(frame.minX >= safeFrame.minX + 28 - 0.5)
            #expect(frame.maxX <= safeFrame.maxX - 28 + 0.5)
            #expect(picture.contains(frame) && !frame.intersects(target))
            #expect(button.bounds.size == CGSize(width: 44, height: 44))
        }
        #expect(overlay.hitTest(CGPoint(x: overlay.bounds.midX, y: overlay.bounds.midY), with: nil) == nil)
        #expect(abs(picture.minY - window.safeAreaLayoutGuide.layoutFrame.minY) <= 1)
        #expect(!picture.intersects(target))
        #expect(window.safeAreaLayoutGuide.layoutFrame.contains(target))
    }

    @Test func pictureInPictureRestoresThePlayingItemAfterLeavingThePage() async throws {
        let tabs = AppTabBarController()
        let window = try makeVisibleTestWindow(rootViewController: tabs)
        defer { window.isHidden = true }
        tabs.select(.video)
        let navigation = try #require(tabs.selectedViewController as? UINavigationController)
        let detail = VideoPlayerViewController(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil))
        navigation.pushViewController(detail, animated: false)
        window.layoutIfNeeded()
        let screen = try #require(detail.children.compactMap { $0 as? AVPlayerViewController }.first)
        let player = try #require(screen.player)
        defer { player.pause() }
        try #require(await waitForCondition { player.timeControlStatus == .playing })
        let item = try #require(player.currentItem)
        #expect(screen.delegate === detail)
        #expect(screen.allowsPictureInPicturePlayback && screen.canStartPictureInPictureAutomaticallyFromInline)
        #expect((Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("audio") == true)
        detail.playerViewControllerWillStartPictureInPicture(screen)
        navigation.popViewController(animated: false)
        tabs.select(.examples)
        #expect(player.rate > 0)
        var restored = false
        detail.playerViewController(screen, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler: { restored = $0 })
        #expect(restored && tabs.selectedFeature == .video && navigation.topViewController === detail)
        #expect(player.currentItem === item)
        detail.playerViewControllerDidStopPictureInPicture(screen)
        tabs.select(.examples)
        #expect(player.rate == 0)
    }

    /// 在真正的 AVPlayer 时间线上播放、定位、暂停、再打开影片，验证续播检查点。
    @Test func localPlaybackSeeksAndResumes() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = VideoLibraryStore(defaults: defaults)
        let film = VideoItem.titles[0]
        let model = VideoPlayerViewModel(video: film, library: library)
        model.play(film)
        defer { model.pause() }
        try #require(await waitForCondition { model.player.currentItem?.status == .readyToPlay && model.time > 0 })
        model.seek(12)
        try #require(await waitForCondition { model.time >= 12 })
        model.pause()
        #expect(abs(library.position(film) - 12) < 2)
        model.play(VideoItem.titles[1])
        model.play(film)
        try #require(await waitForCondition { model.time >= 12 && model.playing })
        #expect(library.videos(in: .history).first == film)
    }

    /// 使用局部窗口尺寸模拟 iPad 窄窗和 Duo 分隔带；同一设备可以往返经过多个分支。
    @Test func adaptiveWindowAndHingeGeometry() {
        let phone = CGSize(width: 375, height: 690)
        let compact = CGSize(width: 420, height: 500)
        let large = CGSize(width: 850, height: 630)
        #expect(VideoPlayerLayoutMode.resolve(size: phone, divisions: []) == .vertical(playerHeight: phone.width * 9 / 16, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: compact, divisions: []) == .vertical(playerHeight: compact.width * 9 / 16, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: CGSize(width: 760, height: 320), divisions: []) == .horizontal(playerWidth: 760 * 0.56, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: large, divisions: []) == .horizontal(playerWidth: large.width * 0.56, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: large, divisions: [CGRect(x: 418, y: -50, width: 12, height: 750)]) == .horizontal(playerWidth: 418, spacing: 12))
        #expect(VideoPlayerLayoutMode.resolve(size: large, divisions: [CGRect(x: -10, y: 290, width: 900, height: 14)]) == .vertical(playerHeight: 290, spacing: 14))
        #expect(VideoPlayerLayoutMode.resolve(size: phone, divisions: [CGRect(x: -12, y: 0, width: 12, height: 690)]) == .vertical(playerHeight: phone.width * 9 / 16, spacing: 0))
        #expect(VideoCollectionView.columns(width: 365, accessibility: false) == 2)
        #expect(VideoCollectionView.columns(width: 508, accessibility: false) == 3)
        #expect(VideoCollectionView.columns(width: 705, accessibility: false) == 4)
        #expect(VideoCollectionView.columns(width: 365, accessibility: true) == 1)
    }
}

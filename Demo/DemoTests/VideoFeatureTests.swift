import AVKit
import QuickLayoutKit
import struct Demo.VideoItem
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
        controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 24, bottom: 0, right: 12)
        window.layoutIfNeeded()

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
            #expect(panel.visibleCollection === list)
            let frame = list.convert(list.bounds, to: panel)
            #expect(abs(frame.minX - panel.bounds.minX) < 1)
            #expect(abs(frame.maxX - panel.bounds.maxX) < 1)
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
        #expect(panel.visibleCollection === discussion)
        pager.setSelectedIndex(0, animated: false)
        panel.layoutIfNeeded()
        #expect(model.section == .overview)
        #expect(segments.selectedSegmentIndex == 0)
        #expect(overview.contentOffset.approximatelyEquals(overviewOffset))
        #expect(panel.visibleCollection === overview)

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

    @Test func detailUsesNavigationToolbarAndLastCardClearsIt() async throws {
        let tabs = AppTabBarController()
        let window = try makeVisibleTestWindow(rootViewController: tabs)
        defer { window.isHidden = true }
        tabs.select(.video)
        let section = try #require(tabs.sections[.video] as? MediaSection)
        try #require(await waitForCondition {
            section.list.topViewController is VideoLibraryViewController && section.list.viewIfLoaded?.window === window
        })
        let player = VideoDetailViewController(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil))
        player.hidesBottomBarWhenPushed = true
        section.open(player, animated: false)
        let navigation = try #require(player.navigationController)
        window.layoutIfNeeded()
        let panel = try #require(player.view.allSubviews(of: VideoDetailView.self).first)
        let list = try #require(panel.visibleCollection)
        let last = IndexPath(item: VideoItem.titles.count - 2, section: 1)
        try #require(await waitForCondition {
            window.layoutIfNeeded()
            return !navigation.isToolbarHidden && list.layoutAttributesForItem(at: last) != nil
        })
        let items = try #require(player.toolbarItems)
        #expect(items.compactMap(\.accessibilityIdentifier) == [
            "video.action.comment", "video.action.save", "video.action.export", "video.action.share"
        ])
        #expect(player.contentScrollView(for: .bottom) === list)
        let offset = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height
        list.setContentOffset(CGPoint(x: 0, y: max(0, offset)), animated: false)
        let attributes = try #require(list.layoutAttributesForItem(at: last))
        let safeBottom = player.view.safeAreaLayoutGuide.layoutFrame.maxY
        #expect(list.convert(attributes.frame, to: player.view).maxY <= safeBottom + 1)

        let segments = try #require(panel.allSubviews(of: UISegmentedControl.self).first)
        segments.selectedSegmentIndex = 1
        segments.sendActions(for: .valueChanged)
        let discussion = try #require(panel.visibleCollection)
        #expect(discussion !== list)
        #expect(player.contentScrollView(for: .bottom) === discussion)
        navigation.popViewController(animated: false)
        #expect(await waitForCondition { navigation.isToolbarHidden })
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

    @Test(arguments: [UISemanticContentAttribute.forceLeftToRight, .forceRightToLeft])
    func inlinePlayerNavigationMatchesSystemSideMargins(direction: UISemanticContentAttribute) throws {
        let overlay = VideoPlayerNavigationView()
        overlay.semanticContentAttribute = direction
        let controller = UIViewController()
        controller.view = overlay
        controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 32)
        let window = try makeVisibleTestWindow(rootViewController: controller)
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        let buttons = overlay.allSubviews(of: UIButton.self)
        let back = try #require(buttons.first { $0.accessibilityIdentifier == "video.action.back" })
        let language = try #require(buttons.first { $0.accessibilityIdentifier == "demo.language.menu" })
        let backFrame = back.convert(back.bounds, to: overlay)
        let languageFrame = language.convert(language.bounds, to: overlay)
        let safeFrame = overlay.safeAreaLayoutGuide.layoutFrame
        let buttonsFrame = backFrame.union(languageFrame)
        #expect(abs(buttonsFrame.minX - safeFrame.minX - 16) <= 0.5)
        #expect(abs(safeFrame.maxX - buttonsFrame.maxX - 16) <= 0.5)
        #expect((backFrame.midX < languageFrame.midX) == (direction == .forceLeftToRight))
    }

    /// 视频和导航按钮从顶部安全区开始，按钮以外的区域允许触摸穿透。
    @Test func inlinePlayerStartsAtSafeAreaTop() async throws {
        let controller = VideoDetailViewController(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil))
        let navigation = UINavigationController(rootViewController: UIViewController())
        let window = try makeVisibleTestWindow(rootViewController: navigation)
        defer { controller.resignActiveTab(); window.isHidden = true }
        navigation.pushViewController(controller, animated: false)
        window.layoutIfNeeded()
        let player = try #require(controller.screen.viewIfLoaded)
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
        let back = try #require(buttons.first { $0.accessibilityIdentifier == "video.action.back" })
        let pip = try #require(buttons.first { $0.accessibilityIdentifier == "playback.pip" })
        let language = try #require(buttons.first { $0.accessibilityIdentifier == "demo.language.menu" })
        #expect(player.allSubviews(of: UIButton.self).filter { $0.accessibilityIdentifier == "playback.pip" }.count == 1)
        let backFrame = back.convert(back.bounds, to: overlay)
        let pipFrame = pip.convert(pip.bounds, to: overlay)
        let languageFrame = language.convert(language.bounds, to: overlay)
        if overlay.effectiveUserInterfaceLayoutDirection == .rightToLeft {
            #expect(languageFrame.maxX + 8 <= pipFrame.minX + 0.5)
            #expect(pipFrame.maxX <= backFrame.minX)
        } else {
            #expect(backFrame.maxX <= pipFrame.minX)
            #expect(pipFrame.maxX + 8 <= languageFrame.minX + 0.5)
        }
        if !pip.isHidden {
            // 真机先显示画中画入口，媒体就绪后按钮才能响应点击。
            try #require(await waitForCondition { pip.isEnabled })
            #expect(overlay.hitTest(CGPoint(x: pipFrame.midX, y: pipFrame.midY), with: nil) === pip)
        }
        for button in buttons {
            let frame = button.convert(button.bounds, to: window)
            #expect(abs(frame.minY - picture.minY) <= 0.5)
            #expect(frame.minX >= safeFrame.minX + 16 - 0.5)
            #expect(frame.maxX <= safeFrame.maxX - 16 + 0.5)
            #expect(picture.contains(frame) && !frame.intersects(target))
            #expect(button.bounds.size == CGSize(width: 44, height: 44))
        }
        #expect(overlay.hitTest(CGPoint(x: overlay.bounds.midX, y: overlay.bounds.midY), with: nil) == nil)
        #expect(abs(picture.minY - window.safeAreaLayoutGuide.layoutFrame.minY) <= 1)
        #expect(!picture.intersects(target))
        #expect(window.safeAreaLayoutGuide.layoutFrame.contains(target))
    }

    @Test func inlineVideoAndControlsFitDetailSafeWidth() async throws {
        let tabs = AppTabBarController()
        let window = try makeVisibleTestWindow(rootViewController: tabs)
        let clip = try #require(VideoItem.titles.first { $0.id == "preview-video-05" })
        let detail = VideoDetailViewController(video: clip, library: VideoLibraryStore(defaults: nil))
        defer { detail.resignActiveTab(); window.isHidden = true }
        tabs.select(.video)
        let section = try #require(tabs.sections[.video] as? MediaSection)
        section.open(detail)
        window.layoutIfNeeded()
        let canvas = try #require(detail.view.allSubviews(of: UIView.self).first { $0.layer is AVPlayerLayer })
        let layer = try #require(canvas.layer as? AVPlayerLayer)
        try #require(await waitForCondition { layer.isReadyForDisplay && !layer.videoRect.isEmpty })
        detail.screen.session.pause()
        let buttons = detail.screen.view.allSubviews(of: UIButton.self)
        let play = try #require(buttons.first { $0.accessibilityIdentifier == "playback.play" })
        let expand = try #require(buttons.first { $0.accessibilityIdentifier == "playback.fullscreen" })
        let back = try #require(buttons.first { $0.accessibilityIdentifier == "video.action.back" })
        let language = try #require(buttons.first { $0.accessibilityIdentifier == "demo.language.menu" })
        let timeline = try #require(detail.screen.view.allSubviews(of: UIView.self).first { $0.accessibilityIdentifier == "playback.progress" })

        // 第二轮改变同一详情页的非对称边距，也覆盖初始横向安全区为零的设备。
        for inset in [UIEdgeInsets.zero, UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 32)] {
            detail.additionalSafeAreaInsets = inset
            try #require(await waitForCondition {
                window.layoutIfNeeded()
                let safe = detail.view.safeAreaLayoutGuide.layoutFrame
                let frame = canvas.convert(canvas.bounds, to: detail.view)
                return abs(frame.minX - safe.minX) < 1 && abs(frame.maxX - safe.maxX) < 1
            })
            let frame = canvas.convert(canvas.bounds, to: window)
            let picture = canvas.convert(layer.videoRect, to: window)
            let expected = AVMakeRect(aspectRatio: try #require(layer.player?.currentItem?.presentationSize), insideRect: frame)
            #expect(abs(picture.width - expected.width) < 1 && abs(picture.height - expected.height) < 1)
            #expect(abs(picture.midX - frame.midX) < 1 && abs(picture.midY - frame.midY) < 1)
            for control in [play, timeline, expand, back, language] {
                let rect = control.convert(control.bounds, to: window)
                #expect(!rect.isEmpty && frame.insetBy(dx: -1, dy: -1).contains(rect))
            }
            let progress = timeline.convert(timeline.bounds, to: window)
            let playFrame = play.convert(play.bounds, to: window)
            #expect(abs(expand.convert(expand.bounds, to: window).midY - playFrame.midY) < 1)
            #expect(abs(progress.midY - playFrame.midY) < 1 || abs(progress.maxY - playFrame.minY) < 1)
            #expect(abs(back.convert(back.bounds, to: window).midY - language.convert(language.bounds, to: window).midY) < 1)
        }
    }

    @Test func pictureInPictureRestoresThePlayingItemAfterLeavingThePage() async throws {
        let tabs = AppTabBarController()
        let window = try makeVisibleTestWindow(rootViewController: tabs)
        defer { window.isHidden = true }
        tabs.select(.video)
        let section = try #require(tabs.sections[.video] as? MediaSection)
        let detail = VideoDetailViewController(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil))
        section.open(detail, animated: false)
        let navigation = try #require(detail.navigationController)
        window.layoutIfNeeded()
        let screen = detail.screen
        let players = detail.view.allSubviews(of: UIView.self).compactMap { ($0.layer as? AVPlayerLayer)?.player }
        let player = try #require(players.first)
        defer { player.pause() }
        try #require(await waitForCondition { player.timeControlStatus == .playing })
        let item = try #require(player.currentItem)
        #expect(screen.pictureInPictureDelegate === detail)
        #expect(screen.allowsPictureInPicturePlayback)
        #expect((Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("audio") == true)
        let scene = try #require(window.windowScene)
        detail.videoPlayerWillStartPictureInPicture(screen)
        navigation.popViewController(animated: false)
        tabs.select(.examples)
        #expect(player.rate > 0)
        let restored = await detail.videoPlayer(screen, restoreHostForPictureInPictureStopIn: scene)
        #expect(restored)
        #expect(tabs.selectedFeature == .video)
        #expect(detail.navigationController?.topViewController === detail)
        #expect(player.currentItem === item)
        detail.videoPlayerDidStopPictureInPicture(screen)
        tabs.select(.examples)
        #expect(player.rate == 0)
    }

    /// 从控件入口驱动真实媒体；暂停拖动、重播和换片共用同一播放器。
    @Test func customPlaybackControlsDriveTheCurrentItem() async throws {
        let url = try #require(VideoItem.titles[0].url)
        let session = VideoPlayerSession()
        let screen = VideoPlayerViewController(session: session)
        let host = UIViewController()
        screen.setInlineContainer(host.view, in: host)
        session.load(.init(id: "first", url: url), autoplay: false)
        defer { session.pause() }
        screen.localizationLocale = Locale(identifier: "zh-Hans")
        let window = try makeVisibleTestWindow(rootViewController: host)
        defer { window.isHidden = true }
        let players = host.view.allSubviews(of: UIView.self).compactMap { ($0.layer as? AVPlayerLayer)?.player }
        let player = try #require(players.first)
        let play = try #require(host.view.allSubviews(of: UIButton.self).first { $0.accessibilityIdentifier == "playback.play" })
        let slider = try #require(host.view.allSubviews(of: QuickLayoutSlider.self).first)
        // 首次启动模拟器时，AVFoundation 准备本地媒体和可定位区间可能超过两秒。
        try #require(await waitForCondition(attempts: 800) { play.isEnabled && slider.isEnabled })
        let duration = try #require(player.currentItem?.duration.seconds)
        session.preferredRate = 1.5
        #expect(player.rate == 0)
        slider.trackConfiguration = .init(allowsTickValuesOnly: false, ticks: [
            .init(position: 0, title: "Intro"), .init(position: 0.3, title: "Scene"), .init(position: 0.8, title: "Credits")
        ])
        slider.sendActions(for: .editingDidBegin)
        slider.value = 0.4
        slider.sendActions(for: .valueChanged)
        let thumbnail = try #require(host.view.allSubviews(of: UIImageView.self).first {
            $0.accessibilityIdentifier == "playback.scrubThumbnail"
        })
        try #require(await waitForCondition(attempts: 800) { thumbnail.image != nil && !thumbnail.isHidden })
        let chapter = try #require(thumbnail.superview?.allSubviews(of: UILabel.self).first { $0.text == "Scene" })
        #expect(chapter.superview?.isHidden == false)
        #expect(thumbnail.superview?.isHidden == false)
        #expect(player.currentTime().seconds < 1)
        slider.sendActions(for: .editingDidEnd)
        #expect(thumbnail.image == nil && thumbnail.superview?.isHidden == true)
        try #require(await waitForCondition { abs(player.currentTime().seconds - duration * 0.4) < 0.2 })
        #expect(player.rate == 0)
        slider.accessibilityIncrement()
        try #require(await waitForCondition { abs(player.currentTime().seconds - duration * 0.4 - 10) < 0.2 })
        #expect(player.rate == 0)
        play.sendActions(for: .touchUpInside)
        try #require(await waitForCondition { player.rate == 1.5 && player.timeControlStatus == .playing })
        slider.sendActions(for: .editingDidBegin)
        slider.value = 0.998
        slider.sendActions(for: .editingDidEnd)
        try #require(await waitForCondition { player.timeControlStatus == .paused && player.currentTime().seconds > duration - 0.2 })
        try #require(await waitForCondition { play.accessibilityLabel == "重新播放" })
        play.sendActions(for: .touchUpInside)
        try #require(await waitForCondition { player.rate == 1.5 && player.currentTime().seconds < 2 })
        play.sendActions(for: .touchUpInside)
        #expect(player.rate == 0)
        slider.sendActions(for: .editingDidBegin)
        slider.value = 0.9
        session.load(.init(id: "next", url: try #require(VideoItem.titles[1].url)), autoplay: false)
        try #require(await waitForCondition { player.currentItem?.status == .readyToPlay && slider.value < 0.01 })
        slider.sendActions(for: .editingDidEnd)
        #expect(player.currentTime().seconds < 1)
        #expect(session.preferredRate == 1.5)
    }

    /// 停留在暂停或拖动状态时控件保持可见，继续播放后重新计算隐藏时间。
    @Test func playbackControlsWaitForAnIdlePlayingInterval() async throws {
        let session = VideoPlayerSession()
        let screen = VideoPlayerViewController(session: session)
        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host)
        defer { window.isHidden = true }
        screen.setInlineContainer(host.view, in: host)
        session.load(.init(id: "idle", url: try #require(VideoItem.titles[0].url)), autoplay: false)
        let slider = try #require(host.view.allSubviews(of: QuickLayoutSlider.self).first)
        let controls = try #require(slider.superview)
        try #require(await waitForCondition { slider.isEnabled })
        session.play()
        try #require(await waitForCondition { session.state.effectiveRate > 0 })
        slider.sendActions(for: .editingDidBegin)
        try await Task.sleep(for: .milliseconds(3200))
        #expect(!controls.isHidden)
        slider.sendActions(for: .touchCancel)
        try #require(await waitForCondition(attempts: 450) { controls.isHidden })
        session.pause()
        try #require(await waitForCondition { !controls.isHidden })
    }

    /// 在真实窗口中进出全屏，检查同一显示图层和暂停的时间线回到内嵌位置。
    @Test func customFullscreenReturnsTheOriginalLayerAndPlaybackState() async throws {
        let detail = VideoDetailViewController(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil))
        let window = try makeVisibleTestWindow(rootViewController: UINavigationController(rootViewController: detail))
        defer { window.isHidden = true }
        let screen = detail.screen
        let layer = try #require(detail.view.allSubviews(of: UIView.self).map(\.layer).compactMap { $0 as? AVPlayerLayer }.first)
        let player = try #require(layer.player)
        try #require(await waitForCondition { player.timeControlStatus == .playing })
        let item = try #require(player.currentItem)
        screen.session.pause()
        screen.session.preferredRate = 2
        let position = player.currentTime()
        try await screen.enterFullscreen(animated: false)
        #expect(screen.displayMode == .fullscreen)
        #expect((layer.delegate as? UIView)?.isDescendant(of: detail.view) == false)
        try await screen.exitFullscreen(animated: false)
        #expect(screen.displayMode == .inline)
        #expect((layer.delegate as? UIView)?.isDescendant(of: detail.view) == true)
        #expect(layer.player === player && player.currentItem === item)
        #expect(player.currentTime() == position && player.rate == 0)
        #expect(screen.session.preferredRate == 2)
    }

    @Test func animatedFullscreenKeepsTheLayerInWindowWhenReversed() async throws {
        let screen = VideoPlayerViewController(session: VideoPlayerSession())
        let parent = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: parent)
        defer { window.isHidden = true }
        let slot = UIView(frame: CGRect(x: 12, y: 90, width: 250, height: 142))
        parent.view.addSubview(slot)
        screen.setInlineContainer(slot, in: parent)
        let canvas = try #require(slot.allSubviews(of: UIView.self).first { $0.layer is AVPlayerLayer })
        let entering = Task { try await screen.enterFullscreen() }
        try #require(await waitForCondition { screen.displayMode == .enteringFullscreen })
        #expect(canvas.window === window)
        try await screen.exitFullscreen()
        await #expect(throws: CancellationError.self) { try await entering.value }
        #expect(canvas.window === window && canvas.isDescendant(of: slot))
        #expect(canvas.bounds.size == slot.bounds.size)
    }

    /// 动态拼接随 Demo 分发的短片，覆盖真实媒体的 01:30 → 01:10 暂停往返。
    @Test func pausedTimelineReturnsToInlineAtSeventySeconds() async throws {
        let source = AVURLAsset(url: try #require(VideoItem.titles[0].url))
        let composition = AVMutableComposition()
        let length = try await source.load(.duration)
        try #require(length.isNumeric && length > .zero)
        while composition.duration.seconds < 95 {
            try await composition.insertTimeRange(.init(start: .zero, duration: length), of: source, at: composition.duration)
        }
        let export = try #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: file) }
        export.outputURL = file
        export.outputFileType = .mov
        await withCheckedContinuation { done in export.exportAsynchronously { done.resume() } }
        try #require(export.status == .completed)

        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host)
        defer { window.isHidden = true }
        let session = VideoPlayerSession()
        let player = VideoPlayerViewController(session: session)
        player.setInlineContainer(host.view, in: host)
        session.preferredRate = 1.5
        session.load(.init(id: "timeline", url: file), startAt: CMTime(seconds: 90, preferredTimescale: 600), autoplay: false)
        let layers = player.view.allSubviews(of: UIView.self).compactMap { $0.layer as? AVPlayerLayer }
        let layer = try #require(layers.first)
        let transport = try #require(layer.player)
        try #require(await waitForCondition(attempts: 800) {
            if case .paused = session.state.playbackState { return abs(transport.currentTime().seconds - 90) < 0.1 }
            return false
        })
        let original = try #require(transport.currentItem)
        try await player.enterFullscreen(animated: false)
        let slider = try #require(window.allSubviews(of: QuickLayoutSlider.self).first)
        slider.sendActions(for: .editingDidBegin)
        slider.value = Float(70 / original.duration.seconds)
        slider.sendActions(for: .editingDidEnd)
        try #require(await waitForCondition { abs(transport.currentTime().seconds - 70) < 0.1 })
        try await player.exitFullscreen(animated: false)
        #expect(session.state.intent == .pause && transport.rate == 0 && session.preferredRate == 1.5)
        #expect(transport.currentItem === original && layer.player === transport)
        #expect((layer.delegate as? UIView)?.isDescendant(of: player.view) == true)
        #expect(abs(transport.currentTime().seconds - 70) < 0.1)
    }

    /// 在第二个宿主接管内嵌栏后退出全屏，仍回到同一控制器的同一播放层。
    @Test func replacingInlineHostWhileFullscreenPreservesNativeContainment() async throws {
        let root = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: root)
        defer { window.isHidden = true }
        let first = UIViewController()
        let second = UIViewController()
        for (index, host) in [first, second].enumerated() {
            root.addChild(host)
            host.view.frame = CGRect(x: 0, y: 100 + index * 160, width: 280, height: 150)
            root.view.addSubview(host.view)
            host.didMove(toParent: root)
        }
        let player = VideoPlayerViewController(session: VideoPlayerSession())
        first.addChild(player)
        player.view.frame = first.view.bounds
        first.view.addSubview(player.view)
        player.didMove(toParent: first)
        let canvas = try #require(player.view.allSubviews(of: UIView.self).first { $0.layer is AVPlayerLayer })
        try await player.enterFullscreen(animated: false)
        player.setInlineContainer(second.view, in: second)
        #expect(player.displayMode == .fullscreen && player.parent === second)
        #expect(first.children.isEmpty && player.view.superview === second.view)
        #expect(canvas.window === window && !canvas.isDescendant(of: player.view))
        try await player.exitFullscreen(animated: false)
        #expect(canvas.isDescendant(of: player.view) && canvas.window === window)
        player.detach()
        #expect(second.children.isEmpty && player.parent == nil)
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
        try #require(await waitForCondition { model.session.state.effectiveRate > 0 && model.time > 0 })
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
        let splitInsets = EdgeInsets(top: 0, leading: 300, bottom: 0, trailing: 70)
        let split = VideoPlayerLayoutMode.resolve(size: large, divisions: [], safeAreaInsets: splitInsets)
        #expect(split == .init(playerHeight: 270, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: phone, divisions: []) == .init(playerHeight: phone.width * 9 / 16, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: compact, divisions: []) == .init(playerHeight: compact.width * 9 / 16, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: CGSize(width: 760, height: 320), divisions: []) == .init(playerHeight: 320 * 0.48, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: large, divisions: []) == .init(playerHeight: large.height * 0.48, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: large, divisions: [CGRect(x: 418, y: -50, width: 12, height: 750)]) == .init(playerHeight: large.height * 0.48, spacing: 0))
        #expect(VideoPlayerLayoutMode.resolve(size: large, divisions: [CGRect(x: -10, y: 290, width: 900, height: 14)]) == .init(playerHeight: 290, spacing: 14))
        #expect(VideoPlayerLayoutMode.resolve(size: phone, divisions: [CGRect(x: -12, y: 0, width: 12, height: 690)]) == .init(playerHeight: phone.width * 9 / 16, spacing: 0))
        #expect(VideoCollectionView.columns(width: 365, accessibility: false) == 2)
        #expect(VideoCollectionView.columns(width: 508, accessibility: false) == 3)
        #expect(VideoCollectionView.columns(width: 705, accessibility: false) == 4)
        #expect(VideoCollectionView.columns(width: 365, accessibility: true) == 1)
    }
}

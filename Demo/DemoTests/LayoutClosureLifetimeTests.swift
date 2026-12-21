import Testing
import UIKit
import QuickLayout
import QuickLayoutKit
@testable import Demo

@MainActor
@Suite(.serialized)
struct LayoutClosureLifetimeTests {
    @MainActor
    private final class LayoutOwner {
        let scrollView = QuickLayoutScrollView()
        let icon = UIView()
        let title = UILabel()
        let compactTitle = UILabel()
        let footer = UILabel()

        func makeLayout() -> Layout {
            ScrollView(scrollView) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        icon
                        title
                    }
                    compactTitle
                }
                .safeAreaInset(edge: .bottom) { footer }
            }
        }
    }

    @Test func synchronousBuildersAllowImplicitSelfWithoutRetainingOwner() throws {
        weak var owner: LayoutOwner?
        let scrollView = autoreleasepool {
            let page = LayoutOwner()
            owner = page
            _ = page.makeLayout()
            return page.scrollView
        }
        try #require(owner == nil)
        verifyDetachedLayouts([scrollView])
    }

    @Test func geometryReaderPagesReleaseAfterLayout() throws {
        func checkRelease(_ makePage: () -> QuickLayoutHostingController) {
            weak var owner: UIViewController?
            let (name, cachedLayout) = autoreleasepool {
                let page = makePage()
                owner = page
                page.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
                page.view.setNeedsLayout()
                page.view.layoutIfNeeded()
                #expect(!page.view.subviews.isEmpty)
                return (String(describing: type(of: page)), page.body)
            }
            // 模拟容器缓存整个布局，确保 Reader 的内容闭包不会反向持有页面。
            withExtendedLifetime(cachedLayout) {
                #expect(owner == nil, "\(name) should release even while its layout is cached")
            }
        }

        checkRelease { GeometryViewController() }
        checkRelease { DirectionalGridViewController() }
        checkRelease { ContainerRelativeSizeViewController() }
        checkRelease { FrameLabViewController() }
        checkRelease { BoardingPassViewController() }
        let photo = try #require(JournalPhoto.collection.first)
        checkRelease { TrailPlaceController(photo: photo) }
        if #available(iOS 26.0, *) {
            checkRelease { LiquidGlassAlbumController() }
        }
        checkRelease { VideoDetailViewController(video: VideoItem.titles[0], library: VideoLibraryStore(defaults: nil)) }
    }

    @Test func adaptiveGridReleasesAfterGeometryDelivery() {
        weak var owner: GeometryAdaptiveGridView?
        autoreleasepool {
            let grid = GeometryAdaptiveGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 360))
            owner = grid
            grid.setNeedsLayout()
            grid.layoutIfNeeded()
            #expect(grid.metrics != nil)
        }
        #expect(owner == nil)
    }

    @Test func waterfallProvidersDoNotRetainController() async {
        weak var owner: ContentConfigurationWaterfallViewController?
        let layout = autoreleasepool {
            let page = ContentConfigurationWaterfallViewController()
            owner = page
            page.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            page.view.layoutIfNeeded()
            #expect(page.waterfallLayout.itemMetadataProvider != nil)
            return page.waterfallLayout
        }
        let released = await waitForCondition { owner == nil }
        withExtendedLifetime(layout) { #expect(released) }
    }

    @available(iOS 26.0, *)
    @Test func dividedAlbumReleasesControllerWithCachedPaneLayouts() {
        weak var owner: LiquidGlassAlbumController?
        autoreleasepool {
            let page = LiquidGlassAlbumController()
            owner = page
            // 不依赖设备提供分隔带，直接挂载相册的分屏分支。
            let container = QuickLayoutView { [weak page] in
                if let page { page.dividedPage }
            }
            page.view.addSubview(container)
            container.frame = CGRect(x: 0, y: 0, width: 760, height: 600)
            container.setNeedsLayout()
            container.layoutIfNeeded()
            #expect(!container.subviews.isEmpty)
        }
        #expect(owner == nil)
    }

    @Test func composerContainersOutliveOwnerWithoutRetainingIt() throws {
        guard #available(iOS 26.0, *) else { return }
        weak var owner: ComposerView?
        let containers: [UIView] = autoreleasepool {
            let composer = ComposerView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
            owner = composer
            let views: [UIView] = [
                composer.attachmentGlassView, composer.editorContainer,
                composer.textActionContainer, composer.inputGlassView,
                composer.recordingGlassView, composer.previewGlassView,
                composer.audioCancelGlassView, composer.previewDurationContainer,
            ]
            for view in views {
                _ = view.sizeThatFits(CGSize(width: 390, height: 200))
                view.removeFromSuperview()
            }
            return views
        }
        try #require(owner == nil)
        verifyDetachedLayouts(containers)
    }

    @Test func previewGlassCanLayoutAfterControlsDeallocation() throws {
        guard #available(iOS 26.0, *) else { return }
        weak var owner: AttachmentPreviewControlsView?
        let glass: QuickLayoutVisualEffectView = try autoreleasepool {
            let controls = AttachmentPreviewControlsView(items: [], selectedIndex: 0)
            owner = controls
            controls.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            controls.layoutIfNeeded()
            let glass = try #require(controls.allSubviews(of: QuickLayoutVisualEffectView.self).first)
            glass.removeFromSuperview()
            return glass
        }
        try #require(owner == nil)
        verifyDetachedLayouts([glass])
    }

    @Test func deferredRepresentableCanLoadAfterControllerDeallocation() throws {
        weak var owner: ViewControllerRepresentableViewController?
        let deferred = autoreleasepool {
            let controller = ViewControllerRepresentableViewController()
            owner = controller
            return controller.makeLazyChild(name: "Detached")
        }
        #expect(!deferred.isLoaded)
        try #require(owner == nil)
        let host = deferred.loadIfNeeded()
        #expect(deferred.isLoaded)
        verifyDetachedLayouts([host])
    }

    private func verifyDetachedLayouts(_ views: [UIView]) {
        for view in views {
            for width in [320.0, 720.0] {
                let size = view.sizeThatFits(CGSize(width: width, height: .infinity))
                #expect(size.width.isFinite)
                #expect(size.height.isFinite)
                view.frame = CGRect(x: 0, y: 0, width: width, height: 200)
                view.setNeedsLayout()
                view.layoutIfNeeded()
            }
        }
    }
}

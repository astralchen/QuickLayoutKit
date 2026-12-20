import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct ViewControllerInvalidatingTests {
    private final class RootView: UIView {
        var layoutRequests = 0
        var sizeRequests = 0

        override func invalidateIntrinsicContentSize() {
            sizeRequests += 1
            super.invalidateIntrinsicContentSize()
        }

        override func setNeedsLayout() {
            layoutRequests += 1
            super.setNeedsLayout()
        }
    }

    private final class Host: QuickLayoutHostingController {
        @Invalidating(.contentSize) var isExpanded = false
        @Invalidating var isTrailing = false
        private let content = UIView()

        override var body: Layout {
            content.resizable().frame(width: 100, height: isExpanded ? 80 : 40)
        }
    }

    private final class Controller: UIViewController {
        @Invalidating(.layout) var spacing = 8
        var requests: [String] = []
        @Invalidating(.init { $0.requests.append("first") }, .init { $0.requests.append("second") })
        var count = 0
    }

    @Test func contentSizeRequestsMeasurementOnlyWhenLoadedAndChanged() {
        let host = Host()
        host.isExpanded = true
        #expect(!host.isViewLoaded)

        let root = RootView()
        host.view = root
        let sizes = root.sizeRequests
        let layouts = root.layoutRequests
        host.isExpanded = true
        #expect(root.sizeRequests == sizes)
        #expect(root.layoutRequests == layouts)
        host.isExpanded = false
        #expect(root.sizeRequests == sizes + 1)
        #expect(root.layoutRequests > layouts)
    }

    @Test func contentSizePublishesPreferredSizeWithoutAVisibleLayoutPass() async {
        let host = Host()
        host.sizingOptions = [.preferredContentSize]
        host.loadViewIfNeeded()
        #expect(host.preferredContentSize.height == 40)
        host.isExpanded = true
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(host.preferredContentSize.height == 80)
    }

    @Test func controllerStrategiesReceiveTheOwnerEvenBeforeViewLoading() {
        let controller = Controller()
        controller.count = 1
        controller.count = 1
        #expect(controller.requests == ["first", "second"])
        #expect(!controller.isViewLoaded)
    }

    @Test func layoutTargetsOnlyTheLoadedRootOfAnyController() {
        let controller = Controller()
        controller.spacing = 24
        #expect(!controller.isViewLoaded)

        let root = RootView()
        controller.view = root
        let initial = root.layoutRequests
        let sizes = root.sizeRequests
        controller.spacing = 24
        #expect(root.layoutRequests == initial)
        controller.spacing = 40
        #expect(root.layoutRequests == initial + 1)
        #expect(root.sizeRequests == sizes)
    }

    @Test func hostingControllerDefaultsToLayoutOnly() {
        let host = Host()
        let root = RootView()
        host.view = root
        let initial = root.layoutRequests
        let sizes = root.sizeRequests
        host.isTrailing = true
        #expect(root.layoutRequests == initial + 1)
        #expect(root.sizeRequests == sizes)
    }

    @Test func representableOnlyForwardsLayoutToLoadedChild() {
        let child = UIViewController()
        let container = QuickLayoutViewControllerRepresentable(child)
        container.setNeedsLayout()
        #expect(!child.isViewLoaded)

        let root = RootView()
        child.view = root
        let initial = root.layoutRequests
        container.setNeedsLayout()
        #expect(root.layoutRequests == initial + 1)
    }

    @Test func buttonNotifiesParentWhenItsSizeChanges() {
        let parent = RootView()
        let button = QuickLayoutButton(frame: .zero)
        parent.addSubview(button)
        let initial = parent.layoutRequests
        button.setNeedsLayout()
        #expect(parent.layoutRequests == initial)
        button.invalidateIntrinsicContentSize()
        #expect(parent.layoutRequests > initial)
    }
}

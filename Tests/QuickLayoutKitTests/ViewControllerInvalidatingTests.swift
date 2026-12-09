import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct ViewControllerInvalidatingTests {
    private final class RootView: UIView {
        var layoutRequests = 0

        override func setNeedsLayout() {
            layoutRequests += 1
            super.setNeedsLayout()
        }
    }

    private final class Host: QuickLayoutHostingController {
        @Invalidating(.quickLayout) var spacing = 8
        @Invalidating var isExpanded = false
    }

    private final class Controller: UIViewController {
        var requests: [String] = []
        @Invalidating(.init { $0.requests.append("first") }, .init { $0.requests.append("second") })
        var count = 0
    }

    private final class SizingHost: QuickLayoutHostingController {
        @Invalidating(.contentSize) var isExpanded = false
        var updates = 0

        override func setNeedsQuickLayout() {
            updates += 1
            super.setNeedsQuickLayout()
        }
    }

    @Test func contentSizeRequestsMeasurementOnlyWhenLoadedAndChanged() {
        let host = SizingHost()
        host.isExpanded = true
        #expect(host.isExpanded)
        #expect(!host.isViewLoaded)
        #expect(host.updates == 0)

        host.loadViewIfNeeded()
        let initial = host.updates
        host.isExpanded = true
        #expect(host.updates == initial)
        host.isExpanded = false
        #expect(host.updates == initial + 1)
    }

    @Test func controllerStrategiesReceiveTheOwnerEvenBeforeViewLoading() {
        let controller = Controller()
        controller.count = 1
        controller.count = 1
        #expect(controller.requests == ["first", "second"])
        #expect(!controller.isViewLoaded)
    }

    @Test func quickLayoutTargetsOnlyTheLoadedRoot() {
        let host = Host()
        host.spacing = 24
        #expect(host.spacing == 24)
        #expect(!host.isViewLoaded)

        let root = RootView()
        host.view = root
        let initial = root.layoutRequests
        host.spacing = 24
        #expect(root.layoutRequests == initial)
        host.spacing = 40
        #expect(root.layoutRequests == initial + 1)
        host.isExpanded = true
        #expect(root.layoutRequests == initial + 2)
    }
}

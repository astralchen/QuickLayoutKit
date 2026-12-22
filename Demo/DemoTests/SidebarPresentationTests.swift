@testable import Demo
import QuickLayoutKit
import Testing
import UIKit
import UIKit.UIGestureRecognizerSubclass

@MainActor
@Suite(.serialized)
struct SidebarPresentationTests {
    @Test(arguments: [true, false])
    func cancelledDragReturnsSmoothlyToItsStartingPosition(opening: Bool) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        let content = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        window.layoutIfNeeded()
        host.view.semanticContentAttribute = .forceLeftToRight

        let interaction = host.installSidebarPresentationInteraction(makeViewController: { content }) {
            $0.detent = .absolute(160)
            $0.presentingViewSpacing = 0
        }
        let target: NSObject
        if opening {
            target = interaction
        } else {
            await withCheckedContinuation { continuation in
                interaction.present(animated: false) { continuation.resume() }
            }
            target = try #require(content.sidebarPresentationController)
        }

        let pan = SidebarTestPan()
        host.view.addGestureRecognizer(pan)
        func send(_ state: UIGestureRecognizer.State, distance: CGFloat) {
            pan.state = state
            pan.distance = distance
            _ = target.perform(NSSelectorFromString("drag:"), with: pan)
        }

        func visibleOffset() -> CGFloat {
            (host.view.layer.presentation()?.affineTransform() ?? host.view.transform).tx
        }

        let start = host.view.transform.tx
        let distance: CGFloat = opening ? 32 : -32
        send(.began, distance: 0)
        try await Task.sleep(for: .milliseconds(50))
        send(.changed, distance: distance)
        try await Task.sleep(for: .milliseconds(50))
        #expect(abs(visibleOffset() - (start + distance)) < 2)

        send(.ended, distance: distance)
        let minimumVisibleDuration: Duration = UIAccessibility.isReduceMotionEnabled ? .milliseconds(80) : .milliseconds(130)
        let clock = ContinuousClock()
        let released = clock.now
        var samples: [(time: Duration, offset: CGFloat)] = []
        for _ in 0..<25 {
            try await Task.sleep(for: .milliseconds(16))
            samples.append((released.duration(to: clock.now), abs(visibleOffset() - start)))
        }
        #expect(samples.contains { $0.time >= minimumVisibleDuration && $0.offset > 1 && $0.offset < abs(distance) - 2 })
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $1.offset <= $0.offset + 1 })
        #expect(abs(visibleOffset() - start) < 1)

        if opening {
            #expect(host.presentedViewController == nil)
        } else {
            #expect(host.presentedViewController === content)
            await withCheckedContinuation { continuation in
                content.dismiss(animated: false) { continuation.resume() }
            }
        }
    }

    @Test func workspaceSidebarShowsControlsWhilePresentationIsUnsettled() throws {
        let sidebar = WorkspaceThreadListViewController(threads: [], selectedID: "", onSelect: { _ in }, onCreate: {})
        sidebar.loadViewIfNeeded()
        sidebar.view.frame = CGRect(x: 0, y: 0, width: 310, height: 700)
        sidebar.view.layoutIfNeeded()
        let search = try #require(sidebar.view.subviews.compactMap { $0 as? UISearchBar }.first)
        let newThread = try #require(sidebar.view.subviews.first { $0.accessibilityIdentifier == "sidebar.new" })
        for control in [search, newThread] {
            #expect(control.alpha == 1)
            #expect(!control.isHidden)
            #expect(!control.isUserInteractionEnabled)
        }
    }

    @Test func cornerBackdropMatchesSidebarAndShadowOverlaysBoth() async throws {
        guard #available(iOS 17, *) else { return }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.overrideUserInterfaceStyle = .dark
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            previous?.makeKey()
        }
        window.layoutIfNeeded()
        let parent = try #require(host.view.superview)
        parent.traitOverrides.userInterfaceLevel = .base

        let content = UIViewController()
        content.view.backgroundColor = .secondarySystemBackground
        content.view.traitOverrides.userInterfaceLevel = .elevated
        await withCheckedContinuation { continuation in
            host.presentSidebar(content, animated: false, configure: {
                $0.presentingViewSpacing = 0
            }, completion: { continuation.resume() })
        }

        let hostIndex = try #require(parent.subviews.firstIndex(of: host.view))
        let cornerBackground = try #require(parent.subviews[..<hostIndex].last)
        let presentation = try #require(content.sidebarPresentationController)
        let container = try #require(presentation.containerView)
        let panel = try #require(presentation.presentedView)
        let panelIndex = try #require(container.subviews.firstIndex(of: panel))
        let shadow = try #require(container.subviews.dropFirst(panelIndex + 1).first { $0.layer.mask is CAShapeLayer })
        #expect(abs(shadow.alpha - 0.13) < 0.001)
        #expect(!shadow.isUserInteractionEnabled)
        #expect(!shadow.frame.intersection(panel.frame).isEmpty)
        let color = UIColor.secondarySystemBackground
        let sidebarColor = color.resolvedColor(with: content.view.traitCollection)
        let baseColor = color.resolvedColor(with: cornerBackground.traitCollection)
        #expect(sidebarColor != baseColor)
        #expect(cornerBackground.backgroundColor?.resolvedColor(with: cornerBackground.traitCollection) == sidebarColor)

        content.view.traitOverrides.userInterfaceLevel = .base
        content.view.layoutIfNeeded()
        let updatedColor = color.resolvedColor(with: content.view.traitCollection)
        #expect(updatedColor == baseColor)
        #expect(cornerBackground.backgroundColor?.resolvedColor(with: cornerBackground.traitCollection) == updatedColor)

        await withCheckedContinuation { continuation in
            content.dismiss(animated: false) { continuation.resume() }
        }
        #expect(cornerBackground.superview == nil)
        #expect(shadow.superview == nil)
    }

    @Test func movesTheWholeTabHostAndRestoresItsState() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let source = UIViewController()
        let navigation = UINavigationController(rootViewController: source)
        let tabs = UITabBarController()
        tabs.viewControllers = [navigation]
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        window.layoutIfNeeded()
        source.view.semanticContentAttribute = .forceLeftToRight

        let originalTransform = tabs.view.transform
        tabs.view.layer.cornerRadius = 5
        tabs.view.clipsToBounds = false
        let content = UIViewController()
        content.preferredContentSize = CGSize(width: 200, height: 0)
        let originalMask = UIView()
        originalMask.backgroundColor = .black
        content.view.mask = originalMask
        let spacing: CGFloat = 8

        await withCheckedContinuation { continuation in
            source.presentSidebar(content, from: .leading, animated: false, configure: {
                $0.minimumPeekWidth = 56
                $0.presentingViewSpacing = spacing
                $0.presentingViewCornerRadius = 24
                $0.presentingViewDimmingTarget = source.view
            }, completion: { continuation.resume() })
        }
        let controller = try #require(content.sidebarPresentationController)
        #expect(controller.edge == .leading)
        #expect(content.presentingViewController === tabs)
        #expect(controller.frameOfPresentedViewInContainerView.width == 200)
        #expect(content.view.bounds.width == 200)
        #expect(tabs.view.transform.tx == originalTransform.tx + 200 + spacing)
        #expect(tabs.view.layer.cornerRadius == 24)
        #expect(tabs.view.accessibilityElementsHidden)
        let dimmingView = try #require(source.view.subviews.last)
        #expect(abs(dimmingView.alpha - 0.55) < 0.001)
        #expect(dimmingView.frame == source.view.bounds)
        #expect(!dimmingView.isUserInteractionEnabled)

        let container = try #require(controller.containerView)
        controller.presentingViewSpacing = 20
        container.layoutIfNeeded()
        #expect(content.view.bounds.width == 200)
        #expect(tabs.view.transform.tx == originalTransform.tx + 220)
        controller.presentingViewSpacing = spacing
        // 保持同一个解析闭包，在主执行器上修改宽度，验证主动失效后会重新取值。
        @MainActor final class WidthRequest {
            var value: CGFloat = 180
        }
        let requestedWidth = WidthRequest()
        controller.detent = .custom { context in
            #expect(context.containerSize == container.bounds.size)
            #expect(context.safeAreaInsets == container.safeAreaInsets)
            #expect(context.preferredContentSize == content.preferredContentSize)
            #expect(context.edge == .leading)
            #expect(context.layoutDirection == .leftToRight)
            #expect(context.presentingViewSpacing == spacing)
            #expect(context.maximumDetentValue == container.bounds.width - 56 - spacing)
            return requestedWidth.value
        }
        container.layoutIfNeeded()
        #expect(tabs.view.transform.tx == originalTransform.tx + 180 + spacing)
        requestedWidth.value = 160
        controller.invalidateDetent()
        container.layoutIfNeeded()
        #expect(tabs.view.transform.tx == originalTransform.tx + 160 + spacing)
        controller.animateChanges { controller.detent = .fractional(0.5) }
        let proportionalWidth = (container.bounds.width - 56 - spacing) / 2
        #expect(controller.frameOfPresentedViewInContainerView.width == proportionalWidth)
        #expect(tabs.view.transform.tx == originalTransform.tx + proportionalWidth + spacing)
        controller.detent = .absolute(.infinity)
        container.layoutIfNeeded()
        #expect(controller.frameOfPresentedViewInContainerView.width == 200)

        controller.presentingViewEffect = .slide
        container.layoutIfNeeded()
        #expect(tabs.view.transform.tx == originalTransform.tx + 200 + spacing)
        #expect(tabs.view.layer.cornerRadius == 5)
        #expect(!tabs.view.clipsToBounds)
        #expect(dimmingView.alpha == 0)
        controller.animateChanges {
            controller.presentingViewEffect = .card(cornerRadius: 18, shadowOpacity: 0.25)
        }
        #expect(tabs.view.transform.tx == originalTransform.tx + 200 + spacing)
        #expect(tabs.view.layer.cornerRadius == 18)
        #expect(tabs.view.clipsToBounds)

        if #available(iOS 26, *) {
            let reference = UIView(frame: container.bounds)
            reference.isHidden = true
            reference.cornerConfiguration = .corners(radius: .containerConcentric())
            container.insertSubview(reference, at: 0)
            controller.presentingViewCornerRadius = .nan

            let originalConfiguration = container.cornerConfiguration
            defer {
                container.cornerConfiguration = originalConfiguration
                reference.removeFromSuperview()
            }
            for radius in [36.0, 52.0] {
                container.cornerConfiguration = .corners(radius: .fixed(radius))
                container.setNeedsLayout()
                container.layoutIfNeeded()
                let expected = reference.effectiveRadius(corner: .allCorners)
                #expect(abs(expected - radius) < 0.01)
                #expect(abs(controller.presentingViewCornerRadius - expected) < 0.01)
                #expect(abs(tabs.view.layer.cornerRadius - expected) < 0.01)
            }
        }

        if #available(iOS 17, *) {
            content.preferredContentSize = .zero
            controller.detent = .automatic()
            container.traitOverrides.verticalSizeClass = .regular
            container.traitOverrides.horizontalSizeClass = .compact
            container.layoutIfNeeded()
            let width = container.bounds.width
            let compactWidth = min(width * 0.8, width - 56 - spacing)
            #expect(controller.frameOfPresentedViewInContainerView.width == compactWidth)
            #expect(tabs.view.transform.tx == originalTransform.tx + compactWidth + spacing)

            container.traitOverrides.horizontalSizeClass = .regular
            container.layoutIfNeeded()
            let regularWidth = min(compactWidth, max(320, min(width / 2, 480)))
            #expect(controller.frameOfPresentedViewInContainerView.width == regularWidth)

            controller.minimumPeekWidth = width / 2
            container.layoutIfNeeded()
            #expect(controller.frameOfPresentedViewInContainerView.width == min(regularWidth, width / 2 - spacing))
        }

        await withCheckedContinuation { continuation in
            content.dismiss(animated: false) { continuation.resume() }
        }
        #expect(tabs.view.transform == originalTransform)
        #expect(tabs.view.layer.cornerRadius == 5)
        #expect(!tabs.view.clipsToBounds)
        #expect(!tabs.view.accessibilityElementsHidden)
        #expect(dimmingView.superview == nil)
        #expect(content.view.mask === originalMask)
    }
}

private final class SidebarTestPan: UIPanGestureRecognizer {
    override var state: UIGestureRecognizer.State {
        get { reportedState }
        set { reportedState = newValue }
    }

    private var reportedState: UIGestureRecognizer.State = .possible
    var distance: CGFloat = 0

    override func translation(in view: UIView?) -> CGPoint { CGPoint(x: distance, y: 0) }
    override func velocity(in view: UIView?) -> CGPoint { .zero }
}

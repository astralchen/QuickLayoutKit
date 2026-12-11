import QuickLayoutKit
@testable import QuickLayoutKitUIKit
import Testing
import UIKit
@testable import Demo

private final class CardAppearanceProbe: UIViewController {
    enum Event: Equatable {
        case willAppear(Bool), didAppear(Bool), willDisappear(Bool), didDisappear(Bool)
    }

    private var events: [Event] = []
    private(set) var hasAppeared = false

    func takeEvents() -> [Event] {
        defer { events.removeAll() }
        return events
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        events.append(.willAppear(animated))
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        events.append(.didAppear(animated))
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        events.append(.willDisappear(animated))
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        events.append(.didDisappear(animated))
    }
}

/// 同步收起、恢复、关闭的用例从已经显示的页面开始，避免测试窗口先于首次外观转场释放。
@MainActor
private func makeAppearedTestWindow(rootViewController: UIViewController, size: CGSize? = nil) async throws -> UIWindow {
    let page = (rootViewController as? UINavigationController)?.topViewController ?? rootViewController
    let probe = CardAppearanceProbe()
    page.addChild(probe)
    probe.view.frame = .zero
    page.view.addSubview(probe.view)
    probe.didMove(toParent: page)
    defer {
        probe.willMove(toParent: nil)
        probe.view.removeFromSuperview()
        probe.removeFromParent()
    }
    let window = try makeVisibleTestWindow(rootViewController: rootViewController, size: size)
    try #require(await waitForCondition { probe.hasAppeared })
    return window
}

@MainActor
@Suite(.serialized)
struct FloatingWindowControllerTests {
    @Test func roomCoverFitsAvailableSpaceAndKeepsTitleOverGradient() throws {
        let content = RoomFloatingWindowContentView(room: RoomListing.catalog[0], title: "一个需要分成两行显示的房间标题")
        for (available, expected) in [(CGSize(width: 300, height: 300), CGSize(width: 108, height: 144)),
                                      (CGSize(width: 72, height: 200), CGSize(width: 72, height: 96)),
                                      (CGSize(width: 108, height: 80), CGSize(width: 60, height: 80))] {
            let size = content.sizeThatFits(available)
            #expect(size == expected)
            content.frame.size = size
            content.layoutIfNeeded()
            let cover = try #require(content.subviews.compactMap { $0 as? UIImageView }.first)
            let shade = try #require(content.subviews.compactMap { $0 as? QuickLayoutLinearGradientView }.first)
            let title = try #require(content.subviews.compactMap { $0 as? UILabel }.first)
            #expect(cover.frame == content.bounds)
            #expect(shade.frame == CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2))
            #expect(title.frame.minX == 8 && title.frame.width == size.width - 16)
            #expect(title.frame.maxY == size.height - 8 && title.frame.height > 0 && title.frame.height <= size.height / 2)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func contentControllerSurvivesDockingAndRestoreRetry(separateWindow: Bool, animated: Bool) async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let floating = FloatingWindowController(window: window, usesSeparateWindow: separateWindow)
        let mini = CardAppearanceProbe()
        let button = UIButton(frame: CGRect(x: 4, y: 50, width: 40, height: 40))
        mini.view.addSubview(button)
        var allowRestore = false
        try #require(floating.collapse(page, contentViewController: mini, animated: animated,
                                       onCollapse: {}, onRestore: { _ in allowRestore }, onClose: { _ in }))
        try #require(await waitForCondition { floating.state == .floating })
        let host = try #require(mini.parent)
        let card = try #require(mini.view.superview as? FloatingCardView)
        let cardWindow = try #require(card.window)
        #expect((cardWindow !== window) == separateWindow)
        #expect(mini.takeEvents() == [.willAppear(animated), .didAppear(animated)])
        card.layoutIfNeeded()
        #expect(mini.view.frame == card.bounds)
        #expect(card.hitTest(button.center, with: nil) === button)
        floating.collapseToEdge(animated: animated)
        let hideAnimated = floating.state == .collapsingToEdge
        try #require(await waitForCondition { floating.state == .collapsedToEdge })
        #expect(mini.parent === host)
        #expect(mini.takeEvents() == [.willDisappear(hideAnimated), .didDisappear(hideAnimated)])
        floating.expandFromEdge(animated: animated)
        let revealAnimated = floating.state == .expandingFromEdge
        try #require(await waitForCondition { floating.state == .floating })
        #expect(mini.takeEvents() == [.willAppear(revealAnimated), .didAppear(revealAnimated)])
        floating.restore(animated: animated)
        #expect(floating.state == .floating && mini.parent === host)
        #expect(mini.takeEvents().isEmpty)
        allowRestore = true
        floating.restore(animated: animated)
        try #require(await waitForCondition { floating.state == .idle })
        #expect(mini.parent == nil && mini.view.superview == nil)
        #expect(mini.takeEvents() == [.willDisappear(animated), .didDisappear(animated)])
    }

    @Test func globallyDisabledAnimationsAndAnimatedCloseReportTheirOwnFlags() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let floating = FloatingWindowController(window: window)
        let mini = CardAppearanceProbe()
        UIView.performWithoutAnimation {
            #expect(floating.collapse(page, contentViewController: mini, animated: true,
                                      onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
            floating.collapseToEdge(animated: true)
            floating.expandFromEdge(animated: true)
        }
        #expect(mini.takeEvents() == [.willAppear(false), .didAppear(false), .willDisappear(false),
                                      .didDisappear(false), .willAppear(false), .didAppear(false)])
        floating.close(animated: true)
        try #require(await waitForCondition { floating.state == .idle })
        #expect(mini.takeEvents() == [.willDisappear(true), .didDisappear(true)])
    }

    @Test func closingNewDockingWindowBeforeItsFirstAppearance() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let floating = FloatingWindowController(window: window, usesSeparateWindow: true)
        let mini = CardAppearanceProbe()
        weak var dock: UIWindow?
        UIView.performWithoutAnimation {
            #expect(floating.collapse(page, contentViewController: mini, animated: false,
                                      onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
            dock = mini.view.window
            #expect(dock is FloatingCardWindow)
            floating.close(animated: false)
            #expect(dock?.isHidden == true)
            #expect(mini.parent == nil && mini.view.window == nil)
        }
        #expect(mini.takeEvents() == [.willAppear(false), .didAppear(false), .willDisappear(false), .didDisappear(false)])
        #expect(await waitForCondition { dock == nil })
    }

    @Test func rejectsMountedContentAndReleasesChildOnClose() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let floating = FloatingWindowController(window: window)
        let mounted = UIViewController()
        page.addChild(mounted)
        mounted.didMove(toParent: page)
        for invalid in [page, mounted] {
            #expect(!floating.collapse(page, contentViewController: invalid, animated: false,
                                       onCollapse: { Issue.record("Unexpected collapse") },
                                       onRestore: { _ in false }, onClose: { _ in }))
        }
        #expect(floating.state == .idle && mounted.parent === page)
        weak var retained: UIViewController?
        do {
            let mini = UIViewController()
            retained = mini
            try #require(floating.collapse(page, contentViewController: mini, animated: false,
                                           onCollapse: {}, onRestore: { _ in false }, onClose: { _ in }))
        }
        #expect(retained?.parent != nil)
        floating.close(animated: false)
        #expect(await waitForCondition { retained == nil })
    }

    @Test func snapshotPreservesAsymmetricCornersAndCardFollowsContainer() async throws {
        guard #available(iOS 26, *) else { return }
        let example = FloatingWindowExampleViewController()
        let window = try await makeAppearedTestWindow(rootViewController: example)
        defer { window.isHidden = true }
        let source = UIView(frame: CGRect(x: 40, y: 120, width: 100, height: 140))
        source.cornerConfiguration = .corners(topLeftRadius: 4, topRightRadius: 12, bottomLeftRadius: 22, bottomRightRadius: 31)
        example.view.addSubview(source)
        let corners: [UIRectCorner] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        let controller = FloatingWindowController(window: window)
        let content = UIView()
        var snapshotRadii: [CGFloat]?
        let started = controller.collapse(example, sourceView: source, contentView: content, animated: false) {
            // 收起回调发生在来源视图被移走前，此时可检查窗口覆盖层中的转场首帧。
            if let preview = content.superview?.superview?.subviews.last as? UIImageView {
                snapshotRadii = corners.map { preview.effectiveRadius(corner: $0) }
            }
        } onRestore: { _ in true } onClose: { _ in }
        try #require(started)
        defer { controller.close(animated: false) }
        #expect(snapshotRadii == [4, 12, 22, 31])
        let card = try #require(content.superview)
        let cover = try #require(example.view.child("floatingExample.open"))
        let concentric = UICornerConfiguration.corners(radius: .containerConcentric(minimum: 14))
        #expect(card.cornerConfiguration == concentric)
        #expect(cover.cornerConfiguration == concentric)
        let slider = try #require(example.view.child("floatingExample.cornerRadius") as? UISlider)
        #expect(slider.value == 14)
        slider.value = 38
        slider.sendActions(for: .valueChanged)
        #expect(cover.cornerConfiguration == .corners(radius: .containerConcentric(minimum: 38)))
        let reference = UIView()
        reference.cornerConfiguration = concentric
        window.addSubview(reference)
        for origin in [CGPoint.zero, CGPoint(x: window.bounds.midX, y: window.bounds.midY)] {
            reference.frame = CGRect(origin: origin, size: card.bounds.size)
            card.frame = window.convert(reference.frame, to: card.superview)
            window.layoutIfNeeded()
            await Task.yield()
            let expected = corners.map { reference.effectiveRadius(corner: $0) }
            let actual = corners.map { card.effectiveRadius(corner: $0) }
            #expect(actual == expected)
            #expect(actual.allSatisfy { $0 >= 14 })
        }
    }

    @Test func navigationZoomReturnsSamePageAndPreservesItsOriginalTransition() async throws {
        guard #available(iOS 18.0, *) else { return }
        let root = UIViewController()
        let page = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let window = try await makeAppearedTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let transition = UIViewController.Transition.zoom { _ in root.view }
        page.preferredTransition = transition
        nav.pushViewController(page, animated: false)
        try #require(await waitForCondition { page.view.window === window })

        let controller = FloatingWindowController(window: window)
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        var canRestore = false
        let mini = CardAppearanceProbe()
        var config = FloatingWindowController.Configuration()
        config.cornerRadius = 24
        try #require(controller.collapse(page, in: nav, contentViewController: mini, configuration: config,
                                         prepareToRestore: { canRestore }))
        try #require(await waitForCondition { controller.state == .floating })
        #expect(mini.takeEvents() == [.willAppear(true), .didAppear(true)])
        let card = try #require(mini.view.superview)
        if #available(iOS 26, *) {
            #expect(card.cornerConfiguration == .corners(radius: .containerConcentric(minimum: 24)))
        } else {
            #expect(card.layer.cornerRadius == 24)
        }
        let dockedFrame = card.frame
        controller.setCornerRadius(36)
        if #available(iOS 26, *) {
            #expect(card.cornerConfiguration == .corners(radius: .containerConcentric(minimum: 36)))
        } else {
            #expect(card.layer.cornerRadius == 36)
        }
        #expect(card.frame == dockedFrame)
        #expect(nav.topViewController === root)
        #expect(page.preferredTransition === transition)
        controller.restore()
        #expect(delegate.failures == [.hostDeclined])
        #expect(mini.takeEvents().isEmpty)
        canRestore = true
        controller.restore()
        try #require(await waitForCondition { controller.state == .idle })
        #expect(mini.takeEvents() == [.willDisappear(true), .didDisappear(true)])
        #expect(nav.topViewController === page)
        #expect(page.preferredTransition === transition)
        #expect(delegate.shown == [page])
        #expect(delegate.restored == [page])
        #expect(window.child("floatingWindow.card") == nil)
    }

    @Test func cancelledNavigationCollapseKeepsPageAndCanRetry() async throws {
        guard #available(iOS 18, *) else { return }
        let page = UIViewController()
        let nav = InteractivePopNavigationController(rootViewController: UIViewController())
        let window = try await makeAppearedTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let originalTransition = UIViewController.Transition.zoom { _ in nil }
        page.preferredTransition = originalTransition
        nav.pushViewController(page, animated: false)
        try #require(await waitForCondition { page.viewIfLoaded?.window === window })

        let controller = FloatingWindowController(window: window)
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        let pop = InteractivePop()
        nav.delegate = pop
        let mini = CardAppearanceProbe()
        try #require(controller.collapse(page, in: nav, contentViewController: mini) { _ in
            Issue.record("Cancelling a collapse must keep the page open")
        })
        try #require(await waitForCondition { nav.transitionCoordinator?.isInteractive == true })
        pop.interaction.update(0.4)
        pop.interaction.cancel()

        try #require(await waitForCondition { controller.state == .idle })
        #expect(nav.topViewController === page)
        #expect(page.preferredTransition === originalTransition)
        #expect(window.child("floatingWindow.card") == nil)
        #expect(mini.takeEvents().isEmpty)
        #expect(mini.parent == nil && mini.view.superview == nil)
        #expect(delegate.states == [.collapsingToFloatingWindow, .idle])
        #expect(delegate.showRequests == [page])
        #expect(delegate.cancelledCollapses == [page])
        #expect(delegate.shown.isEmpty && delegate.restored.isEmpty && delegate.closed.isEmpty)
        #expect(delegate.restoreRequests.isEmpty && delegate.failures.isEmpty)

        nav.delegate = nil
        let restarted = controller.collapse(page, in: nav, contentViewController: mini, animated: false,
                                            resolveRestoreDestination: { resolve in resolve(nav) })
        try #require(restarted)
        #expect(controller.state == .floating)
        #expect(mini.takeEvents() == [.willAppear(false), .didAppear(false)])
        controller.restore(animated: false)
        #expect(mini.takeEvents() == [.willDisappear(false), .didDisappear(false)])
        #expect(delegate.restored == [page])
        #expect(delegate.cancelledCollapses == [page])
    }

    @Test func navigationRestoreWaitsForCurrentStack() async throws {
        let origin = UINavigationController(rootViewController: UIViewController())
        let detail = UIViewController()
        let current = UINavigationController(rootViewController: detail)
        let tabs = UITabBarController()
        tabs.viewControllers = [origin, current]
        let window = try makeVisibleTestWindow(rootViewController: tabs)
        defer { window.isHidden = true }
        let room = UIViewController()
        origin.pushViewController(room, animated: false)
        try #require(await waitForCondition { room.viewIfLoaded?.window === window })

        var destination: UINavigationController?
        let floating = FloatingWindowController(window: window)
        let delegate = CompletionDelegate()
        floating.delegate = delegate
        let started = floating.collapse(room, in: origin, animated: false, restoreDestination: { destination })
        try #require(started)
        try #require(await waitForCondition { floating.state == .floating })
        floating.restore(animated: false)
        #expect(floating.state == .floating)
        #expect(room.parent == nil)
        #expect(delegate.failures == [.navigationUnavailable])
        tabs.selectedViewController = current
        try #require(await waitForCondition { detail.viewIfLoaded?.window === window })
        destination = current
        floating.restore(animated: false)
        try #require(await waitForCondition { floating.state == .idle })
        #expect(current.viewControllers == [detail, room])
        #expect(origin.viewControllers.count == 1)
    }

    @Test(arguments: [false, true])
    func roomReusesOriginalStackOnlyWhilePreviousPageIsVisible(replacePreviousPage: Bool) async throws {
        let previous = UIViewController()
        let nav = UINavigationController(rootViewController: previous)
        let window = try await makeAppearedTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let coordinator = RoomFloatingWindowCoordinator()
        let stage = VoiceRoomViewController()
        nav.pushViewController(stage, animated: false)
        try #require(await waitForCondition { stage.viewIfLoaded?.window === window })
        coordinator.collapseToFloatingWindow(stage, room: RoomListing.catalog[0])
        let floating = try #require(coordinator.floatingWindow)
        try #require(await waitForCondition { floating.state == .floating })

        let current = replacePreviousPage ? UIViewController() : previous
        if replacePreviousPage {
            nav.setViewControllers([current], animated: false)
            try #require(await waitForCondition { current.viewIfLoaded?.window === window })
        }
        floating.restore(animated: false)
        try #require(await waitForCondition { !stage.isRetainedForFloatingWindow && stage.viewIfLoaded?.window === window })
        if replacePreviousPage {
            #expect(nav.viewControllers == [current])
            #expect(stage.navigationController === nav.presentedViewController)
            #expect(stage.navigationController?.modalPresentationStyle == .overFullScreen)
        } else {
            #expect(nav.viewControllers == [previous, stage])
            #expect(nav.presentedViewController == nil)
        }
    }

    @available(iOS 18.0, *)
    @Test func roomHeaderKeepsItsTopInsetDuringOverlayZoom() async throws {
        let nav = UINavigationController(rootViewController: UIViewController())
        let window = try await makeAppearedTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let stage = VoiceRoomViewController()
        nav.pushViewController(stage, animated: false)
        try #require(await waitForCondition { stage.roomHeaderView.window === window })
        let coordinator = RoomFloatingWindowCoordinator()
        coordinator.collapseToFloatingWindow(stage, room: RoomListing.catalog[0])
        let floating = try #require(coordinator.floatingWindow)
        try #require(await waitForCondition { floating.state == .floating })
        let other = UIViewController()
        nav.setViewControllers([other], animated: false)
        try #require(await waitForCondition { other.viewIfLoaded?.window === window })

        // 在房间自身坐标系中测量，排除系统 Zoom 对整个页面施加的缩放和平移。
        func headerTop() -> CGFloat {
            stage.roomHeaderView.convert(stage.roomHeaderView.bounds, to: stage.view).minY
        }
        var samples = [CGFloat]()
        floating.restore()
        try #require(await waitForCondition {
            if stage.viewIfLoaded?.window === window, stage.transitionCoordinator?.isAnimated == true {
                samples.append(headerTop())
            }
            return floating.state == .idle
        })
        #expect(stage.navigationController === nav.presentedViewController)
        let lowest = try #require(samples.min())
        let highest = try #require(samples.max())
        #expect(abs(lowest - headerTop()) <= 1)
        #expect(abs(highest - headerTop()) <= 1)
    }

    @Test(arguments: [UIModalPresentationStyle.pageSheet, .fullScreen])
    func roomRestoresAbovePresentedPageAndLeavesItsPresenterIntact(_ style: UIModalPresentationStyle) async throws {
        let root = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let window = try await makeAppearedTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let scene = try #require(window.windowScene)
        let originalKeyWindow = scene.windows.first(where: \.isKeyWindow)
        let coordinator = RoomFloatingWindowCoordinator()
        let room = try #require(RoomListing.catalog.first)
        let stage = VoiceRoomViewController()
        nav.pushViewController(stage, animated: false)
        try #require(await waitForCondition { stage.viewIfLoaded?.window === window })
        coordinator.collapseToFloatingWindow(stage, room: room)
        func dock() -> UIWindow? {
            scene.windows.first { $0 is FloatingCardWindow && !$0.isHidden }
        }
        try #require(await waitForCondition { dock() != nil })
        let cardWindow = try #require(dock())
        #expect(cardWindow.windowLevel > window.windowLevel)
        #expect(cardWindow.canBecomeKey == false)
        #expect(scene.windows.first(where: \.isKeyWindow) === originalKeyWindow)
        #expect(cardWindow.hitTest(.zero, with: nil) == nil)
        let sheet = UIViewController()
        sheet.modalPresentationStyle = style
        nav.present(sheet, animated: false)
        try #require(await waitForCondition { sheet.viewIfLoaded?.window === window })
        let restore = try #require(cardWindow.child("floatingWindow.restore") as? UIButton)
        let center = restore.convert(CGPoint(x: restore.bounds.midX, y: restore.bounds.midY), to: cardWindow)
        #expect(cardWindow.hitTest(center, with: nil) === restore)
        #expect(coordinator.handleSelection(room))
        try #require(await waitForCondition { !stage.isRetainedForFloatingWindow && stage.viewIfLoaded?.window === window })
        #expect(stage.view.bounds.size == window.bounds.size)
        #expect(cardWindow.isHidden)
        #expect(sheet.presentedViewController === stage.navigationController)
        coordinator.collapseToFloatingWindow(stage, room: room)
        try #require(await waitForCondition { dock() != nil && sheet.presentedViewController == nil })
        #expect(nav.presentedViewController === sheet)
        #expect(sheet.view.window === window)
        let close = try #require(dock()?.child("floatingWindow.close") as? UIButton)
        close.sendActions(for: .touchUpInside)
        try #require(await waitForCondition { dock() == nil })
    }

    @Test func minimizedCornerRadiusUsesEachSessionsConfiguration() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        var config = FloatingWindowController.Configuration()
        #expect(config.cornerRadius == 14)
        for (input, expected): (CGFloat, CGFloat) in [(28, 28), (0, 0), (-1, 14), (.nan, 14), (.infinity, 14)] {
            config.cornerRadius = input
            let content = UIView()
            try #require(controller.collapse(page, contentView: content, configuration: config, animated: false,
                                             onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
            let card = try #require(content.superview)
            if #available(iOS 26, *) {
                #expect(card.cornerConfiguration == .corners(radius: .containerConcentric(minimum: expected)))
            } else {
                #expect(card.layer.cornerRadius == expected)
            }
            controller.close(animated: false)
        }
    }

    @Test func manualDockSurvivesControllerAndDirectionChanges() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        let key = UUID().uuidString
        defer {
            window.isHidden = true
            UserDefaults.standard.removeObject(forKey: key)
        }
        func present(_ position: FloatingWindowController.DockingPosition? = nil) throws -> (FloatingWindowController, UIView) {
            let controller = FloatingWindowController(window: window, positionStorageKey: key)
            let content = UIView()
            var config = FloatingWindowController.Configuration()
            config.initialDockingPosition = position
            try #require(controller.collapse(page, contentView: content, configuration: config, animated: false,
                                             onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
            return (controller, try #require(content.superview))
        }
        page.view.semanticContentAttribute = .forceRightToLeft
        let (configured, configuredCard) = try present(.init(edge: .leading, verticalFraction: 1))
        #expect(configuredCard.frame.midX > window.bounds.midX)
        #expect(configuredCard.frame.midY > window.bounds.midY)
        configured.close(animated: false)
        let (first, card) = try present()
        #expect(card.frame.midX < window.bounds.midX)
        #expect(UserDefaults.standard.object(forKey: key) == nil)
        let pan = CardTestPan()
        pan.state = .began
        first.drag(pan)
        pan.movement = CGPoint(x: 0, y: 60)
        pan.state = .ended
        first.drag(pan)
        let docked = card.frame
        first.close(animated: false)
        page.view.semanticContentAttribute = .forceLeftToRight
        let (second, restored) = try present()
        defer { second.close(animated: false) }
        #expect(restored.frame == docked)
    }

    @Test func thumbnailUsesSourceAndRestoresTheOriginalPage() async throws {
        let page = UIViewController()
        let nav = UINavigationController(rootViewController: UIViewController())
        let window = try await makeAppearedTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        nav.pushViewController(page, animated: false)
        let source = UIView(frame: CGRect(x: 20, y: 100, width: 180, height: 100))
        source.backgroundColor = .systemOrange
        page.view.addSubview(source)
        try #require(await waitForCondition { source.window === window })
        let controller = FloatingWindowController(window: window)
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        var restores = 0
        var canRestore = false
        let started = controller.collapse(page, sourceView: source, animated: false) {
            #expect(delegate.showRequests == [page])
            nav.popViewController(animated: false)
        } onRestore: { original in
            #expect(delegate.restoreRequests == (canRestore ? [page, page] : [page]))
            guard canRestore else { return false }
            #expect(original === page)
            restores += 1
            nav.pushViewController(original, animated: false)
            return true
        } onClose: { _ in Issue.record("Unexpected close") }
        #expect(started)
        #expect(controller.state == .floating)
        let button = try #require(window.child("floatingWindow.restore") as? UIButton)
        let card = try #require(button.superview)
        let thumbnail = try #require(card.subviews.compactMap { $0 as? UIImageView }.first)
        #expect(thumbnail.image?.size == source.bounds.size)
        let point = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        #expect(window.hitTest(point, with: nil)?.isDescendant(of: nav.view) == true)
        controller.restore(animated: false)
        #expect(controller.state == .floating)
        #expect(delegate.shown == [page])
        #expect(delegate.restored.isEmpty)
        #expect(delegate.failures == [.hostDeclined])
        canRestore = true
        controller.restore(animated: false)
        controller.restore(animated: false)
        #expect(delegate.restoreRequests == [page, page])
        #expect(restores == 1)
        #expect(await waitForCondition { controller.state == .idle })
        #expect(delegate.restored == [page])
        #expect(nav.topViewController === page)
        #expect(card.window == nil)
    }

    @Test func releasedWindowReportsRestoreFailure() async throws {
        let page = UIViewController()
        let delegate = CompletionDelegate()
        weak var originalWindow: UIWindow?
        let controller = try autoreleasepool {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
            originalWindow = window
            window.addSubview(page.view)
            page.view.frame = window.bounds
            let controller = FloatingWindowController(window: window)
            controller.delegate = delegate
            try #require(controller.collapse(page, animated: false) {
                page.view.removeFromSuperview()
            } onRestore: { _ in
                Issue.record("Unexpected restore without a window")
                return false
            } onClose: { _ in Issue.record("Unexpected close") })
            return controller
        }
        try #require(await waitForCondition { originalWindow == nil })
        controller.restore(animated: false)
        #expect(delegate.failures == [.windowUnavailable])
        #expect(delegate.failedPages == [page])
        #expect(delegate.closed.isEmpty && delegate.restored.isEmpty)
    }

    @Test func hiddenCustomSourceStillSuppliesItsSnapshot() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let source = UIView(frame: CGRect(x: 16, y: 48, width: 88, height: 112))
        source.backgroundColor = .systemOrange
        page.view.addSubview(source)
        let controller = FloatingWindowController(window: window)
        func thumbnail(hidden: Bool) throws -> Data {
            source.isHidden = hidden
            try #require(controller.collapse(page, sourceView: source, animated: false) {
            } onRestore: { _ in true } onClose: { _ in })
            defer { controller.close(animated: false) }
            #expect(source.isHidden == hidden)
            let card = try #require(window.child("floatingWindow.card"))
            let image = try #require(card.subviews.compactMap { $0 as? UIImageView }.first?.image)
            return try #require(image.pngData())
        }
        let visible = try thumbnail(hidden: false)
        let hidden = try thumbnail(hidden: true)
        #expect(visible == hidden)
    }

    @Test func releasedCustomSourceRestoresFromPageCenter() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        var source: UIView? = UIView(frame: CGRect(x: 18, y: 70, width: 64, height: 90))
        page.view.addSubview(try #require(source))
        let controller = FloatingWindowController(window: window)
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        let content = UIView()
        try #require(controller.collapse(page, sourceView: source, contentView: content, animated: false) {
            source?.removeFromSuperview()
            source = nil
        } onRestore: { _ in true } onClose: { _ in })
        let overlay = try #require(content.superview?.superview)
        controller.restore()
        let preview = try #require(overlay.subviews.last as? UIImageView)
        // 回退帧与页面同心，同时改变透明度和尺寸。普通卡片展开从停靠点开始。
        let center = page.view.convert(page.view.bounds, to: overlay)
        let sawFade = await waitForCondition {
            guard let layer = preview.layer.presentation(), layer.opacity > 0, layer.opacity < 1 else { return false }
            return abs(layer.frame.midX - center.midX) < 1 && abs(layer.frame.midY - center.midY) < 1
                && (UIAccessibility.isReduceMotionEnabled || layer.frame.width < center.width - 1)
        }
        #expect(sawFade)
        if !UIAccessibility.isReduceMotionEnabled {
            let zoom = try #require(preview.layer.animation(forKey: "transform"))
            #expect(abs(zoom.duration - 0.57) < 0.001)
            let fade = try #require(preview.layer.animation(forKey: "opacity"))
            #expect(fade.duration < zoom.duration)
        }
        #expect(await waitForCondition { controller.state == .idle })
        #expect(delegate.restored == [page])
        #expect(delegate.failures.isEmpty)
    }

    enum ZoomSourceState: CaseIterable { case scrolled, hidden, removed }

    @Test(arguments: ZoomSourceState.allCases)
    func navigationRestoreResolvesCurrentCard(_ sourceState: ZoomSourceState) async throws {
        guard #available(iOS 18, *) else { return }
        let root = UIViewController()
        let host = CardTrackingView()
        root.view = host
        let nav = UINavigationController(rootViewController: root)
        let window = try await makeAppearedTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        let page = UIViewController()
        nav.pushViewController(page, animated: false)
        try #require(await waitForCondition { page.view.window === window })
        let controller = FloatingWindowController(window: window)
        let content = UIView()
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        try #require(controller.collapse(page, in: nav, contentView: content))
        try #require(await waitForCondition { controller.state == .floating && nav.transitionCoordinator == nil })
        let card = try #require(content.superview)
        let scroll = UIScrollView(frame: window.bounds)
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentSize = CGSize(width: scroll.bounds.width, height: scroll.bounds.height * 3)
        let overlay = try #require(card.superview)
        overlay.addSubview(scroll)
        scroll.addSubview(card)
        card.frame = CGRect(x: 32, y: 70, width: 88, height: 112)
        switch sourceState {
        case .scrolled: scroll.contentOffset.y = window.bounds.height
        case .hidden: card.isHidden = true
        case .removed: card.removeFromSuperview()
        }
        let expected = sourceState == .removed ? nil : card.convert(card.bounds, to: host)
        host.tracked = card
        controller.restore()
        try #require(await waitForCondition { controller.state == .idle })
        #expect(nav.topViewController === page)
        #expect(delegate.failures.isEmpty)
        #expect(host.lastCardFrame == expected)
    }

    @Test(arguments: [FloatingWindowController.RestoreFailureReason.targetViewUnavailable, .targetNotInWindow, .targetBoundsEmpty])
    func invalidRestoreTargetReportsReason(_ reason: FloatingWindowController.RestoreFailureReason) async throws {
        let root = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: root)
        defer { window.isHidden = true }
        let page = UIViewController()
        let source = UIView(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
        root.view.addSubview(source)
        let controller = FloatingWindowController(window: window)
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        try #require(controller.collapse(page, sourceView: source, animated: false) {
            source.removeFromSuperview()
        } onRestore: { _ in
            if reason == .targetNotInWindow { page.loadViewIfNeeded() }
            if reason == .targetBoundsEmpty {
                root.view.addSubview(page.view)
                page.view.bounds = .zero
            }
            return true
        } onClose: { _ in Issue.record("Unexpected close") })
        controller.restore(animated: false)
        #expect(await waitForCondition { controller.state == .idle })
        controller.restore(animated: false)
        #expect(delegate.failures == [reason])
        #expect(delegate.failedPages == [page])
        #expect(delegate.restored.isEmpty && delegate.closed.isEmpty)
    }

    @Test func customContentAndCloseAreIndependentAndScopedToOneWindow() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        let other = try await makeAppearedTestWindow(rootViewController: UIViewController())
        defer { window.isHidden = true; other.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let content = UIView()
        let action = UISwitch(frame: CGRect(x: 5, y: 55, width: 55, height: 32))
        content.addSubview(action)
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        var closes = 0
        #expect(controller.collapse(page, contentView: content, animated: false) {
        } onRestore: { _ in false } onClose: { _ in closes += 1 })
        window.layoutIfNeeded()
        let card = try #require(content.superview)
        card.layoutIfNeeded()
        #expect(window.hitTest(action.convert(CGPoint(x: 20, y: 15), to: window), with: nil)?.isDescendant(of: action) == true)
        #expect(other.child("floatingWindow.close") == nil)
        #expect(!controller.collapse(page, onCollapse: {}, onRestore: { _ in false }, onClose: { _ in }))
        let close = try #require(window.child("floatingWindow.close") as? UIButton)
        #expect(close.bounds.width >= 44 && close.bounds.height >= 44)
        close.sendActions(for: .touchUpInside)
        controller.close(animated: false)
        controller.close(animated: false)
        #expect(closes == 1)
        #expect(delegate.closed == [page])
        #expect(controller.state == .idle)
        #expect(content.window == nil)
    }

    @Test func outwardDragCanTuckOnEitherEdgeAndKeepsAReachableHandleAfterResize() {
        let area = CGRect(x: 10, y: 50, width: 390, height: 560)
        let size = CGSize(width: 108, height: 144)
        for left in [true, false] {
            var placement = FloatingWindowPlacement()
            let translation = CGPoint(x: left ? -400 : 400, y: 170)
            let initial = placement.frame(in: area, preferredSize: size)
            let desired = initial.offsetBy(dx: translation.x, dy: translation.y)
            let layout = FloatingWindowArea(bounds: area)
            let visible = layout.resolve(desired, docking: .keepsCardVisible)
            #expect(area.contains(visible))
            let tucked = layout.resolve(desired, docking: .allowsEdgeCollapse)
            let collapses = placement.dock(tucked, in: area, windowBounds: area, allowsEdgeCollapse: true)
            #expect(collapses)
            let resized = CGRect(x: 40, y: 22, width: 650, height: 340)
            let hidden = placement.frame(in: resized, preferredSize: FloatingCardView.handleHitSize)
            #expect(hidden.intersection(resized).width == 44)
            #expect(placement.left == left)
            let revealed = placement.frame(in: resized, preferredSize: size)
            #expect(resized.contains(revealed))
            #expect((hidden.midX < resized.midX) == left)
        }
    }

    @Test func dragCanReachWindowCornersAndSettlesInsideSafeAreaOnReleaseOrCancellation() async throws {
        for topLeft in [true, false] {
            let page = UIViewController()
            let window = try await makeAppearedTestWindow(rootViewController: page)
            defer { window.isHidden = true }
            let controller = FloatingWindowController(window: window)
            let delegate = CompletionDelegate()
            controller.delegate = delegate
            let content = UIView()
            #expect(controller.collapse(page, contentView: content, animated: false,
                                        onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
            let card = try #require(content.superview as? FloatingCardView)
            let overlay = try #require(card.superview as? FloatingWindowOverlay)
            let size = card.bounds.size
            let initialFrame = card.frame
            let startInWindow = card.convert(card.bounds, to: window)
            let windowBounds = overlay.bounds
            let target = CGPoint(x: topLeft ? windowBounds.minX : windowBounds.maxX - size.width,
                                 y: topLeft ? windowBounds.minY : windowBounds.maxY - size.height)
            let pan = CardTestPan()
            pan.state = .began
            controller.drag(pan)
            pan.movement = CGPoint(x: 0, y: 10)
            pan.state = .changed
            controller.drag(pan)
            let firstFrame = card.convert(card.bounds, to: window)
            pan.movement = CGPoint(x: target.x - initialFrame.minX, y: target.y - initialFrame.minY)
            pan.state = .changed
            controller.drag(pan)
            let desired = CGRect(origin: target, size: size)
            #expect(card.frame == overlay.dragArea.resolve(desired, docking: .keepsCardVisible))
            let safe = overlay.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 4, dy: 4)
            #expect(!safe.contains(card.frame))

            let lastFrame = card.convert(card.bounds, to: window)
            pan.state = topLeft ? .ended : .cancelled
            controller.drag(pan)
            #expect(delegate.startFrames == [startInWindow])
            #expect(delegate.endFrames == [lastFrame])
            #expect(delegate.endReasons == [topLeft ? .released : .cancelled])
            #expect(delegate.dragFrames == [firstFrame, lastFrame])
            #expect(delegate.draggedPages == [page, page])
            #expect(safe.contains(card.frame))
            if pan.state == .cancelled {
                #expect(card.frame == initialFrame)
            } else {
                #expect(card.frame == overlay.dockingArea.resolve(desired, sideIsLeft: topLeft, docking: .keepsCardVisible))
            }
            try #require(await waitForCondition { delegate.dockFrames.count == 1 })
            #expect(delegate.dockFrames == [card.convert(card.bounds, to: window)])
            #expect(delegate.collapsedAtEdge == [false])
            #expect(!card.restoreButton.isHidden)
            controller.close(animated: false)
        }
    }

    @Test func keyboardMovementKeepsCardAndHandleReachableAndRestoresPlacement() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let floating = FloatingWindowController(window: window, usesSeparateWindow: true)
        let content = UIView()
        var config = FloatingWindowController.Configuration()
        config.initialDockingPosition = .init(edge: .trailing, verticalFraction: 1)
        try #require(floating.collapse(page, contentView: content, configuration: config, animated: false,
                                      onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        defer { floating.close(animated: false) }
        let card = try #require(content.superview as? FloatingCardView)
        let overlay = try #require(card.superview as? FloatingWindowOverlay)
        let original = card.frame
        func keyboard(_ name: Notification.Name, frame: CGRect) {
            NotificationCenter.default.post(name: name, object: window.screen, userInfo: [
                UIResponder.keyboardFrameEndUserInfoKey: overlay.convert(frame, to: window.screen.coordinateSpace),
                UIResponder.keyboardAnimationDurationUserInfoKey: 0.0,
            ])
        }

        let docked = CGRect(x: 0, y: original.midY, width: overlay.bounds.width,
                            height: overlay.bounds.maxY - original.midY)
        keyboard(UIResponder.keyboardWillChangeFrameNotification, frame: docked)
        #expect(card.frame.maxY <= docked.minY - 4)
        #expect(overlay.dragArea.resolve(original, docking: .keepsCardVisible).maxY <= docked.minY)
        floating.collapseToEdge(animated: false)
        #expect(card.frame.maxY <= docked.minY - 4)
        #expect(card.frame.maxX == overlay.bounds.maxX)

        // 浮动键盘移到另一侧时，右侧原来的停靠空间应能立即使用。
        let undocked = CGRect(x: 12, y: original.minY, width: original.width, height: original.height / 2)
        keyboard(UIResponder.keyboardWillChangeFrameNotification, frame: undocked)
        floating.expandFromEdge(animated: false)
        #expect(card.frame == original)
        keyboard(UIResponder.keyboardWillChangeFrameNotification, frame: original)
        #expect(!card.frame.intersects(original))
        keyboard(UIResponder.keyboardWillHideNotification, frame: .zero)
        #expect(card.frame == original)
    }

    @Test func draggingIntoASideInsetDoesNotHideTheCard() {
        let window = CGRect(x: 0, y: 0, width: 800, height: 400)
        let safe = window.insetBy(dx: 60, dy: 20)
        for left in [true, false] {
            var placement = FloatingWindowPlacement()
            var card = CGRect(x: left ? window.minX : window.maxX - 108, y: 90, width: 108, height: 144)
            let staysVisible = !placement.dock(card, in: safe, windowBounds: window, allowsEdgeCollapse: true)
            #expect(staysVisible)
            #expect(safe.contains(placement.frame(in: safe, preferredSize: card.size)))
            card.origin.x += left ? -30 : 30
            let collapses = placement.dock(card, in: safe, windowBounds: window, allowsEdgeCollapse: true)
            #expect(collapses)
        }
    }

    @Test func horizontalFoldKeepsDockedCardAndHandleOnTheNearestUsableSide() {
        let bounds = CGRect(x: 4, y: 8, width: 660, height: 920)
        let division = CGRect(x: 0, y: 448, width: 668, height: 44)
        let layout = FloatingWindowArea(bounds: bounds, divisions: [division])
        for left in [true, false] {
            let x = left ? bounds.minX : bounds.maxX - 108
            let desired = CGRect(x: x, y: 370, width: 108, height: 144)
            let card = layout.resolve(desired, sideIsLeft: left, docking: .keepsCardVisible)
            #expect(card == desired.offsetBy(dx: 0, dy: division.minY - desired.maxY))
            let size = FloatingCardView.handleHitSize
            let handle = CGRect(origin: CGPoint(x: x, y: desired.midY - size.height / 2), size: size)
            let hidden = layout.resolve(handle, sideIsLeft: left, docking: .keepsCardVisible, prefersOuterEdge: true)
            #expect(hidden.intersection(bounds).width == 44)
            #expect(hidden.maxY == division.minY)
            let lower = layout.resolve(desired.offsetBy(dx: 0, dy: 70), docking: .keepsCardVisible)
            #expect(lower.minY == division.maxY)
            #expect(!layout.canAnimate(from: card, to: lower))
            #expect(layout.resolve(lower, docking: .keepsCardVisible) == lower)
        }
    }

    @Test func bookFoldAndCameraPreserveCardSizeAndOnlyHideAtTheWindowEdge() {
        let bounds = CGRect(x: 0, y: 0, width: 900, height: 600)
        let fold = CGRect(x: 430, y: 0, width: 40, height: 600)
        let camera = CGRect(x: 800, y: 130, width: 100, height: 55)
        let layout = FloatingWindowArea(bounds: bounds, divisions: [fold], occlusions: [camera])
        let desired = CGRect(x: 792, y: 120, width: 108, height: 144)
        let docked = layout.resolve(desired, sideIsLeft: false, docking: .keepsCardVisible)
        #expect(docked == CGRect(x: 792, y: 185, width: 108, height: 144))
        let size = FloatingCardView.handleHitSize
        let handle = CGRect(origin: CGPoint(x: bounds.maxX - size.width, y: desired.midY - size.height / 2), size: size)
        let hidden = layout.resolve(handle, sideIsLeft: false, docking: .keepsCardVisible, prefersOuterEdge: true)
        #expect(hidden.intersection(bounds) == CGRect(origin: CGPoint(x: 856, y: 185), size: size))
        let left = layout.resolve(CGRect(x: 380, y: 10, width: 108, height: 144), docking: .allowsEdgeCollapse)
        let right = layout.resolve(CGRect(x: 425, y: 10, width: 108, height: 144), docking: .allowsEdgeCollapse)
        #expect(left.maxX == fold.minX)
        #expect(right.minX == fold.maxX)
        let large = layout.resolve(CGRect(x: 0, y: 0, width: 600, height: 500), sideIsLeft: true, docking: .keepsCardVisible)
        #expect(large == CGRect(x: 0, y: 0, width: 430, height: 500))
    }

    @Test func adaptiveVideoDocksBelowCameraWhenTheSideStripWouldShrinkIt() {
        let bounds = CGRect(x: 0, y: 0, width: 500, height: 500)
        let camera = CGRect(x: 400, y: 80, width: 44, height: 44)
        let area = FloatingWindowArea(bounds: bounds, occlusions: [camera])
        let placement = FloatingWindowPlacement()
        let frame = area.resolve(sideIsLeft: false, docking: .keepsCardVisible, prefersOuterEdge: false) { maximum in
            let width = min(360, maximum.width, maximum.height * 16 / 9)
            return placement.frame(in: bounds, preferredSize: CGSize(width: width, height: width * 9 / 16))
        }
        #expect(frame.size == CGSize(width: 360, height: 202.5))
        #expect(frame.maxX == bounds.maxX)
        #expect(frame.minY >= camera.maxY)
    }

    @Test func mediaRequestsAreScopedToTheirRoomWindowAndRespectManualExpansion() async throws {
        func presentRoom(in tabs: AppTabBarController) async throws -> (UIViewController, FloatingWindowController) {
            tabs.select(.voiceRoom)
            let section = try #require(tabs.sections[.voiceRoom] as? MediaSection)
            let page = VoiceRoomViewController()
            section.open(page, animated: false)
            let nav = try #require(page.navigationController)
            try #require(await waitForCondition { page.viewIfLoaded?.window != nil && nav.transitionCoordinator == nil })
            tabs.roomFloatingWindowCoordinator.collapseToFloatingWindow(page, room: RoomListing.catalog[0])
            let floating = try #require(tabs.roomFloatingWindowCoordinator.floatingWindow)
            try #require(await waitForCondition { floating.state == .floating })
            return (try #require(section.list.topViewController), floating)
        }

        let firstTabs = AppTabBarController()
        let firstWindow = try makeVisibleTestWindow(rootViewController: firstTabs)
        defer { firstWindow.isHidden = true }
        let (page, first) = try await presentRoom(in: firstTabs)
        let secondTabs = AppTabBarController()
        let secondWindow = try makeVisibleTestWindow(rootViewController: secondTabs)
        defer { secondWindow.isHidden = true }
        let (_, second) = try await presentRoom(in: secondTabs)
        defer { second.close(animated: false) }
        let video = RoomFloatingWindowCoordinator.MediaActivity()
        let audio = RoomFloatingWindowCoordinator.MediaActivity()
        video.update(active: true, from: page)
        audio.update(active: true, from: page)
        video.update(active: false, from: page)
        try #require(await waitForCondition { first.state == .collapsedToEdge })
        #expect(second.state == .floating)
        audio.update(active: false, from: page)
        try #require(await waitForCondition { first.state == .floating })

        first.collapseToEdge(animated: false)
        video.update(active: true, from: page)
        video.update(active: false, from: page)
        #expect(first.state == .collapsedToEdge)
        first.expandFromEdge(animated: false)
        audio.update(active: true, from: page)
        first.expandFromEdge(animated: false)
        video.update(active: true, from: page)
        #expect(first.state == .floating)
        first.close(animated: false)
        let (_, replacement) = try await presentRoom(in: firstTabs)
        replacement.collapseToEdge(animated: false)
        video.update(active: false, from: page)
        audio.update(active: false, from: page)
        #expect(replacement.state == .collapsedToEdge)
        replacement.close(animated: false)
    }

    @Test func publicEdgeAPIReportsLifecycleAndRestoresItsPreviousShape() async throws {
        for edge in [FloatingWindowController.DockingPosition.Edge.leading, .trailing] {
            let page = UIViewController()
            let window = try await makeAppearedTestWindow(rootViewController: page)
            defer { window.isHidden = true }
            let controller = FloatingWindowController(window: window)
            let delegate = CompletionDelegate()
            controller.delegate = delegate
            let content = UIView()
            var config = FloatingWindowController.Configuration()
            config.initialDockingPosition = .init(edge: edge)
            try #require(controller.collapse(page, contentView: content,
                                             configuration: config,
                                             animated: false, onCollapse: {}, onRestore: { _ in false }, onClose: { _ in }))
            let card = try #require(content.superview as? FloatingCardView)
            let frame = card.frame
            controller.collapseToEdge(animated: false)
            controller.collapseToEdge(animated: false)
            card.layoutIfNeeded()
            #expect(card.frame.size == CGSize(width: 44, height: 96))
            #expect(card.frame.minX == 0 || card.frame.maxX == window.bounds.maxX)
            #expect(card.hitTest(CGPoint(x: 1, y: 36), with: nil) === card.revealButton)
            controller.restore(animated: false)
            #expect(controller.state == .collapsedToEdge)
            controller.expandFromEdge(animated: false)
            controller.expandFromEdge(animated: false)
            #expect(card.frame == frame)
            controller.close(animated: false)
            #expect(delegate.states == [.collapsingToFloatingWindow, .floating, .collapsingToEdge, .collapsedToEdge,
                                        .restoring, .collapsedToEdge, .expandingFromEdge, .floating, .closing, .idle])
        }
    }

    @Test func reversingAndClosingInterruptAnEdgeTransition() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        try #require(controller.collapse(page, animated: false, onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        controller.collapseToEdge()
        let interrupted = controller.state == .collapsingToEdge
        controller.expandFromEdge(animated: false)
        #expect(controller.state == .floating)
        if interrupted { #expect(!delegate.states.contains(.collapsedToEdge)) }
        controller.collapseToEdge()
        controller.close(animated: false)
        let completed = delegate.states
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(delegate.states == completed)
        #expect(controller.state == .idle)
    }

    @Test(arguments: [false, true])
    func edgePullShowsMaterialBeforeRoomContent(onLeft: Bool) async throws {
        let page = UIViewController()
        page.view.backgroundColor = .systemBackground
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        var config = FloatingWindowController.Configuration()
        config.initialDockingPosition = .init(edge: onLeft ? .leading : .trailing)
        let content = RoomFloatingWindowContentView(room: RoomListing.catalog[0], title: "浮窗")
        try #require(controller.collapse(page, contentView: content, configuration: config, animated: false,
                                         onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        defer { controller.close(animated: false) }
        let card = try #require(content.superview as? FloatingCardView)
        let overlay = try #require(card.superview)
        let size = card.bounds.size
        controller.collapseToEdge(animated: false)
        let pan = CardTestPan()
        pan.state = .began
        controller.drag(pan)
        let preview = try #require(overlay.subviews.compactMap { $0 as? FloatingEdgePreview }.first)
        let handle = try #require(preview.subviews.compactMap { $0 as? FloatingEdgeHandleView }.first)
        let material = try #require(preview.subviews.first as? UIVisualEffectView)
        #expect(material.effect is UIBlurEffect)
        // 先向内拉，再退回模糊阶段，覆盖手指换向但尚未松开的情况。
        for (index, fraction) in [0.15, 0.4, 0.75, 0.15].enumerated() {
            pan.state = .changed
            pan.movement.x = size.width * fraction * (onLeft ? 1 : -1)
            controller.drag(pan)
            #expect(preview.frame == card.frame)
            #expect(abs(overlay.bounds.intersection(preview.frame).width - size.width * fraction) < 0.01)
            #expect(material.frame.size == size)
            #expect(onLeft ? handle.frame.minX == material.frame.maxX : handle.frame.maxX == material.frame.minX)
            if fraction < 0.2 {
                #expect(card.alpha == 0 && handle.alpha == 1)
            } else if fraction > 0.6 {
                #expect(card.alpha == 1 && handle.alpha == 0)
            } else {
                #expect(card.alpha > 0 && card.alpha < 1)
            }
            if !onLeft && index < 3 {
                let crop = CGRect(x: window.bounds.maxX - size.width - 44, y: preview.frame.minY - 12,
                                  width: size.width + 44, height: size.height + 24)
                let image = UIGraphicsImageRenderer(size: crop.size).image { renderer in
                    renderer.cgContext.translateBy(x: -crop.minX, y: -crop.minY)
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                Attachment.record(try #require(image.pngData()), named: "edge-pull-\(index).png")
            }
        }
        pan.state = .ended
        controller.drag(pan)
        try #require(await waitForCondition { controller.state == .collapsedToEdge })
        #expect(card.alpha == 1 && !card.revealButton.isHidden)
        #expect(!overlay.subviews.contains { $0 is FloatingEdgePreview })
    }

    @Test func hiddenHandleRevealsTheCardBeforeRestoring() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let delegate = CompletionDelegate()
        controller.delegate = delegate
        var restores = 0
        var config = FloatingWindowController.Configuration()
        config.docking = .allowsEdgeCollapse
        #expect(controller.collapse(page, configuration: config, animated: false) {
        } onRestore: { _ in restores += 1; return true } onClose: { _ in })
        let restore = try #require(window.child("floatingWindow.restore") as? UIButton)
        let card = try #require(restore.superview)
        let expandedSize = card.bounds.size
        let action = try #require(restore.accessibilityCustomActions?.first)
        #expect(action.actionHandler?(action) == true)
        let reveal = try #require(window.child("floatingWindow.reveal") as? UIButton)
        window.layoutIfNeeded()
        if controller.state == .collapsingToEdge {
            #expect(card.bounds.size == expandedSize)
        }
        try #require(await waitForCondition { delegate.collapsedAtEdge == [true] })
        #expect(!reveal.isHidden && restore.isHidden)
        #expect(reveal.bounds.width >= 44 && reveal.bounds.height >= 44)
        #expect(delegate.dockFrames == [card.convert(card.bounds, to: window)])
        reveal.sendActions(for: .touchUpInside)
        #expect(reveal.isHidden && !restore.isHidden)
        try #require(await waitForCondition { delegate.collapsedAtEdge == [true, false] })
        #expect(delegate.dockFrames.last == card.convert(card.bounds, to: window))
        #expect(restores == 0)
        // 在下一次贴边动画进行时恢复，旧动画不能再报告停靠完成。
        #expect(action.actionHandler?(action) == true)
        let completedBeforeRestore = delegate.dockFrames.count
        controller.restore(animated: false)
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(delegate.dockFrames.count == completedBeforeRestore)
        #expect(restores == 1)
    }

    @Test func smallFixedCardHasDistinctRestoreAndCloseTargets() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let content = UIView()
        let size = CGSize(width: 64, height: 64)
        var config = FloatingWindowController.Configuration()
        config.preferredContentSize = size
        #expect(controller.collapse(page, contentView: content, configuration: config,
                                    animated: false, onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        let card = try #require(content.superview as? FloatingCardView)
        card.layoutIfNeeded()
        #expect(card.bounds.size == size)
        #expect(card.hitTest(CGPoint(x: 32, y: 32), with: nil) === card.restoreButton)
        #expect(card.hitTest(CGPoint(x: 50, y: 12), with: nil) === card.closeButton)
    }

    @Test func compactCardsCanTuckWithAReachableHandle() {
        let window = CGRect(x: 0, y: 0, width: 400, height: 600)
        let safe = window.insetBy(dx: 4, dy: 4)
        for width: CGFloat in [44, 64] {
            let desired = CGRect(x: -width / 2, y: 60, width: width, height: width)
            let dragged = FloatingWindowArea(bounds: window).resolve(desired, docking: .allowsEdgeCollapse)
            var placement = FloatingWindowPlacement()
            let collapses = placement.dock(dragged, in: safe, windowBounds: window, allowsEdgeCollapse: true, draggedOriginX: desired.minX)
            #expect(collapses)
            #expect(placement.left)
        }
    }

    @Test func adaptiveVideoPreservesAspectRatioOnResizeAndReleasesSizingPolicyOnClose() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page, size: CGSize(width: 580, height: 500))
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let video = UIView()
        var config = FloatingWindowController.Configuration()
        config.contentSizeProvider = { context in
            let width = min(360, context.maximumContentSize.width, context.maximumContentSize.height * 16 / 9)
            return CGSize(width: width, height: width * 9 / 16)
        }
        #expect(controller.collapse(page, contentView: video, configuration: config, animated: false,
                                    onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        let card = try #require(video.superview)
        let original = card.bounds.size
        #expect(original == CGSize(width: 360, height: 202.5))
        window.frame.size.width = 240
        window.layoutIfNeeded()
        card.superview?.layoutIfNeeded()
        #expect(card.bounds.width < original.width)
        #expect(abs(card.bounds.width * 9 / 16 - card.bounds.height) < 0.01)
        window.frame.size.width = 580
        window.layoutIfNeeded()
        card.superview?.layoutIfNeeded()
        #expect(card.bounds.size == original)
        controller.close(animated: false)

        let thumbnail = UIView()
        #expect(controller.collapse(page, contentView: thumbnail, animated: false,
                                    onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        #expect(thumbnail.superview?.bounds.size == CGSize(width: 104, height: 144))
        controller.close(animated: false)
    }

    @Test func contentSizeProviderRemeasuresOnInvalidationAndTraitsButNotOnDrag() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let label = UILabel()
        label.numberOfLines = 0
        label.text = "Initial"
        var measurements = 0
        var traits: UIContentSizeCategory?
        var config = FloatingWindowController.Configuration()
        config.preferredContentSize = CGSize(width: 90, height: 60)
        config.contentSizeProvider = { context in
            measurements += 1
            traits = context.traitCollection.preferredContentSizeCategory
            if label.text == nil { return .zero }
            let width = min(110, context.maximumContentSize.width)
            return CGSize(width: width, height: max(44, label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
        }
        #expect(controller.collapse(page, contentView: label, configuration: config, animated: false,
                                    onCollapse: {}, onRestore: { _ in true }, onClose: { _ in }))
        let card = try #require(label.superview as? FloatingCardView)
        let overlay = try #require(card.superview as? FloatingWindowOverlay)
        overlay.layoutIfNeeded()
        let initialPass = measurements
        #expect(card.bounds.size == CGSize(width: 110, height: 44))
        let pan = CardTestPan()
        pan.state = .began
        controller.drag(pan)
        pan.state = .changed
        pan.movement = CGPoint(x: -80, y: 15)
        controller.drag(pan)
        pan.state = .ended
        controller.drag(pan)
        #expect(measurements == initialPass)

        label.text = String(repeating: "Long caption ", count: 10)
        controller.invalidateContentSize()
        controller.invalidateContentSize()
        #expect(measurements == initialPass)
        overlay.layoutIfNeeded()
        #expect(card.bounds.height > 44)
        let remeasureCount = measurements - initialPass
        #expect(remeasureCount > 0)
        controller.invalidateContentSize()
        overlay.layoutIfNeeded()
        #expect(measurements == initialPass + 2 * remeasureCount)

        overlay.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()
        overlay.layoutIfNeeded()
        #expect(traits == .accessibilityExtraExtraExtraLarge)

        label.text = nil
        controller.invalidateContentSize()
        overlay.layoutIfNeeded()
        #expect(card.bounds.size == config.preferredContentSize)
        controller.close(animated: false)
    }

    @Test func changingWindowSizeConvergesAnInFlightMinimize() async throws {
        let page = UIViewController()
        let window = try await makeAppearedTestWindow(rootViewController: page, size: CGSize(width: 700, height: 600))
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        var config = FloatingWindowController.Configuration()
        config.preferredContentSize = CGSize(width: 110, height: 120)
        #expect(controller.collapse(page, configuration: config) {
        } onRestore: { _ in true } onClose: { _ in })
        let card = try #require(window.child("floatingWindow.card"))
        let overlay = try #require(card.superview)
        let old = overlay.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 4, dy: 4)
        let fraction = (card.frame.minY - old.minY) / (old.height - card.bounds.height)
        window.frame.size = CGSize(width: 375, height: 650)
        window.layoutIfNeeded()
        overlay.layoutIfNeeded()
        let area = overlay.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 4, dy: 4)
        #expect(controller.state == .floating)
        #expect(abs(card.frame.maxX - area.maxX) < 1)
        #expect(abs(card.frame.minY - area.minY - (area.height - card.bounds.height) * fraction) < 1)
        controller.close(animated: false)
    }
}

final class CardTestPan: UIPanGestureRecognizer {
    private var phase: UIGestureRecognizer.State = .possible
    var movement = CGPoint.zero

    override var state: UIGestureRecognizer.State {
        get { phase }
        set { phase = newValue }
    }

    override func translation(in view: UIView?) -> CGPoint { movement }
}

private extension UIView {
    func child(_ identifier: String) -> UIView? {
        if accessibilityIdentifier == identifier { return self }
        for view in subviews {
            if let match = view.child(identifier) { return match }
        }
        return nil
    }
}

private final class CardTrackingView: UIView {
    weak var tracked: UIView?
    var lastCardFrame: CGRect?

    override func willRemoveSubview(_ subview: UIView) {
        if subview === tracked { lastCardFrame = subview.frame }
        super.willRemoveSubview(subview)
    }
}

/// UIKit's built-in Zoom owns its interaction. Use the test delegate's transition
/// for this pop so the test can drive and cancel it through public UIKit APIs.
@available(iOS 18, *)
private final class InteractivePopNavigationController: UINavigationController {
    override func popViewController(animated: Bool) -> UIViewController? {
        if delegate is InteractivePop { topViewController?.preferredTransition = nil }
        return super.popViewController(animated: animated)
    }
}

/// Supplies an interactive pop so the test can cancel a real navigation transition.
@MainActor
private final class InteractivePop: NSObject, UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning {
    let interaction = UIPercentDrivenInteractiveTransition()

    func navigationController(_ navigationController: UINavigationController, animationControllerFor operation: UINavigationController.Operation,
                              from fromVC: UIViewController, to toVC: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        operation == .pop ? self : nil
    }

    func navigationController(_ navigationController: UINavigationController,
                              interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning)
        -> (any UIViewControllerInteractiveTransitioning)? { interaction }

    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0.25 }

    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        guard let from = transitionContext.view(forKey: .from), let to = transitionContext.view(forKey: .to) else {
            transitionContext.completeTransition(false)
            return
        }
        transitionContext.containerView.insertSubview(to, belowSubview: from)
        UIView.animate(withDuration: transitionDuration(using: transitionContext)) {
            from.alpha = 0
        } completion: { _ in
            from.alpha = 1
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
        }
    }
}

@MainActor
private final class CompletionDelegate: FloatingWindowControllerDelegate {
    var states: [FloatingWindowController.State] = []

    func floatingWindowController(_ controller: FloatingWindowController, didChangeStateFrom oldState: FloatingWindowController.State,
                                  to newState: FloatingWindowController.State) {
        #expect(controller.state == newState)
        #expect(oldState == (states.last ?? .idle))
        states.append(newState)
    }

    var dockFrames: [CGRect] = []
    var collapsedAtEdge: [Bool] = []

    func floatingWindowController(_ controller: FloatingWindowController, didDock page: UIViewController,
                                  frameInWindow: CGRect, isCollapsedToEdge: Bool) {
        #expect(controller.state == (isCollapsedToEdge ? .collapsedToEdge : .floating))
        #expect(shown.last === page)
        dockFrames.append(frameInWindow)
        collapsedAtEdge.append(isCollapsedToEdge)
    }

    var cancelledCollapses: [UIViewController] = []

    func floatingWindowController(_ controller: FloatingWindowController, didCancelCollapseOf page: UIViewController) {
        #expect(controller.state == .idle)
        cancelledCollapses.append(page)
    }

    var showRequests: [UIViewController] = []
    var restoreRequests: [UIViewController] = []
    var draggedPages: [UIViewController] = []
    var dragFrames: [CGRect] = []
    var startFrames: [CGRect] = []
    var endFrames: [CGRect] = []
    var endReasons: [FloatingWindowController.DragEndReason] = []

    func floatingWindowController(_ controller: FloatingWindowController, didBeginDragging page: UIViewController, frameInWindow: CGRect) {
        #expect(shown.last === page)
        startFrames.append(frameInWindow)
    }

    func floatingWindowController(_ controller: FloatingWindowController, didEndDragging page: UIViewController,
                                  frameInWindow: CGRect, reason: FloatingWindowController.DragEndReason) {
        #expect(shown.last === page)
        endFrames.append(frameInWindow)
        endReasons.append(reason)
    }

    func floatingWindowController(_ controller: FloatingWindowController, willCollapse page: UIViewController) {
        #expect(controller.state == .collapsingToFloatingWindow)
        showRequests.append(page)
    }

    func floatingWindowController(_ controller: FloatingWindowController, willRestore page: UIViewController) {
        #expect(controller.state == .restoring)
        restoreRequests.append(page)
    }

    func floatingWindowController(_ controller: FloatingWindowController, didDrag page: UIViewController, frameInWindow: CGRect) {
        #expect(controller.state == .floating)
        draggedPages.append(page)
        dragFrames.append(frameInWindow)
    }

    var shown: [UIViewController] = []
    var restored: [UIViewController] = []
    var closed: [UIViewController] = []
    var failedPages: [UIViewController] = []
    var failures: [FloatingWindowController.RestoreFailureReason] = []

    func floatingWindowController(_ controller: FloatingWindowController, didClose page: UIViewController) {
        #expect(controller.state == .idle)
        closed.append(page)
    }

    func floatingWindowController(_ controller: FloatingWindowController, didFailToRestore page: UIViewController,
                                  reason: FloatingWindowController.RestoreFailureReason) {
        if reason == .hostDeclined || reason == .navigationUnavailable || reason == .navigationCancelled {
            #expect(controller.state == .floating || controller.state == .collapsedToEdge)
        } else {
            #expect(controller.state == .idle)
        }
        failures.append(reason)
        failedPages.append(page)
    }

    func floatingWindowController(_ controller: FloatingWindowController, didCollapse page: UIViewController) {
        #expect(controller.state == .floating)
        shown.append(page)
    }

    func floatingWindowController(_ controller: FloatingWindowController, didRestore page: UIViewController) {
        #expect(controller.state == .idle)
        restored.append(page)
    }
}

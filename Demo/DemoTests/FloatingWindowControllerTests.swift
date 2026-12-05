import QuickLayoutKit
@testable import QuickLayoutKitUIKit
import Testing
import UIKit
@testable import Demo

@MainActor
@Suite(.serialized)
struct FloatingWindowControllerTests {
    @Test func manualDockSurvivesControllerAndDirectionChanges() throws {
        let page = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: page)
        let key = UUID().uuidString
        defer {
            window.isHidden = true
            UserDefaults.standard.removeObject(forKey: key)
        }
        func present(_ position: FloatingWindowController.DockingPosition? = nil) throws -> (FloatingWindowController, UIView) {
            let controller = FloatingWindowController(window: window, positionStorageKey: key)
            let content = UIView()
            try #require(controller.minimize(page, contentView: content, configuration: .init(initialDockingPosition: position), animated: false,
                                             onMinimize: {}, onRestore: { _ in true }, onClose: { _ in }))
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
        let window = try makeVisibleTestWindow(rootViewController: nav)
        defer { window.isHidden = true }
        nav.pushViewController(page, animated: false)
        let source = UIView(frame: CGRect(x: 20, y: 100, width: 180, height: 100))
        source.backgroundColor = .systemOrange
        page.view.addSubview(source)
        try #require(await waitForCondition { source.window === window })
        let controller = FloatingWindowController(window: window)
        var restores = 0
        var canRestore = false
        let started = controller.minimize(page, sourceView: source, animated: false) {
            nav.popViewController(animated: false)
        } onRestore: { original in
            guard canRestore else { return false }
            #expect(original === page)
            restores += 1
            nav.pushViewController(original, animated: false)
            return true
        } onClose: { _ in Issue.record("Unexpected close") }
        #expect(started)
        #expect(controller.state == .minimized)
        let button = try #require(window.child("floatingWindow.restore") as? UIButton)
        let card = try #require(button.superview)
        let thumbnail = try #require(card.subviews.compactMap { $0 as? UIImageView }.first)
        #expect(thumbnail.image?.size == source.bounds.size)
        let point = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        #expect(window.hitTest(point, with: nil)?.isDescendant(of: nav.view) == true)
        controller.restore(animated: false)
        #expect(controller.state == .minimized)
        canRestore = true
        controller.restore(animated: false)
        controller.restore(animated: false)
        #expect(restores == 1)
        #expect(await waitForCondition { controller.state == .idle })
        #expect(nav.topViewController === page)
        #expect(card.window == nil)
    }

    @Test func customContentAndCloseAreIndependentAndScopedToOneWindow() throws {
        let page = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: page)
        let other = try makeVisibleTestWindow(rootViewController: UIViewController())
        defer { window.isHidden = true; other.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let content = UIView()
        let action = UISwitch(frame: CGRect(x: 5, y: 55, width: 55, height: 32))
        content.addSubview(action)
        var closes = 0
        #expect(controller.minimize(page, contentView: content, animated: false) {
        } onRestore: { _ in false } onClose: { _ in closes += 1 })
        window.layoutIfNeeded()
        let card = try #require(content.superview)
        card.layoutIfNeeded()
        #expect(window.hitTest(action.convert(CGPoint(x: 20, y: 15), to: window), with: nil)?.isDescendant(of: action) == true)
        #expect(other.child("floatingWindow.close") == nil)
        #expect(!controller.minimize(page, onMinimize: {}, onRestore: { _ in false }, onClose: { _ in }))
        let close = try #require(window.child("floatingWindow.close") as? UIButton)
        #expect(close.bounds.width >= 44 && close.bounds.height >= 44)
        close.sendActions(for: .touchUpInside)
        controller.close(animated: false)
        controller.close(animated: false)
        #expect(closes == 1)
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
            let visible = layout.resolve(desired, docking: .visible)
            #expect(area.contains(visible))
            let tucked = layout.resolve(desired, docking: .allowsHiding)
            placement.dock(tucked, in: area, windowBounds: area, allowsHiding: true)
            #expect(placement.hiddenAtEdge)
            let resized = CGRect(x: 40, y: 22, width: 650, height: 340)
            let hidden = placement.frame(in: resized, preferredSize: size)
            #expect(hidden.intersection(resized).width == 44)
            #expect(placement.left == left)
            placement.hiddenAtEdge = false
            let revealed = placement.frame(in: resized, preferredSize: size)
            #expect(resized.contains(revealed))
            #expect(hidden.minY == revealed.minY)
        }
    }

    @Test func dragCanReachWindowCornersAndSettlesInsideSafeAreaOnReleaseOrCancellation() throws {
        for topLeft in [true, false] {
            let page = UIViewController()
            let window = try makeVisibleTestWindow(rootViewController: page)
            defer { window.isHidden = true }
            let controller = FloatingWindowController(window: window)
            let content = UIView()
            #expect(controller.minimize(page, contentView: content, animated: false,
                                        onMinimize: {}, onRestore: { _ in true }, onClose: { _ in }))
            let card = try #require(content.superview as? FloatingWindowCardView)
            let overlay = try #require(card.superview as? FloatingWindowOverlay)
            let size = card.bounds.size
            let initialFrame = card.frame
            let windowBounds = overlay.bounds
            let target = CGPoint(x: topLeft ? windowBounds.minX : windowBounds.maxX - size.width,
                                 y: topLeft ? windowBounds.minY : windowBounds.maxY - size.height)
            let pan = CardTestPan()
            pan.state = .began
            controller.drag(pan)
            pan.movement = CGPoint(x: target.x - card.frame.minX, y: target.y - card.frame.minY)
            pan.state = .changed
            controller.drag(pan)
            let desired = CGRect(origin: target, size: size)
            #expect(card.frame == overlay.dragArea.resolve(desired, docking: .visible))
            let safe = overlay.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 4, dy: 4)
            #expect(!safe.contains(card.frame))

            pan.state = topLeft ? .ended : .cancelled
            controller.drag(pan)
            #expect(safe.contains(card.frame))
            if pan.state == .cancelled {
                #expect(card.frame == initialFrame)
            } else {
                #expect(card.frame == overlay.dockingArea.resolve(desired, sideIsLeft: topLeft, docking: .visible))
            }
            #expect(!card.restoreButton.isHidden)
            controller.close(animated: false)
        }
    }

    @Test func draggingIntoASideInsetDoesNotHideTheCard() {
        let window = CGRect(x: 0, y: 0, width: 800, height: 400)
        let safe = window.insetBy(dx: 60, dy: 20)
        for left in [true, false] {
            var placement = FloatingWindowPlacement()
            var card = CGRect(x: left ? window.minX : window.maxX - 108, y: 90, width: 108, height: 144)
            placement.dock(card, in: safe, windowBounds: window, allowsHiding: true)
            #expect(!placement.hiddenAtEdge)
            #expect(safe.contains(placement.frame(in: safe, preferredSize: card.size)))
            card.origin.x += left ? -30 : 30
            placement.dock(card, in: safe, windowBounds: window, allowsHiding: true)
            #expect(placement.hiddenAtEdge)
        }
    }

    @Test func horizontalFoldKeepsDockedCardAndHandleOnTheNearestUsableSide() {
        let bounds = CGRect(x: 4, y: 8, width: 660, height: 920)
        let division = CGRect(x: 0, y: 448, width: 668, height: 44)
        let layout = FloatingWindowArea(bounds: bounds, divisions: [division])
        for left in [true, false] {
            let x = left ? bounds.minX : bounds.maxX - 108
            let desired = CGRect(x: x, y: 370, width: 108, height: 144)
            let card = layout.resolve(desired, sideIsLeft: left, docking: .visible)
            #expect(card == desired.offsetBy(dx: 0, dy: division.minY - desired.maxY))
            let hidden = layout.resolve(desired, sideIsLeft: left, docking: .allowsHiding, hidden: true)
            #expect(hidden.intersection(bounds).width == 44)
            #expect(hidden.maxY == division.minY)
            let lower = layout.resolve(desired.offsetBy(dx: 0, dy: 70), docking: .visible)
            #expect(lower.minY == division.maxY)
            #expect(!layout.canAnimate(from: card, to: lower))
            #expect(layout.resolve(lower, docking: .visible) == lower)
        }
    }

    @Test func bookFoldAndCameraPreserveCardSizeAndOnlyHideAtTheWindowEdge() {
        let bounds = CGRect(x: 0, y: 0, width: 900, height: 600)
        let fold = CGRect(x: 430, y: 0, width: 40, height: 600)
        let camera = CGRect(x: 800, y: 130, width: 100, height: 55)
        let layout = FloatingWindowArea(bounds: bounds, divisions: [fold], occlusions: [camera])
        let desired = CGRect(x: 792, y: 120, width: 108, height: 144)
        let docked = layout.resolve(desired, sideIsLeft: false, docking: .visible)
        #expect(docked == CGRect(x: 792, y: 185, width: 108, height: 144))
        let hidden = layout.resolve(desired, sideIsLeft: false, docking: .allowsHiding, hidden: true)
        #expect(hidden.intersection(bounds) == CGRect(x: 856, y: 185, width: 44, height: 144))
        let left = layout.resolve(CGRect(x: 380, y: 10, width: 108, height: 144), docking: .allowsHiding)
        let right = layout.resolve(CGRect(x: 425, y: 10, width: 108, height: 144), docking: .allowsHiding)
        #expect(left.maxX == fold.minX)
        #expect(right.minX == fold.maxX)
        let large = layout.resolve(CGRect(x: 0, y: 0, width: 600, height: 500), sideIsLeft: true, docking: .visible)
        #expect(large == CGRect(x: 0, y: 0, width: 430, height: 500))
        let tuckedLarge = layout.resolve(CGRect(x: 0, y: 0, width: 600, height: 500), sideIsLeft: false,
                                        docking: .allowsHiding, hidden: true)
        #expect(tuckedLarge.minX == bounds.maxX - 44)
        #expect(tuckedLarge.intersection(bounds).width == 44)
    }

    @Test func adaptiveVideoDocksBelowCameraWhenTheSideStripWouldShrinkIt() {
        let bounds = CGRect(x: 0, y: 0, width: 500, height: 500)
        let camera = CGRect(x: 400, y: 80, width: 44, height: 44)
        let area = FloatingWindowArea(bounds: bounds, occlusions: [camera])
        let placement = FloatingWindowPlacement()
        let frame = area.resolve(sideIsLeft: false, docking: .visible, hidden: false) { maximum in
            let width = min(360, maximum.width, maximum.height * 16 / 9)
            return placement.frame(in: bounds, preferredSize: CGSize(width: width, height: width * 9 / 16))
        }
        #expect(frame.size == CGSize(width: 360, height: 202.5))
        #expect(frame.maxX == bounds.maxX)
        #expect(frame.minY >= camera.maxY)
    }

    @Test func hiddenHandleRevealsTheCardBeforeRestoring() throws {
        let page = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        var restores = 0
        #expect(controller.minimize(page, configuration: .init(docking: .allowsHiding), animated: false) {
        } onRestore: { _ in restores += 1; return true } onClose: { _ in })
        let restore = try #require(window.child("floatingWindow.restore") as? UIButton)
        let action = try #require(restore.accessibilityCustomActions?.first)
        #expect(action.actionHandler?(action) == true)
        let reveal = try #require(window.child("floatingWindow.reveal") as? UIButton)
        window.layoutIfNeeded()
        #expect(!reveal.isHidden && restore.isHidden)
        #expect(reveal.bounds.width >= 44 && reveal.bounds.height >= 44)
        reveal.sendActions(for: .touchUpInside)
        #expect(reveal.isHidden && !restore.isHidden)
        #expect(restores == 0)
        controller.restore(animated: false)
        #expect(restores == 1)
    }

    @Test func smallFixedCardHasDistinctRestoreAndCloseTargets() throws {
        let page = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let content = UIView()
        let size = CGSize(width: 64, height: 64)
        #expect(controller.minimize(page, contentView: content, configuration: .init(preferredContentSize: size),
                                    animated: false, onMinimize: {}, onRestore: { _ in true }, onClose: { _ in }))
        let card = try #require(content.superview as? FloatingWindowCardView)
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
            let dragged = FloatingWindowArea(bounds: window).resolve(desired, docking: .allowsHiding)
            var placement = FloatingWindowPlacement()
            placement.dock(dragged, in: safe, windowBounds: window, allowsHiding: true, draggedOriginX: desired.minX)
            #expect(placement.hiddenAtEdge)
            #expect(placement.frame(in: safe, preferredSize: desired.size).intersection(safe).width == 44)
        }
    }

    @Test func adaptiveVideoPreservesAspectRatioOnResizeAndReleasesSizingPolicyOnClose() throws {
        let page = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: page, size: CGSize(width: 580, height: 500))
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let video = UIView()
        var config = FloatingWindowController.Configuration()
        config.contentSizeProvider = { context in
            let width = min(360, context.maximumContentSize.width, context.maximumContentSize.height * 16 / 9)
            return CGSize(width: width, height: width * 9 / 16)
        }
        #expect(controller.minimize(page, contentView: video, configuration: config, animated: false,
                                    onMinimize: {}, onRestore: { _ in true }, onClose: { _ in }))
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
        #expect(controller.minimize(page, contentView: thumbnail, animated: false,
                                    onMinimize: {}, onRestore: { _ in true }, onClose: { _ in }))
        #expect(thumbnail.superview?.bounds.size == CGSize(width: 104, height: 144))
        controller.close(animated: false)
    }

    @Test func contentSizeProviderRemeasuresOnInvalidationAndTraitsButNotOnDrag() throws {
        let page = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        let label = UILabel()
        label.numberOfLines = 0
        label.text = "Initial"
        var measurements = 0
        var traits: UIContentSizeCategory?
        let config = FloatingWindowController.Configuration(preferredContentSize: CGSize(width: 90, height: 60),
                                                            contentSizeProvider: { context in
            measurements += 1
            traits = context.traitCollection.preferredContentSizeCategory
            if label.text == nil { return .zero }
            let width = min(110, context.maximumContentSize.width)
            return CGSize(width: width, height: max(44, label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
        })
        #expect(controller.minimize(page, contentView: label, configuration: config, animated: false,
                                    onMinimize: {}, onRestore: { _ in true }, onClose: { _ in }))
        let card = try #require(label.superview as? FloatingWindowCardView)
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

    @Test func changingWindowSizeConvergesAnInFlightMinimize() throws {
        let page = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: page, size: CGSize(width: 700, height: 600))
        defer { window.isHidden = true }
        let controller = FloatingWindowController(window: window)
        #expect(controller.minimize(page, configuration: .init(preferredContentSize: CGSize(width: 110, height: 120))) {
        } onRestore: { _ in true } onClose: { _ in })
        let card = try #require(window.child("floatingWindow.card"))
        let overlay = try #require(card.superview)
        let old = overlay.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 4, dy: 4)
        let fraction = (card.frame.minY - old.minY) / (old.height - card.bounds.height)
        window.frame.size = CGSize(width: 375, height: 650)
        window.layoutIfNeeded()
        overlay.layoutIfNeeded()
        let area = overlay.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 4, dy: 4)
        #expect(controller.state == .minimized)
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

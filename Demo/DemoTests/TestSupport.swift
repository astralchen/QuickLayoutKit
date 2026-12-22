import AVFAudio
import CoreGraphics
import Testing
import UIKit
import AppLocalization
import QuickLayoutKit
import StickyPagerKit
@_spi(Testing) import QuickLayoutKitUIKit
@testable import Demo

extension ApplicationTests {
    func layout(
        _ viewController: LocalizedQuickLayoutHostingController,
        in navigationController: UINavigationController
    ) {
        navigationController.view.setNeedsLayout()
        navigationController.view.layoutIfNeeded()
        viewController.view.setNeedsLayout()
        viewController.view.layoutIfNeeded()
    }
}

@MainActor
@discardableResult
func applyVoiceRoomSnapshot(
    to viewController: VoiceRoomViewController,
    roomMode: RoomMode,
    audienceSeatState: AudienceSeatState
) -> Bool {
    let current = viewController.viewModel.state.snapshot
    let assignments = VoiceRoomViewModel.fixtureAssignments(
        for: roomMode
    )
    return viewController.viewModel.consumeStageSnapshot(
        RoomStageSnapshot(
            revision: current.revision + 1,
            roomMode: roomMode,
            audienceSeatState: audienceSeatState,
            assignments: assignments,
            capabilities: RoomCapability.defaults(
                for: roomMode
            )
        )
    )
}

/// 测试专用的可控关注接口，用于分别断言请求开始、成功和失败状态。
@MainActor
final class ControlledFollowRequestHandler:
    FollowRequestHandling {

    private enum RequestError: Error {
        case failed
    }

    private var continuation: CheckedContinuation<Void, Error>?
    private(set) var requestedStates: [Bool] = []

    func updateFollowing(_ isFollowing: Bool) async throws {
        requestedStates.append(isFollowing)
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
        }
    }

    func succeed() {
        continuation?.resume()
        continuation = nil
    }

    func fail() {
        continuation?.resume(throwing: RequestError.failed)
        continuation = nil
    }
}

@MainActor
func applyTestLayoutDirection(_ direction: UIUserInterfaceLayoutDirection, to controller: UIViewController) {
    // 独立页面方向用例直接建立原生 trait 边界，不借用旧版本的逐页语义覆盖。
    if #available(iOS 17.0, *) {
        controller.traitOverrides.layoutDirection = direction == .rightToLeft ? .rightToLeft : .leftToRight
        controller.updateTraitsIfNeeded()
        // 离屏页面测试没有 Scene；在其根视图建立明确的原生 trait 边界。
        controller.view.traitOverrides.layoutDirection = direction == .rightToLeft ? .rightToLeft : .leftToRight
        controller.view.updateTraitsIfNeeded()
    } else {
        controller.view.semanticContentAttribute = direction == .rightToLeft ? .forceRightToLeft : .forceLeftToRight
    }
}

@MainActor
func applyTestLayoutDirection(_ direction: UIUserInterfaceLayoutDirection, to view: UIView) {
    if #available(iOS 17.0, *) {
        view.traitOverrides.layoutDirection = direction == .rightToLeft ? .rightToLeft : .leftToRight
        view.updateTraitsIfNeeded()
    } else {
        view.semanticContentAttribute = direction == .rightToLeft ? .forceRightToLeft : .forceLeftToRight
    }
    view.setNeedsLayout()
}

@MainActor
func makeVisibleLocalizedTestWindow(
    rootViewController: UIViewController,
    size: CGSize? = nil,
    semanticContentAttribute: UISemanticContentAttribute = .unspecified,
    contentSizeCategory: UIContentSizeCategory? = nil
) throws -> UIWindow {
    let window = try makeVisibleTestWindow(
        rootViewController: rootViewController,
        size: size,
        semanticContentAttribute: semanticContentAttribute,
        contentSizeCategory: contentSizeCategory
    )
    // 测试创建并拥有的窗口显式参与内容与方向事务；协调器弱持有窗口。
    Localization.register(window: window)
    return window
}

@MainActor
func makeVisibleTestWindow(
    rootViewController: UIViewController,
    size: CGSize? = nil,
    semanticContentAttribute: UISemanticContentAttribute = .unspecified,
    contentSizeCategory: UIContentSizeCategory? = nil
) throws -> UIWindow {
    let windowScene = try #require(
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
    )
    let window = UIWindow(windowScene: windowScene)
    let sceneSize: CGSize
    if #available(iOS 26.0, *) {
        sceneSize = windowScene.effectiveGeometry.coordinateSpace.bounds.size
    } else {
        sceneSize = windowScene.coordinateSpace.bounds.size
    }
    window.frame = CGRect(
        origin: .zero,
        size: size ?? sceneSize
    )
    window.semanticContentAttribute = semanticContentAttribute
    if let contentSizeCategory {
        if #available(iOS 17.0, *) {
            rootViewController.traitOverrides.preferredContentSizeCategory = contentSizeCategory
            window.rootViewController = rootViewController
        } else {
            let container = UIViewController()
            window.rootViewController = container
            container.addChild(rootViewController)
            container.setOverrideTraitCollection(
                UITraitCollection(preferredContentSizeCategory: contentSizeCategory),
                forChild: rootViewController
            )
            container.view.addSubview(rootViewController.view)
            rootViewController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            rootViewController.didMove(toParent: container)
        }
    } else {
        window.rootViewController = rootViewController
    }
    window.isHidden = false
    rootViewController.view.frame = window.bounds
    rootViewController.view.setNeedsLayout()
    rootViewController.view.layoutIfNeeded()
    return window
}

final class TestAppearanceProbe: UIViewController {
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

/// view.window 在 viewDidAppear 之前就可能非空。等待初始页面完成显示后再操作导航栈或释放窗口。
@MainActor
func makeAppearedTestWindow(
    rootViewController: UIViewController,
    size: CGSize? = nil,
    contentSizeCategory: UIContentSizeCategory? = nil
) async throws -> UIWindow {
    // 将探针挂到内容页，不能直接往 UIKit 管理的导航、标签或分栏容器添加子控制器。
    let navigation: UINavigationController?
    if let tabs = rootViewController as? AppTabBarController {
        navigation = tabs.sections[tabs.selectedFeature]?.list
    } else if let split = rootViewController as? AdaptiveSplitViewController {
        navigation = split.section.list
    } else {
        navigation = rootViewController as? UINavigationController
    }
    let page: UIViewController
    if let navigation {
        if navigation.viewControllers.isEmpty { navigation.loadViewIfNeeded() }
        page = try #require(navigation.topViewController)
    } else if let pager = rootViewController as? StickyPagerKit.PageViewController {
        // 分页容器只向当前选中页转发显示事件，探针需要随该页一起显示。
        pager.loadViewIfNeeded()
        page = try #require(pager.selectedViewController)
    } else {
        page = rootViewController
    }
    let probe = TestAppearanceProbe()
    page.addChild(probe)
    probe.view.frame = .zero
    page.view.addSubview(probe.view)
    probe.didMove(toParent: page)
    defer {
        probe.willMove(toParent: nil)
        probe.view.removeFromSuperview()
        probe.removeFromParent()
    }
    // 在首次显示前应用字体大小，保持语言和导航测试的初始环境。
    let window = try makeVisibleTestWindow(
        rootViewController: rootViewController, size: size, contentSizeCategory: contentSizeCategory
    )
    let appeared = await waitForCondition { probe.hasAppeared }
    if !appeared { window.isHidden = true }
    try #require(appeared)
    return window
}

@MainActor
func activate(_ control: UIControl) {
    if let button = control as? QuickLayoutButton {
        button.performAction()
    } else {
        control.sendActions(for: .touchUpInside)
    }
}

/// 在请求焦点前开始监听。布局指南在动画开始时就会到达目标位置，
/// 这时立即收起键盘，UIKit 的下一次弹出框布局仍可能避让上一帧的键盘。
@MainActor
final class TestKeyboard: NSObject {
    private var shown = false
    private var hidden = false

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didShow), name: UIResponder.keyboardDidShowNotification, object: nil)
        center.addObserver(self, selector: #selector(willHide), name: UIResponder.keyboardWillHideNotification, object: nil)
        center.addObserver(self, selector: #selector(didHide), name: UIResponder.keyboardDidHideNotification, object: nil)
    }

    @objc private func didShow() { shown = true }
    @objc private func willHide() { shown = false }
    @objc private func didHide() { hidden = true }

    func dismiss(in window: UIWindow) async {
        // 外接键盘下可能没有显示和收起通知。
        let wasShown = await waitForCondition { shown }
        hidden = false
        window.endEditing(true)
        if wasShown {
            #expect(await waitForCondition { hidden })
        }
        if let view = window.rootViewController?.viewIfLoaded {
            #expect(await waitForCondition { view.keyboardLayoutGuide.layoutFrame.height <= view.safeAreaInsets.bottom + 1 })
        }
    }
}

@MainActor
func waitForCondition(
    attempts: Int = 200,
    _ condition: () -> Bool
) async -> Bool {
    for _ in 0..<attempts {
        if condition() {
            return true
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return condition()
}

func isHorizontalMirror(
    _ frame: CGRect,
    of originalFrame: CGRect,
    in containerWidth: CGFloat,
    tolerance: CGFloat = 1
) -> Bool {
    abs(frame.midX - (containerWidth - originalFrame.midX)) < tolerance
        && abs(frame.midY - originalFrame.midY) < tolerance
        && abs(frame.width - originalFrame.width) < tolerance
        && abs(frame.height - originalFrame.height) < tolerance
}

extension CGPoint {
    func approximatelyEquals(
        _ other: CGPoint,
        tolerance: CGFloat = 1
    ) -> Bool {
        abs(x - other.x) < tolerance
            && abs(y - other.y) < tolerance
    }
}

extension CGRect {
    func approximatelyEquals(
        _ other: CGRect,
        tolerance: CGFloat = 1
    ) -> Bool {
        abs(minX - other.minX) < tolerance
            && abs(minY - other.minY) < tolerance
            && abs(width - other.width) < tolerance
            && abs(height - other.height) < tolerance
    }
}

extension String {
    /// Foundation may add Unicode bidi-isolation marks around formatted
    /// substitutions on newer SDKs. They are correct for rendering but should
    /// not make localized copy assertions SDK-dependent.
    var removingBidiIsolationMarks: String {
        replacingOccurrences(of: "\u{2066}", with: "")
            .replacingOccurrences(of: "\u{2067}", with: "")
            .replacingOccurrences(of: "\u{2068}", with: "")
            .replacingOccurrences(of: "\u{2069}", with: "")
    }
}

extension UIView {
    func allSubviews<T: UIView>(of type: T.Type) -> [T] {
        subviews.flatMap { subview -> [T] in
            var matches: [T] = []
            if let typed = subview as? T {
                matches.append(typed)
            }
            matches.append(contentsOf: subview.allSubviews(of: type))
            return matches
        }
    }
}

/// 等待 UIKit 完成首次显示，避免短用例在显示转场尚未结束时隐藏测试窗口。
@MainActor
final class ChatAppearanceProbe: UIViewController {
    private(set) var appeared = false

    func waitForAppearance(in window: UIWindow) async throws {
        let ready = await waitForCondition { self.appeared }
        if !ready { window.isHidden = true }
        try #require(ready)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared = true
    }
}

/// 在原有控制器下观察首次显示，不改变导航栈、窗口大小或键盘焦点。
@MainActor
func makeAppearedChatWindow(rootViewController root: UIViewController, size: CGSize? = nil) async throws -> UIWindow {
    let page = (root as? UINavigationController)?.topViewController ?? root
    let probe = ChatAppearanceProbe()
    page.addChild(probe)
    probe.view.frame = .zero
    page.view.addSubview(probe.view)
    probe.didMove(toParent: page)
    defer {
        probe.willMove(toParent: nil)
        probe.view.removeFromSuperview()
        probe.removeFromParent()
    }
    let window = try makeVisibleTestWindow(rootViewController: root, size: size)
    try await probe.waitForAppearance(in: window)
    return window
}

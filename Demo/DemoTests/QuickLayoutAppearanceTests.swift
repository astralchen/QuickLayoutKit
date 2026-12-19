import QuickLayout
import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct QuickLayoutAppearanceTests {
    private final class Host: QuickLayoutView {
        let button = UIButton(type: .custom)
        var showsButton = false

        override var body: Layout {
            VStack {
                if showsButton {
                    button.frame(width: 44, height: 44)
                }
            }
        }
    }

    /// 淡入期间按钮恢复可用时，展示层应跟随新的透明度，不能停留在插入时的值。
    @Test func buttonReflectsAlphaChangedDuringAppearance() async throws {
        let controller = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: controller)
        defer { window.isHidden = true }

        let host = Host(frame: CGRect(x: 32, y: 120, width: 200, height: 100))
        controller.view.addSubview(host)
        host.layoutIfNeeded()
        // 等待首次挂载完成，确保本次测试走动态插入动画。
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }

        let button = host.button
        button.alpha = 0.4
        host.showsButton = true
        host.setNeedsQuickLayout()
        UIView.animate(withDuration: 0.2) { host.layoutIfNeeded() }
        try #require(button.layer.animationKeys()?.isEmpty == false)
        button.alpha = 1

        // 直接观察展示层，仅读模型值无法发现已可点击但仍半透明的回归。
        let restored = await waitForCondition {
            guard let opacity = button.layer.presentation()?.opacity else { return false }
            return abs(opacity - 1) < 0.01
        }
        #expect(restored)
        #expect(host.hitTest(button.center, with: nil) === button)
    }
}

import UIKit

/// 页面只声明 toolbarItems。目录栈和详情栈各自管理自己的系统工具栏。
class AppNavigationController: UINavigationController, UINavigationControllerDelegate {
    weak var listSection: NavigationSection?
    private var toolbarObservation: NSKeyValueObservation?

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
    }

    func navigationController(_ navigationController: UINavigationController, willShow page: UIViewController, animated: Bool) {
        toolbarObservation = nil
        updateToolbar(for: page, animated: animated)
        listSection?.updateTabBarVisibility(showingDetail: page !== viewControllers.first, animated: animated)
    }

    func navigationController(_ navigationController: UINavigationController, didShow page: UIViewController, animated: Bool) {
        // 交互式返回可能取消，按最终显示的页面恢复两种底栏。
        updateToolbar(for: page, animated: false)
        listSection?.updateTabBarVisibility()
        toolbarObservation = page.observe(\.toolbarItems) { [weak self] page, _ in
            MainActor.assumeIsolated {
                self?.toolbarItemsDidChange(on: page, animated: false)
            }
        }
    }

    func toolbarItemsDidChange(on page: UIViewController, animated: Bool) {
        guard topViewController === page, toolbarObservation != nil else { return }
        updateToolbar(for: page, animated: animated)
    }

    private func updateToolbar(for page: UIViewController, animated: Bool) {
        let hidden = page.toolbarItems?.isEmpty ?? true
        if isToolbarHidden != hidden { setToolbarHidden(hidden, animated: animated) }
    }
}

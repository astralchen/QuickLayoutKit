import UIKit

extension UITabBarController {
    /// 替换控制器管理的页面，按声明顺序展示。重排时保留仍在列表中的选中页面。
    public func setViewControllers(
        animated: Bool = false,
        @QuickLayoutBarContentBuilder<UIViewController> content: () -> [UIViewController]
    ) {
        setViewControllers(content(), animated: animated)
    }

    /// 安装原生标签，支持 `UITabGroup` 和 `UISearchTab`。
    @available(iOS 18.0, *)
    public func setTabs(
        animated: Bool = false,
        @QuickLayoutBarContentBuilder<UITab> content: () -> [UITab]
    ) {
        setTabs(content(), animated: animated)
    }
}

extension UITabBar {
    /// 替换独立标签栏的标签项。控制器管理的标签栏可通过控制器的 `setViewControllers` 或 `setTabs` 更新。
    public func setItems(
        animated: Bool = false,
        @QuickLayoutBarContentBuilder<UITabBarItem> content: () -> [UITabBarItem]
    ) {
        setItems(content(), animated: animated)
    }
}

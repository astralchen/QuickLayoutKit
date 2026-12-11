import UIKit

extension UINavigationItem {
    /// 为当前页面的标准、紧凑以及各自的滚动边缘状态设置完整外观。
    /// 传入 `nil` 时四个状态均恢复继承导航栏的设置。
    public func setNavigationBarAppearance(_ appearance: UINavigationBarAppearance?) {
        standardAppearance = appearance
        compactAppearance = appearance
        scrollEdgeAppearance = appearance
        compactScrollEdgeAppearance = appearance
    }
}

/// 页面中可以放置一组原生栏按钮的位置。
public enum QuickLayoutBarButtonPlacement: Sendable {
    case topBarLeading
    case topBarTrailing
    case bottomBar
}

/// 按声明顺序收集工具栏或标签栏的内容，支持条件和循环。
@resultBuilder
public enum QuickLayoutBarContentBuilder<Item> {
    public static func buildExpression(_ item: Item) -> [Item] {
        [item]
    }

    /// 可选项为 `nil` 时跳过该项。
    public static func buildExpression(_ item: Item?) -> [Item] {
        item.map { [$0] } ?? []
    }

    /// 允许空元组及返回 `Void` 的配置语句出现在内容中。
    public static func buildExpression(_: Void) -> [Item] {
        []
    }

    public static func buildBlock(_ components: [Item]...) -> [Item] {
        components.flatMap { $0 }
    }

    public static func buildOptional(_ component: [Item]?) -> [Item] {
        component ?? []
    }

    public static func buildEither(first component: [Item]) -> [Item] {
        component
    }

    public static func buildEither(second component: [Item]) -> [Item] {
        component
    }

    public static func buildArray(_ components: [[Item]]) -> [Item] {
        components.flatMap { $0 }
    }
}

/// 用于原生工具栏按钮的构建器。
public typealias QuickLayoutBarButtonItemBuilder = QuickLayoutBarContentBuilder<UIBarButtonItem>

extension UIViewController {
    /// 声明本页在导航控制器底部工具栏中的按钮，支持在入栈前配置。
    /// 空内容清空本页按钮，动画参数原样传给 UIKit。
    public func setToolbarItems(
        animated: Bool = false,
        @QuickLayoutBarButtonItemBuilder content: () -> [UIBarButtonItem]
    ) {
        setToolbarItems(content(), animated: animated)
    }

    /// 按 UIKit 数组顺序替换指定位置的按钮，空内容会清空该位置。
    /// 底部按钮属于本页面，底部栏显隐由导航控制器管理。
    public func setBarButtonItems(
        for placement: QuickLayoutBarButtonPlacement,
        animated: Bool = false,
        @QuickLayoutBarButtonItemBuilder content: () -> [UIBarButtonItem]
    ) {
        switch placement {
        case .topBarLeading: navigationItem.setLeftBarButtonItems(content(), animated: animated)
        case .topBarTrailing: navigationItem.setRightBarButtonItems(content(), animated: animated)
        case .bottomBar: setToolbarItems(animated: animated, content: content)
        }
    }
}

extension UINavigationController {
    /// 更新当前栈顶页面的底部按钮。空导航栈会跳过配置，空内容清空栈顶页面的按钮。
    public func setTopViewControllerToolbarItems(
        animated: Bool = false,
        @QuickLayoutBarButtonItemBuilder content: () -> [UIBarButtonItem]
    ) {
        topViewController?.setToolbarItems(animated: animated, content: content)
    }

    /// 为系统底部工具栏的标准、紧凑及对应滚动边缘状态提供相同外观。
    public func setToolbarAppearance(_ appearance: UIToolbarAppearance) {
        toolbar.standardAppearance = appearance
        toolbar.compactAppearance = appearance
        toolbar.scrollEdgeAppearance = appearance
        toolbar.compactScrollEdgeAppearance = appearance
    }
}

extension UIToolbar {
    /// 按声明顺序替换工具栏上的按钮。空内容会清空工具栏。
    public func setItems(
        animated: Bool = false,
        @QuickLayoutBarButtonItemBuilder content: () -> [UIBarButtonItem]
    ) {
        setItems(content(), animated: animated)
    }
}

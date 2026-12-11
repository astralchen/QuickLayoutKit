import UIKit

@MainActor private var navigationTitleRenameKey: UInt8 = 0

@available(iOS 16.0, *)
@MainActor
private final class NavigationTitleRenameHandler: UINavigationItemRenameDelegate {
    let onRename: (String) -> Void

    init(_ onRename: @escaping (String) -> Void) {
        self.onRename = onRename
    }

    func navigationItem(_ navigationItem: UINavigationItem, didEndRenamingWith title: String) {
        // UIKit 已提交标题，应用可以在回调中进一步校正它。
        onRename(title)
    }
}

/// 原生可定制栏项目组的位置。
@available(iOS 16.0, *)
public enum QuickLayoutToolbarGroupPlacement: Sendable {
    case topBarLeading
    case center
    case topBarTrailing
}

@available(iOS 16.0, *)
public extension UINavigationItem {
    /// 设置标题并接收系统已提交的重命名。导航项目持有回调，传入 `nil` 解除此方法安装的代理。
    func setTitle(_ title: String?, onRename: ((String) -> Void)?) {
        self.title = title
        if let onRename {
            let handler = NavigationTitleRenameHandler(onRename)
            objc_setAssociatedObject(self, &navigationTitleRenameKey, handler, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            renameDelegate = handler
        } else {
            let handler = objc_getAssociatedObject(self, &navigationTitleRenameKey) as? NavigationTitleRenameHandler
            if let handler, renameDelegate === handler { renameDelegate = nil }
            objc_setAssociatedObject(self, &navigationTitleRenameKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    /// 替换一个位置的原生组。UIKit 会以同侧的新组替换先前配置的普通按钮。
    func setBarButtonItemGroups(
        for placement: QuickLayoutToolbarGroupPlacement,
        @QuickLayoutBarContentBuilder<UIBarButtonItemGroup> content: () -> [UIBarButtonItemGroup]
    ) {
        let groups = content()
        switch placement {
        case .topBarLeading: leadingItemGroups = groups
        case .center: centerItemGroups = groups
        case .topBarTrailing: trailingItemGroups = groups
        }
    }

    /// 将声明的操作追加到系统溢出菜单。空内容清除这一配置。
    func setAdditionalOverflowItems(
        @QuickLayoutBarContentBuilder<UIMenuElement> content: () -> [UIMenuElement]
    ) {
        let items = content()
        additionalOverflowItems = items.isEmpty ? nil : UIDeferredMenuElement { completion in completion(items) }
    }
}

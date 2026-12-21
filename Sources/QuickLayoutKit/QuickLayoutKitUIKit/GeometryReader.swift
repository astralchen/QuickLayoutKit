import QuickLayout
import QuickLayoutKitCore
import UIKit

/// 根据自身尺寸和坐标空间构建内容的弹性布局容器。
///
/// Reader 接受父布局在各轴提供的有限尺寸；未指定的轴使用 10 点理想长度。
/// 内容不会反向撑大容器。多个直接子元素叠放在顶部前缘，且不会自动裁剪溢出内容。
/// 在垂直滚动内容中，应显式设置高度，否则未指定的垂直轴仅占 10 点。
///
/// ```swift
/// GeometryReader { [card] proxy in
///     card.resizable().frame(width: proxy.size.width * 0.5, height: 80)
/// }
/// .frame(height: 160)
/// ```
///
/// 内容在主线程测量阶段构建，同一次测量生成完整子树，业务视图直接挂在外层宿主。
/// `size` 来自本轮建议；位置和安全区域使用最近一次已应用的快照，首次测量时尚不可知。
/// 实际几何变化会使外层宿主重新布局。UIView 应由调用方保持稳定身份；
/// 闭包中创建的 UIView 不具有 SwiftUI 值类型视图的自动状态协调机制。
///
/// - Important: 返回的布局会保存 `content`，以便在每次测量时调用。闭包中使用
///   `self.`、捕获 `[self]` 或直接传入实例方法（如 `content: pageLayout`）都会强引用实例。
///   如果实例又直接或通过滚动视图持有该布局，就会形成循环引用。常见的引用链为
///   `控制器 → QuickLayoutScrollView → GeometryReader 布局 → content → 控制器`。
///
/// 只用到固定的子视图时，用 `[card]` 单独捕获它。需要读取宿主的最新状态时，
/// 用 `[weak self]`，并在闭包内用 `if let self` 解包，宿主释放后便不再生成子元素。
///
/// ```swift
/// ScrollView(scrollView) {
///     GeometryReader { [card] proxy in
///         card.resizable().frame(width: proxy.size.width * 0.5, height: 80)
///     }
///     .frame(height: 160)
/// }
/// ```
///
/// - Parameter content: 每次测量时执行一次的布局构建器。只声明布局，避免业务副作用。
/// - Returns: 在测量时根据当前几何信息生成内容的布局。
@MainActor public func GeometryReader(
    _fileID: StaticString = #fileID,
    _line: UInt = #line,
    _column: UInt = #column,
    @FastArrayBuilder<Element> content: @escaping (GeometryProxy) -> [Element]
) -> Element & Layout {
    GeometryReaderLayout(
        file: String(describing: _fileID),
        line: _line,
        column: _column,
        content: content
    )
}

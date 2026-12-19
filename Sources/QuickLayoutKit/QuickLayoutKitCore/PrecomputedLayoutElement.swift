import QuickLayout
import UIKit

/// 在放置和对齐时复用已测量的节点。视图由原始元素提取，避免重复挂载。
struct PrecomputedLayoutElement: Layout {
    private let node: LayoutNode

    init(_ node: LayoutNode) {
        self.node = node
    }

    init(view: UIView, size: CGSize) {
        self.init(LayoutNode(view: view, dimensions: ElementDimensions(size)))
    }

    func quick_layoutThatFits(_ proposedSize: CGSize) -> LayoutNode { node }
    func quick_flexibility(for axis: Axis) -> Flexibility { .fixedSize }
    func quick_layoutPriority() -> CGFloat { 0 }
    func quick_extractViewsIntoArray(_ views: inout [UIView]) {}
}

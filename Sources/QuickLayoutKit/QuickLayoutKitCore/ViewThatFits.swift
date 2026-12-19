import CoreGraphics
import QuickLayout
import UIKit

/// 选择理想尺寸能够容纳在建议尺寸内的第一个备选布局。
///
/// 该函数按照声明顺序评估备选布局，并且只在 `axes` 指定的轴上检查是否能够容纳。
/// 如果此前的备选布局均无法容纳，则使用最后一个备选布局。
/// 当 `axes` 为空集合时，不执行尺寸检查，并始终使用第一个备选布局。
/// 内容构建器未生成任何元素时返回空布局。
///
/// - Parameters:
///   - axes: 执行尺寸检查的轴。
///   - content: 按优先顺序生成备选布局的构建器。
/// - Returns: 根据建议尺寸选择备选项的布局元素。
public func ViewThatFits(
    in axes: AxisSet = [.horizontal, .vertical],
    @FastArrayBuilder<Element> content: () -> [Element]
) -> Element & Layout {
    ViewThatFitsElement(children: content(), axes: axes)
}

/// 按声明顺序选择可容纳内容，并折叠其他视图的布局元素。
private struct ViewThatFitsElement: Layout {

    /// 按优先级排列的备选元素；最后一个始终作为回退项。
    let children: [Element]
    /// 检查理想尺寸是否能够容纳的轴。
    let axes: AxisSet

    /// 采用所有备选元素中伸缩能力最强的弹性。
    func quick_flexibility(for axis: Axis) -> Flexibility {
        ZStackElement(children: children).quick_flexibility(for: axis)
    }

    /// 使用默认布局优先级，不额外影响父布局的空间分配。
    func quick_layoutPriority() -> CGFloat {
        0
    }

    /// 选择第一个可容纳的备选项，全部不适合时用最后一项；空列表返回空节点。
    func quick_layoutThatFits(_ proposedSize: CGSize) -> LayoutNode {
        guard let fallback = children.last else {
            return .empty
        }

        // 所选轴均无界时，fixedSize 不会改变建议，首个候选项只需测量一次。
        let checksWidth = axes.contains(.horizontal) && proposedSize.width.isFinite
        let checksHeight = axes.contains(.vertical) && proposedSize.height.isFinite
        if !checksWidth && !checksHeight {
            return layout(selecting: children[0], proposedSize: proposedSize)
        }

        for child in children.dropLast() {
            let idealLayout = child.fixedSize(axis: axes).quick_layoutThatFits(proposedSize)
            if fits(idealLayout.size, in: proposedSize) {
                return layout(
                    selecting: child,
                    proposedSize: proposedSize
                )
            }
        }

        return layout(
            selecting: fallback,
            proposedSize: proposedSize
        )
    }

    /// 共享视图只挂载一次，后续分支独有的背景仍须位于对应的共享内容下方。
    func quick_extractViewsIntoArray(_ views: inout [UIView]) {
        let start = views.endIndex
        var extractedViewIDs = Set(views.map(ObjectIdentifier.init))
        for child in children {
            var pending: [UIView] = []
            for view in extractedViews(from: child) {
                if extractedViewIDs.insert(ObjectIdentifier(view)).inserted {
                    pending.append(view)
                } else if !pending.isEmpty, let index = views[start...].firstIndex(where: { $0 === view }) {
                    // QuickLayout 将背景、内容、覆盖层按从后到前的顺序提取。
                    views.insert(contentsOf: pending, at: index)
                    pending.removeAll(keepingCapacity: true)
                }
            }
            views.append(contentsOf: pending)
        }
    }

    /// 比较所选轴的理想长度与建议长度；空轴集合始终可容纳。
    private func fits(_ idealSize: CGSize, in proposedSize: CGSize) -> Bool {
        if axes.contains(.horizontal), idealSize.width > proposedSize.width {
            return false
        }
        if axes.contains(.vertical), idealSize.height > proposedSize.height {
            return false
        }
        return true
    }

    /// 布局选中内容，并将未被选中内容独占的视图压缩为零尺寸。
    private func layout(
        selecting selectedChild: Element,
        proposedSize: CGSize
    ) -> LayoutNode {
        let selectedLayout = selectedChild.quick_layoutThatFits(proposedSize)
        var included = Set(extractedViews(from: selectedChild).map(ObjectIdentifier.init))
        var hidden: [Element] = []
        for child in children {
            for view in extractedViews(from: child) where included.insert(ObjectIdentifier(view)).inserted {
                hidden.append(PrecomputedLayoutElement(view: view, size: .zero))
            }
        }
        // 清零未选视图时，只有选中项决定尺寸、原点和对外参考线。
        guard !hidden.isEmpty else { return selectedLayout }
        return LayeringElement(
            target: PrecomputedLayoutElement(selectedLayout),
            layer: ZStackElement(children: hidden),
            type: .overlay
        ).quick_layoutThatFits(proposedSize)
    }
}

/// 收集元素向 QuickLayout 暴露的 UIKit 视图。
private func extractedViews(from element: Element) -> [UIView] {
    SingleElement(child: element).views()
}

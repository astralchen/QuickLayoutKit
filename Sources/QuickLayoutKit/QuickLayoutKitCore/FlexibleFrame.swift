import QuickLayout
import UIKit

public extension Element {

    /// 将元素放置在具有最小、理想和最大尺寸的弹性框架中。
    ///
    /// 理想尺寸用于替换对应轴上未指定的尺寸建议。父元素提供的有限尺寸建议仍具有更高优先级。
    /// 固定尺寸与弹性尺寸分属 QuickLayout 的两个重载；需要混合两个轴时，应按期望的布局顺序
    /// 连续调用，例如 `.frame(minWidth: 96).frame(height: 42)`。
    ///
    /// - Parameters:
    ///   - minWidth: 框架的最小宽度；`nil` 表示不设置最小宽度。
    ///   - idealWidth: 未指定水平约束时使用的理想宽度；`nil` 表示不提供备用宽度。
    ///   - maxWidth: 框架的最大宽度；`nil` 表示不设置最大宽度。
    ///   - minHeight: 框架的最小高度；`nil` 表示不设置最小高度。
    ///   - idealHeight: 未指定垂直约束时使用的理想高度；`nil` 表示不提供备用高度。
    ///   - maxHeight: 框架的最大高度；`nil` 表示不设置最大高度。
    ///   - alignment: 元素在框架内的对齐方式。
    /// - Returns: 放置在弹性框架中的元素。
    func frame(
        minWidth: CGFloat? = nil,
        idealWidth: CGFloat? = nil,
        maxWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil,
        idealHeight: CGFloat? = nil,
        maxHeight: CGFloat? = nil,
        alignment: Alignment = .center
    ) -> Element & Layout {
        return IdealFlexibleFrameElement(
            child: self,
            idealWidth: idealFrameDimension(idealWidth),
            idealHeight: idealFrameDimension(idealHeight),
            frame: FlexibleFrameElement(
                child: self,
                minWidth: minWidth,
                maxWidth: maxWidth,
                minHeight: minHeight,
                maxHeight: maxHeight,
                alignment: alignment
            )
        )
    }
}

/// 组合最小、理想和最大尺寸，并保留布局值传递的弹性框架。
private struct IdealFlexibleFrameElement: Layout, _LayoutValueProvidingElement {

    let child: Element
    let idealWidth: CGFloat?
    let idealHeight: CGFloat?
    let frame: FlexibleFrameElement

    var _layoutValueChild: Element { child }
    func _layoutValue(for key: ObjectIdentifier) -> _AnyLayoutValue? { nil }

    /// 仅补充无界轴的理想值，约束、测量与对齐由 QuickLayout 完成。
    func quick_layoutThatFits(_ proposedSize: CGSize) -> LayoutNode {
        let proposal = CGSize(
            width: proposedSize.width.isFinite ? proposedSize.width : idealWidth ?? proposedSize.width,
            height: proposedSize.height.isFinite ? proposedSize.height : idealHeight ?? proposedSize.height
        )
        return frame.quick_layoutThatFits(proposal)
    }

    func quick_flexibility(for axis: Axis) -> Flexibility { frame.quick_flexibility(for: axis) }
    func quick_layoutPriority() -> CGFloat { frame.quick_layoutPriority() }
    func quick_extractViewsIntoArray(_ views: inout [UIView]) { frame.quick_extractViewsIntoArray(&views) }
}

/// 未指定或无效的理想值不覆盖父建议，其余值作为新的尺寸建议处理。
private func idealFrameDimension(_ value: CGFloat?) -> CGFloat? {
    guard let value, !value.isNaN else { return nil }
    return ProposedSize.normalized(value)
}

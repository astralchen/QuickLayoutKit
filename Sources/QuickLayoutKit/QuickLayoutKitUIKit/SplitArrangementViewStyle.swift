import QuickLayout
import QuickLayoutKitCore
import UIKit

/// 在主轴上为两个内容分配独立空间。默认在宽扁区域横排，在高窄区域竖排。
public struct SplitArrangementViewStyle: ArrangementViewStyle {
    private var allowedAxes: AxisSet = [.horizontal, .vertical]

    private var collapsesInCompactSize = true

    public init() {}

    public func axes(_ axes: AxisSet) -> Self {
        var copy = self
        copy.allowedAxes = axes
        return copy
    }

    /// 宽、高尺寸类别均为紧凑且没有活动分隔区时，是否收起辅助栏。默认收起。
    /// 关闭后按可用空间的长边选轴，仍遵循允许的轴和内容的尺寸约束。
    public func collapsesSecondaryInCompactSize(_ collapses: Bool) -> Self {
        var copy = self
        copy.collapsesInCompactSize = collapses
        return copy
    }

    public func makeBody(configuration: Configuration) -> some Layout {
        ResizableElement(child: ArrangementHost.make(panes: configuration, style: .split, axes: allowedAxes,
                                                     collapsesInCompactSize: collapsesInCompactSize),
                         axis: [.horizontal, .vertical])
    }
}

public extension ArrangementViewStyle where Self == SplitArrangementViewStyle {
    static var split: Self { Self() }
}

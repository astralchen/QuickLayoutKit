import CoreGraphics
import QuickLayout

/// 向元素提出的尺寸建议。
///
/// 进入 QuickLayout 测量时，`nil`、正无穷和最大有限值都表示在该轴请求理想长度。
/// 零表示请求最小长度。
@frozen
public struct ProposedSize: Equatable, Sendable {

    /// 建议的水平尺寸；未指定时为 `nil`。
    public var width: CGFloat?

    /// 建议的垂直尺寸；未指定时为 `nil`。
    public var height: CGFloat?

    /// 两个维度均为零的尺寸建议。
    public static let zero = ProposedSize(width: 0, height: 0)

    /// 两个维度均为无穷大的尺寸建议。
    public static let infinity = ProposedSize(width: .infinity, height: .infinity)

    /// 两个维度均未指定的尺寸建议。
    public static let unspecified = ProposedSize(width: nil, height: nil)

    /// 使用可选维度创建尺寸建议。
    ///
    /// - Parameters:
    ///   - width: 建议的水平尺寸；传入 `nil` 表示不指定。
    ///   - height: 建议的垂直尺寸；传入 `nil` 表示不指定。
    public init(width: CGFloat?, height: CGFloat?) {
        self.width = width
        self.height = height
    }

    /// 使用确定的尺寸创建尺寸建议。
    ///
    /// - Parameter size: 同时提供水平和垂直维度的尺寸。
    public init(_ size: CGSize) {
        width = size.width
        height = size.height
    }

    /// 使用备用尺寸中对应的维度替换未指定的维度。
    ///
    /// - Parameter size: 未指定维度使用的备用尺寸。
    /// - Returns: 不含未指定维度的确定尺寸。
    public func replacingUnspecifiedDimensions(
        by size: CGSize = CGSize(width: 10, height: 10)
    ) -> CGSize {
        CGSize(
            width: width ?? size.width,
            height: height ?? size.height
        )
    }
}

extension ProposedSize {
    /// 与 QuickLayout 的 Layout.sizeThatFits 一致。仅用于测量建议，不用于实际坐标或视图尺寸。
    package static func normalized(_ value: CGFloat) -> CGFloat {
        if value == .greatestFiniteMagnitude { return .infinity }
        return value.isNaN ? 0 : max(0, value)
    }

    package static func normalized(_ size: CGSize) -> CGSize {
        CGSize(width: normalized(size.width), height: normalized(size.height))
    }

    /// QuickLayout 已在测量入口处理尺寸，这里仅将无界轴映射为 nil。
    package init(quickLayoutProposal size: CGSize) {
        width = size.width.isFinite ? size.width : nil
        height = size.height.isFinite ? size.height : nil
    }

    /// UIKit 可以直接调用视图的 sizeThatFits，绕过 QuickLayout 的测量入口。
    package init(uiKitProposal size: CGSize) {
        self.init(quickLayoutProposal: Self.normalized(size))
    }

    /// 自定义布局的建议直接交给 quick_layoutThatFits，需要在此处处理外部输入。
    var quickLayoutProposal: CGSize {
        Self.normalized(CGSize(width: width ?? .infinity, height: height ?? .infinity))
    }
}

public extension Element {
    /// 使用 QuickLayout 的尺寸约定测量元素。含 UIView 的布局应在主线程查询。
    @_disfavoredOverload
    func sizeThatFits(_ proposal: ProposedSize) -> CGSize {
        quick_layoutThatFits(proposal.quickLayoutProposal).size
    }
}

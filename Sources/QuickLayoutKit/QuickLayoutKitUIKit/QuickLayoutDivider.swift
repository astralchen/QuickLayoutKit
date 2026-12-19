import QuickLayout
import QuickLayoutKitCore
import UIKit

/// 沿最近一层栈的交叉轴延伸的分割线。在 HStack 中竖直显示，其他情况下默认水平显示。
public typealias Divider = QuickLayoutDivider

/// 使用系统分隔色绘制一像素的分割线。可通过 `backgroundColor` 更改颜色。
@MainActor
public final class QuickLayoutDivider: UIView {
    public override init(frame: CGRect) {
        super.init(frame: frame)
        configureView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureView()
    }

    private func configureView() {
        backgroundColor = .separator
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    // QuickLayout 的 Spacer 只在最近一层栈的主轴上伸展。分割线恰好沿另一轴伸展，
    // 因此在每次测量时读取它的弹性，嵌套栈和 padding 等包装也能保留方向。
    private var isVertical: Bool {
        SpacerElement().quick_flexibility(for: .horizontal) == .fullyFlexible
    }

    public override func quick_flexibility(for axis: Axis) -> Flexibility {
        axis == (isVertical ? .vertical : .horizontal) ? .fullyFlexible : .fixedSize
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let vertical = isVertical
        let proposal = ProposedSize(uiKitProposal: size)
        let length = (vertical ? proposal.height : proposal.width) ?? 10
        let thickness = 1 / max(1, traitCollection.displayScale)
        return vertical
            ? CGSize(width: thickness, height: length)
            : CGSize(width: length, height: thickness)
    }
}

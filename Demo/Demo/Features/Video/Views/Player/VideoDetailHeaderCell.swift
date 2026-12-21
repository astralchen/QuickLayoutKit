import QuickLayoutKit
import UIKit

/// 详情简介作为列表的首行随内容滚动，简介展开后仅重新测量这一行。
final class VideoDetailHeaderCell: QuickLayoutCollectionViewCell {
    override func quickLayoutFlexibility(for axis: Axis) -> Flexibility {
        axis == .horizontal ? .fixedSize : .fullyFlexible
    }

    private var header: UIView?

    func display(_ header: UIView) {
        self.header = header
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override var body: Layout {
        VStack { if let header { header.resizable(axis: .horizontal) } }
    }

}

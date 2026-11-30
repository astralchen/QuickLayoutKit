import QuickLayoutKit
import UIKit

/// 详情简介作为列表的首行随内容滚动，简介展开后仅重新测量这一行。
final class VideoDetailHeaderCell: QuickLayoutCollectionViewCell {
    private var header: UIView?

    func display(_ header: UIView) {
        self.header = header
        setNeedsQuickLayout()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        quickLayoutHorizontalFlexibility = .fixedSize
    }
    required init?(coder: NSCoder) { fatalError() }

    override var body: Layout {
        VStack { if let header { header.resizable(axis: .horizontal) } }
    }

}

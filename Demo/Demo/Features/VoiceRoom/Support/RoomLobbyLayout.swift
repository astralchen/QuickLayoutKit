import UIKit

enum RoomLobbyLayout {
    /// 为完整封面、两行文字和系统 disclosure 留出一列的最小可读宽度。
    static func columns(width: CGFloat, category: UIContentSizeCategory) -> Int {
        guard !category.isAccessibilityCategory else { return 1 }
        return max(1, min(3, Int((width - 36 + 16) / (320 + 16))))
    }
}

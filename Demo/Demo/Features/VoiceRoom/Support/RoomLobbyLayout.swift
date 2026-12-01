import QuickLayoutKit
import UIKit

enum RoomLobbyLayout {
    /// 为完整封面、两行文字和系统 disclosure 留出一列的最小可读宽度。
    static func columns(width: CGFloat, category: UIContentSizeCategory) -> Int {
        guard !category.isAccessibilityCategory else { return 1 }
        return max(1, min(3, Int((width - 36 + 16) / (320 + 16))))
    }

    static func viewport(in proxy: GeometryProxy) -> CGRect {
        let bounds = CGRect(origin: .zero, size: proxy.size)
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            return viewport(in: bounds, divisions: proxy.reservedRegions(kind: .division).map(\.frame))
        }
        #endif
        return bounds
    }

    /// QuickLayout 的逻辑坐标以 leading 为起点。活动分隔带贯穿页面时选择较大的一侧，
    /// 等宽选起始侧、等高选上侧；菜单和当前频道始终作为一个可操作区域。
    static func viewport(in bounds: CGRect, divisions: [CGRect]) -> CGRect {
        var region = bounds
        for division in divisions {
            let cut = region.intersection(division)
            guard !cut.isNull else { continue }
            if cut.height >= region.height - 1, cut.minX > region.minX, cut.maxX < region.maxX {
                let before = cut.minX - region.minX, after = region.maxX - cut.maxX
                region = region.divided(atDistance: max(before, after), from: before >= after ? .minXEdge : .maxXEdge).slice
            } else if cut.width >= region.width - 1, cut.minY > region.minY, cut.maxY < region.maxY {
                let before = cut.minY - region.minY, after = region.maxY - cut.maxY
                region = region.divided(atDistance: max(before, after), from: before >= after ? .minYEdge : .maxYEdge).slice
            }
        }
        return region
    }
}

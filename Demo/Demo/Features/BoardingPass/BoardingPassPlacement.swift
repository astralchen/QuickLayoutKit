import UIKit

/// 使用安全区域内的物理坐标；登机牌在阅读起始侧，操作面板在另一侧。
enum BoardingPassPlacement: Equatable {
    case stacked(CGRect)
    case panes(ticket: CGRect, editor: CGRect)

    static func resolve(size: CGSize, divisions: [CGRect], largeText: Bool, rtl: Bool) -> Self {
        let bounds = CGRect(origin: .zero, size: size)
        for division in divisions {
            let cut = bounds.intersection(division)
            guard !cut.isNull else { continue }
            if cut.height > cut.width, cut.height >= size.height - 1 {
                let left = bounds.divided(atDistance: cut.minX, from: .minXEdge).slice
                let right = bounds.divided(atDistance: cut.maxX, from: .minXEdge).remainder
                if min(left.width, right.width) < 230 || largeText {
                    return .stacked(left.width >= right.width ? left : right)
                }
                return .panes(ticket: rtl ? right : left, editor: rtl ? left : right)
            }
            if cut.width > cut.height, cut.width >= size.width - 1 {
                let top = bounds.divided(atDistance: cut.minY, from: .minYEdge).slice
                let bottom = bounds.divided(atDistance: cut.maxY, from: .minYEdge).remainder
                if min(top.height, bottom.height) < 140 || largeText {
                    return .stacked(top.height >= bottom.height ? top : bottom)
                }
                return .panes(ticket: top, editor: bottom)
            }
        }
        guard size.width >= 660, !largeText else { return .stacked(bounds) }
        let panes = bounds.divided(atDistance: size.width * 0.52, from: rtl ? .maxXEdge : .minXEdge)
        return .panes(ticket: panes.slice, editor: panes.remainder)
    }
}

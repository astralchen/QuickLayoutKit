import UIKit

/// 矩形使用 GeometryProxy 的局部逻辑坐标；position 在 RTL 中进行同样的镜像。
enum AlbumPageLayout: Equatable {
    case stacked(CGRect)
    case columns(galleryWidth: CGFloat)
    case divided

    static func resolve(size: CGSize, divisions: [CGRect], largeText: Bool) -> Self {
        let bounds = CGRect(origin: .zero, size: size)
        for division in divisions {
            let cut = bounds.intersection(division)
            guard !cut.isEmpty else { continue }
            if cut.height >= size.height - 1 {
                let leading = bounds.divided(atDistance: cut.minX, from: .minXEdge).slice
                let trailing = bounds.divided(atDistance: cut.maxX, from: .minXEdge).remainder
                // 分栏边缘可能只露出折痕另一边的一小段。
                if min(leading.width, trailing.width) < 208 {
                    return .stacked(leading.width > trailing.width ? leading : trailing)
                }
                return .divided
            }
            if cut.width >= size.width - 1 {
                let top = bounds.divided(atDistance: cut.minY, from: .minYEdge).slice
                let bottom = bounds.divided(atDistance: cut.maxY, from: .minYEdge).remainder
                if min(top.height, bottom.height) < 156 {
                    return .stacked(top.height > bottom.height ? top : bottom)
                }
                return .divided
            }
        }
        // 矮窗口优先横排，为玻璃工具保留照片高度；大字号需要更宽的详情栏。
        let minimumWidth: CGFloat = largeText ? 900 : (size.height < 400 ? 520 : 620)
        if size.width >= minimumWidth && (size.width > size.height || size.width >= 960) {
            let galleryWidth = min(420, max(228, size.width * 0.34))
            return .columns(galleryWidth: galleryWidth)
        }
        return .stacked(bounds)
    }
}

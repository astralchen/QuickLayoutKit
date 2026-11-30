import QuickLayoutKit
import UIKit

/// 只将贯穿当前内容区的活动分隔带当作书本或桌面姿态。iPad 窗口缩放直接按可用尺寸布局。
enum VideoPlayerLayoutMode: Equatable {
    case stacked, wide, book, tabletop

    static func resolve(size: CGSize, divisions: [CGRect]) -> Self {
        let bounds = CGRect(origin: .zero, size: size)
        for division in divisions {
            let cut = bounds.intersection(division)
            guard !cut.isEmpty else { continue }
            if cut.width >= size.width - 1, cut.minY > 0, cut.maxY < size.height { return .tabletop }
            if cut.height >= size.height - 1, cut.minX > 0, cut.maxX < size.width { return .book }
        }
        return size.width >= 680 && (size.width > size.height || size.width >= 960) ? .wide : .stacked
    }

    static func division(in proxy: GeometryProxy) -> Self? {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            let mode = resolve(size: proxy.size, divisions: proxy.reservedRegions(kind: .division).map(\.frame))
            if mode == .book || mode == .tabletop { return mode }
        }
        #endif
        return nil
    }
}

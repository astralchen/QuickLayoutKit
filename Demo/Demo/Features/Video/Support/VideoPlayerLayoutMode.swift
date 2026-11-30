import QuickLayoutKit
import UIKit

/// 两个内容区共用同一份容器几何。间距取活动分隔带的厚度，普通窗口中为零。
enum VideoPlayerLayoutMode: Equatable {
    case vertical(playerHeight: CGFloat, spacing: CGFloat)
    case horizontal(playerWidth: CGFloat, spacing: CGFloat)

    static func resolve(size: CGSize, divisions: [CGRect]) -> Self {
        let bounds = CGRect(origin: .zero, size: size)
        for division in divisions {
            let cut = bounds.intersection(division)
            guard !cut.isEmpty else { continue }
            if cut.width >= size.width - 1, cut.minY > 0, cut.maxY < size.height {
                return .vertical(playerHeight: cut.minY, spacing: cut.height)
            }
            if cut.height >= size.height - 1, cut.minX > 0, cut.maxX < size.width {
                return .horizontal(playerWidth: cut.minX, spacing: cut.width)
            }
        }
        if size.width >= 680 && (size.width > size.height || size.width >= 960) {
            return .horizontal(playerWidth: size.width * 0.56, spacing: 0)
        }
        return .vertical(playerHeight: min(size.width * 9 / 16, size.height * 0.48), spacing: 0)
    }

    static func resolve(in proxy: GeometryProxy) -> Self {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            // GeometryProxy 给出从布局前缘计算的局部坐标，与 HStack 的排列方向一致。
            return resolve(size: proxy.size, divisions: proxy.reservedRegions(kind: .division).map(\.frame))
        }
        #endif
        return resolve(size: proxy.size, divisions: [])
    }
}

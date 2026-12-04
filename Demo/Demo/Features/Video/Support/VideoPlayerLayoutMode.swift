import QuickLayoutKit
import UIKit

/// 两个内容区共用同一份容器几何。间距取活动分隔带的厚度，普通窗口中为零。
struct VideoPlayerLayoutMode: Equatable {
    let playerHeight: CGFloat
    let spacing: CGFloat

    static func resolve(size: CGSize, divisions: [CGRect]) -> Self {
        let bounds = CGRect(origin: .zero, size: size)
        for division in divisions {
            let cut = bounds.intersection(division)
            guard !cut.isEmpty else { continue }
            if cut.width >= size.width - 1, cut.minY > 0, cut.maxY < size.height {
                return Self(playerHeight: cut.minY, spacing: cut.height)
            }
        }
        return Self(playerHeight: min(size.width * 9 / 16, size.height * 0.48), spacing: 0)
    }

    static func resolve(in proxy: GeometryProxy) -> Self {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            // 上下分区时，视频底边贴近实际分隔带。
            return resolve(size: proxy.size, divisions: proxy.reservedRegions(kind: .division).map(\.frame))
        }
        #endif
        return resolve(size: proxy.size, divisions: [])
    }
}

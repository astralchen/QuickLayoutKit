import UIKit

/// 浮窗在覆盖视图坐标系内可使用的区域。
///
/// 折叠带将区域分成独立的分区。摄像头等局部遮挡则允许卡片从不同方向避让。
struct FloatingWindowArea: Equatable {
    let bounds: CGRect
    private let regions: [CGRect]

    init(bounds: CGRect, divisions: [CGRect] = [], occlusions: [CGRect] = []) {
        self.bounds = bounds
        let panes = SheetRegionGeometry.regions(in: bounds, divisions: divisions)
        regions = SheetRegionGeometry.excluding(occlusions, from: panes)
    }

    /// 返回固定期望矩形在可用区域内的实际位置和尺寸。
    ///
    /// 拖动时将 `sideIsLeft` 设为 `nil`，松手后传入选定的停靠侧。
    func resolve(_ desired: CGRect, sideIsLeft: Bool? = nil, docking: FloatingWindowController.Docking,
                 prefersOuterEdge: Bool = false) -> CGRect {
        resolve(sideIsLeft: sideIsLeft, docking: docking, prefersOuterEdge: prefersOuterEdge) { _ in desired }
    }

    /// 按各候选区域的尺寸分别测量卡片，并选出符合当前停靠方式的矩形。
    ///
    /// - Parameter desiredFrame: 接收候选区域的最大尺寸，返回覆盖视图坐标系内的期望矩形。
    /// - Returns: 实际放置的矩形。没有可用区域时返回 `.zero`。
    func resolve(sideIsLeft: Bool?, docking: FloatingWindowController.Docking, prefersOuterEdge: Bool,
                 desiredFrame: (CGSize) -> CGRect) -> CGRect {
        var best = CGRect.null
        var bestScore = (CGFloat.infinity, CGFloat.infinity, CGFloat.infinity)
        for region in regions where !region.isEmpty {
            let desired = desiredFrame(region.size)
            let width = min(desired.width, region.width)
            let height = min(desired.height, region.height)
            let overhang = docking == .allowsEdgeCollapse ? max(0, width - 44) : 0
            let leftLimit = region.minX - (region.minX == bounds.minX ? overhang : 0)
            let rightLimit = region.maxX - width + (region.maxX == bounds.maxX ? overhang : 0)
            let x: CGFloat
            var edgeDistance: CGFloat = 0
            if let sideIsLeft {
                edgeDistance = sideIsLeft ? region.minX - bounds.minX : bounds.maxX - region.maxX
                x = sideIsLeft ? region.minX : region.maxX - width
            } else {
                x = min(max(desired.minX, leftLimit), rightLimit)
            }
            let y = min(max(desired.minY, region.minY), region.maxY - height)
            let candidate = CGRect(x: x, y: y, width: width, height: height)
            let dx = desired.midX - candidate.midX
            let dy = desired.midY - candidate.midY
            // 各区域会分别测量自适应内容。停靠时优先保留最大的实际显示面积，避免选中遮挡旁的窄条。
            // 贴边收起时仍优先贴外边缘，拖动时则按手指位置选择可容纳内容的分区。
            let clippedArea = desired.width * desired.height - width * height
            let sizeScore = sideIsLeft == nil ? clippedArea : -(width * height)
            let score = (prefersOuterEdge ? edgeDistance : sizeScore, prefersOuterEdge ? sizeScore : edgeDistance, dx * dx + dy * dy)
            if score < bestScore {
                best = candidate
                bestScore = score
            }
        }
        return best.isNull ? .zero : best
    }

    /// 返回吸附动画在窗口内经过的矩形范围是否完全落在同一个可用区域中。
    func canAnimate(from start: CGRect, to end: CGRect) -> Bool {
        let swept = start.union(end).intersection(bounds)
        return regions.contains { $0.contains(swept) }
    }
}

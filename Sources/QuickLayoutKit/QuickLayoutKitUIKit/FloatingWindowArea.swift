import UIKit

/// 覆盖视图坐标系中可用于放置浮窗的区域。
///
/// 折叠带将区域分成独立分区，摄像头等局部遮挡限制各分区的可用范围。
struct FloatingWindowArea: Equatable {
    let bounds: CGRect
    private let regions: [CGRect]

    /// 根据整体边界、折叠分隔带和局部遮挡创建可用区域。
    ///
    /// 所有矩形均使用覆盖视图的坐标系。
    init(bounds: CGRect, divisions: [CGRect] = [], occlusions: [CGRect] = []) {
        self.bounds = bounds
        let panes = SheetRegionGeometry.regions(in: bounds, divisions: divisions)
        regions = SheetRegionGeometry.excluding(occlusions, from: panes)
    }

    /// 返回将指定矩形放入可用区域后的卡片矩形。
    ///
    /// 拖动时将 `sideIsLeft` 设为 `nil`，停靠时传入选定的停靠侧。
    /// `prefersOuterEdge` 为 `true` 时，优先选择靠近该侧外边缘的区域。
    ///
    /// - Returns: 覆盖视图坐标系中的矩形。没有可用区域时为 `.zero`。
    func resolve(_ desired: CGRect, sideIsLeft: Bool? = nil, docking: FloatingWindowController.Docking,
                 prefersOuterEdge: Bool = false) -> CGRect {
        resolve(sideIsLeft: sideIsLeft, docking: docking, prefersOuterEdge: prefersOuterEdge) { _ in desired }
    }

    /// 根据每个候选区域的可用尺寸测量卡片，并返回选定的卡片矩形。
    ///
    /// - Parameter desiredFrame: 接收候选区域的最大尺寸，并返回覆盖视图坐标系中的期望矩形。
    /// - Returns: 最终选定的卡片矩形。没有可用区域时为 `.zero`。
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

    /// 返回吸附动画在窗口内经过的范围是否完全位于同一可用区域。
    func canAnimate(from start: CGRect, to end: CGRect) -> Bool {
        let swept = start.union(end).intersection(bounds)
        return regions.contains { $0.contains(swept) }
    }
}

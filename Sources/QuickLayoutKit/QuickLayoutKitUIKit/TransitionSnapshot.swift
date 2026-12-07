import UIKit

@MainActor
enum TransitionSnapshot {
    static func image(_ view: UIView) -> UIImage {
        // UIKit Zoom 仍使用隐藏来源的内容。仅在同步绘制快照期间显示该视图。
        let wasHidden = view.isHidden
        if wasHidden { view.isHidden = false }
        defer { if wasHidden { view.isHidden = true } }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = view.traitCollection.displayScale
        return UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { context in
            if !view.drawHierarchy(in: CGRect(origin: .zero, size: view.bounds.size), afterScreenUpdates: true) {
                view.layer.render(in: context.cgContext)
            }
        }
    }

    /// 快照挂在窗口覆盖层，先从真实端点分别读取四角，避免在不同容器中解析出另一组半径。
    static func matchCorners(_ preview: UIView, to endpoint: UIView) {
        if #available(iOS 26, *) {
            // 卡片和快照同处覆盖层时共享动态配置，布局变化仍由 UIKit 逐角解析。
            if preview.superview === endpoint.superview {
                preview.cornerConfiguration = endpoint.cornerConfiguration
                return
            }
            endpoint.layoutIfNeeded()
            let fillsWindow = endpoint.window.map { endpoint.convert(endpoint.bounds, to: $0) == $0.bounds } ?? false
            func radius(_ corner: UIRectCorner) -> UICornerRadius {
                let effective = endpoint.effectiveRadius(corner: corner)
                // 整窗页面的可见轮廓还受窗口裁切，由 UIKit 匹配当前窗口的对应角。
                return fillsWindow ? .containerConcentric(minimum: effective) : .fixed(effective)
            }
            preview.cornerConfiguration = .corners(topLeftRadius: radius(.topLeft), topRightRadius: radius(.topRight),
                                                   bottomLeftRadius: radius(.bottomLeft), bottomRightRadius: radius(.bottomRight))
        } else {
            preview.layer.cornerRadius = endpoint.layer.cornerRadius
            preview.layer.maskedCorners = endpoint.layer.maskedCorners
        }
    }
}

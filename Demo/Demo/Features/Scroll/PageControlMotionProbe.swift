#if DEBUG
import QuickLayoutKit
import UIKit

/// 仅在手势回归测试中采样。读取显示中的圆点，避免只检查动画结束后的静态页码。
final class PageControlMotionProbe: UIGestureRecognizer {
    private weak var output: UILabel?
    private var link: CADisplayLink?
    private var releaseTime: CFTimeInterval?
    private var initialWidth: CGFloat = 0
    private var peakScale: CGFloat = 1
    private var positions: [CGFloat] = []
    private var travel: CGFloat = 0
    private var initialImages: [[CGFloat]] = []
    private var samples: [[String: Any]] = []
    private var pages: [Int] = []
    private var sawBackground = false
    private var fadeDuration: TimeInterval = 0
    private var discreteDuration: TimeInterval = 0

    static func install(on control: UIControl, output: UILabel) {
        let probe = PageControlMotionProbe()
        probe.output = output
        probe.cancelsTouchesInView = false
        probe.delaysTouchesEnded = false
        control.addGestureRecognizer(probe)
        control.addAction(UIAction { [weak probe] action in
            if let native = action.sender as? UIPageControl {
                probe?.pages.append(native.currentPage)
            } else if let custom = action.sender as? QuickLayoutPageControl {
                probe?.pages.append(custom.currentPage)
            }
        }, for: .valueChanged)
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        link?.invalidate()
        output?.accessibilityValue = nil
        releaseTime = nil
        initialWidth = 0
        peakScale = 1
        travel = 0
        positions = []
        initialImages = []
        pages = []
        samples = []
        sawBackground = false
        fadeDuration = 0
        discreteDuration = 0
        sample()
        link = CADisplayLink(target: self, selector: #selector(sample))
        link?.add(to: .main, forMode: .common)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        releaseTime = CACurrentMediaTime()
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        touchesEnded(touches, with: event)
    }

    @objc private func sample() {
        guard let view, view.window != nil else {
            link?.invalidate()
            link = nil
            return
        }
        guard let root = view.layer.presentation() else { return }
        if let releaseTime,
           (view as? UIPageControl)?.interactionState == .discrete ||
           (view as? QuickLayoutPageControl)?.interactionState == .discrete {
            discreteDuration = CACurrentMediaTime() - releaseTime
        }
        var width: CGFloat = 0
        var centers: [CGFloat] = []
        var images: [[CGFloat]] = []
        func visit(_ child: UIView) {
            guard let layer = child.layer.presentation(), !child.isHidden, layer.opacity > 0.05 else { return }
            if let indicator = child as? UIImageView {
                let rect = layer.convert(layer.bounds, to: root)
                width = max(width, rect.width)
                if rect.width > 3 {
                    centers.append(rect.midX)
                    if let image = indicator.image {
                        images.append([rect.midX - root.bounds.midX, rect.width, rect.height, image.size.width, image.size.height])
                    }
                }
                // 仅比较颜色动画的时长，不依赖系统的图层属性名。
                for key in child.layer.animationKeys() ?? [] {
                    guard let animation = child.layer.animation(forKey: key) as? CABasicAnimation,
                          let value = animation.fromValue,
                          CFGetTypeID(value as AnyObject) == CGColor.typeID else { continue }
                    fadeDuration = max(fadeDuration, animation.duration)
                }
            } else if child is UIVisualEffectView {
                sawBackground = true
            } else {
                for subview in child.subviews { visit(subview) }
            }
        }
        for child in view.subviews { visit(child) }
        if let custom = view as? QuickLayoutPageControl, let progress = custom.progress {
            recordProgress(progress.currentProgress, visible: progress.isProgressVisible,
                           running: (progress as? QuickLayoutPageControlTimerProgress)?.isRunning == true,
                           width: width)
        } else if #available(iOS 17.0, *), let native = view as? UIPageControl, let progress = native.progress {
            recordProgress(progress.currentProgress, visible: progress.isProgressVisible,
                           running: (progress as? UIPageControlTimerProgress)?.isRunning == true,
                           width: trackWidth(in: native, relativeTo: root))
        }
        if initialWidth == 0 {
            initialWidth = width
            positions = centers
            initialImages = images
        }
        let scale = width / max(1, initialWidth)
        peakScale = max(scale, peakScale)
        // 圆点滑过两个静止槽位的中点时，和最近初始中心的距离约为半个间距。
        if let left = positions.min(), let right = positions.max() {
            for x in centers where x > left && x < right {
                let nearest = positions.map { abs($0 - x) }.min() ?? 0
                travel = max(nearest, travel)
            }
        }
        guard let releaseTime, CACurrentMediaTime() - releaseTime >= (samples.isEmpty ? 0.45 : 0.8) else { return }
        link?.invalidate()
        link = nil
        let values: [String: Any] = ["samples": samples, "peak": peakScale, "final": scale, "travel": travel,
                                     "before": initialImages, "after": images,
                                     "background": sawBackground, "pages": pages,
                                     "fade": fadeDuration, "discrete": discreteDuration,
                                     "reduceMotion": UIAccessibility.isReduceMotionEnabled]
        if let data = try? JSONSerialization.data(withJSONObject: values) {
            output?.accessibilityValue = String(decoding: data, as: UTF8.self)
        }
    }

    private func recordProgress(_ value: Float, visible: Bool, running: Bool, width: CGFloat) {
        samples.append(["value": value, "visible": visible, "running": running, "width": width,
                        "released": releaseTime != nil])
    }

    // 在系统控件中，进度轨道独立于普通圆点。采样与圆点同高的横向胶囊。
    private func trackWidth(in view: UIView, relativeTo root: CALayer) -> CGFloat {
        guard let layer = view.layer.presentation(), !view.isHidden, layer.opacity > 0.05 else { return 0 }
        let rect = layer.convert(layer.bounds, to: root)
        // 填充层在展开时会超出父层的裁剪范围，只读轨道本身的宽度。
        if (6...8.5).contains(rect.height) { return rect.width }
        var width: CGFloat = 0
        for child in view.subviews {
            width = max(width, trackWidth(in: child, relativeTo: root))
        }
        return width
    }
}
#endif

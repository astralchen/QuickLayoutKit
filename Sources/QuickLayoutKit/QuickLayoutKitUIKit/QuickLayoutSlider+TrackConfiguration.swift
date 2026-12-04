import UIKit

extension QuickLayoutSlider {
    /// 轨道配置中的位置使用 0...1 的比例，独立于滑块的实际数值范围。
    public struct TrackConfiguration: Hashable {
        /// 刻度可以携带标题与图片，在拖到该刻度时显示。
        public struct Tick: Hashable {
            public let position: Float
            public var title: String?
            public var image: UIImage?

            public init(position: Float, title: String? = nil, image: UIImage? = nil) {
                self.position = position
                self.title = title
                self.image = image
            }
        }

        public var allowsTickValuesOnly: Bool
        public var neutralValue: Float
        public var enabledRange: ClosedRange<Float>
        public let ticks: [Tick]

        /// 忽略越界刻度，同一位置保留第一个，然后按位置排序。
        public init(allowsTickValuesOnly: Bool = true, neutralValue: Float = 0,
                    enabledRange: ClosedRange<Float> = 0...1, ticks: [Tick]) {
            self.allowsTickValuesOnly = allowsTickValuesOnly
            self.neutralValue = neutralValue
            self.enabledRange = enabledRange
            var seen = Set<Float>()
            self.ticks = ticks.filter { (0...1).contains($0.position) && seen.insert($0.position).inserted }
                .sorted { $0.position < $1.position }
        }

        /// 单个刻度位于中央，两个及以上的刻度等距排列并包含两端。
        public init(allowsTickValuesOnly: Bool = true, neutralValue: Float = 0,
                    enabledRange: ClosedRange<Float> = 0...1, numberOfTicks: Int) {
            self.allowsTickValuesOnly = allowsTickValuesOnly
            self.neutralValue = neutralValue
            self.enabledRange = enabledRange
            if numberOfTicks == 1 {
                ticks = [Tick(position: 0.5)]
            } else {
                ticks = (0..<max(0, numberOfTicks)).map { Tick(position: Float($0) / Float(numberOfTicks - 1)) }
            }
        }

        var selectableRange: ClosedRange<Float> {
            min(1, max(0, enabledRange.lowerBound))...min(1, max(0, enabledRange.upperBound))
        }
    }
}

/// 在轨道内部绘制所有刻度，浅色短线表示已填充的刻度。
final class SliderTrackMarksView: UIView {
    var configuration: QuickLayoutSlider.TrackConfiguration? {
        didSet { setNeedsDisplay() }
    }
    var rightToLeft = false {
        didSet { if oldValue != rightToLeft { setNeedsDisplay() } }
    }

    var filledRange: ClosedRange<CGFloat> = 0...0 {
        didSet { if configuration != nil, oldValue != filledRange { setNeedsDisplay() } }
    }

    override func draw(_ rect: CGRect) {
        guard let configuration, let context = UIGraphicsGetCurrentContext() else { return }
        let width = min(2, bounds.width)
        let height = min(bounds.height, 8)
        guard width > 0, height > 0 else { return }
        let radius = width / 2
        let range = configuration.selectableRange
        for tick in configuration.ticks {
            let relativeX = CGFloat(rightToLeft ? 1 - tick.position : tick.position) * bounds.width
            let x = min(bounds.width - radius, max(radius, relativeX))
            let mark = CGRect(x: x - radius, y: bounds.midY - height / 2, width: width, height: height)
            context.setAlpha(range.contains(tick.position) ? 1 : 0.35)
            let color = filledRange.contains(relativeX) ? UIColor.white : UIColor(white: 0.55, alpha: 1)
            context.setFillColor(color.cgColor)
            context.addPath(UIBezierPath(roundedRect: mark, cornerRadius: radius).cgPath)
            context.fillPath()
        }
    }
}

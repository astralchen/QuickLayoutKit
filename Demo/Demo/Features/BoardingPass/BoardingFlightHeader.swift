import QuickLayoutKit
import UIKit

/// 票面按旅程顺序显示机场和当地起降时间。航班号和机场代码沿用航空标识。
final class BoardingFlightHeader: QuickLayoutView {
    private let airline = boardingLabel(.headline, color: .white)
    private let date = boardingLabel(.subheadline, color: .white)
    private let departure = boardingLabel(.largeTitle, color: .white)
    private let arrival = boardingLabel(.largeTitle, color: .white)
    private let origin = boardingLabel(.subheadline, color: .white)
    private let destination = boardingLabel(.subheadline, color: .white)
    private let outboundTime = boardingLabel(.title3, color: .white)
    private let inboundTime = boardingLabel(.title3, color: .white)
    private let plane = UIImageView(image: UIImage(systemName: "airplane"))
    private let routeLine = UIView()

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.12, green: 0.20, blue: 0.29, alpha: 1)
                : UIColor(red: 0.075, green: 0.18, blue: 0.29, alpha: 1)
        }
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        plane.preferredSymbolConfiguration = .init(textStyle: .headline)
        plane.tintColor = .white
        plane.isAccessibilityElement = false
        routeLine.backgroundColor = UIColor.white.withAlphaComponent(0.55)
        for (label, text) in [(departure, "PVG"), (arrival, "NRT")] {
            let font = UIFont.systemFont(ofSize: 40, weight: .bold)
            label.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: font)
            label.text = text
        }
        outboundTime.text = "09:15"
        inboundTime.text = "13:05"
        reloadLabels()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func reloadLabels() {
        airline.text = Localization.text("boarding.flight")
        date.text = Localization.text("boarding.date")
        origin.text = Localization.text("boarding.origin")
        destination.text = Localization.text("boarding.destination")
        setNeedsQuickLayout()
    }

    override var body: Layout {
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        return VStack(alignment: .leading, spacing: 20) {
            if large {
                VStack(alignment: .leading, spacing: 4) { airline; date }
            } else {
                HStack(spacing: 8) { airline; Spacer(); date }
            }
            if large {
                VStack(alignment: .leading, spacing: 16) { originBlock; destinationBlock }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    originBlock
                    HStack(spacing: 4) {
                        routeLine.resizable().frame(height: 1)
                        plane
                    }.frame(maxWidth: .infinity)
                    destinationBlock
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    private var originBlock: Layout {
        VStack(alignment: .leading, spacing: 3) { departure; origin; outboundTime }
    }

    private var destinationBlock: Layout {
        VStack(alignment: .leading, spacing: 3) { arrival; destination; inboundTime }
    }
}

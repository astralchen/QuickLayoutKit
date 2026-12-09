import QuickLayoutKit
import UIKit

@MainActor
final class BoardingPassTicket {
    private let paper = UIView()
    private let flightHeader = BoardingFlightHeader()
    private let itinerary = boardingLabel(.headline)
    private let seatCaption = boardingLabel(.subheadline, color: .secondaryLabel)
    private let seat = boardingLabel(.largeTitle)
    private let perforation = BoardingPassPerforationView()
    private let gateCaption = boardingLabel(.subheadline, color: .secondaryLabel)

    init() {
        paper.backgroundColor = .secondarySystemGroupedBackground
        paper.layer.cornerRadius = 20
        paper.layer.cornerCurve = .continuous
        seat.text = "18A"
        gateCaption.isAccessibilityElement = false
        perforation.backgroundColor = .clear
        perforation.isOpaque = false
        perforation.contentMode = .redraw
        perforation.isAccessibilityElement = true
        perforation.accessibilityTraits = .image
        perforation.accessibilityIdentifier = "boarding.perforation"
        itinerary.accessibilityIdentifier = "boarding.itinerary"
    }

    func setDashed(_ isDashed: Bool) {
        perforation.isDashed = isDashed
    }

    func reloadLocalizedContent() {
        flightHeader.reloadLabels()
        seatCaption.text = Localization.text("boarding.seat")
        itinerary.text = Localization.text("boarding.itinerary")
        gateCaption.text = Localization.text("boarding.gate")
        perforation.accessibilityLabel = Localization.text("boarding.line")
    }

    private func gateBlock(_ gateHost: QuickLayoutViewControllerRepresentable) -> Layout {
        VStack(alignment: .leading, spacing: 2) {
            gateCaption
            gateHost.resizable().frame(height: ceil(UIFont.preferredFont(forTextStyle: .largeTitle).lineHeight) + 4)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var seatBlock: Layout {
        VStack(alignment: .leading, spacing: 2) { seatCaption; seat }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    func layout(gateHost: QuickLayoutViewControllerRepresentable, spacing: CGFloat, largeText: Bool) -> Layout {
        VStack(spacing: 0) {
            flightHeader.resizable(axis: .horizontal)
            VStack(alignment: .leading, spacing: spacing) {
                itinerary
                perforation.resizable().frame(height: 8)
                if largeText {
                    VStack(alignment: .leading, spacing: 8) { gateBlock(gateHost); seatBlock }
                } else {
                    HStack(alignment: .top, spacing: 16) { gateBlock(gateHost); seatBlock }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }.background { paper.resizable() }
    }
}

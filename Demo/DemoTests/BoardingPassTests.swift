import Testing
import UIKit
@testable import Demo

@MainActor
struct BoardingPassTests {
    @Test func ticketActionsAndAppearancePublishChangesOnce() {
        let model = BoardingPassViewModel()
        var snapshots: [BoardingPassViewModel.State] = []
        model.bind { snapshots.append($0) }
        #expect(snapshots == [.init()])
        model.setSpacious(false)
        model.setDashed(true)
        #expect(snapshots.count == 1)
        model.setSpacious(true)
        #expect(model.state.spacing == 28)
        model.setSpacious(false)
        #expect(model.state.spacing == 12)
        model.setDashed(false)
        #expect(!model.state.isDashed)
        model.setDashed(true)
        model.changeGate()
        #expect(model.state.gate == "B07")
        model.toggleSettings()
        #expect(model.state.showsSettings && model.state.showsUpdatedPass)
        model.changeGate()
        #expect(model.state.gate == "A12")
        model.openBaggage()
        model.toggleBaggage()
        #expect(model.state.isExpanded)
        model.toggleBaggage()
        #expect(!model.state.isExpanded)
        model.toggleBaggage()
        model.openBaggage()
        #expect(!model.state.isExpanded)
        #expect(snapshots.last == model.state)
    }

    @Test func gateSurvivesChangingTheContainerOnScreen() async throws {
        let host = UIViewController()
        let page = BoardingPassViewController()
        let window = try makeVisibleTestWindow(rootViewController: host)
        defer { window.isHidden = true }
        host.addChild(page)
        host.view.addSubview(page.view)
        page.didMove(toParent: host)
        var firstGate: BoardingGateViewController?
        for (step, width) in [CGFloat(350), 850, 350].enumerated() {
            window.frame.size = CGSize(width: width + 80, height: 820)
            host.view.frame = window.bounds
            page.view.frame = CGRect(x: 40, y: 80, width: width, height: 650)
            page.view.setNeedsLayout()
            var frames = ""
            let settled = await waitForCondition {
                page.view.layoutIfNeeded()
                frames = "identifiers: " + page.view.allSubviews(of: UIView.self).compactMap(\.accessibilityIdentifier).joined(separator: ",")
                guard let title = page.view.allSubviews(of: UILabel.self).first(where: { $0.accessibilityIdentifier == "boarding.itinerary" }),
                      let density = page.view.allSubviews(of: UIButton.self).first(where: { $0.accessibilityIdentifier == "boarding.changeGate" }),
                      page.children.contains(where: { $0 is BoardingGateViewController }) else { return false }
                let flight = title.convert(title.bounds, to: page.view)
                let control = density.convert(density.bounds, to: page.view)
                let safe = page.view.safeAreaLayoutGuide.layoutFrame
                var folds: [CGRect] = []
                #if compiler(>=6.4)
                if #available(iOS 27.1, *) {
                    folds = page.view.reservedRegions(kind: .division).map { $0.frame.offsetBy(dx: -safe.minX, dy: -safe.minY) }
                }
                #endif
                frames = "safe \(safe), divisions \(folds), flight \(flight), density \(control)"
                guard !flight.isEmpty, !control.isEmpty else { return false }
                let placement = BoardingPassPlacement.resolve(size: safe.size, divisions: folds,
                    largeText: page.traitCollection.preferredContentSizeCategory.isAccessibilityCategory,
                    rtl: page.view.effectiveUserInterfaceLayoutDirection == .rightToLeft)
                if case let .panes(ticket, editor) = placement, ticket.minY == editor.minY {
                    return control.minX >= flight.maxX || flight.minX >= control.maxX
                }
                return control.minY >= flight.maxY
            }
            try #require(settled, "Step \(step), width \(width), \(frames)")
            let gate = try #require(page.children.compactMap { $0 as? BoardingGateViewController }.first)
            if let firstGate {
                #expect(gate === firstGate)
                #expect(gate.gate == "B07")
            } else {
                firstGate = gate
                let button = try #require(page.view.allSubviews(of: UIButton.self).first { $0.accessibilityIdentifier == "boarding.changeGate" })
                button.sendActions(for: .touchUpInside)
                #expect(gate.gate == "B07")
            }
        }
    }

    #if compiler(>=6.4)
    @available(iOS 27.1, *)
    @Test func visiblePanesRespectTheSystemDivision() async throws {
        let page = BoardingPassViewController()
        let window = try makeVisibleTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        let settled = await waitForCondition {
            page.view.layoutIfNeeded()
            guard let ticket = page.view.allSubviews(of: UILabel.self).first(where: { $0.accessibilityIdentifier == "boarding.itinerary" }),
                  let editor = page.view.allSubviews(of: UIButton.self).first(where: { $0.accessibilityIdentifier == "boarding.changeGate" })
            else { return false }
            let safe = page.view.safeAreaLayoutGuide.layoutFrame
            let preview = ticket.convert(ticket.bounds, to: page.view)
            let picker = editor.convert(editor.bounds, to: page.view)
            guard !preview.isEmpty, !picker.isEmpty, safe.contains(preview), safe.contains(picker) else { return false }
            for division in page.view.reservedRegions(kind: .division) {
                let cut = safe.intersection(division.frame)
                guard !cut.isEmpty else { continue }
                guard !preview.intersects(cut), !picker.intersects(cut) else { return false }
                if cut.height >= safe.height - 1, min(cut.minX - safe.minX, safe.maxX - cut.maxX) >= 230 {
                    guard (preview.midX < cut.midX) != (picker.midX < cut.midX) else { return false }
                } else if cut.width >= safe.width - 1, min(cut.minY - safe.minY, safe.maxY - cut.maxY) >= 140 {
                    guard preview.maxY <= cut.minY, picker.minY >= cut.maxY else { return false }
                }
            }
            return true
        }
        #expect(settled)
        print("Boarding pass active divisions:", page.view.reservedRegions(kind: .division).map(\.frame))
    }
    #endif

    @Test func changingPerforationRepaintsTheMountedTicket() async throws {
        let page = BoardingPassViewController()
        let window = try makeVisibleTestWindow(rootViewController: page)
        defer { window.isHidden = true }
        page.view.layoutIfNeeded()
        let settings = try #require(page.view.allSubviews(of: UIButton.self).first { $0.accessibilityIdentifier == "boarding.settings" })
        settings.sendActions(for: .touchUpInside)
        page.view.layoutIfNeeded()
        let picker = try #require(page.view.allSubviews(of: UISegmentedControl.self).first { $0.accessibilityIdentifier == "boarding.stroke" })
        let line = try #require(page.view.allSubviews(of: BoardingPassPerforationView.self).first)
        try #require(line.bounds.width > 10 && line.bounds.height > 0)

        func pixels() -> Data? {
            line.layer.displayIfNeeded()
            return UIGraphicsImageRenderer(bounds: line.bounds).image { context in
                line.layer.render(in: context.cgContext)
            }.pngData()
        }
        let dashed = try #require(pixels())
        picker.selectedSegmentIndex = 1
        picker.sendActions(for: .valueChanged)
        #expect(!line.isDashed)
        #expect(pixels() != dashed)
        picker.selectedSegmentIndex = 0
        picker.sendActions(for: .valueChanged)
        #expect(line.isDashed)
        #expect(pixels() == dashed)
    }

    @Test func placementUsesVisiblePanesAtBothFoldOrientations() {
        let size = CGSize(width: 800, height: 600)
        let left = CGRect(x: 0, y: 0, width: 340, height: 600)
        let right = CGRect(x: 360, y: 0, width: 440, height: 600)
        let book = [CGRect(x: 340, y: -50, width: 20, height: 700)]
        #expect(BoardingPassPlacement.resolve(size: size, divisions: book, largeText: false, rtl: false) == .panes(ticket: left, editor: right))
        #expect(BoardingPassPlacement.resolve(size: size, divisions: book, largeText: false, rtl: true) == .panes(ticket: right, editor: left))
        #expect(BoardingPassPlacement.resolve(size: size, divisions: book, largeText: true, rtl: false) == .stacked(right))
        let tabletop = [CGRect(x: 0, y: 280, width: 800, height: 40)]
        #expect(BoardingPassPlacement.resolve(size: size, divisions: tabletop, largeText: false, rtl: true) ==
                .panes(ticket: CGRect(x: 0, y: 0, width: 800, height: 280), editor: CGRect(x: 0, y: 320, width: 800, height: 280)))
        let clipped = [CGRect(x: -10, y: 0, width: 20, height: 600)]
        #expect(BoardingPassPlacement.resolve(size: size, divisions: clipped, largeText: false, rtl: false) ==
                .stacked(CGRect(x: 10, y: 0, width: 790, height: 600)))
        for size in [CGSize(width: 375, height: 600), size] {
            #expect(BoardingPassPlacement.resolve(size: size, divisions: [], largeText: true, rtl: true) == .stacked(CGRect(origin: .zero, size: size)))
        }
    }
}

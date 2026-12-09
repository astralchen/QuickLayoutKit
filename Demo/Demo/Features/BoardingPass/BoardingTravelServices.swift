import QuickLayoutKit
import UIKit

@MainActor
final class BoardingTravelServices {
    private let notification = boardingLabel(.title2)
    private let gateMessage = boardingLabel(.body)
    private let servicesTitle = boardingLabel(.title2)
    private let baggageSummary = boardingLabel(.subheadline, color: .secondaryLabel)
    private let noticePaper = UIView()
    private let servicesPaper = UIView()
    private let layoutLabel = boardingLabel(.headline)
    private let lineLabel = boardingLabel(.headline)
    private let densityControl = UISegmentedControl(items: ["", ""])
    private let strokeControl = UISegmentedControl(items: ["", ""])
    private let gateButton = UIButton(configuration: .tinted())
    private let bagButton = UIButton(configuration: .tinted())
    private let settingsButton = UIButton(configuration: .plain())

    init(
        onChangeGate: @escaping () -> Void,
        onShowBaggage: @escaping (UIView) -> Void,
        onToggleSettings: @escaping () -> Void,
        onSetSpacious: @escaping (Bool) -> Void,
        onSetDashed: @escaping (Bool) -> Void
    ) {
        for surface in [noticePaper, servicesPaper] {
            surface.backgroundColor = .secondarySystemGroupedBackground
            surface.layer.cornerCurve = .continuous
            surface.layer.cornerRadius = 16
        }
        notification.accessibilityTraits.insert(.header)
        servicesTitle.accessibilityTraits.insert(.header)
        gateMessage.accessibilityIdentifier = "boarding.notice"
        gateButton.configuration?.image = UIImage(systemName: "arrow.triangle.2.circlepath")
        gateButton.configuration?.imagePadding = 8
        bagButton.configuration?.image = UIImage(systemName: "suitcase")
        bagButton.configuration?.imagePadding = 8
        settingsButton.configuration?.image = UIImage(systemName: "slider.horizontal.3")
        settingsButton.configuration?.imagePadding = 8
        densityControl.accessibilityIdentifier = "boarding.density"
        strokeControl.accessibilityIdentifier = "boarding.stroke"
        gateButton.accessibilityIdentifier = "boarding.changeGate"
        bagButton.accessibilityIdentifier = "boarding.baggage"
        settingsButton.accessibilityIdentifier = "boarding.settings"
        densityControl.addAction(UIAction { [weak densityControl] _ in
            guard let densityControl else { return }
            onSetSpacious(densityControl.selectedSegmentIndex == 1)
        }, for: .valueChanged)
        strokeControl.addAction(UIAction { [weak strokeControl] _ in
            guard let strokeControl else { return }
            onSetDashed(strokeControl.selectedSegmentIndex == 0)
        }, for: .valueChanged)
        gateButton.addAction(UIAction { _ in onChangeGate() }, for: .touchUpInside)
        bagButton.addAction(UIAction { [weak bagButton] _ in
            guard let bagButton else { return }
            onShowBaggage(bagButton)
        }, for: .touchUpInside)
        settingsButton.addAction(UIAction { _ in onToggleSettings() }, for: .touchUpInside)
    }

    func render(_ state: BoardingPassViewModel.State) {
        gateButton.accessibilityValue = state.gate
        densityControl.selectedSegmentIndex = state.spacious ? 1 : 0
        strokeControl.selectedSegmentIndex = state.isDashed ? 0 : 1
        gateMessage.text = Localization.text(state.showsUpdatedPass ? "boarding.updatedNotice" : "boarding.originalNotice")
        gateButton.configuration?.title = Localization.text(state.showsUpdatedPass ? "boarding.originalPass" : "boarding.updatedPass")
        settingsButton.configuration?.title = Localization.text(state.showsSettings ? "boarding.hideSettings" : "boarding.settings")
    }

    func reloadLocalizedContent() {
        notification.text = Localization.text("boarding.notification")
        servicesTitle.text = Localization.text("boarding.services")
        baggageSummary.text = Localization.text("boarding.allowance")
        layoutLabel.text = Localization.text("boarding.layout")
        lineLabel.text = Localization.text("boarding.line")
        densityControl.accessibilityLabel = layoutLabel.text
        strokeControl.accessibilityLabel = lineLabel.text
        for (index, key) in ["boarding.compact", "boarding.spacious"].enumerated() {
            densityControl.setTitle(Localization.text(key), forSegmentAt: index)
        }
        for (index, key) in ["boarding.dashed", "boarding.solid"].enumerated() {
            strokeControl.setTitle(Localization.text(key), forSegmentAt: index)
        }
        bagButton.configuration?.title = Localization.text("boarding.baggage")
    }

    func layout(showsSettings: Bool) -> Layout {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                notification
                gateMessage
                gateButton.frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background { noticePaper.resizable() }

            VStack(alignment: .leading, spacing: 8) {
                servicesTitle
                baggageSummary
                bagButton.frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background { servicesPaper.resizable() }

            settingsButton.frame(minHeight: 44)
            if showsSettings {
                layoutLabel
                densityControl.resizable(axis: .horizontal).frame(minHeight: 44)
                lineLabel
                strokeControl.resizable(axis: .horizontal).frame(minHeight: 44)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

import QuickLayoutKit
import UIKit

@MainActor
func boardingLabel(_ style: UIFont.TextStyle, color: UIColor = .label) -> UILabel {
    let label = UILabel()
    label.font = .preferredFont(forTextStyle: style)
    label.adjustsFontForContentSizeCategory = true
    label.textColor = color
    label.numberOfLines = 0
    return label
}

struct PerforationInvalidation: @MainActor UIViewInvalidating {
    @MainActor func invalidate(view: UIView) {
        view.setNeedsDisplay(CGRect(x: 0, y: view.bounds.midY - 2, width: view.bounds.width, height: 4))
    }
}

final class BoardingPassPerforationView: UIView {
    @UIView.Invalidating(PerforationInvalidation()) var isDashed = true

    override var accessibilityValue: String? {
        get { Localization.text(isDashed ? "boarding.dashed" : "boarding.solid") }
        set { super.accessibilityValue = newValue }
    }

    override func draw(_ rect: CGRect) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: bounds.midY))
        path.addLine(to: CGPoint(x: bounds.width, y: bounds.midY))
        path.lineWidth = 2
        if isDashed { path.setLineDash([5, 4], count: 2, phase: 0) }
        UIColor.secondaryLabel.setStroke()
        path.stroke()
    }
}

final class BoardingGateViewController: UIViewController {
    @Invalidating(.init { $0.updateGateDisplay() }) var gate: String = "A12"
    private let label = boardingLabel(.largeTitle)

    override func loadView() {
        label.accessibilityIdentifier = "boarding.gate"
        view = label
        updateGateDisplay()
    }

    func updateGateDisplay() {
        guard isViewLoaded else { return }
        label.text = gate
        label.accessibilityLabel = Localization.text("boarding.gate")
        label.accessibilityValue = gate
    }
}

final class BoardingBaggageViewController: LocalizedQuickLayoutHostingController {
    @Invalidating(.contentSize) var isExpanded = false
    var onToggle: (() -> Void)?
    var idealWidth: CGFloat = 300
    private let summary = boardingLabel(.headline)
    private let rules = boardingLabel(.body)
    private let toggle = UIButton(configuration: .tinted())
    private let close = UIButton(configuration: .plain())
    private let scroll = QuickLayoutScrollView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.accessibilityIdentifier = "boarding.baggagePanel"
        rules.accessibilityIdentifier = "boarding.rules"
        toggle.accessibilityIdentifier = "boarding.toggleRules"
        close.accessibilityIdentifier = "boarding.close"
        toggle.addAction(UIAction { [weak self] _ in self?.onToggle?() }, for: .touchUpInside)
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        summary.text = Localization.text("boarding.allowance")
        rules.text = Localization.text("boarding.rules")
        close.configuration?.title = Localization.text("boarding.done")
        refreshToggle()
    }

    func refreshToggle() {
        toggle.configuration?.title = Localization.text(isExpanded ? "boarding.collapse" : "boarding.expand")
    }

    private var contents: Layout {
        VStack(alignment: .leading, spacing: 12) {
            summary
            toggle.frame(minHeight: 44)
            if isExpanded { rules }
            close.frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    override var body: Layout {
        if modalPresentationStyle == .pageSheet || traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            ScrollView(scroll) { contents }.safeAreaPadding(0)
        } else {
            contents.frame(width: idealWidth)
        }
    }
}

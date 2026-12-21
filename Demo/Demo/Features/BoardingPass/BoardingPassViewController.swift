import QuickLayoutKit
import UIKit

final class BoardingPassViewController: LocalizedQuickLayoutHostingController {
    override var localizedTitleKey: String? { "boarding.title" }
    @Invalidating(.layout) private var spacing: CGFloat = 12
    @Invalidating(.layout) private var showsSettings = false

    private let model = BoardingPassViewModel()
    // 每个滚动宿主记录自己已挂载的子视图。栏数改变时更换宿主，
    // 让返回的票面和控件重新挂载；业务视图、子控制器和 ViewModel 仍是原实例。
    private var primaryScroll = QuickLayoutScrollView()
    private var secondaryScroll: QuickLayoutScrollView?

    private let ticket = BoardingPassTicket()
    private lazy var services = BoardingTravelServices(
        onChangeGate: { [weak self] in self?.showPassVersion() },
        onShowBaggage: { [weak self] source in self?.showBaggage(from: source) },
        onToggleSettings: { [model] in model.toggleSettings() },
        onSetSpacious: { [model] in model.setSpacious($0) },
        onSetDashed: { [model] in model.setDashed($0) }
    )
    private let gate = BoardingGateViewController()
    private lazy var gateHost = QuickLayoutViewControllerRepresentable(gate, parent: self)
    private weak var baggage: BoardingBaggageViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        model.bind { [weak self] state in self?.render(state) }
    }

    private func render(_ state: BoardingPassViewModel.State) {
        spacing = CGFloat(state.spacing)
        gate.gate = state.gate
        ticket.setDashed(state.isDashed)
        services.render(state)
        showsSettings = state.showsSettings
        baggage?.isExpanded = state.isExpanded
        baggage?.refreshToggle()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        ticket.reloadLocalizedContent()
        services.reloadLocalizedContent()
        gate.updateGateDisplay()
        baggage?.reloadLocalizedContent()
        render(model.state)
    }

    override var body: Layout {
        GeometryReader { [weak self] proxy in
            guard let self else { return [] }
            return pageLayout(in: proxy)
        }
        .safeAreaPadding(0)
    }

    @FastArrayBuilder<Element>
    private func pageLayout(in proxy: GeometryProxy) -> [Element] {
        var divisions: [CGRect] {
            #if compiler(>=6.4)
            if #available(iOS 27.1, *) {
                return proxy.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed).map(\.frame)
            }
            #endif
            return []
        }
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        switch BoardingPassPlacement.resolve(size: proxy.size, divisions: divisions, largeText: largeText, rtl: rtl) {
        case .stacked(let area):
            let scrolls = scrolls(forTwoPanes: false)
            ScrollView(scrolls.primary) {
                VStack(alignment: .leading, spacing: 24) {
                    ticket.layout(gateHost: gateHost, spacing: spacing, largeText: largeText)
                    services.layout(showsSettings: showsSettings)
                }.padding(16)
            }
            .frame(width: area.width, height: area.height)
            .position(x: rtl ? proxy.size.width - area.midX : area.midX, y: area.midY)
        case .panes(let preview, let controls):
            let scrolls = scrolls(forTwoPanes: true)
            ZStack {
                ScrollView(scrolls.primary) {
                    ticket.layout(gateHost: gateHost, spacing: spacing, largeText: largeText).padding(16)
                }
                .frame(width: preview.width, height: preview.height)
                .position(x: rtl ? proxy.size.width - preview.midX : preview.midX, y: preview.midY)
                if let secondary = scrolls.secondary {
                    ScrollView(secondary) { services.layout(showsSettings: showsSettings).padding(16) }
                        .frame(width: controls.width, height: controls.height)
                        .position(x: rtl ? proxy.size.width - controls.midX : controls.midX, y: controls.midY)
                }
            }
        }
    }

    private func scrolls(forTwoPanes twoPanes: Bool) -> (primary: QuickLayoutScrollView, secondary: QuickLayoutScrollView?) {
        if twoPanes != (secondaryScroll != nil) {
            primaryScroll = QuickLayoutScrollView()
            secondaryScroll = twoPanes ? QuickLayoutScrollView() : nil
        }
        return (primaryScroll, secondaryScroll)
    }

    private func showPassVersion() {
        model.changeGate()
        guard let gateView = gate.viewIfLoaded else { return }
        view.layoutIfNeeded()
        let rect = gateView.convert(gateView.bounds, to: primaryScroll).insetBy(dx: 0, dy: -16)
        primaryScroll.scrollRectToVisible(rect, animated: !UIAccessibility.isReduceMotionEnabled)
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .layoutChanged, argument: gateView)
        }
    }

    private func showBaggage(from source: UIView) {
        guard presentedViewController == nil else { return }
        let content = BoardingBaggageViewController()
        content.onToggle = { [weak self] in self?.model.toggleBaggage() }
        content.idealWidth = min(340, max(1, view.safeAreaLayoutGuide.layoutFrame.width - 32))
        content.modalPresentationStyle = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .pageSheet : .popover
        content.sizingOptions = [.preferredContentSize]
        content.popoverPresentationController?.delegate = self
        content.popoverPresentationController?.sourceView = source
        content.popoverPresentationController?.sourceRect = source.bounds
        baggage = content
        model.openBaggage()
        present(content, animated: true)
    }
}

extension BoardingPassViewController: UIPopoverPresentationControllerDelegate {
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle {
        traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .pageSheet : .none
    }
}

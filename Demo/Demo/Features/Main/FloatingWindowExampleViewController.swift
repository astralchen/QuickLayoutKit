import QuickLayoutKit
import UIKit

/// 用同一张封面和详情页，对照默认 push、系统 Zoom 与可拖动浮窗。
final class FloatingWindowExampleViewController: LocalizedViewController, FloatingWindowControllerDelegate {
    override var localizedTitleKey: String? { "demo.floatingWindow.title" }

    private let modes = UISegmentedControl()
    private let hint = UILabel()
    private let radiusLabel = UILabel()
    private let radiusSlider = UISlider()
    private let controlsScroll = UIScrollView()
    private let cover = UIButton(type: .custom)
    private let image = UIImage(named: "RoomCoverJazz")
    private var cardConfiguration: FloatingWindowController.Configuration = {
        var configuration = FloatingWindowController.Configuration()
        configuration.preferredContentSize = CGSize(width: 108, height: 144)
        configuration.docking = .allowsEdgeCollapse
        configuration.initialDockingPosition = .init(verticalFraction: 0.5)
        return configuration
    }()
    private var floatingWindow: FloatingWindowController?
    private var isFloatingMode: Bool { modes.selectedSegmentIndex == modes.numberOfSegments - 1 }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        modes.insertSegment(withTitle: "Push", at: 0, animated: false)
        if #available(iOS 18.0, *) { modes.insertSegment(withTitle: "Zoom", at: 1, animated: false) }
        modes.insertSegment(withTitle: nil, at: modes.numberOfSegments, animated: false)
        modes.selectedSegmentIndex = modes.numberOfSegments - 1
        modes.addAction(UIAction { [weak self] _ in self?.floatingWindow?.close(animated: false) }, for: .valueChanged)
        modes.accessibilityIdentifier = "floatingExample.mode"
        hint.font = .preferredFont(forTextStyle: .subheadline)
        hint.adjustsFontForContentSizeCategory = true
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0

        var style = UIButton.Configuration.plain()
        style.background.image = image
        style.background.imageContentMode = .scaleAspectFill
        style.cornerStyle = .fixed
        style.background.cornerRadius = 0
        cover.configuration = style
        cover.clipsToBounds = true
        cover.accessibilityIdentifier = "floatingExample.open"
        cover.addAction(UIAction { [weak self] _ in self?.openCover() }, for: .touchUpInside)

        radiusLabel.font = .preferredFont(forTextStyle: .subheadline)
        radiusLabel.adjustsFontForContentSizeCategory = true
        radiusLabel.numberOfLines = 0
        radiusLabel.isAccessibilityElement = false
        radiusSlider.maximumValue = Float(cardConfiguration.preferredContentSize.width / 2)
        radiusSlider.value = Float(cardConfiguration.cornerRadius)
        radiusSlider.accessibilityIdentifier = "floatingExample.cornerRadius"
        radiusSlider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            radiusSlider.value = radiusSlider.value.rounded()
            cardConfiguration.cornerRadius = CGFloat(radiusSlider.value)
            updateRadius()
        }, for: .valueChanged)

        let controls = UIStackView(arrangedSubviews: [modes, radiusLabel, radiusSlider, hint])
        controls.axis = .vertical
        controls.spacing = 12
        controls.translatesAutoresizingMaskIntoConstraints = false
        controls.setCustomSpacing(2, after: radiusLabel)
        controlsScroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(controlsScroll)
        controlsScroll.addSubview(controls)
        view.addSubview(cover)
        let content = controlsScroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: content.topAnchor),
            controls.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            controls.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            controls.widthAnchor.constraint(equalTo: controlsScroll.frameLayoutGuide.widthAnchor)
        ])
        reloadLocalizedContent()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 4, dy: 4)
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        // 使用窗口安全区的垂直中点，使基准封面和首次停靠的浮窗具有相同的缩放端点。
        let midY = view.window.map { view.convert($0.safeAreaLayoutGuide.layoutFrame, from: $0).midY } ?? safe.midY
        let cardSize = cardConfiguration.preferredContentSize
        cover.frame = CGRect(x: rtl ? safe.minX : safe.maxX - cardSize.width,
                             y: midY - cardSize.height / 2, width: cardSize.width, height: cardSize.height)

        // 矮窗口将控件放在封面旁边，窄窗口在封面上方滚动，保留封面的系统转场起点。
        var available = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 16, dy: 16)
        if available.width > available.height {
            let minX = rtl ? cover.frame.maxX + 12 : available.minX
            let maxX = rtl ? available.maxX : cover.frame.minX - 12
            available.origin.x = minX
            available.size.width = max(0, maxX - minX)
        } else {
            available.size.height = max(0, cover.frame.minY - 12 - available.minY)
        }
        controlsScroll.frame = available
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        if modes.numberOfSegments > 0 {
            modes.setTitle(Localization.text("floatingExample.window"), forSegmentAt: modes.numberOfSegments - 1)
        }
        hint.text = Localization.text("floatingExample.hint")
        cover.accessibilityLabel = Localization.text("floatingExample.open")
        radiusSlider.accessibilityLabel = Localization.text("floatingExample.radius")
        updateRadius()
    }

    private func updateRadius() {
        let value = Localization.text("floatingExample.points", Int(cardConfiguration.cornerRadius))
        radiusLabel.text = [Localization.text("floatingExample.radius"), value].joined(separator: "  ")
        radiusSlider.accessibilityValue = value
        if #available(iOS 26, *) {
            cover.cornerConfiguration = .corners(radius: .containerConcentric(minimum: cardConfiguration.cornerRadius))
        } else {
            cover.layer.cornerRadius = cardConfiguration.cornerRadius
            cover.layer.cornerCurve = .continuous
        }
        floatingWindow?.updateCornerRadius(cardConfiguration.cornerRadius)
    }

    private func openCover() {
        guard let nav = navigationController, nav.topViewController === self, nav.transitionCoordinator == nil else { return }
        let detail = UIViewController()
        detail.view = makeCover()
        detail.view.isUserInteractionEnabled = true
        detail.hidesBottomBarWhenPushed = true
        let actionTitle = Localization.text(isFloatingMode ? "floatingWindow.collapsePage" : "floatingExample.back")
        let detailAction = UIAction(title: actionTitle) { [weak self, weak nav, weak detail] _ in
            guard let self, let nav, let detail, nav.topViewController === detail,
                  nav.transitionCoordinator == nil, let window = detail.view.window else { return }
            if isFloatingMode {
                let controller = FloatingWindowController(window: window)
                controller.delegate = self
                floatingWindow = controller
                cover.isHidden = true
                let card = UIViewController()
                card.view = makeCover()
                if !controller.collapseToFloatingWindow(detail, in: nav, contentViewController: card, configuration: cardConfiguration,
                                       prepareToRestore: { [weak self, weak nav] in
                    guard let self else { return false }
                    guard nav?.topViewController === self else { return false }
                    (tabBarController as? AppTabBarController)?.select(.examples)
                    return true
                }) {
                    showCover()
                }
            } else {
                nav.popViewController(animated: true)
            }
        }
        detail.navigationItem.rightBarButtonItem = UIBarButtonItem(primaryAction: detailAction)
        detail.navigationItem.rightBarButtonItem?.accessibilityIdentifier = "floatingExample.detailAction"
        if #available(iOS 18.0, *), modes.selectedSegmentIndex != 0 {
            detail.preferredTransition = .zoom { [weak self] _ in self?.cover }
        }
        nav.pushViewController(detail, animated: true)
    }

    private func makeCover() -> UIImageView {
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        return imageView
    }

    func floatingWindowController(_ controller: FloatingWindowController, didRestore page: UIViewController) {
        showCover()
    }

    func floatingWindowController(_ controller: FloatingWindowController, didClose page: UIViewController) {
        showCover()
    }

    func floatingWindowController(_ controller: FloatingWindowController, didCancelCollapseOf page: UIViewController) {
        showCover()
    }

    private func showCover() {
        floatingWindow = nil
        cover.isHidden = false
    }
}

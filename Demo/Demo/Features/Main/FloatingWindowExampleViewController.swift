import QuickLayoutKit
import UIKit

/// 用同一张封面和详情页，对照默认 push、系统 Zoom 与可拖动浮窗。
final class FloatingWindowExampleViewController: LocalizedViewController, FloatingWindowControllerDelegate {
    override var localizedTitleKey: String? { "demo.floatingWindow.title" }

    private let modes = UISegmentedControl()
    private let hint = UILabel()
    private let cover = UIButton(type: .custom)
    private let image = UIImage(named: "RoomCoverJazz")
    private let cardConfiguration = FloatingWindowController.Configuration(
        preferredContentSize: CGSize(width: 108, height: 144), initialDockingPosition: .init(verticalFraction: 0.5)
    )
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
        if #available(iOS 26, *) {
            cover.cornerConfiguration = .corners(radius: .containerConcentric(minimum: cardConfiguration.cornerRadius))
        } else {
            cover.layer.cornerRadius = cardConfiguration.cornerRadius
            cover.layer.cornerCurve = .continuous
        }
        cover.clipsToBounds = true
        cover.accessibilityIdentifier = "floatingExample.open"
        cover.addAction(UIAction { [weak self] _ in self?.openCover() }, for: .touchUpInside)

        let controls = UIStackView(arrangedSubviews: [modes, hint])
        controls.axis = .vertical
        controls.spacing = 12
        controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        view.addSubview(cover)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16),
            controls.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            controls.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16)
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
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        if modes.numberOfSegments > 0 {
            modes.setTitle(Localization.text("floatingExample.window"), forSegmentAt: modes.numberOfSegments - 1)
        }
        hint.text = Localization.text("floatingExample.hint")
        cover.accessibilityLabel = Localization.text("floatingExample.open")
    }

    private func openCover() {
        guard let nav = navigationController, nav.topViewController === self, nav.transitionCoordinator == nil else { return }
        let detail = UIViewController()
        detail.view = makeCover()
        detail.view.isUserInteractionEnabled = true
        detail.hidesBottomBarWhenPushed = true
        let minimize = UIAction(title: Localization.text("liveRoom.minimize")) { [weak self, weak nav, weak detail] _ in
            guard let self, let nav, let detail, nav.topViewController === detail,
                  nav.transitionCoordinator == nil, let window = detail.view.window else { return }
            if isFloatingMode {
                let controller = FloatingWindowController(window: window)
                controller.delegate = self
                if controller.minimize(detail, in: nav, contentView: makeCover(), configuration: cardConfiguration,
                                       prepareToRestore: { [weak self, weak nav] in
                    guard let self else { return false }
                    guard nav?.topViewController === self else { return false }
                    (tabBarController as? AppTabBarController)?.select(.examples)
                    return true
                }) {
                    floatingWindow = controller
                    cover.isHidden = true
                }
            } else {
                nav.popViewController(animated: true)
            }
        }
        detail.navigationItem.rightBarButtonItem = UIBarButtonItem(primaryAction: minimize)
        detail.navigationItem.rightBarButtonItem?.accessibilityIdentifier = "floatingExample.minimize"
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
        floatingWindow = nil
        cover.isHidden = false
    }

    func floatingWindowController(_ controller: FloatingWindowController, didClose page: UIViewController) {
        floatingWindow = nil
        cover.isHidden = false
    }
}

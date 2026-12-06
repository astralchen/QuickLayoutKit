import AppLocalization
import QuickLayoutKit
import UIKit
import class SwiftUI.UIHostingController

/// 在短信式输入栏中对比关闭动画和两种动画时长的伸缩效果。
final class QuickLayoutTextFieldExampleController: LocalizedQuickLayoutHostingController, UITextViewDelegate {
    override var localizedTitleKey: String? { "demo.quickLayoutTextField.title" }

    private let editor = QuickLayoutTextField()
        .textFieldStyle(.plain)
        .lineLimit(1...5)
    private let sendButton = UIButton(type: .system)
    private let durationControl = UISegmentedControl(items: ["", "", ""])
    private let sentMessage = UITextView()

    private let surface: UIVisualEffectView = {
        let surface: UIVisualEffectView
        if #available(iOS 26.0, *) {
            surface = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            surface.cornerConfiguration = .uniformCorners(radius: .fixed(22))
        } else {
            surface = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
            surface.layer.cornerRadius = 22
            surface.clipsToBounds = true
        }
        surface.isUserInteractionEnabled = false
        return surface
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 16.0, *) {
            navigationItem.leftItemsSupplementBackButton = true
            let comparison = UIBarButtonItem(image: UIImage(systemName: "ruler"), primaryAction: UIAction { [weak self] _ in
                self?.navigationController?.pushViewController(UIHostingController(rootView: TextFieldSizingComparison()), animated: true)
            })
            comparison.accessibilityLabel = "QuickLayout / SwiftUI"
            navigationItem.leftBarButtonItem = comparison
        }
        quickLayoutKeyboardSafeAreaBehavior = .followsDockedKeyboard()
        durationControl.selectedSegmentIndex = 1
        durationControl.addTarget(self, action: #selector(changeAnimation), for: .valueChanged)

        editor.delegate = self
        editor.backgroundColor = .clear
        editor.font = .preferredFont(forTextStyle: .body)
        editor.textContainerInset = UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
        editor.textContainer.lineFragmentPadding = 0
        editor.accessibilityIdentifier = "quickLayoutTextField.editor"
        sendButton.setImage(UIImage(systemName: "arrow.up.circle.fill", withConfiguration:
            UIImage.SymbolConfiguration(pointSize: 30, weight: .semibold)), for: .normal)
        sendButton.accessibilityIdentifier = "quickLayoutTextField.send"
        sendButton.addTarget(self, action: #selector(sendMessage), for: .touchUpInside)
        sentMessage.isEditable = false
        sentMessage.backgroundColor = .clear
        sentMessage.font = .preferredFont(forTextStyle: .body)
        sentMessage.adjustsFontForContentSizeCategory = true
        sentMessage.accessibilityIdentifier = "quickLayoutTextField.sent"

        textViewDidChange(editor)
    }

    override var body: Layout {
        VStack(spacing: 0) {
            durationControl
                .padding(.bottom, 12)
            sentMessage
                .resizable()
                .padding(.bottom, 8)
            HStack(alignment: .bottom, spacing: 0) {
                editor
                sendButton.resizable().frame(width: 44, height: 44)
            }
            .padding(.leading, 14)
            // 输入栏只占用内容所需的高度，剩余空间交给上方的消息区域。
            .fixedSize(axis: .vertical)
            .background { surface.resizable() }
        }
        .safeAreaPadding(.top, 12)
        .safeAreaPadding(.horizontal, 16)
        // 键盘停靠时，底部安全区域包含键盘高度；额外的 6 点是输入栏与键盘的间距。
        .safeAreaPadding(.bottom, 6)
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        editor.placeholder = Localization.text("imessage.composer.placeholder")
        editor.accessibilityLabel = editor.placeholder
        sendButton.accessibilityLabel = Localization.text("imessage.composer.send")
        durationControl.accessibilityLabel = Localization.text("quickLayoutTextField.animation")
        durationControl.setTitle(Localization.text("quickLayoutTextField.noAnimation"), forSegmentAt: 0)
        let formatter = MeasurementFormatter()
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .short
        for (index, seconds) in [0.2, 0.6].enumerated() {
            durationControl.setTitle(formatter.string(from: Measurement(value: seconds, unit: UnitDuration.seconds)),
                                     forSegmentAt: index + 1)
        }
    }

    @objc private func changeAnimation() {
        editor.animateHeightChange = durationControl.selectedSegmentIndex != 0
        editor.animationDuration = durationControl.selectedSegmentIndex == 2 ? 0.6 : 0.2
    }

    func textViewDidChange(_ textView: UITextView) {
        sendButton.isHidden = textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @objc private func sendMessage() {
        sentMessage.text = editor.text
        editor.text = ""
        textViewDidChange(editor)
    }
}

import QuickLayoutKit
import UIKit

/// 分栏尚未选中内容或当前会话被删除时显示的详情页。
final class DetailPlaceholderViewController: LocalizedQuickLayoutHostingController {
    private let sectionID: AppTab
    private var fallback: UIView?

    init(tab: AppTab) {
        sectionID = tab
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var localizedTitleKey: String? { sectionID == .chat ? nil : sectionID.titleKey }

    override func viewDidLoad() {
        super.viewDidLoad()
        if sectionID != .chat { view.backgroundColor = .systemGroupedBackground }
        view.accessibilityIdentifier = sectionID == .chat ? "chats.placeholder" : "\(sectionID.rawValue).placeholder"
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        let state: EmptyState
        switch sectionID {
        case .examples:
            state = EmptyState(text: Localization.text("app.examples.select"), symbol: sectionID.symbol)
        case .voiceRoom:
            state = EmptyState(text: Localization.text("app.voiceRoom.select"), symbol: sectionID.symbol)
        case .video:
            state = EmptyState(text: Localization.text("app.video.select"), symbol: sectionID.symbol)
        case .chat:
            state = EmptyState(text: Localization.text("chats.select"), secondaryText: Localization.text("chats.selectHint"),
                               symbol: "bubble.left.and.bubble.right")
        }
        if #available(iOS 17.0, *) {
            contentUnavailableConfiguration = state.configuration
        } else {
            fallback = state.makeFallbackView()
        }
    }

    override var body: Layout {
        guard let fallback else { return super.body }
        return fallback.resizable().safeAreaPadding()
    }
}

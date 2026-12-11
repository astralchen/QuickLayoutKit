import QuickLayoutKit
import UIKit

@MainActor
struct WorkspaceThread {
    let id: String
    let titleKey: String
    let author: String
    let symbol: String
    let pinned: Bool
    let messageKey: String?
    var followUpKey: String?
    var replies: [String] = []
    var draft = ""

    var title: String {
        guard messageKey == nil, let first = replies.first else { return Localization.text(titleKey) }
        return String(first.prefix(36))
    }

    var preview: String {
        replies.last ?? (followUpKey ?? messageKey).map { Localization.text($0) } ?? Localization.text("sidebar.thread.empty")
    }

    static func new() -> Self {
        Self(id: UUID().uuidString, titleKey: "sidebar.new", author: "", symbol: "bubble.left",
             pinned: false, messageKey: nil)
    }

    static let samples: [Self] = [
        .init(id: "release", titleKey: "sidebar.release", author: "Mia", symbol: "paperplane",
              pinned: true, messageKey: "sidebar.release.message", followUpKey: "sidebar.release.followUp"),
        .init(id: "research", titleKey: "sidebar.research", author: "Alex", symbol: "person.2",
              pinned: true, messageKey: "sidebar.research.message"),
        .init(id: "handoff", titleKey: "sidebar.handoff", author: "Jo", symbol: "square.stack",
              pinned: false, messageKey: "sidebar.handoff.message"),
        .init(id: "feedback", titleKey: "sidebar.feedback", author: "Sam", symbol: "bubble.left",
              pinned: false, messageKey: "sidebar.feedback.message"),
        .init(id: "sprint", titleKey: "sidebar.sprint", author: "Mia", symbol: "calendar",
              pinned: false, messageKey: "sidebar.sprint.message"),
        .init(id: "assets", titleKey: "sidebar.assets", author: "Jo", symbol: "photo",
              pinned: false, messageKey: "sidebar.assets.message"),
        .init(id: "support", titleKey: "sidebar.support", author: "Alex", symbol: "lifepreserver",
              pinned: false, messageKey: "sidebar.support.message"),
    ]
}

final class SidebarWorkspaceViewController: LocalizedQuickLayoutHostingController, UITextFieldDelegate {
    override var localizedTitleKey: String? { "sidebar.workspace" }

    static let accent = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.35, green: 0.87, blue: 0.75, alpha: 1)
            : UIColor(red: 0.0, green: 0.38, blue: 0.32, alpha: 1)
    }

    private var threads = WorkspaceThread.samples
    private var selectedID = "release"
    private var messages: [Layout] = []
    private let heading = UILabel()
    private let empty = UILabel()
    private let scroll = QuickLayoutScrollView(.vertical)
    private let composerBackground = UIView()
    private let composer = LocalizedTextField()
    private let send = UIButton(type: .system)
    private lazy var openButton = UIBarButtonItem(
        image: UIImage(systemName: "sidebar.leading"), style: .plain, target: self, action: #selector(openSidebar)
    )
    private var interaction: SidebarPresentationInteraction?
    private var previousBackGestures: [(UIGestureRecognizer, Bool)] = []

    override var body: Layout {
        VStack(spacing: 8) {
            ScrollView(scroll) {
                VStack(alignment: .leading, spacing: 20) {
                    heading
                    if messages.isEmpty { empty }
                    for message in messages { message }
                }
                .frame(maxWidth: 620)
                .padding(EdgeInsets(top: 28, leading: 20, bottom: 24, trailing: 20))
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 10) {
                composer.resizable(axis: .horizontal)
                send.resizable().frame(width: 44, height: 44)
            }
            .padding(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 6))
            .background { composerBackground.resizable() }
            .frame(maxWidth: 620)
            .padding(.horizontal, 16)
        }
        .safeAreaPadding(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
    }

    override func viewDidLoad() {
        quickLayoutKeyboardSafeAreaBehavior = .followsDockedKeyboard()
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.tintColor = Self.accent
        view.accessibilityIdentifier = "sidebar.workspace"
        openButton.accessibilityIdentifier = "sidebar.open"
        openButton.tintColor = Self.accent
        navigationItem.leftItemsSupplementBackButton = true
        navigationItem.leftBarButtonItem = openButton

        configureTranscript()
        configureComposer()
        interaction = installSidebarPresentationInteraction(from: .leading, makeViewController: { [weak self] in
            self?.makeSidebar() ?? UIViewController()
        }, configure: { [weak self] presentation in
            // 主页与侧栏底面直接相接，留白由侧栏内容自身的边距提供。
            presentation.presentingViewSpacing = 0
            presentation.presentingViewDimmingTarget = self?.viewIfLoaded
            if self?.traitCollection.userInterfaceIdiom == .pad {
                presentation.detent = .fractional(1)
            }
        })
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 在这个工作台内，边缘手势用于打开会话。仍可以通过导航栏的返回按钮离开。
        guard previousBackGestures.isEmpty, let navigationController else { return }
        var gestures = [navigationController.interactivePopGestureRecognizer]
        if #available(iOS 26, *) { gestures.append(navigationController.interactiveContentPopGestureRecognizer) }
        previousBackGestures = gestures.compactMap { gesture in
            guard let gesture else { return nil }
            let enabled = gesture.isEnabled
            gesture.isEnabled = false
            return (gesture, enabled)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        for (gesture, _) in previousBackGestures { gesture.isEnabled = false }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        for (gesture, wasEnabled) in previousBackGestures { gesture.isEnabled = wasEnabled }
        previousBackGestures.removeAll()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        openButton.accessibilityLabel = Localization.text("sidebar.open")
        composer.placeholder = Localization.text("sidebar.message")
        send.accessibilityLabel = Localization.text("sidebar.send")
        empty.text = Localization.text("sidebar.thread.empty")
        renderThread()
    }

    private func configureTranscript() {
        scroll.keyboardDismissMode = .interactive

        heading.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 34, weight: .bold))
        heading.adjustsFontForContentSizeCategory = true
        heading.numberOfLines = 0
        heading.accessibilityTraits.insert(.header)
        heading.accessibilityIdentifier = "sidebar.thread.title"

        empty.font = .preferredFont(forTextStyle: .body)
        empty.adjustsFontForContentSizeCategory = true
        empty.numberOfLines = 0
        empty.textColor = .secondaryLabel
    }

    private func configureComposer() {
        composer.font = .preferredFont(forTextStyle: .body)
        composer.adjustsFontForContentSizeCategory = true
        composer.borderStyle = .none
        composer.clearButtonMode = .whileEditing
        composer.returnKeyType = .send
        composer.delegate = self
        composer.accessibilityIdentifier = "sidebar.composer"
        composer.addTarget(self, action: #selector(draftChanged), for: .editingChanged)

        var sendStyle = UIButton.Configuration.filled()
        sendStyle.image = UIImage(systemName: "arrow.up")
        sendStyle.cornerStyle = .capsule
        sendStyle.baseBackgroundColor = Self.accent
        sendStyle.baseForegroundColor = .systemBackground
        send.configuration = sendStyle
        send.accessibilityIdentifier = "sidebar.send"
        send.addTarget(self, action: #selector(sendReply), for: .touchUpInside)

        composerBackground.backgroundColor = .secondarySystemBackground
        composerBackground.layer.cornerRadius = 24
        composerBackground.layer.cornerCurve = .continuous
    }

    private func makeSidebar() -> UIViewController {
        view.endEditing(true)
        let sidebar = WorkspaceSidebarViewController(threads: threads, selectedID: selectedID, onSelect: { [weak self] id in
            self?.showThread(id)
        }, onCreate: { [weak self] in
            guard let self else { return }
            let thread = WorkspaceThread.new()
            threads.insert(thread, at: 0)
            showThread(thread.id)
        })
        if traitCollection.userInterfaceIdiom == .phone {
            sidebar.preferredContentSize.width = 300 + WorkspaceSidebarViewController.contentInsetAtPageEdge
        }
        return sidebar
    }

    private func showThread(_ id: String) {
        selectedID = id
        renderThread()
        view.layoutIfNeeded()
        scroll.scrollTo(.top, animated: false)
    }

    private func renderThread() {
        guard let thread = threads.first(where: { $0.id == selectedID }) else { return }
        messages.removeAll()
        heading.text = thread.title
        if let key = thread.messageKey {
            messages.append(makeMessage(author: thread.author, detail: Localization.text(key),
                                        symbol: thread.symbol, isReply: false))
        }
        let you = Localization.text("sidebar.you")
        if let key = thread.followUpKey {
            messages.append(makeMessage(author: you, detail: Localization.text(key),
                                        symbol: "person.crop.circle", isReply: true))
        }
        for reply in thread.replies {
            messages.append(makeMessage(author: you, detail: reply, symbol: "person.crop.circle", isReply: true))
        }
        composer.text = thread.draft
        send.isEnabled = !thread.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        setNeedsQuickLayout()
    }

    private func makeMessage(author: String, detail: String, symbol: String, isReply: Bool) -> Layout {
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.contentMode = .center
        icon.tintColor = Self.accent
        icon.backgroundColor = Self.accent.withAlphaComponent(0.12)
        icon.layer.cornerRadius = 18
        icon.accessibilityElementsHidden = true
        let name = makeLabel(.headline)
        name.text = author
        let message = makeLabel(.body)
        message.text = detail
        if isReply { message.accessibilityIdentifier = "sidebar.reply" }

        let background = UIView()
        background.backgroundColor = isReply ? Self.accent.withAlphaComponent(0.08) : .secondarySystemBackground
        background.layer.cornerCurve = .continuous
        background.layer.cornerRadius = 20

        return HStack(alignment: .top, spacing: 12) {
            icon.resizable().frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 5) {
                name
                message
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background { background.resizable() }
    }

    private func makeLabel(_ style: UIFont.TextStyle) -> UILabel {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textColor = .label
        return label
    }

    @objc private func openSidebar() { interaction?.present() }

    @objc private func draftChanged() {
        guard let index = threads.firstIndex(where: { $0.id == selectedID }) else { return }
        let text = composer.text ?? ""
        threads[index].draft = text
        send.isEnabled = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @objc private func sendReply() {
        guard let index = threads.firstIndex(where: { $0.id == selectedID }) else { return }
        let reply = (composer.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else { return }
        var thread = threads.remove(at: index)
        thread.replies.append(reply)
        thread.draft = ""
        threads.insert(thread, at: 0)
        renderThread()
        view.layoutIfNeeded()
        scroll.scrollTo(.bottom)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        sendReply()
        return false
    }
}

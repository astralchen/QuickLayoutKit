import QuickLayoutKit
import UIKit

/// 短评写入当前影片的本机记录。取消编辑不会创建空记录。
final class VideoCommentEditorViewController: QuickLayoutHostingController, UITextViewDelegate {
    private let film = JournalLabel(.headline)
    private let editor = QuickLayoutTextField()
    private let post: (String) -> Void
    init(title: String, post: @escaping (String) -> Void) {
        self.post = post
        super.init(nibName: nil, bundle: nil)
        film.text = title
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        quickLayoutKeyboardSafeAreaBehavior = .followsDockedKeyboard()
        view.backgroundColor = .systemBackground
        title = Localization.text("video.comment")
        editor.placeholder = Localization.text("video.comment.placeholder")
        editor.font = .preferredFont(forTextStyle: .body)
        editor.scrollsWhenHeightConstrained = true
        editor.animateHeightChange = false
        editor.backgroundColor = .secondarySystemBackground
        editor.layer.cornerRadius = 12
        editor.delegate = self
        editor.accessibilityLabel = title
        editor.accessibilityIdentifier = "video.comment.editor"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: Localization.text("video.post"), primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            post(editor.text)
            dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "video.comment.post"
        textViewDidChange(editor)
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        editor.becomeFirstResponder()
    }

    func textViewDidChange(_ textView: UITextView) {
        navigationItem.rightBarButtonItem?.isEnabled = !textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    override var body: Layout {
        VStack(alignment: .leading, spacing: 12) {
            film
            editor.resizable()
        }
        .safeAreaPadding(16)
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("撰写影片短评") {
    UINavigationController(rootViewController: VideoCommentEditorViewController(title: VideoPreviewData.film.title) { _ in })
}
#endif

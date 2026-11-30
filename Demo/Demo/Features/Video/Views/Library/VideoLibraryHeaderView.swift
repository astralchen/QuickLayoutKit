import QuickLayoutKit
import UIKit

/// 将品牌、输入框和语言菜单放进同一条中心线，横屏与折叠分区共享这套几何关系。
final class VideoLibraryHeaderView: QuickLayoutVisualEffectView, UITextFieldDelegate {
    private let brand = UILabel()
    private let search = UISearchTextField(frame: .zero)
    private let language = UIButton(type: .system)
    var searchDidChange: ((String) -> Void)?
    var rowHeightDidChange: ((CGFloat) -> Void)?

    init() {
        super.init(effect: UIBlurEffect(style: .systemThinMaterial))
        brand.font = .systemFont(ofSize: 22, weight: .heavy)
        brand.textColor = VideoTheme.accent
        brand.accessibilityIdentifier = "video.brand"
        search.accessibilityIdentifier = "video.search"
        search.returnKeyType = .search
        search.autocorrectionType = .no
        search.clearButtonMode = .whileEditing
        search.delegate = self
        search.addTarget(self, action: #selector(queryChanged), for: .editingChanged)
        language.setImage(UIImage(systemName: "globe"), for: .normal)
        language.tintColor = .secondaryLabel
        language.showsMenuAsPrimaryAction = true
        language.accessibilityIdentifier = "demo.language.menu"
    }

    required init?(coder: NSCoder) { fatalError() }

    func reloadLocalizedContent() {
        brand.text = Localization.text("video.brand")
        search.placeholder = Localization.text("video.search")
        language.menu = Localization.languageMenu()
        language.accessibilityLabel = Localization.text("language.menu.accessibility")
        setNeedsQuickLayout()
    }

    @objc private func queryChanged() { searchDidChange?(search.text ?? "") }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    override var body: Layout {
        HStack(alignment: .center, spacing: 10) {
            brand.fixedSize()
            search.resizable(axis: .horizontal).frame(height: 38)
            language.frame(width: 44, height: 44)
        }.padding(.horizontal, 14).padding(.top, 4)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { [weak self] height in
                self?.rowHeightDidChange?(height)
            }
            // 材质覆盖状态栏，搜索与语言按钮只占用可交互的安全区域。
            .safeAreaPadding([.top, .horizontal], 0)
    }
}

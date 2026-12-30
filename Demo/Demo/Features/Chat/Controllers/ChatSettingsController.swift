import ChatCore
import AppLocalization
import UIKit

/// Shared native table styling and live language updates for the three detail screens.
@available(iOS 26.0, *)
class ChatSettingsTableController: UITableViewController, UIKitLocalizationApplying {
    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        localize()
    }

    func localize() {}

    func applyLocalization(_ update: LocalizationUpdate) {
        guard isViewLoaded else { return }
        ChatPresentation.applyBoundary(update.semanticContentAttribute, to: view)
        localize()
    }
}

@available(iOS 26.0, *)
final class ChatSettingsController: ChatSettingsTableController {
    private weak var chat: ChatViewController?
    private let directory: ConversationDirectory
    private let contact: ChatContact
    private let instanceID: UUID?
    private var entry: ConversationEntry? {
        // 开关和备注回调可能晚于目录替换。首次入库保留原身份，删除重建后旧页立即失效。
        guard chat?.hasCleanedUpChat == false, let current = directory.entries[contact],
              current.instanceID == instanceID else { return nil }
        return current
    }

    init(chat: ChatViewController, directory: ConversationDirectory) {
        self.chat = chat
        self.directory = directory
        self.contact = chat.contact
        self.instanceID = directory.entries[chat.contact]?.instanceID
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func localize() {
        title = ChatPresentation.strings.text("chats.settings.title")
        tableView.reloadData()
    }

    func refresh() {
        // 数据库可能在设置页被背景选择器覆盖或分栏切换时更新。离屏时不查询可见行，
        // 下次挂入窗口时再读取最新状态，避免触发无效的表格布局。
        guard viewIfLoaded?.window != nil else { return }
        for path in tableView.indexPathsForVisibleRows ?? [] {
            guard let cell = tableView.cellForRow(at: path) else { continue }
            configure(cell, at: path)
        }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        refresh()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 4 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 1 ? 2 : 1 }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        configure(cell, at: indexPath)
        return cell
    }

    private func configure(_ cell: UITableViewCell, at path: IndexPath) {
        guard let entry else { return }
        let key: String
        var content = cell.defaultContentConfiguration()
        content.textProperties.numberOfLines = 0
        switch path.section {
        case 0:
            key = "alias"
            content.secondaryText = entry.displayName
            cell.accessoryType = .disclosureIndicator
        case 1:
            let mute = path.row == 0
            key = mute ? "mute" : "pin"
            let toggle = (cell.accessoryView as? UISwitch) ?? UISwitch()
            if cell.accessoryView == nil {
                toggle.addAction(UIAction { [weak self, weak toggle] _ in
                    guard let self, let toggle, self.entry != nil else { return }
                    directory.update(contact) {
                        if mute { $0.preferences.muted = toggle.isOn } else { $0.pinned = toggle.isOn }
                    }
                }, for: .valueChanged)
                cell.accessoryView = toggle
            }
            toggle.isOn = mute ? entry.preferences.muted : entry.pinned
            toggle.accessibilityLabel = ChatPresentation.strings.text("chats.settings." + key)
            toggle.accessibilityIdentifier = "chats.settings." + key + ".switch"
            cell.selectionStyle = .none
        case 2:
            key = "background"
            content.secondaryText = entry.preferences.wallpaper.title
            cell.accessoryType = .disclosureIndicator
        default:
            key = "clear"
            let enabled = chat?.canClearHistory == true
            content.textProperties.color = enabled ? .systemRed : .tertiaryLabel
            cell.isUserInteractionEnabled = enabled
            cell.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
        }
        content.text = ChatPresentation.strings.text("chats.settings." + key)
        cell.contentConfiguration = content
        cell.accessibilityIdentifier = "chats.settings." + key
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let entry else { return }
        switch indexPath.section {
        case 0:
            let page = ChatAliasController(entry: entry) { [weak self] alias in
                guard let self, self.entry != nil else { return }
                directory.update(contact) { $0.preferences.alias = alias }
            }
            navigationController?.pushViewController(page, animated: true)
        case 1:
            directory.update(contact) {
                if indexPath.row == 0 { $0.preferences.muted.toggle() } else { $0.pinned.toggle() }
            }
        case 2:
            let page = ChatBackgroundController(entry: entry, directory: directory)
            navigationController?.pushViewController(page, animated: true)
        default:
            guard chat?.canClearHistory == true else { return }
            let alert = UIAlertController(title: ChatPresentation.strings.text("chats.settings.confirmClear", entry.displayName),
                                          message: ChatPresentation.strings.text("chats.settings.clearBody"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: ChatPresentation.strings.text("imessage.action.cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: ChatPresentation.strings.text("chats.settings.clearAction"), style: .destructive) { [weak self] _ in
                guard let self, self.entry != nil else { return }
                chat?.clearChatHistory()
            })
            present(alert, animated: true)
        }
    }
}

@available(iOS 26.0, *)
private final class ChatAliasController: ChatSettingsTableController, UITextFieldDelegate {
    private let field = UITextField()
    private let contact: ChatContact
    private let save: (String) -> Void

    init(entry: ConversationEntry, save: @escaping (String) -> Void) {
        self.contact = entry.contact
        self.save = save
        super.init()
        field.text = entry.preferences.alias
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .done
        field.delegate = self
        field.accessibilityIdentifier = "chats.settings.alias.field"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func localize() {
        title = ChatPresentation.strings.text("chats.settings.alias")
        field.accessibilityLabel = title
        field.placeholder = contact.name
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: ChatPresentation.strings.text("imessage.action.cancel"), primaryAction: UIAction { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: ChatPresentation.strings.text("common.done"), style: .done,
                                                             target: self, action: #selector(finish))
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "chats.settings.alias.done"
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.becomeFirstResponder()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        cell.contentView.addSubview(field)
        field.translatesAutoresizingMaskIntoConstraints = false
        let margins = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: margins.leadingAnchor), field.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            field.topAnchor.constraint(equalTo: margins.topAnchor), field.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        return cell
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { finish(); return false }

    @objc private func finish() {
        field.unmarkText()
        save((field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        navigationController?.popViewController(animated: true)
    }
}

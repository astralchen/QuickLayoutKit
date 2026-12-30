import ChatCore
import ChatMock
import ChatRuntime
import UIKit

/// 单场景示例。同一时刻只有一个账号，切换期间先收起旧内容，再等待关闭。
@MainActor
final class ChatViewController: UIViewController, UITableViewDataSource, UITextFieldDelegate {
    private let table = UITableView()
    private let input = UITextField()
    private let sendButton = UIButton(type: .system)
    private let status = UILabel()
    private let retry = UIButton(type: .system)
    private let conversation = "peer-1"
    private var account = "A"
    private var client: ChatClient?
    private var observation: Task<Void, Never>?
    private var items: [ChatMessageSnapshot] = []
    private var switching = false
    private var sending = false
    private var drafts: [String: String] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "切换账号", style: .plain,
                                                             target: self, action: #selector(switchAccount))
        table.dataSource = self
        table.keyboardDismissMode = .interactive
        table.separatorStyle = .none
        table.allowsSelection = false
        table.register(UITableViewCell.self, forCellReuseIdentifier: "message")
        status.textAlignment = .center
        status.numberOfLines = 0
        status.font = .preferredFont(forTextStyle: .footnote)
        status.adjustsFontForContentSizeCategory = true
        status.textColor = .secondaryLabel
        input.placeholder = "输入消息"
        input.accessibilityLabel = "消息"
        input.accessibilityIdentifier = "composer"
        input.returnKeyType = .send
        input.borderStyle = .roundedRect
        input.font = .preferredFont(forTextStyle: .body)
        input.adjustsFontForContentSizeCategory = true
        input.delegate = self
        input.addTarget(self, action: #selector(updateControls), for: .editingChanged)
        sendButton.setTitle("发送", for: .normal)
        sendButton.accessibilityIdentifier = "send"
        sendButton.addTarget(self, action: #selector(send), for: .touchUpInside)
        retry.setTitle("重新打开会话", for: .normal)
        retry.addTarget(self, action: #selector(open), for: .touchUpInside)
        for button in [sendButton, retry] {
            button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
        // 让输入框吸收横向剩余空间，发送按钮只占标题和最小触控宽度。
        input.setContentHuggingPriority(.defaultLow, for: .horizontal)
        input.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        sendButton.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let bar = UIStackView(arrangedSubviews: [input, sendButton])
        bar.spacing = 12
        let stack = UIStackView(arrangedSubviews: [table, status, retry, bar])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
            input.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            sendButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 48)
        ])
        open()
    }

    @objc private func switchAccount() {
        guard !switching, !sending else { return }
        drafts[account] = input.text
        account = account == "A" ? "B" : "A"
        input.text = drafts[account]
        open()
    }

    @objc private func open() {
        guard !switching, !sending else { return }
        switching = true
        observation?.cancel()
        let old = client
        client = nil
        retry.isHidden = true
        title = "本地聊天 · 账号 " + account
        render([])
        status.text = "正在打开会话…"
        updateControls()
        Task {
            await old?.close()
            defer { switching = false; updateControls() }
            do {
                let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true)
                let current = try await ChatClient.open(account: account,
                    root: root.appendingPathComponent("Standalone", isDirectory: true),
                    backend: LocalChatMock.backend())
                client = current
                let stream = try await current.messages(in: conversation)
                observe(stream, current: current)
            } catch {
                fail()
            }
        }
    }

    private func observe(_ stream: ChatMessages, current: ChatClient) {
        observation = Task { [weak self] in
            do {
                for try await page in stream {
                    guard let self, !Task.isCancelled, self.client === current else { return }
                    self.render(page)
                }
            } catch {
                guard let self, !Task.isCancelled, self.client === current else { return }
                self.fail()
            }
        }
    }

    private func fail() {
        status.text = "会话暂时不可用，请重试。"
        retry.isHidden = false
        updateControls()
    }

    @objc private func updateControls() {
        let ready = client != nil && !switching && !sending && retry.isHidden
        input.isEnabled = client != nil && retry.isHidden && !switching
        sendButton.isEnabled = ready && !(input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        navigationItem.rightBarButtonItem?.isEnabled = !switching && !sending
        retry.isEnabled = !switching && !sending
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        send()
        return false
    }

    @objc private func send() {
        guard sendButton.isEnabled, let client, let text = input.text else { return }
        sending = true
        updateControls()
        Task {
            defer { sending = false; updateControls() }
            do {
                // 入队与首帧到达顺序不固定，列表只使用观察快照，不追加第二条。
                _ = try await client.send(text: text, to: conversation)
                if input.text == text { input.text = nil }
            } catch {
                status.text = "未能确认发送结果，请重新打开会话核对。"
                retry.isHidden = false
            }
        }
    }

    private func render(_ page: [ChatMessageSnapshot]) {
        let follow = items.isEmpty || table.contentSize.height - table.contentOffset.y <= table.bounds.height + 44
        let changed = items.last?.id != page.last?.id
        items = page
        table.reloadData()
        if retry.isHidden { status.text = page.isEmpty ? "发一条消息，体验本机模拟回复" : "仅在本机模拟收发" }
        if follow && changed && !page.isEmpty {
            table.scrollToRow(at: IndexPath(row: page.count - 1, section: 0), at: .bottom, animated: false)
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "message", for: indexPath)
        let outgoing = item.direction == .outgoing
        let body = switch item.content {
        case .text(let text), .richText(let text): text
        case .localized: "收到你的消息了。"
        case .attachment: "附件"
        }
        let state = switch item.delivery {
        case .sending: " · 发送中"
        case .delivered: " · 已送达"
        case .read: " · 已读"
        case .failed: " · 发送失败"
        case nil: ""
        }
        var content = cell.defaultContentConfiguration()
        content.text = body
        content.textProperties.numberOfLines = 0
        content.secondaryText = outgoing ? "我" + state : "模拟助手"
        content.secondaryTextProperties.color = .secondaryLabel
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: outgoing ? 36 : 4,
                                                                  bottom: 10, trailing: outgoing ? 4 : 36)
        cell.contentConfiguration = content
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = [content.secondaryText, body].compactMap { $0 }.joined(separator: "，")
        cell.accessibilityIdentifier = (outgoing ? "out." : "in.") + item.id
        return cell
    }

    deinit { observation?.cancel() }
}

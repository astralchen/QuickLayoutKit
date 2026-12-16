import UIKit
import GRDB

/// 本地联系人使用稳定标识。切换界面语言只更新展示名，已保存的草稿仍能归到原会话。
enum ChatContact: String, CaseIterable {
    case alex = "demo.chat"
    case lin = "chat.lin"
    case chen = "chat.chen"
    case maya = "chat.maya"
    case noor = "chat.noor"

    @MainActor var name: String {
        switch self {
        case .alex: "Alex"
        case .lin: Localization.text("chats.lin")
        case .chen: Localization.text("chats.chen")
        case .maya: "Maya"
        case .noor: "Noor"
        }
    }

    var tint: UIColor {
        switch self {
        case .alex: .systemIndigo
        case .lin: .systemTeal
        case .chen: .systemOrange
        case .maya: .systemPink
        case .noor: .systemCyan
        }
    }

    /// Alex 沿用旧版草稿目录。UI 测试传入的命名空间按联系人细分，避免测试之间互相覆盖。
    var draftID: String {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-chat-draft-session"), arguments.indices.contains(index + 1) {
            return arguments[index + 1] + (self == .alex ? "" : "." + rawValue)
        }
        return rawValue
    }
}

/// 一行会话的内容。消息和草稿各有来源，编辑草稿时保留最后一条消息的时间。
struct ConversationEntry: Equatable {
    let contact: ChatContact
    var lastMessage: Message?
    var draft: ChatDraftSnapshot?
    var preferences = ChatPreferences()
    var pinned: Bool {
        get { preferences.pinned }
        set { preferences.pinned = newValue }
    }
    @MainActor var displayName: String { preferences.alias.isEmpty ? contact.name : preferences.alias }
    var unread = 0
    var seed: [Message] = []
    var loadsAlexHistory = false

    /// 优先展示未发送的正文或附件数量；清空草稿后，重新按消息类型生成本地化摘要。
    @MainActor var summary: String {
        if let draft, !draft.isEmpty {
            let text = draft.segments.compactMap { segment -> String? in
                switch segment {
                case .text(let value): value
                case .richText(let value): value.text
                case .attachment: nil
                }
            }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            let count = draft.documents.count + (draft.media?.items.count ?? 0) + (draft.audio == nil ? 0 : 1)
            let body = text.isEmpty && count > 0 ? Localization.text("chats.attachments", count) : text
            return Localization.text("chats.draft", body)
        }
        guard let message = lastMessage else { return Localization.text("chats.begin") }
        switch message.content {
        case .userText(let text): return text
        case .richText(let value): return value.text
        case .localized(let key): return Localization.text(key)
        case .attachment(.audio): return Localization.text("imessage.attachment.audio")
        case .attachment(.mediaGroup(let media)): return Localization.text("chats.attachments", media.items.count)
        case .attachment(.link(let link)): return link.title ?? link.url.absoluteString
        case .attachment(.file(let file)): return file.displayName
        }
    }
}

/// 场景独享的会话目录，负责选择、排序与列表摘要。每个聊天详情单独持有消息模型及附件目录。
@MainActor
@available(iOS 16.0, *)
final class ConversationDirectory {
    private(set) var entries: [ChatContact: ConversationEntry] = [:]
    private var environment: ChatEnvironment?
    private var settingsTask: Task<Void, Never>?
    private var observation: Task<Void, Never>?
    deinit { observation?.cancel() }

    /// 让旧窗口中的迟到操作失去目标，同时保留已排队写入的等待句柄。
    @discardableResult
    func resetForLogout() -> Task<Void, Never>? {
        stopObserving()
        changed = nil
        contactRemoved = nil
        observationFailed = nil
        selected = nil
        entries.removeAll()
        return settingsTask
    }

    func stopObserving() {
        observation?.cancel()
        observation = nil
    }

    /// 同一账号的所有窗口订阅同一主库，选中位置和未提交的编辑仍归各自场景持有。
    func observe(_ environment: ChatEnvironment) {
        observation?.cancel()
        self.environment = environment
        entries.removeAll()
        changed?()
        observation = Task { [weak self] in
            do {
                let service = try await environment.service.value
                // 仅比较数据库实际出现过的联系人，避免把刚打开的空会话当作已删除。
                var observed = Set<ChatContact>()
                for try await rows in service.repository.inbox() {
                    guard !Task.isCancelled, let self else { return }
                    var next: [ChatContact: ConversationEntry] = [:]
                    for row in rows {
                        guard let contact = ChatContact(rawValue: row.conversation) else { continue }
                        var entry = self.entries[contact] ?? ConversationEntry(contact: contact)
                        entry.lastMessage = row.last
                        entry.unread = max(row.unread, row.manualUnread ? 1 : 0)
                        entry.preferences = row.preferences
                        if self.selected != contact { entry.draft = row.draft }
                        next[contact] = entry
                    }
                    let removed = observed.subtracting(next.keys)
                    observed = Set(next.keys)
                    // 新建会话从首次发送或保存草稿开始入库。在此之前，其他会话的更新
                    // 不能移除正在编辑的空会话。已入库后被删除的联系人仍按删除处理。
                    if let selected = self.selected, next[selected] == nil, !removed.contains(selected) {
                        next[selected] = self.entries[selected]
                    }
                    self.entries = next
                    for contact in removed { self.contactRemoved?(contact) }
                    self.changed?()
                }
            } catch {
                if !Task.isCancelled { self?.observationFailed?() }
            }
        }
    }
    var contactRemoved: ((ChatContact) -> Void)?
    var observationFailed: (() -> Void)?
    var selected: ChatContact?
    var changed: (() -> Void)?

    /// 列表摘要与详情共用同一批示例消息及时间戳，首次打开不会改变列表排序。
    let preferencesStore: ChatPreferencesStore

    init(now: Date = Date(), preferencesStore: ChatPreferencesStore = .init(defaults: nil)) {
        self.preferencesStore = preferencesStore
        var alex = ConversationEntry(contact: .alex)
        alex.loadsAlexHistory = SampleChatHistory.isEnabled(arguments: ProcessInfo.processInfo.arguments)
        if alex.loadsAlexHistory {
            alex.lastMessage = Message(id: -1, direction: .outgoing, content: .localized(key: "imessage.seed.link.title"),
                                       sentAt: now, deliveryState: .read)
        }
        entries[.alex] = alex
        for (contact, keys, age) in [(ChatContact.lin, ["chats.hello"], 240.0),
                                     (.chen, ["chats.meet", "chats.arrived"], 1200.0)] {
            let messages = keys.enumerated().map { index, key in
                Message(id: index, direction: .incoming, content: .localized(key: key),
                        sentAt: now.addingTimeInterval(-age + Double(index)), deliveryState: nil)
            }
            entries[contact] = ConversationEntry(contact: contact, lastMessage: messages.last,
                                                  unread: contact == .chen ? messages.count : 0, seed: messages)
        }
        for contact in ChatContact.allCases {
            let preferences = preferencesStore.read(contact)
            guard preferences != ChatPreferences() else { continue }
            var entry = entries[contact] ?? ConversationEntry(contact: contact)
            entry.preferences = preferences
            if preferences.historyCleared {
                entry.seed = []
                entry.unread = 0
                entry.lastMessage = nil
                entry.loadsAlexHistory = false
            }
            entries[contact] = entry
        }
    }

    func matches(_ contact: ChatContact, query: String) -> Bool {
        query.isEmpty || contact.name.localizedStandardContains(query)
            || entries[contact]?.displayName.localizedStandardContains(query) == true
    }

    /// 先按名称筛选，再按置顶和最近消息时间排序。同一时间使用稳定身份确定顺序。
    func contacts(matching query: String) -> [ChatContact] {
        entries.values.filter { matches($0.contact, query: query) }
            .sorted { lhs, rhs in
                if lhs.pinned != rhs.pinned { return lhs.pinned }
                let left = lhs.lastMessage?.sentAt ?? .distantPast
                let right = rhs.lastMessage?.sentAt ?? .distantPast
                return left == right ? lhs.contact.rawValue < rhs.contact.rawValue : left > right
            }.map(\.contact)
    }

    func open(_ contact: ChatContact) {
        selected = contact
        // 选择高亮由分栏控制器更新；已有联系人的目录内容没有变化。
        guard entries[contact] == nil else { return }
        entries[contact] = ConversationEntry(contact: contact)
        changed?()
    }

    /// 仅对仍存在的记录提交变化并通知列表。相同状态不会重复应用 ListKit 快照。
    func update(_ contact: ChatContact, _ edit: (inout ConversationEntry) -> Void) {
        guard var entry = entries[contact] else { return }
        let previous = entry
        edit(&entry)
        guard entry != previous else { return }
        entries[contact] = entry
        if let environment {
            let preferences = previous.preferences == entry.preferences ? nil : entry.preferences
            let unread = previous.unread == entry.unread ? nil : entry.unread > 0
            if preferences != nil || unread != nil {
                let previousTask = settingsTask
                settingsTask = Task { [weak self] in
                    await previousTask?.value
                    do {
                        try await environment.service.value.repository.update(contact.rawValue, preferences: preferences, manualUnread: unread)
                    } catch { self?.observationFailed?() }
                }
            }
        } else if previous.preferences != entry.preferences {
            preferencesStore.save(entry.preferences, for: contact)
            if previous.preferences.wallpaper != entry.preferences.wallpaper,
               let oldPhoto = preferencesStore.photoURL(previous.preferences.wallpaper) {
                try? FileManager.default.removeItem(at: oldPhoto)
            }
        }
        changed?()
    }

    /// 重启只恢复草稿；即使联系人不在初始示例列表，也要为这份草稿提供入口。
    func restoreDraft(_ draft: ChatDraftSnapshot, for contact: ChatContact) {
        if entries[contact] == nil { entries[contact] = ConversationEntry(contact: contact) }
        update(contact) { $0.draft = draft }
    }

    /// 删除排在同一窗口已提交的设置之后，防止旧的置顶或备注晚到。
    func removeFromDatabase(_ contact: ChatContact, environment: ChatEnvironment) {
        let previous = settingsTask
        settingsTask = Task { [weak self] in
            await previous?.value
            do {
                try await environment.service.value.repository.delete(in: contact.rawValue, removeConversation: true)
            } catch {
                guard self?.observation != nil else { return }
                self?.observe(environment)
                self?.observationFailed?()
            }
        }
    }

    func remove(_ contact: ChatContact) {
        if let entry = entries.removeValue(forKey: contact), environment == nil {
            preferencesStore.save(.init(), for: contact)
            if let photo = preferencesStore.photoURL(entry.preferences.wallpaper) { try? FileManager.default.removeItem(at: photo) }
        }
        if selected == contact { selected = nil }
        changed?()
    }
}

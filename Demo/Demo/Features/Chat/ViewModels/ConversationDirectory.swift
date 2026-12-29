import UIKit
import struct GRDB.AsyncValueObservation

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

}

/// 一行会话的内容。消息和草稿各有来源，编辑草稿时保留最后一条消息的时间。
struct ConversationEntry: Equatable {
    let contact: ChatContact
    /// 仅标识本窗口这一次会话。首次入库沿用，删除重建时更换，让旧控件的迟到操作失效。
    let instanceID = UUID()
    var lastMessage: Message?
    var draft: ChatDraftSnapshot?
    var preferences = ChatPreferences()
    var pinned: Bool {
        get { preferences.pinned }
        set { preferences.pinned = newValue }
    }
    @MainActor var displayName: String { preferences.alias.isEmpty ? contact.name : preferences.alias }
    var unread = 0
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

/// 只有目录能生成已接收的本地编辑。退出后仍按入队顺序写回原账号，不能借此发起新的网络请求。
struct QueuedChatSettings: Sendable {
    fileprivate let id = UUID()
    let conversation: String
    let deletionRevision: Int64?
    let preferences: ChatPreferenceChanges?
    let unread: Int?

    fileprivate init(_ contact: ChatContact, deletionRevision: Int64?, preferences: ChatPreferenceChanges?, unread: Int?) {
        conversation = contact.rawValue
        self.deletionRevision = deletionRevision
        self.preferences = preferences
        self.unread = unread
    }

    fileprivate func apply(to entry: inout ConversationEntry) {
        if let alias = preferences?.alias { entry.preferences.alias = alias }
        if let muted = preferences?.muted { entry.preferences.muted = muted }
        if let pinned = preferences?.pinned { entry.pinned = pinned }
        if let wallpaper = preferences?.wallpaper { entry.preferences.wallpaper = wallpaper }
        if let unread { entry.unread = unread }
    }
}

/// 场景独享的会话目录，负责选择、排序与列表摘要。每个聊天详情单独持有消息模型及附件目录。
@MainActor
@available(iOS 16.0, *)
final class ConversationDirectory {
    private(set) var entries: [ChatContact: ConversationEntry] = [:]
    private var environment: ChatEnvironment?
    private var settingsTask: Task<Void, Never>?

    /// 按提交顺序覆盖尚未落库的字段。编号用于隔离重新观察、删除后重建和账号退出。
    private struct PendingSettings {
        var committed: ChatPreferences
        var unread: Int
        var edits: [QueuedChatSettings] = []
    }
    private var pendingSettings: [ChatContact: PendingSettings] = [:]
    /// 记录本窗口实际看到的会话版本。临时打开但尚未入库的联系人没有版本。
    private(set) var deletionRevisions: [ChatContact: Int64] = [:]

    private var observation: Task<Void, Never>?
    deinit { observation?.cancel() }

    /// 让旧窗口中的迟到操作失去目标，同时保留已排队写入的等待句柄。
    @discardableResult
    func resetForLogout() -> Task<Void, Never>? {
        stopObserving()
        environment = nil
        changed = nil
        contactRemoved = nil
        operationFailed = nil
        selected = nil
        deletionRevisions.removeAll()
        pendingSettings.removeAll()
        entries.removeAll()
        return settingsTask
    }

    func stopObserving() {
        observation?.cancel()
        observation = nil
    }

    /// 同一账号的所有窗口订阅同一主库，选中位置和未提交的编辑仍归各自场景持有。
    func observe(_ environment: ChatEnvironment) {
        stopObserving()
        self.environment = environment
        deletionRevisions.removeAll()
        pendingSettings.removeAll()
        entries.removeAll()
        changed?()
        subscribe(environment)
    }

    private func subscribe(_ environment: ChatEnvironment) {
        observation = Task { [weak self] in
            do {
                let service = try await environment.service.value
                var invalidWallpapers = Set<ChatContact>()
                // 当前列表只能展示本地联系人，无需先解码其他会话的摘要和草稿。
                let contacts = ChatContact.allCases.map(\.rawValue)
                for try await rows in service.repository.inbox(conversations: contacts) {
                    guard !Task.isCancelled, let self else { return }
                    var next: [ChatContact: ConversationEntry] = [:]
                    var revisions: [ChatContact: Int64] = [:]
                    var invalid = Set<ChatContact>()
                    var removed = Set(self.deletionRevisions.keys)
                    for row in rows {
                        guard let contact = ChatContact(rawValue: row.conversation) else { continue }
                        revisions[contact] = row.deletionRevision
                        if row.invalidWallpaper { invalid.insert(contact) }
                        // 快速删除重建可能只收到最后一个快照。新会话不能复用旧编辑页、待写设置和草稿。
                        let replaced = self.deletionRevisions[contact].map { $0 != row.deletionRevision } ?? false
                        if replaced { self.pendingSettings[contact] = nil }
                        else { removed.remove(contact) }
                        var entry = (replaced ? nil : self.entries[contact]) ?? ConversationEntry(contact: contact)
                        entry.lastMessage = row.last
                        entry.unread = max(row.unread, row.manualUnread ? 1 : 0)
                        entry.preferences = row.preferences
                        if var pending = self.pendingSettings[contact] {
                            pending.committed = entry.preferences
                            pending.unread = entry.unread
                            self.pendingSettings[contact] = pending
                            for edit in pending.edits { edit.apply(to: &entry) }
                        }
                        if replaced || self.selected != contact { entry.draft = row.draft }
                        next[contact] = entry
                    }
                    self.deletionRevisions = revisions
                    // 新建会话从首次发送或保存草稿开始入库。在此之前，其他会话的更新
                    // 不能移除正在编辑的空会话。已入库后被删除的联系人仍按删除处理。
                    if let selected = self.selected, next[selected] == nil, !removed.contains(selected) {
                        next[selected] = self.entries[selected]
                    }
                    // 草稿和排队设置已在本窗口生效。数据库回传相同内容时，仍要更新
                    // 已入库联系人和回滚基线，并处理删除，只省去重复的界面通知。
                    let entriesChanged = self.entries != next
                    self.entries = next
                    for contact in removed {
                        self.pendingSettings[contact] = nil
                        self.contactRemoved?(contact)
                    }
                    if entriesChanged { self.changed?() }
                    // 同一损坏背景只在首次发现时提示，修复后的后续变更仍由原订阅接收。
                    if !invalid.isSubset(of: invalidWallpapers) { self.operationFailed?(.load) }
                    invalidWallpapers = invalid
                }
            } catch {
                if !Task.isCancelled { self?.operationFailed?(.load) }
            }
        }
    }
    var contactRemoved: ((ChatContact) -> Void)?
    /// 回滚和重新观察由目录负责，窗口根据失败的操作选择提示。
    enum Failure { case load, saveSettings, deleteConversation }
    var operationFailed: ((Failure) -> Void)?
    var selected: ChatContact?
    var changed: (() -> Void)?

    /// 只保留窗口的展示快照。已提交的会话、偏好和草稿来自同一个数据库观察。
    let preferencesStore: ChatWallpaperStore

    init(photoDirectory: URL? = nil) {
        preferencesStore = ChatWallpaperStore(photoDirectory: photoDirectory)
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

    /// 页面只交付本次选取的图像，目录负责创建文件并提交设置。
    func applyPhoto(_ data: Data, to contact: ChatContact) throws {
        guard entries[contact] != nil else { return }
        let wallpaper = try preferencesStore.storePhoto(data)
        update(contact, createdPhoto: true) { $0.preferences.wallpaper = wallpaper }
    }

    /// 仅对仍存在的记录提交变化并通知列表。相同状态不会重复应用 ListKit 快照。
    func update(_ contact: ChatContact, _ edit: (inout ConversationEntry) -> Void) {
        update(contact, createdPhoto: false, edit)
    }

    private func update(_ contact: ChatContact, createdPhoto: Bool, _ edit: (inout ConversationEntry) -> Void) {
        guard var entry = entries[contact] else { return }
        let previous = entry
        edit(&entry)
        guard entry != previous else { return }
        entries[contact] = entry
        if let environment {
            let preferences = ChatPreferenceChanges(from: previous.preferences, to: entry.preferences)
            let unread = previous.unread == entry.unread ? nil : entry.unread
            if preferences != nil || unread != nil {
                let change = QueuedChatSettings(contact, deletionRevision: deletionRevisions[contact],
                                                preferences: preferences, unread: unread)
                // 在等待上一笔之前登记，避免其他窗口回滚时删掉排队编辑仍需使用的新图。
                let imports = environment.wallpaperImports
                let photo = imports.reserve(preferences?.wallpaper, created: createdPhoto)
                let baseline = PendingSettings(committed: previous.preferences, unread: previous.unread)
                pendingSettings[contact, default: baseline].edits.append(change)
                settingsTask = environment.enqueueSettings(for: contact, after: settingsTask) { [weak self] in
                    do {
                        try await environment.service.value.commitQueuedSettings(change)
                        if let photo { imports.committed(photo) }
                        self?.finish(change, for: contact, failed: false)
                    } catch {
                        // 窗口已退出也要完成本次文件清理。不能依赖已被清空的页面快照。
                        let repository = try? await environment.service.value.repository
                        if let photo { await imports.failed(photo, repository: repository) }
                        // 其他窗口可能已提交新照片并回收原图。优先读主库，读取也失败时使用最近的快照。
                        guard self?.pendingSettings[contact]?.edits.first?.id == change.id else { return }
                        let row = try? await repository?.inboxRow(contact.rawValue)
                        self?.finish(change, for: contact, failed: true, latest: row)
                    }
                }
            }
        }
        changed?()
    }

    /// 只撤销失败的写入。保留后续选择、草稿和最新消息，避免迟到回调恢复已删除的会话。
    private func finish(_ change: QueuedChatSettings, for contact: ChatContact, failed: Bool, latest: ChatInboxRow? = nil) {
        guard var pending = pendingSettings[contact], pending.edits.first?.id == change.id,
              var entry = entries[contact] else { return }
        pending.edits.removeFirst()
        entry.preferences = latest?.preferences ?? pending.committed
        entry.unread = latest.map { max($0.unread, $0.manualUnread ? 1 : 0) } ?? pending.unread
        if !failed { change.apply(to: &entry) }
        pending.committed = entry.preferences
        pending.unread = entry.unread
        pendingSettings[contact] = pending.edits.isEmpty ? nil : pending
        guard failed else { return }
        for edit in pending.edits { edit.apply(to: &entry) }
        if entry != entries[contact] {
            entries[contact] = entry
            changed?()
        }
        operationFailed?(.saveSettings)
    }

    /// 删除等待同账号所有窗口已接收的该会话设置，删除失败时仍可从主库恢复这些编辑。
    func removeFromDatabase(_ contact: ChatContact, environment: ChatEnvironment) {
        let revision = deletionRevisions[contact]
        settingsTask = environment.enqueueSettings(for: contact, after: settingsTask) { [weak self] in
            do {
                try await environment.service.value.repository.delete(in: contact.rawValue, removeConversation: true,
                                                                        expectedDeletionRevision: revision)
            } catch {
                guard let self, self.environment === environment, observation != nil else { return }
                // 回滚不会产生新的数据库快照。重新订阅以补回删除行，保留其他会话的身份、草稿和排队设置。
                // 沿用删除版本，确保期间被其他窗口重建的会话仍会使旧详情失效。
                stopObserving()
                subscribe(environment)
                operationFailed?(.deleteConversation)
            }
        }
    }

    func remove(_ contact: ChatContact) {
        pendingSettings[contact] = nil
        entries.removeValue(forKey: contact)
        if selected == contact { selected = nil }
        changed?()
    }
}

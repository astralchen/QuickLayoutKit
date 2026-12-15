//
//  ChatViewController.swift
//  Demo
//

import Combine
import AppLocalization
import OSLog
import QuickLayout
import QuickLayoutKit
import UIKit
import QuickLook

/// 支持文本、录制音频和语音转写草稿的一对一聊天 Demo。
@available(iOS 26.0, *)
final class ChatViewController: LocalizedQuickLayoutHostingController, MediaImageLoadingOwner {

    private static let logger = Logger(subsystem: "Demo.Chat", category: "ChatViewController")

    /// 页面全部媒体导入与图片显示共享的服务。
    let mediaImageLoader = MediaImageLoader()
    #if MEDIA_BENCHMARK
    /// 专用性能构建的页面测试驱动；正常构建不包含测试入口。
    private var mediaBenchmark: MediaConcurrencyBenchmark?
    #endif

    /// 异步文件分类任务及当前预览来源，拒绝过期展示请求。
    var attachmentPreviewTask: Task<Void, Never>?
    #if DEBUG
    /// 页面退出时取消测试资源导入，迟到结果不得插入已清理的会话。
    private var resourceFixtureTask: Task<Void, Never>?
    #endif
    /// 只有正常页面入口加载完整历史；注入依赖的测试入口从空会话开始。
    private var loadsInitialHistory = false
    var attachmentPreviewGeneration = 0
    weak var attachmentPreviewController: UIViewController?
    var attachmentPreviewSource: AttachmentPreviewRequest.Source?

    /// 根页面标题会传播到系统 Tab 栏，使用简短且随语言切换的“聊天”。
    override var localizedTitleKey: String? { "app.tab.chat" }

    /// 保存消息并生成时间线展示状态的视图模型。
    let viewModel: ChatViewModel
    var databaseTimeline: ChatTimelineBinding?
    var submittingToDatabase = false
    /// 呈现消息时间线和单元格交互的会话视图。
    let conversationView = ConversationView()
    #if DEBUG
    /// 仅在页面几何变化时打印，避免每次布局回调重复输出同一组尺寸。
    private var debugLastViewportGeometry: String?
    #endif
    /// 承载文本、听写和附件草稿输入的视图。
    private let composerSlot = ComposerSlot()
    private var sheetAccessory: UIView?
    var composerView: ComposerView { composerSlot.composer }
    /// 窗口变形期间让输入栏与照片小档共用同一呈现坐标系。
    private weak var resizingSheet: PhotoPickerController.SheetHostController?
    private var resizeCoordinator: (any UIViewControllerTransitionCoordinator)?
    /// 导航栏中显示联系人头像和副标题的视图。
    let contactTitleView = ContactTitleView(frame: .zero)
    /// 协调页面录音、音频播放和实时听写的控制器。
    let roomComposerActivity = RoomFloatingWindowCoordinator.MediaActivity()
    let roomMessagePlayback = RoomFloatingWindowCoordinator.MediaActivity()
    let audioController: AudioController
    /// 负责内联文件、链接及混合粘贴草稿的控制器。
    let documentController: DocumentController
    /// 负责照片面板展示和媒体组导入的控制器。
    let photoController: PhotoPickerController
    /// 由页面所有附件功能共享的文件存储。
    let attachmentStore: any AttachmentStoring

    /// 当前聊天的稳定草稿标识；Demo 默认使用 `demo.chat`，可通过初始化参数隔离其他会话。
    var conversationID = "demo.chat"
    private(set) var contact: ChatContact = .alex
    weak var directory: ConversationDirectory?
    weak var settingsPage: ChatSettingsController?
    var appliedWallpaper: ChatWallpaper?
    lazy var settingsItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), primaryAction: UIAction { [weak self] _ in
        self?.showSettings()
    })
    var sessionChanged: ((ChatViewModel.UpdateReason) -> Void)?
    var draftChanged: ((ChatDraftSnapshot) -> Void)?
    var readLatest: (() -> Void)?
    var didShow: (() -> Void)?
    /// 用户从列表逐次进入详情时，UIKit 可能恢复该导航栈上次的第一响应者。
    /// 只在显式打开会话时结束这次自动恢复；连续缩放或取消返回手势仍延续当前编辑焦点。
    var opensWithoutKeyboard = false
    private let newMessagesButton = UIButton(type: .system)
    var hasNewMessages = false {
        didSet { if oldValue != hasNewMessages { setNeedsQuickLayout() } }
    }

    /// 正常演示和显式指定命名空间的草稿测试允许访问磁盘，普通测试从隔离的空草稿开始。
    static var usesPersistentDrafts: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-chat-draft-session") || (SampleChatHistory.isEnabled(arguments: args) &&
            NSClassFromString("XCTestCase") == nil && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil)
    }

    /// 多会话入口沿用已有的媒体与草稿服务，再注入联系人和该会话独有的初始消息。
    convenience init(contact: ChatContact, entry: ConversationEntry) {
        self.init()
        self.contact = contact
        conversationID = contact.draftID
        loadsInitialHistory = entry.loadsAlexHistory
        viewModel.contact = contact
        viewModel.messages = entry.seed
        viewModel.nextMessageID = (entry.seed.last?.id ?? -1) + 1
        viewModel.publish(reason: .initial)
    }

    var isActiveChatTab: Bool {
        if let tabs = appTabs { return tabs.selectedFeature == .chat }
        guard let tabs = tabBarController else { return true }
        return tabs.selectedViewController === splitViewController || tabs.selectedViewController === navigationController
    }

    /// 进程活跃不表示每个窗口都在前台。普通单窗口仍沿用应用的生命周期。
    var isChatWindowActive: Bool {
        guard let window = viewIfLoaded?.window else { return false }
        if databaseTimeline != nil, UIApplication.shared.supportsMultipleScenes {
            return window.windowScene?.activationState == .foregroundActive
        }
        return UIApplication.shared.applicationState == .active
    }

    /// 只有活动 Tab 中实际露出最新收到的消息时推进已读；仅选中列表行不会消除未读。
    func checkVisibleMessages() {
        guard readLatest != nil, databaseTimeline?.hasLaterMessages != true, isActiveChatTab, isChatWindowActive,
              presentedViewController == nil, !isBeingDismissed,
              let latest = viewModel.messages.last(where: { $0.direction == .incoming }),
              conversationView.isMessageVisible(latest.id) else { return }
        readLatest?()
        hasNewMessages = false
    }
    /// 可注入的草稿存储；`nil` 表示本页面不读取或保存持久化草稿。
    var draftStore: (any ChatDraftStoring)?
    /// 负责快照去重、防抖提交及文件租约的协调器；启用持久化后创建。
    var draftCoordinator: ChatDraftCoordinator?
    /// 当前批量恢复任务，结束后置为 `nil`，供生命周期测试等待恢复完成。
    var draftRestoreTask: Task<Void, Never>?
    /// 是否正在恢复草稿；此期间禁止输入及自动保存中间状态。
    var isRestoringDraft = false
    /// 是否正在执行可能触发多个控制器回调的输入栏动作，用于合并为最终内容变更。
    var isHandlingDraftAction = false
    /// 等待页面可展示时消费的本地化草稿错误键；没有待提示错误时为 `nil`。
    var pendingDraftNotice: String?

    /// 识别已提交音频文件的服务，与输入栏实时听写分开运行。
    private var audioFileTranscriber: any AudioFileTranscribing = AudioFileTranscriber()

    /// 文件转写独立于录音/播放；异步启动保证发送调用栈先完成附件提交。
    lazy var audioTranscription = AudioTranscriptionCoordinator(
        transcriber: audioFileTranscriber
    ) { [weak self] messageID, attachmentID, text in
        if let binding = self?.databaseTimeline {
            self?.performDatabaseAction { try await binding.transcribe(messageID, attachmentID: attachmentID, text: text) }
        } else { self?.viewModel.updateAudioTranscript(text, messageID: messageID, attachmentID: attachmentID) }
    }

    /// 提供系统键盘可见性、几何和动画上下文的观察对象。
    let keyboardObserver = QuickLayoutKeyboardObserver()
    /// 页面持有的 Combine 订阅，释放时自动取消。
    var cancellables: Set<AnyCancellable> = []
    /// 当前输入栏需要避让的底部内容遮挡高度，单位为点。
    var bottomObstruction: CGFloat = 0
    /// 模态菜单暂时接管焦点时，保存编辑器的目标选区。
    var documentMenuSelection: NSRange?
    /// 以页面视图为坐标基准协调键盘与照片面板交接的对象。
    lazy var bottomObstructionCoordinator =
        BottomObstructionCoordinator(hostView: view)

    /// 创建共享同一附件目录、使用系统媒体协作者的聊天页面。
    convenience init() {
        let attachmentStore = PageAttachmentStore()
        let audioController = AudioController(
            attachmentStore: attachmentStore
        )
        self.init(
            viewModel: ChatViewModel(
                replyAudioSynthesizer: audioController
            ),
            audioController: audioController,
            attachmentStore: attachmentStore
        )
        loadsInitialHistory = SampleChatHistory.isEnabled(arguments: ProcessInfo.processInfo.arguments)
        // 注入入口和 XCTest 宿主默认不访问用户草稿；草稿 UI 测试显式选择独立会话。
        conversationID = ChatContact.alex.draftID
        draftStore = Self.usesPersistentDrafts ? ChatDraftStore.shared : nil
    }

    /// 使用指定的视图模型和真实媒体控制器创建聊天视图控制器。
    ///
    /// - Parameter viewModel: 管理消息时间线的视图模型。
    convenience init(viewModel: ChatViewModel) {
        let attachmentStore = PageAttachmentStore()
        self.init(
            viewModel: viewModel,
            audioController: AudioController(
                attachmentStore: attachmentStore
            ),
            attachmentStore: attachmentStore
        )
    }

    /// 使用可注入的时间线和媒体协作者创建聊天视图控制器。
    ///
    /// - Parameters:
    ///   - viewModel: 管理消息时间线的视图模型。
    ///   - audioController: 管理页面音频操作的控制器。
    ///   - audioFileTranscriber: 已提交语音的转写服务；`nil` 使用默认服务，与输入栏实时听写分离。
    ///   - conversationID: 草稿隔离标识，默认为 `demo.chat`。
    ///   - draftStore: 持久化草稿的存储；默认为 `nil`，注入后启用自动保存与恢复。
    init(
        viewModel: ChatViewModel,
        audioController: AudioController,
        audioFileTranscriber: (any AudioFileTranscribing)? = nil,
        conversationID: String = "demo.chat",
        draftStore: (any ChatDraftStoring)? = nil
    ) {
        self.conversationID = conversationID
        self.draftStore = draftStore
        let attachmentStore = audioController.attachmentStore
        self.viewModel = viewModel
        self.audioFileTranscriber = audioFileTranscriber ?? AudioFileTranscriber()
        self.audioController = audioController
        self.attachmentStore = attachmentStore
        documentController = DocumentController(store: attachmentStore, imageLoader: mediaImageLoader)
        photoController = PhotoPickerController(
            attachmentStore: attachmentStore, imageLoader: mediaImageLoader
        )
        super.init(nibName: nil, bundle: nil)
        (attachmentStore as? PageAttachmentStore)?.imageLoader = mediaImageLoader
    }

    /// 使用指定消息模型、音频控制器和附件存储组装页面依赖。
    ///
    /// - Parameters:
    ///   - viewModel: 管理消息时间线的视图模型。
    ///   - audioController: 管理页面录音、听写及播放的控制器。
    ///   - attachmentStore: 页面附件存储，应与音频控制器的存储共享文件所有权。
    ///   - conversationID: 草稿隔离标识，默认为 `demo.chat`。
    ///   - draftStore: 可注入的草稿存储；默认为 `nil`，不启用持久化。
    init(
        viewModel: ChatViewModel,
        audioController: AudioController,
        attachmentStore: any AttachmentStoring,
        conversationID: String = "demo.chat",
        draftStore: (any ChatDraftStoring)? = nil
    ) {
        self.conversationID = conversationID
        self.draftStore = draftStore
        self.viewModel = viewModel
        self.audioController = audioController
        self.attachmentStore = attachmentStore
        documentController = DocumentController(store: attachmentStore, imageLoader: mediaImageLoader)
        photoController = PhotoPickerController(
            attachmentStore: attachmentStore, imageLoader: mediaImageLoader
        )
        super.init(nibName: nil, bundle: nil)
        (attachmentStore as? PageAttachmentStore)?.imageLoader = mediaImageLoader
    }

    /// 不支持从归档创建 `ChatViewController`。
    ///
    /// 请使用代码初始化方法创建此对象。
    required init?(coder: NSCoder) {
        let audioController = AudioController()
        self.audioController = audioController
        let attachmentStore = audioController.attachmentStore
        self.attachmentStore = attachmentStore
        documentController = DocumentController(store: attachmentStore, imageLoader: mediaImageLoader)
        photoController = PhotoPickerController(
            attachmentStore: attachmentStore, imageLoader: mediaImageLoader
        )
        viewModel = ChatViewModel(
            replyAudioSynthesizer: audioController
        )
        super.init(coder: coder)
        (attachmentStore as? PageAttachmentStore)?.imageLoader = mediaImageLoader
        loadsInitialHistory = SampleChatHistory.isEnabled(arguments: ProcessInfo.processInfo.arguments)
    }

    /// 页面释放时使历史请求失效，并回收正常入口拥有的附件目录。
    isolated deinit {
        viewModel.cancelHistory()
        // 正常入口独占页面目录；外部保留 ViewModel 时也不能延长附件文件生命周期。
        if loadsInitialHistory { attachmentStore.removeAll() }
    }

    /// 为正常入口配置样例来源并请求首页；依赖注入和 fixture 入口保持关闭。
    ///
    /// 来源与页面共享附件目录，并使用模型时钟作为所有分页消息的固定时间基准。
    private func loadInitialHistory() {
        if let databaseTimeline {
            databaseTimeline.observe()
            return
        }
        guard loadsInitialHistory else { return }
        viewModel.configureHistory(source: SampleHistoryLoader(
            store: attachmentStore, localizer: viewModel.localizer, referenceDate: viewModel.clock()))
        viewModel.loadHistory()
    }

    #if DEBUG
    /// 只在调试构建下安装测试指定的照片、文件及视频。
    private func installPreviewFixtures(_ arguments: [String]) {
        if let index = arguments.firstIndex(of: "-imessage-save-fixture"),
           arguments.indices.contains(index + 1),
           AttachmentSavePreviewFixtures.bundledNames.contains(arguments[index + 1]) {
            resourceFixtureTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let fixture = try await AttachmentSavePreviewFixtures.resourceAttachment(
                        named: arguments[index + 1], store: attachmentStore)
                    guard !Task.isCancelled, !hasCleanedUpChat else { return }
                    if arguments.contains("-imessage-preview-draft") {
                        if case .mediaGroup(let group) = fixture { photoController.applyPreviewFixture(group) }
                        else if case .file(let file) = fixture { documentController.importDocument(file.fileURL) }
                    } else { viewModel.appendSavePreviewAttachment(fixture) }
                } catch is CancellationError {
                    // 页面退出属于正常取消，导入器负责回收部分文件。
                } catch {
                    if ChatDiagnostics.isEnabled {
                        Self.logger.error("[AttachmentPreviewFixture] import failed: \(String(describing: error), privacy: .public)")
                    }
                }
            }
        }
        if let fixture = try? AttachmentSavePreviewFixtures.attachment(store: attachmentStore) {
            if ProcessInfo.processInfo.arguments.contains("-imessage-preview-draft") {
                if case .mediaGroup(let group) = fixture { photoController.applyPreviewFixture(group) }
                else if case .file(let file) = fixture { documentController.importDocument(file.fileURL) }
            } else {
                viewModel.appendSavePreviewAttachment(fixture,
                    direction: arguments.contains("-imessage-menu-audio-outgoing") ? .outgoing : .incoming)
            }
        }
        let previewVideoFile = ProcessInfo.processInfo.arguments.contains("preview-video-file")
        if ProcessInfo.processInfo.arguments.contains("preview-video") || previewVideoFile {
            Task { [weak self] in
                guard let self, let fixture = try? await AttachmentSavePreviewFixtures.videoAttachment(
                    store: attachmentStore, transform: previewVideoFile ? CGAffineTransform(rotationAngle: .pi / 2) : .identity),
                    !hasCleanedUpChat else { return }
                if previewVideoFile, let item = fixture.mediaGroup?.items.first {
                    viewModel.appendSavePreviewAttachment(.file(.init(id: UUID(), fileURL: item.originalFileURL,
                        displayName: "Portrait.mov", typeIdentifier: "com.apple.quicktime-movie", byteCount: 0)))
                } else { viewModel.appendSavePreviewAttachment(fixture) }
            }
        }
    }
    #endif

    /// 定义 `ChatViewController` 的布局层级、间距和对齐方式。
    override var body: Layout {
        ZStack(alignment: .bottom) {
            conversationView
                .resizable()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 0) {
                if hasNewMessages { newMessagesButton.fixedSize().padding(.bottom, 4) }
                composerSlot.resizable(axis: .horizontal).fixedSize(axis: .vertical)
            }
                .frame(maxWidth: .infinity)
                .padding(.bottom, bottomObstruction)
                .safeAreaPadding([.horizontal, .bottom], 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 配置导航标题、保存状态与交互绑定，并开始观察消息和底部遮挡变化。
    override func viewDidLoad() {
        quickLayoutKeyboardSafeAreaBehavior = .disabled
        super.viewDidLoad()

        view.accessibilityIdentifier = "imessage.page"
        newMessagesButton.configuration = .glass()
        newMessagesButton.accessibilityIdentifier = "chats.newMessages"
        newMessagesButton.addAction(UIAction { [weak self] _ in
            if let binding = self?.databaseTimeline, binding.hasLaterMessages {
                binding.loadLater(jumpToLatest: true)
            } else {
                self?.conversationView.scrollToBottom(animated: !UIAccessibility.isReduceMotionEnabled)
            }
        }, for: .touchUpInside)
        databaseTimeline?.activityOutsideWindow = { [weak self] in self?.hasNewMessages = true }
        conversationView.loadLaterHistory = { [weak self] in self?.databaseTimeline?.loadLater() }
        conversationView.readingDidChange = { [weak self] in self?.checkVisibleMessages() }
        contactTitleView.sizeToFit()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.titleView = contactTitleView
        if directory != nil {
            settingsItem.accessibilityIdentifier = "chats.settings"
            navigationItem.rightBarButtonItems = [settingsItem] + (navigationItem.rightBarButtonItems ?? [])
            refreshSettings()
        }
        let timeline = conversationView.collectionView
        setContentScrollView(timeline, for: .top)
        timeline.bottomEdgeEffect.style = .soft
        // 将边缘交互挂在悬浮输入栏上，让 UIKit 根据输入栏的位置对其后方的消息做淡出处理。
        let composerEdge = UIScrollEdgeElementContainerInteraction()
        composerEdge.scrollView = timeline
        composerEdge.edge = .bottom
        composerView.addInteraction(composerEdge)
        view.keyboardLayoutGuide.followsUndockedKeyboard = true
        bottomObstructionCoordinator.restingInputFrame = { [weak self] in
            guard let self, composerView.bounds.height > 0 else { return .null }
            let frame = composerView.convert(composerView.bounds, to: view)
            return CGRect(x: frame.minX, y: view.safeAreaLayoutGuide.layoutFrame.maxY - frame.height,
                          width: frame.width, height: frame.height)
        }
        conversationView.viewportDidLayout = { [weak self] in self?.updateConversationViewport() }
        composerView.geometryDidLayout = { [weak self] in self?.updateConversationViewport() }
        view.backgroundColor = .systemBackground
        conversationView.attachmentSaveState = { [weak self] key in
            self?.attachmentSaveCoordinator.state(for: key) ?? .available
        }
        attachmentSaveCoordinator.stateDidChange = { [weak self] key, state in
            self?.conversationView.updateSaveState(state, for: key)
            if state == .completed {
                UIAccessibility.post(notification: .announcement, argument: Localization.text("imessage.save.completed"))
            }
        }
        attachmentSaveCoordinator.failed = { [weak self] error in self?.presentAttachmentSaveFailure(error) }
        conversationView.openMenuAttachment = { [weak self] in self?.openMenuAttachment($0) }
        conversationView.menuSaveState = { [weak self] in self?.menuSaveCoordinator.state(for: $0) ?? .available }
        menuSaveCoordinator.failed = { [weak self] in self?.presentAttachmentSaveFailure($0) }
        menuSaveCoordinator.changed = { [weak self] in self?.conversationView.refreshMenuAccessibility() }
        conversationView.loadEarlierHistory = { [weak self] in
            if let binding = self?.databaseTimeline { binding.observe(loadingEarlier: true) }
            else { self?.viewModel.loadHistory() }
        }
        conversationView.retryHistory = { [weak self] in
            if let binding = self?.databaseTimeline { binding.observe() }
            else { self?.viewModel.loadHistory(retrying: true) }
        }
        configureInteractions()
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if databaseTimeline == nil {
            let entries = AttachmentSavePreviewFixtures.menuEntries(arguments)
            if !entries.isEmpty { viewModel.insertInitialHistory(entries) }
        }
        // 已提交的测试消息由数据库初始化。输入栏中的待发草稿仍走页面原有的导入和预览路径。
        if databaseTimeline == nil || arguments.contains("-imessage-preview-draft") {
            installPreviewFixtures(arguments)
        }
        #endif
        if loadsInitialHistory || databaseTimeline != nil {
            conversationView.initialPresentation.waitForHistory(in: conversationView)
        }
        bindViewModel()
        configureDraftPersistence()
        loadInitialHistory()
        observeKeyboard()
        configureBottomObstruction()
        bottomObstructionCoordinator.pickerWillResize = { [weak self] in
            guard let self, let sheet = compactPhotoSheet else { return }
            attachComposer(to: sheet)
        }
        bottomObstructionCoordinator.pickerDidSettle = { [weak self] in
            guard let self, resizeCoordinator == nil else { return }
            restoreComposerFromSheet()
        }
        #if MEDIA_BENCHMARK
        if ProcessInfo.processInfo.arguments.contains("-media-benchmark") {
            mediaBenchmark = MediaConcurrencyBenchmark(chat: self)
            mediaBenchmark?.install()
        }
        #endif
    }

    /// 在页面布局完成后重新采样键盘与照片面板的遮挡几何。
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        bottomObstructionCoordinator.refreshGeometry()
        composerView.updateAvailableViewportHeight(view.safeAreaLayoutGuide.layoutFrame.height - bottomObstruction)
        layoutComposerAboveSheet()
        updateConversationViewport()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        conversationView.debugLogScroll("page.transition", detail: "targetSize=\(size)")
        conversationView.prepareForViewportChange()
        attachComposerForSheetResize(with: coordinator)
        super.viewWillTransition(to: size, with: coordinator)
    }

    override func willTransition(to newCollection: UITraitCollection, with coordinator: any UIViewControllerTransitionCoordinator) {
        if newCollection.horizontalSizeClass != traitCollection.horizontalSizeClass ||
            newCollection.verticalSizeClass != traitCollection.verticalSizeClass {
            attachComposerForSheetResize(with: coordinator)
        }
        super.willTransition(to: newCollection, with: coordinator)
    }

    private func attachComposerForSheetResize(with coordinator: any UIViewControllerTransitionCoordinator) {
        guard resizeCoordinator !== coordinator, let sheet = compactPhotoSheet else { return }
        resizeCoordinator = coordinator
        attachComposer(to: sheet)
        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.layoutComposerAboveSheet()
        }, completion: { [weak self, weak coordinator] _ in
            guard let self, resizeCoordinator === coordinator else { return }
            resizeCoordinator = nil
            bottomObstructionCoordinator.finishPickerResize()
        })
    }

    private var compactPhotoSheet: PhotoPickerController.SheetHostController? {
        guard let sheet = presentedViewController as? PhotoPickerController.SheetHostController,
              sheet.sheetPresentationController?.selectedDetentIdentifier == PhotoPickerController.keyboardDetentIdentifier,
              !sheet.isBeingDismissed else { return nil }
        return sheet
    }

    private func attachComposer(to sheet: PhotoPickerController.SheetHostController) {
        guard sheetAccessory == nil, let surface = sheet.presentationController?.presentedView,
              surface.window != nil, surface.window === view.window, !surface.clipsToBounds else { return }
        // 旋转时系统在渲染端移动面板。让输入栏临时成为面板的子视图，同一次合成即可移动两者。
        let accessory = UIView()
        resizingSheet = sheet
        sheetAccessory = accessory
        UIView.performWithoutAnimation {
            surface.addSubview(accessory)
            layoutComposerAboveSheet()
            accessory.addSubview(composerView)
            composerView.frame = accessory.bounds
        }
    }

    private func layoutComposerAboveSheet() {
        guard let sheet = resizingSheet, let accessory = sheetAccessory,
              let surface = accessory.superview else { return }
        let area = view.convert(view.safeAreaLayoutGuide.layoutFrame, to: surface)
        let height = composerView.sizeThatFits(area.size).height
        let top = sheet.view.convert(sheet.view.bounds, to: surface).minY
        accessory.frame = CGRect(x: area.minX, y: top - height, width: area.width, height: height)
        if composerView.superview === accessory { composerView.frame = accessory.bounds }
    }

    func restoreComposerFromSheet() {
        guard let accessory = sheetAccessory else { return }
        resizingSheet = nil
        sheetAccessory = nil
        resizeCoordinator = nil
        UIView.performWithoutAnimation {
            layoutChatContent()
            composerSlot.addSubview(composerView)
            composerView.frame = composerSlot.bounds
            accessory.removeFromSuperview()
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        conversationView.debugLogScroll("page.safeAreaChanged", detail: "pageSafe=\(view.safeAreaInsets)")
        conversationView.prepareForViewportChange()
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    /// 输入栏的实际顶部是列表可见区域的底边；键盘只移动输入栏，不缩小列表。
    func updateConversationViewport() {
        let list = conversationView.collectionView
        guard list.superview != nil, composerView.superview != nil,
              list.bounds.height > 0, composerView.bounds.height > 0 else { return }
        let listFrame = list.convert(list.bounds, to: view)
        let composerFrame = composerView.convert(composerView.bounds, to: view)
        #if DEBUG
        let geometry = "page=\(view.bounds) list=\(listFrame) composer=\(composerFrame) pageSafe=\(view.safeAreaInsets) obstruction=\(bottomObstruction)"
        if debugLastViewportGeometry != geometry {
            debugLastViewportGeometry = geometry
            conversationView.debugLogScroll("page.geometry", detail: geometry)
        }
        #endif
        // QuickLayout 分步更新子视图；宽窄切换时不能混用旧列表尺寸与新的页面安全区。
        // 等列表和输入栏都到达本次布局位置后再消费已捕获的阅读锚点。
        guard abs(listFrame.width - view.bounds.width) < 0.5,
              abs(listFrame.height - view.bounds.height) < 0.5,
              abs(composerFrame.maxY - (view.bounds.maxY - view.safeAreaInsets.bottom - bottomObstruction)) < 0.5 else {
            return
        }
        let safeFrame = view.safeAreaLayoutGuide.layoutFrame
        conversationView.updateViewportInsets(UIEdgeInsets(
            top: max(0, safeFrame.minY - listFrame.minY),
            left: max(0, safeFrame.minX - listFrame.minX),
            bottom: max(0, listFrame.maxY - composerFrame.minY),
            right: max(0, listFrame.maxX - safeFrame.maxX)
        ))
    }

    /// 高度与遮挡变化共用一个布局事务，避免独立回调重复滚动。
    func layoutChatContent() {
        quickLayoutIfNeeded()
        updateConversationViewport()
    }

    /// 管理附件保存操作、状态反馈和页面退出失效的协调器。
    let attachmentSaveCoordinator = AttachmentSaveCoordinator()
    let menuSaveCoordinator = MessageMenuSaveCoordinator()
    /// 指示页面或其父容器正在退出聊天层级的布尔值。
    private var isLeavingChat = false
    /// 指示页面退出清理已经执行的布尔值，防止重复取消和删除资源。
    var hasCleanedUpChat = false

    /// 在页面即将出现时重置退出标记，使取消返回手势后仍可继续使用。
    override var keyCommands: [UIKeyCommand]? {
        let send = UIKeyCommand(input: "\r", modifierFlags: .command, action: #selector(sendFromKeyboard))
        send.discoverabilityTitle = Localization.text("imessage.composer.send")
        return (super.keyCommands ?? []) + [send]
    }

    @objc private func sendFromKeyboard() {
        guard composerView.textView.markedTextRange == nil else { return }
        composerView.sendButtonDidTap()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isLeavingChat = false
    }

    /// 页面完成显示后尝试展示恢复错误或此前保存失败的提示。
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if opensWithoutKeyboard {
            opensWithoutKeyboard = false
            composerView.textView.resignFirstResponder()
        }
        conversationView.restoreReadingPosition()
        didShow?()
        checkVisibleMessages()
        presentPendingDraftNotice()
    }

    /// 停止当前音频播放，并沿父控制器层级判断是否正在退出聊天。
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        audioController.stopPlayback()
        // 同时覆盖聊天页自身退出和导航/Tab 等父容器被关闭。
        var ancestor: UIViewController? = self
        while let controller = ancestor {
            if controller.isMovingFromParent || controller.isBeingDismissed {
                isLeavingChat = true
                conversationView.invalidateMessageMenu()
                break
            }
            ancestor = controller.parent
        }
    }

    /// 在页面确实退出且转场未取消时统一清理任务、草稿、面板与附件目录。
    ///
    /// 临时被其他界面覆盖不触发整页资源清理。
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // 临时覆盖只停播放；交互式返回取消后仍需要这些附件和页面任务。
        guard isLeavingChat, transitionCoordinator?.isCancelled != true,
              !hasCleanedUpChat else { return }
        if sessionChanged != nil {
            if viewIfLoaded?.window == nil { resignActiveTab() }
            return
        }
        endConversation()
    }

    /// 会话被删除或独立详情真正退出后，释放本页拥有的异步任务、媒体和临时目录。
    func endConversation(savingDraft: Bool = true) {
        guard !hasCleanedUpChat else { return }
        // 先冻结快照并取得文件租约，再关闭回调和清理页面，防止复制源被提前删除。
        if savingDraft { flushDraftBeforeLeaving() }
        else { draftCoordinator = nil }
        hasCleanedUpChat = true
        databaseTimeline?.stopObserving()
        viewModel.cancelHistory()
        #if MEDIA_BENCHMARK
        mediaBenchmark?.cancel()
        mediaBenchmark = nil
        #endif
        #if DEBUG
        resourceFixtureTask?.cancel()
        resourceFixtureTask = nil
        #endif
        attachmentPreviewTask?.cancel()
        attachmentPreviewGeneration += 1
        let activePreview = attachmentPreviewController
        (activePreview as? AttachmentPreviewController)?.completeDismissal()
        activePreview?.dismiss(animated: false)
        attachmentSaveCoordinator.invalidate()
        conversationView.invalidateMessageMenu()
        menuSaveCoordinator.invalidate()
        composerView.dismissRecordingUnavailableHint()
        composerView.pasteCoordinator.invalidate()
        audioTranscription.cancelAll()
        viewModel.cancelPendingReply()
        audioController.stopAll()
        audioController.cancelRecordingOrPreview()
        photoController.dismissPicker(animated: false)
        photoController.discardDraft()
        documentController.discardAll()
        bottomObstructionCoordinator.stop()
        mediaImageLoader.cancelAll()
        mediaImageLoader.clearCache()
        attachmentStore.removeAll()
    }

    /// 刷新联系人、输入栏、媒体动作和时间线使用的本地化内容。
    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        newMessagesButton.configuration?.title = Localization.text("chats.newMessages")
        settingsItem.title = Localization.text("chats.settings.title")
        settingsItem.accessibilityLabel = settingsItem.title
        contactTitleView.configure(
            name: viewModel.displayName, tint: contact.tint, subtitle: Localization.text("imessage.contact.subtitle")
        )
        contactTitleView.sizeToFit()
        let mediaStrings = makeMediaStrings()
        composerView.configure(
            strings: ComposerStrings(
                placeholder: Localization.text(
                    "imessage.composer.placeholder"
                ),
                send: Localization.text("imessage.composer.send"),
                addAttachment: Localization.text(
                    "imessage.attachment.add"
                ),
                audio: Localization.text("imessage.attachment.audio"),
                dictate: Localization.text("imessage.dictation.start"),
                stopDictation: Localization.text(
                    "imessage.dictation.stop"
                ),
                stopRecording: Localization.text(
                    "imessage.audio.record.stop"
                ),
                cancelAudio: Localization.text(
                    "imessage.audio.cancel"
                ),
                playAudio: Localization.text("imessage.audio.play"),
                pauseAudio: Localization.text("imessage.audio.pause"),
                recordingRequiresEmptyDraft: Localization.text(
                    "imessage.audio.record.requiresEmptyDraft"
                ),
                file: Localization.text("imessage.attachment.file"),
                link: Localization.text("imessage.attachment.link"),
                mediaPlaceholder: Localization.text("imessage.composer.mediaPlaceholder")
            ),
            mediaStrings: mediaStrings
        )
        conversationView.configureMediaStrings(mediaStrings)
        viewModel.refreshLocalizedContent()
    }

    /// 将应用布局方向同步到输入栏、联系人标题和消息时间线。
    override func reloadLayoutDirection(
        _ direction: UIUserInterfaceLayoutDirection
    ) {
        super.reloadLayoutDirection(direction)

        composerView.applyLayoutDirection(direction)
        conversationView.applyLayoutDirection(direction)
        setNeedsQuickLayout()
    }
}

#if DEBUG
/// 创建使用固定时钟与示例依赖的完整聊天页面预览。
@available(iOS 26.0, *)
@MainActor
private func makeChatViewControllerPreview() -> UIViewController {
    let viewModel = ChatViewModel(
        localizer: .live,
        clock: { ConversationPreviewData.fixedDate },
        sleeper: { duration in
            try await Task.sleep(for: duration)
        }
    )
    return UINavigationController(
        rootViewController: ChatViewController(viewModel: viewModel)
    )
}

@available(iOS 26.0, *)
#Preview("iMessage 聊天页面") {
    makeChatViewControllerPreview()
}
#endif


/// 在页面中保留输入栏的位置，使屏幕切换前后都以相同的局部坐标布局输入栏。
@available(iOS 26.0, *)
private final class ComposerSlot: UIView {
    let composer = ComposerView()

    init() {
        super.init(frame: .zero)
        addSubview(composer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { composer.intrinsicContentSize }

    override func sizeThatFits(_ size: CGSize) -> CGSize { composer.sizeThatFits(size) }

    override func layoutSubviews() {
        super.layoutSubviews()
        if composer.superview === self { composer.frame = bounds }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

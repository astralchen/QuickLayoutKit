# P7-H3 至 J6 聊天源码归属和宿主接入合同

> 以下为迁移前的阶段记录。P7-L 的正式归属及验证命令见[本地包迁移验收](ChatPackageMigrationAcceptance.md)。旧生成器与补丁可在迁移前提交 `329da28` 中复查。

2026-12-30 · `codex/chat-standalone-trial` · [迁移计划](ChatPackageMigrationPlan.md) · [现有风险](ChatPackageRisks.md) · [阶段清单](ChatModularizationChecklist.md#p7-h-候选修正与迁移计划)

## J 阶段收敛

[测试归属与接口兼容策略](ChatPackageTestOwnership.md) · [普通产品与隔离验收](ChatPackagePreflight.md)

仍有 44 份候选运行源码。媒体草稿的导入槽位、展示尺寸、角标和展示集合归宿主。草稿版本号只在包内管理。语音合成由宿主执行，持久化与临时资源释放由运行时完成。测试目标可以检查内部状态，完整应用只导入三个普通产品。旧注入协议的模拟协调器只归测试。正式迁移时保留一份展示源码并移除临时生成方式。

## I 阶段宿主接入

2026-12-30 · [普通宿主演练与限制](ChatPackageHostAcceptance.md) · [示例测试](../Examples/ChatStandalone/Tests/ChatSessionTests.swift)

H3 的 36 份同名原件和 4 份专有入口之外，候选新增 ChatHistoryPage、ChatSessionAPI、ChatBootstrap、ChatDraftEditor 四份，共 44 份。现有 ChatEnvironment.swift 在候选内定义公开 ChatSession。原 Demo 的 MockAdapter、MockRemoteMedia、MockServerIM、MockVendorIM 只在隔离兼容测试内编译，未作为产品导出。

| 使用方 | 入口与责任 |
|---|---|
| 文本宿主 | 继续使用 ChatClient.open、messages、send、close |
| 完整应用 | 主线程创建 ChatSession。等待 ready，失败与正常退出都等待 close。每个账号目录只能有一个拥有者。多个窗口共享该登录，各自取消观察 |
| 会话窗口 | 使用 observeInbox、observeTimeline 和 page 恢复目录与阅读位置。保留同一会话的游标和删除代次。以本地锚点查询搜索上下文，不能用行号代替远端身份 |
| 编辑页 | 每个会话每个编辑页拥有独立 ChatDraftEditor。先 load 再编辑，按顺序 save 或 submit。仅用户确认后允许替换冲突修订。入队成功后继续观察送达状态 |
| 资源与模拟后台 | 由 LocalChatMock.backend 装配。主程序提供语音、示例内容和释放临时文件的闭包，客户端负责复制。设置与整会话删除走同一顺序队列。ChatWallpapers 仅在 iOS 16 及以上使用 |

最小的完整会话生命周期示例。实际应用由账号协调者持有会话直到登出，窗口关闭只取消自身的任务。

```swift
import Foundation
import ChatCore
import ChatRuntime
import ChatMock

@MainActor
func readInbox(root: URL) async throws -> ChatInboxRow? {
    let session = ChatSession(account: "alice", root: root, backend: LocalChatMock.backend(),
                              contacts: ["bob"], visible: ["bob"])
    do {
        try await session.ready()
        let row = try await session.inboxRow("bob")
        await session.close()
        return row
    } catch {
        await session.close()
        throw error
    }
}
```

以下 H3 表格保留当时的范围和数量，当前候选的编译清单以 I5 为准。

## 维护边界

当前 [Demo 聊天目录](../Demo/Demo/Features/Chat) 是生产实现的唯一来源。以 `main@f41b2170751a2a2b1ffe35997af166cc86718d69` 为对照，原件 36 份，候选独有 4 份。表中所有目标均为拟归属，尚未变更 Demo 编译输入。已有主线修复先在原件完成，进入 H4 前重做差异核对，把必要修复带入演练。禁止从候选目录反向整批覆盖原件。

- **边界** 共 25 份，只涉及模块导入与包内访问范围。**构造** 共 8 份，还补齐显式初始化。
- **投影** 保留与正文同序的持久消息 ID。**隔离** 从模拟端移除宿主进程开关，H4 仅在诊断副本恢复原故障时点，正式方案仍需隔离注入。**H1** 增加旧账号校验及保护，保持目录摘要算法和数据库版本。
- **新增** 包含四份无旧原件的入口。H1、H2 只在候选代码实现并验证，不能把它们当作当前 Demo 已经提供的行为。
- 测试列为迁移后应检查的关联测试文件。实际运行情况以[本轮证据](ChatPackageMigrationPlan.md#h1-至-h3-实测记录)为准。

| 原件相对路径 | 候选目标及文件 | 差异 | 职责或宿主交接 | 关联验证 |
|---|---|---|---|---|
| [Models/Attachment.swift](../Packages/ChatKit/Sources/ChatCore/Attachment.swift) | [ChatCore/Attachment.swift](../Packages/ChatKit/Sources/ChatCore/Attachment.swift) | 构造 | 附件语义与编码 | [ChatSemanticContractTests](../Packages/ChatKit/Tests/MigrationTests/ChatSemanticContractTests.swift) |
| [Models/AudioAttachment.swift](../Packages/ChatKit/Sources/ChatCore/AudioAttachment.swift) | [ChatCore/AudioAttachment.swift](../Packages/ChatKit/Sources/ChatCore/AudioAttachment.swift) | 边界 | 语音草稿与播放状态 | [ChatAudioAttachmentTests](../Demo/DemoTests/ChatAudioAttachmentTests.swift) |
| 仅候选 | [ChatCore/ChatBackend.swift](../Packages/ChatKit/Sources/ChatCore/ChatBackend.swift) | 新增 | 宿主只能取得不透明后台值 | [ChatProviderContractTests](../Demo/DemoTests/ChatProviderContractTests.swift) |
| [Models/ChatDraftSnapshot.swift](../Packages/ChatKit/Sources/ChatCore/ChatDraftSnapshot.swift) | [ChatCore/ChatDraftSnapshot.swift](../Packages/ChatKit/Sources/ChatCore/ChatDraftSnapshot.swift) | 构造 | 编辑器交付草稿版本 | [ChatStoredDraftTests](../Demo/DemoTests/ChatStoredDraftTests.swift) |
| [Models/ChatPreferences.swift](../Packages/ChatKit/Sources/ChatCore/ChatPreferences.swift) | [ChatCore/ChatPreferences.swift](../Packages/ChatKit/Sources/ChatCore/ChatPreferences.swift) | 构造 | 目录和会话设置值 | [ChatStoredInteractionTests](../Demo/DemoTests/ChatStoredInteractionTests.swift) |
| [Transport/IMAttachmentCodec.swift](../Packages/ChatKit/Sources/ChatCore/IMAttachmentCodec.swift) | [ChatCore/IMAttachmentCodec.swift](../Packages/ChatKit/Sources/ChatCore/IMAttachmentCodec.swift) | 边界 | 附件载荷与资源身份 | [ChatSemanticContractTests](../Packages/ChatKit/Tests/MigrationTests/ChatSemanticContractTests.swift) |
| [Transport/IMProvider.swift](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) | [ChatCore/IMProvider.swift](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) | 构造 | 包内传输协议、能力和错误 | [ChatProviderContractTests](../Demo/DemoTests/ChatProviderContractTests.swift) |
| [Models/MediaAttachment.swift](../Packages/ChatKit/Sources/ChatCore/MediaAttachment.swift) | [ChatCore/MediaAttachment.swift](../Packages/ChatKit/Sources/ChatCore/MediaAttachment.swift) | 边界 | 媒体组与配对资源 | [ChatMediaPersistenceTests](../Demo/DemoTests/ChatMediaPersistenceTests.swift) |
| [Models/Message.swift](../Packages/ChatKit/Sources/ChatCore/Message.swift) | [ChatCore/Message.swift](../Packages/ChatKit/Sources/ChatCore/Message.swift) | 构造 | 时间线正文及状态 | [ChatMessageStatusTests](../Demo/DemoTests/ChatMessageStatusTests.swift) |
| [Models/MessageText.swift](../Packages/ChatKit/Sources/ChatCore/MessageText.swift) | [ChatCore/MessageText.swift](../Packages/ChatKit/Sources/ChatCore/MessageText.swift) | 构造 | 富文本语义和草稿片段 | [ChatSemanticContractTests](../Packages/ChatKit/Tests/MigrationTests/ChatSemanticContractTests.swift) |
| 仅候选 | [ChatMock/LocalChatMock.swift](../Packages/ChatKit/Sources/ChatMock/LocalChatMock.swift) | 新增 | 工厂只开放自动回复选项 | [ChatClientTests](../Examples/ChatStandalone/Tests/ChatClientTests.swift) |
| [Transport/MockIMProvider.swift](../Packages/ChatKit/Sources/ChatMock/MockIMProvider.swift) | [ChatMock/MockIMProvider.swift](../Packages/ChatKit/Sources/ChatMock/MockIMProvider.swift) | 隔离 | 装配模拟日志和回执 | [ChatDatabaseUITests](../Demo/DemoUITests/ChatDatabaseUITests.swift) |
| [Services/ChatAccountBackend.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatAccountBackend.swift) | [ChatRuntime/ChatAccountBackend.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatAccountBackend.swift) | 边界 | 选择后台与媒体权限 | [ChatAdapterTests](../Packages/ChatKit/Tests/MigrationTests/ChatAdapterTests.swift) |
| 仅候选 | [ChatRuntime/ChatClient.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatClient.swift) | 新增、H1/H2 | 客户端入口与关闭任务 | [RecipientTests](../Packages/ChatKit/Tests/ChatRuntimeTests/RecipientTests.swift) |
| [Environment/ChatEnvironment.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift) | [ChatRuntime/ChatEnvironment.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift) | 边界 | 账号启动、保存和关闭 | [ChatAccountTests](../Packages/ChatKit/Tests/MigrationTests/ChatAccountTests.swift) |
| [Services/ChatEventSubscription.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatEventSubscription.swift) | [ChatRuntime/ChatEventSubscription.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatEventSubscription.swift) | 边界 | 服务持有回调与取消 | [ChatReconnectTests](../Packages/ChatKit/Tests/MigrationTests/ChatReconnectTests.swift) |
| [Services/ChatMediaDownload.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaDownload.swift) | [ChatRuntime/ChatMediaDownload.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaDownload.swift) | 边界 | 下载安排与取消 | [ChatRemoteMediaTests](../Packages/ChatKit/Tests/MigrationTests/ChatRemoteMediaTests.swift) |
| [Services/ChatMediaTransfers.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaTransfers.swift) | [ChatRuntime/ChatMediaTransfers.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaTransfers.swift) | 边界 | 传输进度和资源所有权 | [ChatRemoteMediaTests](../Packages/ChatKit/Tests/MigrationTests/ChatRemoteMediaTests.swift) |
| 仅候选 | [ChatRuntime/ChatMessages.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatMessages.swift) | 新增 | 最新页只读投影 | [ChatClientTests](../Examples/ChatStandalone/Tests/ChatClientTests.swift) |
| [Services/ChatService.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) | [ChatRuntime/ChatService.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) | 边界 | 发件、恢复、重试和服务观察 | [RecoveryTests](../Packages/ChatKit/Tests/ChatRuntimeTests/RecoveryTests.swift) |
| [Database/ChatAccountDirectory.swift](../Packages/ChatKit/Sources/ChatStorage/ChatAccountDirectory.swift) | [ChatStorage/ChatAccountDirectory.swift](../Packages/ChatKit/Sources/ChatStorage/ChatAccountDirectory.swift) | 边界 | 原字节目录计算 | [AccountIdentityTests](../Packages/ChatKit/Tests/ChatRuntimeTests/AccountIdentityTests.swift) |
| [Repositories/ChatConversationActions.swift](../Packages/ChatKit/Sources/ChatStorage/ChatConversationActions.swift) | [ChatStorage/ChatConversationActions.swift](../Packages/ChatKit/Sources/ChatStorage/ChatConversationActions.swift) | 边界 | 会话删除与清空 | [ChatMessageDeletionTests](../Demo/DemoTests/ChatMessageDeletionTests.swift) |
| [Database/ChatDatabase.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift) | [ChatStorage/ChatDatabase.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift) | H1 | 建库、身份和版本检查 | [AccountIdentityTests](../Packages/ChatKit/Tests/ChatRuntimeTests/AccountIdentityTests.swift) |
| [Storage/ChatDraftFiles.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDraftFiles.swift) | [ChatStorage/ChatDraftFiles.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDraftFiles.swift) | 边界 | 草稿资源复制与回收 | [ChatStoredDraftTests](../Demo/DemoTests/ChatStoredDraftTests.swift) |
| [Repositories/ChatDraftRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDraftRepository.swift) | [ChatStorage/ChatDraftRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDraftRepository.swift) | 边界 | 修订检查及持久化 | [ChatStoredDraftTests](../Demo/DemoTests/ChatStoredDraftTests.swift) |
| [Storage/ChatLegacyMedia.swift](../Packages/ChatKit/Sources/ChatStorage/ChatLegacyMedia.swift) | [ChatStorage/ChatLegacyMedia.swift](../Packages/ChatKit/Sources/ChatStorage/ChatLegacyMedia.swift) | 边界 | 旧媒体引用兼容 | [ChatLegacyMediaTests](../Packages/ChatKit/Tests/MigrationTests/ChatLegacyMediaTests.swift) |
| [Storage/ChatMediaCache.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaCache.swift) | [ChatStorage/ChatMediaCache.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaCache.swift) | 边界 | 下载文件引用 | [ChatRemoteMediaTests](../Packages/ChatKit/Tests/MigrationTests/ChatRemoteMediaTests.swift) |
| [Storage/ChatMediaRecords.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaRecords.swift) | [ChatStorage/ChatMediaRecords.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaRecords.swift) | 边界 | 媒体与消息事务 | [ChatMediaPersistenceTests](../Demo/DemoTests/ChatMediaPersistenceTests.swift) |
| [Storage/ChatMediaStorage.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaStorage.swift) | [ChatStorage/ChatMediaStorage.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaStorage.swift) | 边界 | 账号目录资源管理 | [ChatMediaRecoveryTests](../Packages/ChatKit/Tests/MigrationTests/ChatMediaRecoveryTests.swift) |
| [Repositories/ChatMessageRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMessageRepository.swift) | [ChatStorage/ChatMessageRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMessageRepository.swift) | 构造 | 发送入队及接收合并 | [ChatServiceTests](../Packages/ChatKit/Tests/MigrationTests/ChatServiceTests.swift) |
| [Repositories/ChatOutbox.swift](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift) | [ChatStorage/ChatOutbox.swift](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift) | 边界 | 持久发送任务 | [ChatRecoveryTests](../Packages/ChatKit/Tests/MigrationTests/ChatRecoveryTests.swift) |
| [Repositories/ChatReadState.swift](../Packages/ChatKit/Sources/ChatStorage/ChatReadState.swift) | [ChatStorage/ChatReadState.swift](../Packages/ChatKit/Sources/ChatStorage/ChatReadState.swift) | 边界 | 未读与已读边界 | [ChatReceiptTests](../Packages/ChatKit/Tests/MigrationTests/ChatReceiptTests.swift) |
| [Repositories/ChatSampleImport.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSampleImport.swift) | [ChatStorage/ChatSampleImport.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSampleImport.swift) | 边界 | 从宿主接收初始数据 | [ChatBootstrapTests](../Demo/DemoTests/ChatBootstrapTests.swift) |
| [Database/ChatSchema.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSchema.swift) | [ChatStorage/ChatSchema.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSchema.swift) | 边界 | 主库 v5 表结构 | [ChatDatabaseTests](../Packages/ChatKit/Tests/MigrationTests/ChatDatabaseTests.swift) |
| [Repositories/ChatSearchIndex.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSearchIndex.swift) | [ChatStorage/ChatSearchIndex.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSearchIndex.swift) | 边界 | 搜索、文件索引和恢复 | [ChatSearchIndexTests](../Packages/ChatKit/Tests/MigrationTests/ChatSearchIndexTests.swift) |
| [Repositories/ChatSequenceRecovery.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSequenceRecovery.swift) | [ChatStorage/ChatSequenceRecovery.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSequenceRecovery.swift) | 边界 | 增量游标及缺口 | [ChatSynchronizationTests](../Demo/DemoTests/ChatSynchronizationTests.swift) |
| [Repositories/ChatSettingsRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSettingsRepository.swift) | [ChatStorage/ChatSettingsRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSettingsRepository.swift) | 构造 | 设置、删除代次及写回 | [ChatStoredInteractionTests](../Demo/DemoTests/ChatStoredInteractionTests.swift) |
| [Repositories/ChatTimeline.swift](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift) | [ChatStorage/ChatTimeline.swift](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift) | 投影 | 分页锚点与快照 | [ChatTimelineTests](../Demo/DemoTests/ChatTimelineTests.swift) |
| [Storage/ChatWallpaperStore.swift](../Packages/ChatKit/Sources/ChatStorage/ChatWallpaperStore.swift) | [ChatStorage/ChatWallpaperStore.swift](../Packages/ChatKit/Sources/ChatStorage/ChatWallpaperStore.swift) | 边界 | 在途壁纸及引用保护 | [ChatRecoveryTests](../Packages/ChatKit/Tests/MigrationTests/ChatRecoveryTests.swift) |
| [Transport/IMMediaFingerprint.swift](../Packages/ChatKit/Sources/ChatStorage/IMMediaFingerprint.swift) | [ChatStorage/IMMediaFingerprint.swift](../Packages/ChatKit/Sources/ChatStorage/IMMediaFingerprint.swift) | 边界 | 传输资源指纹 | [ChatRemoteMediaTests](../Packages/ChatKit/Tests/MigrationTests/ChatRemoteMediaTests.swift) |

## 最小公开接口

| 入口 | 宿主责任 | 客户端保证 |
|---|---|---|
| `LocalChatMock.backend(autoReply:)` | 按场景选择是否自动回复 | 唯一公开的本机后台工厂。外部不能取得目录或构造本机媒体提供者 |
| `ChatClient.open(account:root:backend:)` | 传入专属本地根和稳定账号。新键采用 NFC，旧键按原字节。登录复用以根、后台范围和账号原字节为准 | 返回当前登录客户端。非法新键拒绝，存量绑定冲突停止，已占用目录拒绝第二个持有者 |
| `messages(in:limit:)` | 每个窗口持有自己的观察，离开时取消。会话必须是对方的稳定标识 | `ChatMessages` 提供 1 至 10,000 条内的有界完整页面，默认 50。每个迭代器独立，停服后不交付旧帧 |
| `send(text:to:)` | 禁止以发送回调追加第二条消息。结果未知先核对，再决定后续操作 | 返回完成本地事务的 message_id。它与消息快照 ID 一致。确认、送达和已读分开推进 |
| `close()` | 先撤销页面观察、交付已受理的保存任务，账号退出等待关闭。单个窗口离开不关闭共享客户端 | 拒绝新工作，等已登记文本写入，停服务、索引与主库，最后释放目录锁。并发关闭共享完成时点 |

`ChatClientError` 区分 `invalidInput`、`accountInUse`、`closed`、`storage` 和 `backendUnavailable`。非法输入由宿主修正，目录冲突不得删库或自动选取其他账号。客户端已关闭时优先返回 `closed`。保留独立的取消语义。对端传入的异常内容仍走服务和恢复逻辑。宿主不根据任意后台错误直接重发。

**产品选择验证。** 在仓库外临时工程删除 App 和无宿主测试的 ChatCore 产品引用、链接项及显式 import，只选 ChatRuntime 和 ChatMock。两个目标均成功链接，无宿主接口测试 2 项通过。ChatCore 仍是传递依赖。单独导入 ChatRuntime 并尝试 `backend: .init()` 被拒绝。另一个包外模块直接构造 ChatBackend 和访问 IMProvider、ChatDatabase、ChatService、MockIMProvider 均被拒绝。保留三个候选产品，宿主的最小接入组合可选两个。未添加外部后台构造器、公开存储目标或任何测试开关。

## Demo 接入前还需定义的能力

以下为 H3 的接口设计约束。I 阶段已提供本机模拟端所需的公开能力。逐文件调用关系见[十个宿主文件](ChatPackageMigrationPlan.md#h3-确定源码归属和接入合同)。

| 宿主交给客户端的内容 | 客户端交付及不变量 | 仍归宿主 |
|---|---|---|
| 账号键、初始化联系人值、示例数据批次 | 一次性引导结果和当前登录令牌。已删除会话不因引导重现 | 登录意图、初始数据选择、语言、Scene 生命周期、旧登录回调丢弃 |
| 会话范围、分页方向、消息锚点、预期删除代次 | 有序目录与时间线、前后游标、修订或失效结果。旧会话请求不能修改新会话 | 列表选中、原生返回、滚动与键盘联动、搜索跳转及阅读位置 |
| 稳定消息 ID、操作及期望代次 | 重试、已读、删除及清空的确定结果。摘要和未读与主库同事务对应 | 菜单与破坏性确认、失败提示和显式重试 |
| 草稿值、预期修订、附件批次和末条请求 ID | 返回新修订或冲突。成功才消费对应草稿。仅回收本次操作失去最后引用的资源 | 输入法、编辑顺序、权限、语音互斥、Sheet、附件预览及焦点恢复 |
| 查询条件和资源标识 | 分页搜索结果、可定位的消息标识或已失效结果。派生索引失败不改主库 | 搜索界面、定位后的高亮、壁纸和媒体呈现 |

**测试归属。** 包内测试掌握数据库样本、故障替身和队列断言。独立工程只使用公开产品。现有 Demo 的场景与界面测试继续留在宿主。原有 27 份内部类型引用测试和 25 份直接导入 GRDB 的测试存在重叠，正式切换前按断言归属划分，禁止通过删除用例或放宽访问控制解决编译问题。

**支持范围与责任。** 候选包采用 Swift 6、tools 6.2、iOS 15 编译目标、GRDB 7.12.0。本轮实测 iOS 27.3 模拟器。未确认最低系统运行和二进制兼容性。聊天维护角色负责接口与数据版本，宿主维护角色负责交互验收，交付角色决定兼容承诺、发布和回退。具体负责人及正式交付需求仍待确认。H4 单一源码演练、H5 旧库回退及 H6 [拆包决策](ChatPackageDecision.md#h6-正式拆包决策)均限试验范围，不以真实第三方 IM 联调为前提。

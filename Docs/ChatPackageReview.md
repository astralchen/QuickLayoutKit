# QuickLayoutKit 聊天模块独立 Swift Package 评估

> 以下为迁移前的阶段记录。P7-L 的正式归属及验证命令见[本地包迁移验收](ChatPackageMigrationAcceptance.md)。旧生成器与补丁可在迁移前提交 `329da28` 中复查。

## P7 复审结论

2026-12-29 · `e60277f` · [逐文件清单](ChatPackageInventory.md) · [拆包实施方案](ChatModularizationPlan.md) · [阶段验收清单](ChatModularizationChecklist.md)

**P7-E12 复核**　[累计验收](ChatModularizationAcceptance.md)确认运行时 36 份源码可排除界面和具体模拟后台独立编译，Demo 内的真实界面仍由宿主负责。当前交付范围未变。保留[独立消费、跨系统和交互风险](ChatModularizationRisks.md)，待有明确复用目标再评估。

**P7-E 复核**　目录和时间线经账号服务取值，界面和视图模型不再直接使用 GRDB 或访问消息仓库。36 份运行时输入按 Demo 的 Swift 6 隔离选项复编通过。新增的资源与窗口适配仍在 Demo 内，宿主保留导航、语言事务、场景、语音房和系统权限。UI 仍有宿主基类、控件与共享音频队列依赖，目前只有一个完整消费方，建议继续留在 Demo。见[宿主边界](ChatModularizationPlan.md#p7-e-宿主与界面边界)与[E 阶段验收](ChatModularizationChecklist.md#p7-e-宿主与界面)。没有验证独立产品或跨目标访问控制。

**P7-D 复核**　以 P7-C 的 29 份存储输入为起点，加入当时的服务文件后，编译器在 `ChatService.commitQueuedSettings` 报告缺少 `QueuedChatSettings`。该类型原在会话目录中定义。迁移后，包含账号环境和登录生命周期的 36 份源码可以排除视图模型、具体模拟端、宿主装配和示例数据独立编译。另以 14 份输入验证模拟端，无客户端主库和服务。详见 [D 阶段验收](ChatModularizationChecklist.md#p7-d-服务与模拟端)。仍待复核 UI 直接观察仓库的边界，未检验跨目标访问控制。

**P7-C 复核**　存储候选集已独立通过编译器检查。[C6 验收](ChatModularizationChecklist.md#c6-独立编译和模拟器验收)记录实际输入和边界。上传进度与事务归 ChatOutbox，页面草稿桥接和示例内容准备归 Environment。以下 A、B 及 G 阶段保留当时结果，历史行号仅适用于原基线。

**P7-B 复核**　[定向验收](ChatModularizationChecklist.md#p7-b-契约与语义值)已解除契约对具体模拟端、草稿片段对编辑器和模拟收发对客户端媒体存储的依赖。下方 A3、A4 保留 `e60277f` 的检查结果和行号。当前 IMProvider.swift 内部顶层声明 18 个，按相同方法，其他聊天源码命中 28 份，DemoTests 命中 21 份。

**P7-A 基线结论**　 发送身份、同步、错误恢复和账号隔离已有明确复用价值。当时仍有核心引用模拟端、存储引用服务和页面等反向依赖。独立示例应先证明只用公共接口就能收发和重开账号。真实第三方 IM 联调不在本轮范围，也不作为拆包前提。

### P7-A3 复用价值

重新核对下方 G1 的 App、视频及聊天入口。Tab、路由和多个 Scene 仍共用一个 Demo 产品。语音房媒体互斥与视频共用音频队列，不能各建一条。仓库内尚未找到另一个产品调用整套聊天能力。示例可检验独立集成成本，不能单凭示例推断产品需求。

| 候选范围 | 直接收益 | 持续成本与选择 |
|---|---|---|
| 保持现有目标，先分清依赖方向 | 现有账号和聊天界面继续工作，先隔离容易反复出错的协议与持久化语义 | 改动可逐项回退，当前采用。通过受限输入类型检查发现反向依赖 |
| 只抽值与 IM 契约 | 让模拟端、业务服务及将来的自建适配器共用身份、事件和错误规则 | 需要管理编码兼容、能力可信度和公开构造。优先验证，单独交付仍不能完成离线发送 |
| 提供带自有存储的客户端和可选模拟端 | 外部 App 能复用落库、断线补拉、回执与失败恢复，收益最高 | 需要独立处理账号关闭、迁移、媒体占用和事件订阅。作为首个可运行示例目标 |
| 整套 UI 与数据一并发布 | 同交互产品可以减少界面开发 | 牵涉平台、导航、媒体会话、资源和本地化。先保留 Demo UI，只有明确需要整套界面才评估可选 UI 产品 |

按 `IMProvider.swift` 顶层协议、枚举和结构体的 17 个名称，去掉 `//` 行注释后按单词匹配。除定义文件外命中 27 个聊天文件和 20 个 DemoTests 文件，P3-G 当时记录 23 和 18。命中数只用于估计复核范围。当前源文件在同一模块中共享内部声明，直接将这些声明全部改成 `public` 会固定额外的维护成本。

### P7-A4 隔离检查与依赖方向

沿用下方 [G2 命令](#实测文件边界)，模块名 `ChatBoundaryAudit`，Swift 6.4.4 的 Swift 6 模式，arm64 iOS 15 模拟器 SDK 目标，沿用已构建的 GRDB 和 GRDBSQLite 搜索路径。对原文件做六组类型检查，未加替身。下表中“五值”均为 Models 下的 MessageText、Message、Attachment、AudioAttachment、MediaAttachment。

| 输入组 | 退出码 | 直接证据与处理 |
|---|---:|---|
| 五值 | 0 | 可以共同类型检查。仅暴露跨边界的语义值，附件文件定位仍留在内部 |
| Database/*.swift 两文件 | 0 | 在已有 GRDB 模块下可独立检查建库层。事务、迁移和多窗口运行仍需另验 |
| MessageText + IMProvider | 1 | [IMProvider 第 94 行](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) 判断具体 MockIMProvider。将本机媒体授权移交可信装配入口 |
| 五值 + ChatDraftSnapshot + ComposerModel | 1 | [ComposerModel 第 73 行](../Demo/Demo/Features/Chat/Models/ComposerModel.swift#L73) 的编辑器插入需要控制器中的 DocumentDraft。单独提取 DraftSegment，编辑器留在 UI |
| 五值 + IMProvider + MockIMProvider | 1 | [MockIMProvider 第 231 行](../Packages/ChatKit/Sources/ChatMock/MockIMProvider.swift) 依赖 ChatMediaStorage。只下沉无文件访问的编码与校验 |
| 五值 + IMProvider + Services/*.swift | 1 | [ChatMediaDownload](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaDownload.swift) 缺 ChatMediaStorage，[ChatService](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) 缺 ChatMessageRepository。保留服务对存储的正向依赖，反向引用见下表 |

后四组有意限制输入，记录首批缺失符号。它们确认了文件不能照目录直接迁走，未对完整 Demo 构建作出判定。服务层后续应带声明的存储依赖验证，无需追求四组原命令全部通过。

| 现存的跨层引用 | 若直接分目标会发生什么 | 先行处置 |
|---|---|---|
| [ChatOutbox](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift) 扩展 ChatUploadProgress，ChatMessageRepository 依赖服务文件内的 validRemoteID | 仓库和服务互相需要 | 数据进度值与持久化扩展同层，纯标识校验下沉。拆开 ChatMediaDownload 的两个扩展 |
| [ChatDraftRepository](../Packages/ChatKit/Sources/ChatStorage/ChatDraftRepository.swift) 中 DatabaseDraftStore 持有环境，ChatDraftFiles 需要主线程草稿协议 | 数据层牵入账号装配和编辑器 | 环境桥接上移，存储只收草稿值、修订号与文件引用 |
| [ConversationDirectory](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift#L76) 定义 QueuedChatSettings，服务接收该值并带入 ChatContact | 服务要求编译视图模型和示例联系人 | 存储命令改用会话 ID、变更集和删除代次，宿主保留排队顺序与联系人映射 |
| ChatTimelineBinding、ConversationDirectory 直接观察 GRDB 和仓库 | UI 需要读连接及内部行类型 | 将观察放在存储侧，服务输出可取消、可报错的快照，保留锚点和删除代次 |
| ChatEnvironment 负责建库、预填联系人、创建模拟端，ChatSampleImport 读取示例数据 | 通用客户端启动也依赖 Demo 的联系人和资源 | 先分离空库启动与一次性示例导入。保留现有 Demo 默认数据与启动顺序 |
| ChatPreferences 用颜色、主包和本地化，MockVoiceReply 使用音频控制器与语音配置 | 数据和模拟端反向要求 UI | 拆出持久化值，渲染和可选语音回复由宿主提供，详见下方 G4 |

## P3-G 历史评估

下文保留当时的输入、验证及判断。当前执行范围和决策以本页 P7 复审及新方案为准。

2026-12-21，基线 `codex/chat-database-im` 的 `4d4af0d`。本轮审查拆分的收益、边界与成本，保持 Demo 目标、v5 数据库、默认模拟后台和三个依赖锁不变。[逐阶段验收记录](ChatDatabaseAndIMImplementation.md#p3-g--依赖关系与复用价值审查)与[逐文件清单](ChatPackageInventory.md)配套使用。

**结论**　当前保留 Demo 内的聊天模块，暂不拆分独立 Swift Package。仓库内没有第二个使用整套聊天能力的产品。可先复用发送、同步和错误处理的约定，待出现独立调用方时再评审最小公共接口。

[文件与调用方](#g1-文件归属与实际调用方) · [数据库](#g2-数据库模型和存储) · [IM 接口](#g3-im-协议适配器和业务服务) · [平台与资源](#g4-ui平台与宿主资源) · [方案比较](#g5-三种方案比较) · [决策与复审条件](#g6-决策与复审条件)

## G1 文件归属与实际调用方

### 构建边界

- [根清单](../Package.swift) 使用 Swift tools 6.3，平台 iOS 15，唯一对外产品是 QuickLayoutKit。三个库目标的路径都在 `Sources/QuickLayoutKit` 下，聊天文件不在其中。根包直接声明 QuickLayout，UIKit 目标有自己的 Resources。
- [Demo 工程](../Demo/Demo.xcodeproj/project.pbxproj) 的 App 目标使用 Swift 6、默认 nonisolated、最低 iOS 15，两个测试目标最低 iOS 17。F6 的 arm64 模拟器 Demo.SwiftFileList 共 400 行，聊天目录占 163 份 Swift 源文件、12 个一级子目录，另有 1 份 README。源码集中在 Views 51、Support 41、Controllers 18，合计 110 份，Support 内也有非视图工作。
- [清单](ChatPackageInventory.md)按文件去重得到 26 个导入模块名。96 份导入 UIKit，50 份 QuickLayoutKit，46 份 QuickLayout，31 份 AppLocalization，18 份 GRDB，3 份 ListKit。各列有重叠，含条件编译。两个 GRDB 限定导入计入统计。TextAttachment.swift 在 DEBUG 段重复的三个模块各算一次。

### 外部调用及同模块依赖

| 方向 | 可核对的调用点 | 复用判断 |
|---|---|---|
| App → 聊天 | [AppTabBarController](../Demo/Demo/App/AppTabBarController.swift)、[MainRouter](../Demo/Demo/Features/Main/MainRouter.swift) 构建 ChatSplitViewController，[SceneDelegate](../Demo/Demo/App/SceneDelegate.swift) 取 ChatSection | 同一产品的多个入口和窗口，共享一个宿主 |
| 启动 → 聊天 | [AppDelegate](../Demo/Demo/App/AppDelegate.swift) 与 SceneDelegate 写入或读取 ChatLaunchBenchmark | 模拟器压测入口，仍归宿主 |
| 视频 → 聊天目录中的工具 | [VideoDetailViewController](../Demo/Demo/Features/Video/Controllers/VideoDetailViewController.swift) 与 [AudioPreparation](../Demo/Demo/Features/Chat/Support/AudioPreparation.swift) 使用 [AudioSessionOperationQueue.shared](../Demo/Demo/Features/Chat/Support/AudioSessionOperationQueue.swift) | 已有复用价值的是同一条音频串行队列。保留单实例，避免视频依赖整个聊天产品或复制队列 |
| 聊天 → 宿主 | [ChatSplitViewController](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) 使用宿主导航类型，[ChatViewController](../Demo/Demo/Features/Chat/Controllers/ChatViewController.swift) 持有 RoomFloatingWindowCoordinator.MediaActivity | 直接移动目录会留下反向依赖，需把导航和媒体互斥协调交给宿主 |
| 聊天 → 通用辅助 | Localization、LocalizedButton、Localizer、LocalizedQuickLayoutHostingController、CollectionReadingAnchor、OperationScope、LatestTask | 同一 target 内无需显式 import，清单上的框架数低估实际耦合 |

在仓库内按类型声明与跨目录引用交叉检索，逐项复核上述入口。未找到第二个生产 App 使用聊天账号库、ChatService 或 IMProvider 的证据。VoiceRoom 的公屏有自己的展示模型，键盘示例复用了文案键，测试宿主以 `@testable import Demo` 验证行为。这些都不能证明已有第二个聊天产品。仓库外的潜在调用方未做假设。

### 依赖版本

[工作区锁](../QuickLayoutKit.xcworkspace/xcshareddata/swiftpm/Package.resolved)与 [Demo 工程锁](../Demo/Demo.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved)的 10 项 pin 一致。聊天直接使用 GRDB 7.12.0、ListKit `888d0ad`、AppLocalization `f5a7ea3`、QuickLayout `77e1165` 及本仓库 QuickLayoutKit。工程还链接其他功能的产品，不能据此把 StickyPagerKit、VAPView 或 SVGAView 算作聊天的直接依赖。

[独立根包锁](../Package.resolved)只有 QuickLayout `150570f` 与 SwiftSyntax 602.0.0。两个解析上下文的 QuickLayout 提交不同。若将来独立交付，需分别验证独立解析和宿主解析，声明实际导入的产品，并核对重复模块与版本约束。此次不对齐锁文件，不将 Demo 依赖加入根包。

**复核方法**　以 `git ls-files Demo/Demo/Features/Chat` 为基线，与目录递归查找的 Swift 文件及本次 Debug 编译清单中该路径前缀的行做集合比较。按文件提取导入模块并去重。再从聊天和宿主两侧检索类型名、扩展和资源路径。文本检索无法证明运行时调用频率或所有隐式依赖，只有实际编译及集成能证明新目标可用。

## G2 数据库、模型和存储

[ChatDatabase](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift) 按账号计算目录、启用外键并持有 GRDB DatabasePool。空库在事务内建表、写入账号并设为 v5。重开核对版本、关键表、字段及账号。未知版本或错误归属不能静默删库。[ChatSchema](../Packages/ChatKit/Sources/ChatStorage/ChatSchema.swift) 的 main 定义 42 张业务表，search 定义 FTS5 虚表，files 定义文件索引表，后两者属于派生库。表数量不代表已有同等数量的业务功能。

### 实测文件边界

使用当前 F6 的 GRDB 模块、iOS 模拟器 SDK、Swift 6 和 arm64 iOS 15 目标，对原始源文件执行 `swiftc -typecheck -parse-as-library`。未复制或改写 Swift 代码，未创建目标。以下负例故意省略其他目录，用于定位必需依赖。表中列出最先核对的阻塞点，不代表全部错误。

| 单独输入 | 结果 | 对拆分的意义 |
|---|---|---|
| Database 两文件 | 通过 | 首轮漏掉 GRDBSQLite 模块搜索路径，按现有依赖补齐后通过。候选层能开库，但仍绑定当前业务表和 GRDB |
| Models 下 Attachment、AudioAttachment、MediaAttachment、Message、MessageText 五文件 | 通过 | 消息及附件值类型有较好的独立性。仍要区分本地化键、文件 URL 与远端资源标识 |
| 上述五文件加 ChatDraftSnapshot | 缺 DraftSegment | 再加入 ComposerModel 后缺 DocumentDraft，定义在 [DocumentController](../Demo/Demo/Features/Chat/Controllers/DocumentController.swift)。草稿不能直接随消息模型移动 |
| Models 全部 16 文件 | 缺 Localization 等 | [ChatPreferences](../Packages/ChatKit/Sources/ChatCore/ChatPreferences.swift) 混合可存储枚举、UIKit 颜色、宿主本地化和 Bundle.main 壁纸 |
| Database 两文件加 ChatMessageRepository | 缺 IMBody、IMSendRequest、IMEnvelope 等 | 仓库承担收发身份与落库，未定义独立于 IM 的持久化输入 |
| Database、Repositories、Storage、Models 四目录共 31 文件 | 缺 IMBody、IMFailure 等 | 仅移动数据目录无法闭合依赖，媒体编码及会话写入依赖传输模型 |

复核命令模板如下。DD 指向已构建 Demo 的 DerivedData，最后两个参数是数据库正例，用表中对应源文件集合可以复核其他边界。

```sh
chat=Demo/Demo/Features/Chat
xcrun swiftc -typecheck -parse-as-library -swift-version 6 \
  -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target arm64-apple-ios15.0-simulator -module-name ChatAudit \
  -I "$DD/Build/Products/Debug-iphonesimulator" \
  -I "$DD/Build/Intermediates.noindex/GeneratedModuleMaps-iphonesimulator" \
  -I "$DD/SourcePackages/checkouts/GRDB.swift/Sources/GRDBSQLite" \
  "$chat"/Database/*.swift
```

### 持久化约束

- [ChatDraftRepository](../Packages/ChatKit/Sources/ChatStorage/ChatDraftRepository.swift) 同文件还有 iOS 26 的 DatabaseDraftStore，并依赖 Support 中的 ChatDraftFiles、ChatDraftStoring 等。若抽出快照，应先让快照只依赖可编码的文字、标识、附件元数据，编辑器和预览状态由宿主转换。
- [ChatSampleImport](../Packages/ChatKit/Sources/ChatStorage/ChatSampleImport.swift) 读取 ViewModels 中的 ChatContact 并调用页面附件仓库和样例历史。示例填充应由宿主装配，避免数据库层回调页面。
- 消息、附件关系、任务与检查点需要同一事务。文件系统不能参加 SQLite 事务，需保留暂存、失败撤销、共享引用与草稿保护、启动回收和重新打开的顺序。主库和文件路径不能随模块名改变。迁移应验证旧账号、错误账号、未完成任务、已删除消息和索引重建，见[维护指南](ChatDatabaseGuide.md)。
- 可复用的候选是值类型与受控的存储接口。独立暴露连接池、GRDB Row、SQL 表或整套 v5 迁移会把实现细节变成调用方必须跟随的兼容承诺。

## G3 IM 协议、适配器和业务服务

### 可复用契约与反向依赖

| 层次 | 现有调用和证据 | 分离前需要处理 |
|---|---|---|
| 传输语义 | [IMProvider.swift](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) 声明消息体、请求、确认、事件、错误、能力位、增量及可选协议。富文本使用 MessageText | 先确定稳定的身份、编码版本与事件顺序。不要让厂商类型、凭证、GRDB 行或本机路径成为公开消息字段 |
| 能力判断 | 仅把 IMProvider.swift、Models/MessageText.swift 送入 G2 类型检查，因 `self is MockIMProvider` 缺具体类型失败。加 MockIMProvider 后缺 Attachment、ChatMediaStorage；Transport 八文件加 MessageText 仍缺二者 | 如需提取，把仅允许内置模拟端读取本机资源的判定留在宿主装配处。不能删除校验或让任意外部实现自行声明 `localMedia` |
| 模拟实现 | 内置与独立模拟端用 GRDB 和附件载荷。[MockVoiceReply](../Demo/Demo/Features/Chat/Transport/MockVoiceReply.swift) 使用 AudioController、SpeechConfiguration 及宿主本地化。第三方和自建模拟适配器共用 MockIMAdapter 与独立模拟库 | 作为适配器契约用例和 Demo 资源保留，不能以四种模拟配置推断四个独立业务方 |
| 账号和同步 | [ChatService](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) 具体持有 ChatMessageRepository 与 ChatSearchIndex，控制登录周期、重连、同步、回执和发件队列。仅 Services 四文件加 IMProvider、MessageText 会缺 ChatMediaStorage、ChatMessageRepository | 先确定事务拥有方、停止时的回调失效规则及异步取消语义，不能在多个目标里分别重放发件任务 |
| 跨目录扩展 | [ChatOutbox](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift) 扩展服务目录声明的 ChatUploadProgress，[ChatMediaDownload](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaDownload.swift) 同时扩展 ChatMediaStorage 和 ChatService，仓库还使用其中的 validRemoteID | 上传状态和写事务应同属持久化边界。校验可下沉为纯函数，组装与下载留给服务，避免让仓库及服务相互依赖 |

**复用排序**　第一候选为收发身份、请求与确认、增量页和错误语义，以及能独立工作的消息值类型。第二候选为重新定义持久化输入后的 SQLite 层。当前只观察到一条完整业务调用链，账号装配、自动回复、预置历史及演示故障开关保留在宿主。实现真实 IM 时优先复用[接入契约](ChatIMIntegrationGuide.md#p3-f-适配器接入与续期)，分别验证受限 SDK 的未知结果核对和自建服务幂等查询。

## G4 UI、平台与宿主资源

### 入口与交互

- [Tab 入口](../Demo/Demo/App/AppTabBarController.swift)和[示例路由](../Demo/Demo/Features/Main/MainRouter.swift)对聊天分栏使用 iOS 26 可用性判断。Demo 最低 iOS 15，不能据此承诺聊天界面支持 iOS 15，也无需把根库的系统要求提高到 26。
- [ChatSection](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) 依赖宿主的 NavigationSection、AppNavigationController 和占位页。窗口各自管理选中会话、折叠状态和编辑器，账号环境在窗口间共享。未来若移动 UI，宿主应继续负责场景生命周期、导航和弹窗归属，验证收起侧栏、返回、未读标记和切换账号。
- QuickLayoutKit 与 QuickLayout 负责布局。ListKit 用于 ConversationListController、ConversationView 和 AttachmentPreviewController。SwiftUI 出现在 ChatArtworkGallery、QuickLookPreviewController 和 ChatBackgroundController。按 Demo 锁定检出的清单，GRDB 最低 iOS 13，QuickLayout、ListKit 和 AppLocalization 最低 iOS 15。将 UI 与协议一起交付，会让仅处理消息的调用方也承担界面依赖。
- 录音、消息播放通过 [MediaActivity](../Demo/Demo/Features/VoiceRoom/Controllers/RoomFloatingWindowCoordinator.swift) 协调语音房。即使视图可编译，移除协调也可能导致并发播放。需要保留宿主的音频队列、权限注入、打断、退后台和释放顺序。

### 资源归属与核验

以 Git 跟踪的文件逐个对照 F6 模拟器 Demo.app 同一相对路径，比较文件内容。大小为未压缩文件字节之和，不能作为拆分后的下载体积估算。

| 宿主资源 | 文件一致 | 字节 | 使用位置和边界 |
|---|---:|---:|---|
| ChatWallpapers.bundle | 18/18 | 4,691,390 | [ChatPreferences](../Packages/ChatKit/Sources/ChatCore/ChatPreferences.swift) 从 Bundle.main 取原图和 Thumbnails。用户自选原图仍归账号文件目录 |
| AttachmentPreviewResources.bundle | 40/40 | 113,903,960 | [SampleChatHistory](../Demo/Demo/Features/Chat/Support/SampleChatHistory.swift) 支持资源目录注入，AttachmentSavePreviewFixtures 和 MediaConcurrencyBenchmark 也从 Bundle.main 取样例。演示和测试素材留在 Demo |

[本地化目录](../Demo/Demo/Localizable.xcstrings) 中有 137 个 `imessage.` 前缀键，含共享键，不能按前缀整体搬迁。编译产物 Info.plist 含麦克风、语音识别、相册读取与添加用途说明。权限说明与授权时机归宿主，检查声明不代表测试了真实授权。

若未来有第二个 UI 消费者，先通过资源目录、文案与媒体协调接口接入宿主。只有归包独占的资源才由对应目标声明并通过 Bundle.module 读取。复验默认壁纸与缩略图、缺失资源降级、草稿恢复预览、媒体发送顺序、阿拉伯语大字号菜单以及导航和搜索。不要把样例复制进通用库或替换账号内的持久文件路径。

## G5 三种方案比较

比较原有 Demo 继续提供全部聊天功能的三条路径。以当前仓库能确认的使用方为准，未把假设中的外部项目或新后端算作已获得的收益。

| 评估项 | 维持 Demo 内模块 | 局部提取协议和必要值类型 | 整体独立聊天包 |
|---|---|---|---|
| 当前受益方 | 现有 Demo，共享音频队列可继续服务视频 | 收发、同步共用语义，现阶段仍只有一个宿主 | 没有第二个已确认要复用整套页面和本地库的产品 |
| 依赖与平台 | 保留两种解析上下文及入口可用性 | 目标只依赖 Foundation 等必要系统模块，先移出模拟端具体类型判断与样例内容，再验证最低系统版本 | 需隔开数据库、传输和 iOS 26 UI，明确布局、列表、本地化与 GRDB 产品。若包依赖 QuickLayoutKit，根库不能反向依赖聊天包 |
| 直接改动 | 保留 internal 类型和现有工程 | 定义公开构造、语义、错误模型及编码兼容规则，重接宿主、适配器和测试 | 还要改造导航、场景共享、语音房协调、预览资源、权限、数据库装配和跨目录扩展 |
| 主要回归风险 | 隐式依赖继续增长，可按本清单复核 | 本地文件信任边界、未知发送结果、身份与增量语义改变 | 再增加账号路径变化、重复任务、草稿丢失、资源读取和交互时序变化 |
| 验证与维护 | 现有宿主及 UI 套件 | 增加包内契约、外部调用方编译、旧载荷解码和双端接入回归 | 另需跨版本迁移、宿主 UI 适配、打包资源和多应用发布维护 |
| 采用条件 | 当前采用 | 有明确独立调用方，且双方愿意共同维护同一份契约时复审 | 多个宿主明确共用持久化和整套交互，且能独立维护和发布时复审 |

### 迁移影响估算依据

[IMProvider.swift](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) 有 17 个顶层协议、结构体或枚举，当前均为模块内部声明。去掉行注释后按完整标识符匹配，另有 23 份聊天 Swift 源文件、18 份 DemoTests 文件命中这些名称。按[宿主清单脚本](../Scripts/test-chat-regression.py)的文件名前缀筛选，61 份候选文件里 60 份用 `@testable import Demo`，含独立场景与性能专项。两组测试文件有交集。这是需要复核的范围，不能直接推算要修改的文件数。

### 验证决策的依据

若未来拆分，先固定现有路径、身份与恢复行为。用 [ChatDatabaseUITests](../Demo/DemoUITests/ChatDatabaseUITests.swift) 的随机账号分别检查 A → B → A 切换、文本重启持久化、中断发送只恢复一次、遗漏回复只补回一次及已读状态。再用 G4 的界面组核对显示、编辑和导航。当前验证的是 Demo 基线，候选包没有创建或运行。

## G6 决策与复审条件

**保留 Demo 内模块。** 现有跨功能复用点只需同一条音频队列，已有的协议和契约测试足以继续在宿主中适配后台。暂时没有独立业务方分担版本维护成本。整包移动还会带出页面、资源和反向依赖，局部移动也需要先解决模拟端的本机资源权限判定。

### 最小公共接口候选

下表用于将来评审。当前没有导出新符号或引入新产品。

| 责任 | 建议纳入讨论 | 兼容要求 |
|---|---|---|
| 值与身份 | IMBody、IMSendRequest、IMEnvelope、IMBatch、MessageText 及必要的 Run 和 Style | 只开放必要的只读字段和显式构造。约定时间单位、身份范围、空游标、富文本标志和未知载荷版本。宿主负责解释本地化键 |
| 传输 | IMProvider、IMEvent、IMCapabilities、IMFailure、IMSyncFailure | 固定 Sendable、单账号单事件消费者、断线及流结束后的重订阅和取消语义。明确拒绝、结果未知与游标过期的不同恢复方式 |
| 可选能力 | IMAccountBinding、IMAuthentication、IMHistoryTransport、IMReceiptTransport、IMReceiptHistoryTransport、IMMediaTransport 及回执值 | 只按实际能力接入。绑定稳定账号与存储范围，凭证由适配器管理。媒体传输只能操作指定的本地源或目的文件，远端载荷不能指定本地路径 |
| 保持内部 | ChatEnvironment、ChatAccountSession、ChatService、GRDB 实现、账号路径、模拟后台、调试开关与 UIKit 页面 | 宿主装配依赖、控制账号切换和窗口生命周期。真实 SDK 在适配器内转换。后续确有持久化复用需求时，另审事务接口 |

### 迁移和长期维护

以下是相对工作量判断，依据为 G2、G3 的类型检查及 G4、G5 的调用范围。尚未实施迁移，没有实测工期或包体收益。

1. **保留现状，增量成本低。** 沿用 Demo 构建与现有回归。新增宿主依赖、修改能力或引入新调用方时复核清单和接入指南，不新增独立版本与发布流程。
2. **仅提取契约，成本中等。** 先用两个消费方的调用示例确定最小 API，再把具体模拟端的信任判断留在宿主。将可复用契约测试与 Demo 集成测试分开，分别验证独立解析和宿主编译。每次发布维护语义化版本、公开接口变更记录、旧载荷解码样本及各消费方适配器验证。
3. **整体独立，成本高。** 在上述工作之上，另行分离账号存储和服务，消除双向引用，最后再处理 UI 和宿主资源。每次发布增加数据库前后版本、账号文件引用、平台和权限矩阵、双栏多窗口及宿主集成验收。需要明确维护人与发布节奏。

**何时重开**　第二个有独立交付需求的产品提供实际调用示例与目标平台，或真实接入方明确需要独立发布的契约时，先复审最小接口。新增一种后台实现本身不足以启动拆分。若只有音频队列复用需求，可单独评估其宿主归属。

**回退条件**　未来试验应固定包版本及依赖锁，在隔离账号上对照本轮清单。若出现重复发送、跨账号可见、旧载荷无法读取、资源丢失或交互差异，停止切换，恢复宿主原装配和依赖。试验不改变 v5 格式和账号路径。若另需升级格式，应先独立验证备份恢复和回退兼容性。

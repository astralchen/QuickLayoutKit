# QuickLayoutKit 聊天模块拆包实施方案

2026-12-30 · P7-P6 · `codex/chat-standalone-trial` · 试验基线 `f41b217`

[阶段验收清单](ChatModularizationChecklist.md) · [实施总记录](ChatDatabaseAndIMImplementation.md#p7-a-拆包准备) · [依赖清单](ChatPackageInventory.md) · [复用评估与隔离检查](ChatPackageReview.md#p7-复审结论)

## P7-P 账号恢复和关闭契约

[复验报告](ChatPackageMigrationAcceptance.md#p7-p-修复与第二次审查) · [阶段清单](ChatModularizationChecklist.md#p7-p-修复与复审) · [风险清单](ChatPackageRisks.md)

- 已有账号的规范标记或 Media 目录存在时，主库缺失或版本为 0 都停止打开。不得在异常现场重新引导、同步或回收文件。
- 设置、壁纸与删除的持久化按窗口和会话排序，关闭等待这些操作。宿主完成通知独立保序，允许从通知内关闭。等待返回的任务可确认该次通知已执行完毕。
- 普通断线保留日志与重连能力。仅本地工厂创建的后台由会话在最终关库时释放。新增钩子限包内，宿主接入和公开 API 不变。
- 继续使用自有数据库及模拟端。L-W1 仍需跟踪，L-W2 和真实目录回退仍受既有验证范围限制。本轮不发布、不合并。

## P7-O 合并条件

[PR #7](https://github.com/astralchen/QuickLayoutKit/pull/7) 已创建。[首次正式审查](ChatPackageMigrationAcceptance.md#p7-o-首次正式审查)在隔离副本复现异常空库重建导致草稿媒体丢失、设置回调关闭时循环等待，并观察到模拟库连接未释放。当时要求先按[首次审查清单](ChatModularizationChecklist.md#p7-o-首次正式审查)修复并复验，再进行第二次审查。暂缓合并。

## P7-M 迁移后的验证边界

[迁移后复核](ChatPackageMigrationAcceptance.md#p7-m-迁移后复核) · [阶段清单](ChatModularizationChecklist.md#p7-m-迁移后复核) · [风险清单](ChatPackageRisks.md)

普通宿主只依赖三个产品。测试导入只留给测试目标。后续调整聊天产品、工具链或故障夹具时，先用默认 Release 构建两个宿主，再对照 Debug 验证 SPI、测试导入和应用二进制。性能脚本会开启测试能力，不能用其输出判断常规 Release 的接口可见性。

旧库重开检查应先停止观察、关闭原池，再用新连接回读。覆盖共享引用时，在重开后的实例中依次核对删除单条与删除全部后的文件状态。媒体诊断须区分控制台提示、结果包警告和可见故障。

## P7-L 正式实现

[验收与回退](ChatPackageMigrationAcceptance.md) · [阶段清单](ChatModularizationChecklist.md#p7-l-正式迁移) · [剩余风险](ChatPackageRisks.md)

正式源码归属为 `Packages/ChatKit/Sources`，Demo 与独立示例共享一套实现。根 QuickLayoutKit 产品不引入聊天。宿主装配 ChatSession 与 LocalChatMock，媒体展示、UIKit 控件、权限和窗口生命周期留在应用。普通应用不导入数据库模块。只有 Debug 模拟器的故障夹具使用受限的测试接口。

后续功能修复直接改所属模块。新增测试优先按包内语义、存储与宿主交互分配，涉及旧数据时保留旧版本读取证据。历史章节描述各阶段的决策，不能再使用迁移前生成器覆盖现有工程。

## P7-K 迁移前基线与范围

[版本决策](ChatPackageMigrationDecision.md) · [阶段清单](ChatModularizationChecklist.md#p7-k-版本整理与决策) · [执行与回退清单](ChatPackageMigrationPlan.md#k5-正式迁移验收和异常回退)

原件基线 `f41b217`，候选和演练版本 `ac5519b`。暂由 Demo 独立维护现有功能。正式迁移经授权后，允许将无界面实现归入 Packages/ChatKit，保留 Examples/ChatStandalone 供普通消费者验证。原项目继续拥有界面、媒体展示、资源、权限及生命周期装配。Experiments/ChatMigrationRehearsal 只做对照，构建不得依赖生成器或补丁。

正式工程要把测试目标和资源的归属写入工程或包清单，检查直接与传递依赖。应用仅消费三个公开产品，默认构建不能启用故障条件。不得以新增公开存储产品解决测试可见性。

## P7-J 测试归属与兼容策略

[迁移前验收](ChatPackagePreflight.md) · [测试和接口合同](ChatPackageTestOwnership.md) · [切换顺序](ChatPackageMigrationPlan.md#j6-正式切换前的执行顺序) · [剩余风险](ChatPackageRisks.md)

独立包承担存储、账号服务、模拟协议和数据一致性测试。依赖 UIKit、应用资源或真实窗口的混合用例留在宿主。隔离工程恢复原有 Demo 方案，编译 DemoTests 和 DemoUITests。应用仅依赖普通产品，测试夹具和可控替身不能作为发布产品。原 181 份单测文件均有唯一归属。

正式工程保留现状。默认包不带演练条件，模拟端故障由隔离宿主逐个登录指定。临时生成器仅用于固定基线验证，正式切换需要把已核对的成员、资源和测试配置落实为工程配置。真实第三方 IM 不属于当前交付范围。

## P7-I 普通宿主接入结论

[隔离验收报告](ChatPackageHostAcceptance.md) · [接入合同](ChatPackageOwnership.md#i-阶段宿主接入) · [验收清单](ChatModularizationChecklist.md#p7-i-普通宿主接入)

先以旧库回退样本定位 H-W1，再用 ChatSession 和 ChatDraftEditor 承接多窗口应用。ChatClient 继续服务文本示例。宿主提供账号、资源与场景回调，维护阅读位置、键盘与预览交互。包管理目录、数据库、订阅、已接收的写入及本机模拟队列。禁止宿主通过测试导入或手工指定 Swift 包身份接触内部实现。

普通应用已独立接入，原内部 DemoTests 尚未整体划分。保留 [H 阶段](ChatPackageRehearsal.md)作为历史对照。下一阶段优先清点内部测试及产品接口，不在本阶段替换原件。

## P7-H4 至 H6 迁移演练结论

[迁移演练报告](ChatPackageRehearsal.md) · [正式拆包决策](ChatPackageDecision.md#h6-正式拆包决策) · [剩余风险](ChatPackageRisks.md)

两个宿主的编译输入已证明可单独归属。旧库同路径回退和异常拒绝的合成样本通过。H4 的完整 Demo 需要诊断专用的包身份，正式拆包暂缓。后续先在普通宿主验证账号及观察接口，逐步消除内部类型依赖。继续使用自有 SQLite 和本机模拟后台。

## P7-H 候选接口与宿主合同

[源码归属与宿主合同](ChatPackageOwnership.md) · [验证与下一步](ChatPackageMigrationPlan.md#h1-至-h3-实测记录) · [风险清单](ChatPackageRisks.md)

H1、H2 在候选包修复账号分散和非法收件人分类。新账号仅接受 NFC，原绑定按字节重开，未知或冲突绑定停止。旧账号根目录预检仅在专属沙盒运行。宿主须传入对方会话标识，发送和观察遵循相同校验。

H3 已验证最小消费组合 ChatRuntime 和 ChatMock，ChatCore 保持传递依赖及现有产品声明。存储目标继续内部使用。包内回归增加了 ChatStorage、ChatMock 和 GRDB 测试依赖，运行目标关系不变。完整 Demo 页面和交互仍由宿主维护。下面的 A 至 G 记录保留当时的决策。

## P7-G 拆包边界与源码归属

[正式拆包决策](ChatPackageDecision.md) · [剩余风险](ChatPackageRisks.md) · [分阶段迁移方案](ChatPackageMigrationPlan.md)

**暂缓正式拆包。** 当前主线的聊天源码仍是唯一生产来源，F 试验副本仅用于验证。若后续批准切换，包接管已迁移文件，Demo 在同一次改动中移除原编译成员并改用公开能力。保留宿主装配、导航、输入面板、权限与资源。禁止同时打开同一产品库或长期维护两份实现。

| 范围 | 当前判断 | 切换前需要的证据 |
|---|---|---|
| 契约与客户端 | 保留六个公开顶层类型作为候选。ChatCore 的独立产品价值待验证 | 账号标识一致、收件人校验、真实外部工程的产品组合及宿主能力映射 |
| 存储与模拟端 | 存储不独立导出，客户端当前仍直接依赖 GRDB，包外只可通过本机工厂获得后台 | 原版与候选版交替读写同一份隔离样本，证明可回退。恢复跨进程故障时点且不扩大媒体权限 |
| 独立示例与现有 UI | 示例只承担文本消费，现有 Demo 继续负责完整交互 | 正式接入前补齐多场景、锚点分页、草稿修订、媒体批次、接入方资源和错误提示策略 |

以下保留 A 至 F 的设计记录。若与实际试验范围不同，以本节和 G 决策报告为准。

## P7-F 独立消费边界

[试验方案](ChatStandaloneTrial.md) · [独立工程](../Examples/ChatStandalone/README.md) · [验收报告](ChatStandaloneAcceptance.md) · [风险清单](ChatStandaloneRisks.md)

P7-E22 合并后，在隔离目录落地三个候选产品和内部存储目标。包单独声明 Swift tools 6.2、Swift 6、iOS 15 及 GRDB 7.12.0。根包继续使用原工具版本和原产品。示例只用本地包与原生 UIKit，单场景内串行切换账号，用客户端身份拦截旧结果。两路订阅由无宿主的测试进程验证。账号管理和页面逻辑合在示例的 ChatViewController，未将 Demo 场景协调器或聊天界面纳入包。

## 决策和目标

**先在 Demo 目标内解除反向依赖，保留当前交付方式。** 最有价值的复用场景是让另一个应用用自己的账号目录和我们的数据库完成发送、接收、恢复、切换账号。先用内置模拟后台覆盖该场景。当前只有一个完整产品调用方。P7-B 已解开契约、草稿片段和媒体编码的一组反向依赖。P7-C 已将编辑页桥接移到环境层，存储候选集可以独立编译。P7-D 已分开账号运行时、模拟端和 Demo 装配。P7-E 已将目录与时间线的读取收回账号服务，资源、窗口和系统权限由宿主提供。

P7-A1 至 A4 的依据见[逐文件清单](ChatPackageInventory.md)和[六组原文件检查](ChatPackageReview.md#p7-a4-隔离检查与依赖方向)。A5 设计接口，A6 设计独立示例和判定标准。P7-A 时的设计已由 P7-F 部分验证，完整 UI 仍为提案。[P7-B 验收记录](ChatModularizationChecklist.md#p7-b-契约与语义值)对应现有 Demo 目标内的内部改造，工程、资源、表结构、依赖及聊天入口均保持原状。

- 继续维护自有 SQLite 表结构，通过 GRDB 访问。默认仍由本机模拟端应答。保留可替换后台的能力，不接真实 SDK、申请凭证或安排第三方联调。
- 保留 QuickLayoutKit 根包现有产品、目标和最低平台。本次试验使用仓库内独立的 `Packages/ChatKit/Package.swift`，不让布局库使用方解析或链接聊天库。
- 根包沿用 Swift tools 6.3，试验另行声明。无界面层以 iOS 15 为候选下限，须用完整依赖验证。聊天界面沿用 iOS 26 可用性判断。暂不承诺 macOS 或更低系统的完整聊天 UI。

## 目标与依赖方向

箭头由调用方指向依赖。图中含未来候选关系，P7-F 只落地 Example 及其下游，Demo 没有新增依赖。P7-B 起先在同一 Demo target 内按这些边界整理。独立包试验与正式发布需分别决策。

```mermaid
flowchart TD
    Demo[现有 Demo] --> UI[ChatUIKit 可选]
    Demo --> RT[ChatRuntime]
    Demo --> Mock[ChatMock]
    Example[独立示例] --> RT
    Example --> Mock
    Example --> Core[ChatCore]
    UI --> RT
    UI --> Core
    UI --> Layout[QuickLayoutKit / QuickLayout / ListKit]
    RT --> GRDB
    RT --> DB[ChatStorage 内部]
    RT --> Core
    DB --> Core
    DB --> GRDB
    Mock --> Core
    Mock --> GRDB
```

| 候选目标 | 来源及责任 | 明确排除 |
|---|---|---|
| ChatCore | Models 中的语义值、草稿片段、Transport 中的协议与错误、无 I/O 的载荷编解码和标识校验。以 Foundation 为主 | GRDB、UIKit、具体模拟端、资源包、账号路径和文件打开 |
| ChatStorage | Database、Repositories、Storage 的建库、事务、发件箱、草稿、索引、媒体登记与文件恢复。文件指纹计算留在 I/O 侧 | 视图模型、直接访问联系人枚举、语音生成和网络调度。无独立公开产品 |
| ChatRuntime | Services 及 Environment 的账号启动、队列、同步、重试、关闭和观察适配。`ChatClient` 包装现有内部 `ChatService` actor | 具体模拟端、示例种子、AppDelegate、GRDB 行类型对外传递 |
| ChatMock | Transport 的本机模拟服务、独立 `mock.db`、可选回复和模拟适配器。故障开关只给测试使用 | 客户端主库连接、页面控制器、宿主语音配置及真实 IM SDK |
| ChatUIKit（后评估） | Controllers、Views、Animations、ViewModels 中的界面行为及 Support 中的布局和输入辅助。保留主线程隔离 | Demo 路由、语音房单例、启动参数、账号单例、裸仓库及数据库连接 |
| 宿主 | Environment 的 Scene 协调、示例联系人和历史、导航、权限、语言和资源选择。Support 逐符号归属，音频串行队列由视频和聊天共享 | 直接写 SQL、解释传输游标、独立重发和绕开服务回收文件 |

仅同包协作使用 `package`，模块内保持 `internal` 或更窄。当前 Demo 尚无包边界，继续用现有访问级别。未来若有独立产品，首批只让消费者选择 ChatCore、ChatRuntime、ChatMock。ChatStorage 只做内部 target。ChatUIKit 可延后或留在 Demo，避免无界面接入方被迫解析 UI 依赖。

### P7-C 存储边界

[独立检查与回归](ChatModularizationChecklist.md#c6-独立编译和模拟器验收)以现有 Demo 的真实源码为输入。模块名仅用于临时编译检查。P7-C 当时没有独立目标。P7-F 的 ChatStorage 仍无公开数据库 API。

| 数据流 | 宿主与业务服务负责 | 存储负责 |
|---|---|---|
| 开库及示例 | [ChatEnvironment](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift) 确定账号和根目录，Demo 装配提供联系人 ID 顺序。[ChatSampleHistory](../Demo/Demo/Features/Chat/Environment/ChatSampleHistory.swift) 决定示例内容、时间、未读与预览素材 | [ChatSampleImport](../Packages/ChatKit/Sources/ChatStorage/ChatSampleImport.swift) 接收值，管理一次性标记、序号和事务。在准备前及提交时复核资格，已收到消息、已清空或已填充的会话均跳过。提交时失效须先抛出专用错误，让文件批次回滚 |
| 发件 | 服务决定传输、重试和未知结果核对。不能单独拼接任务 ID 和尝试令牌 | [ChatOutbox](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift) 持有上传进度和保存入口，按同一 SendAttempt 更新发件任务与映射。旧令牌拒绝，映射冲突整笔回滚 |
| 编辑与恢复 | [DatabaseDraftStore](../Demo/Demo/Features/Chat/Environment/DatabaseDraftStore.swift) 维护编辑页的排队顺序、读取修订号和覆盖确认 | [ChatDraftRepository](../Packages/ChatKit/Sources/ChatStorage/ChatDraftRepository.swift) 同一快照读取删除代次和草稿，冲突查询只返回同代可见会话的修订号。[ChatDraftFiles](../Packages/ChatKit/Sources/ChatStorage/ChatDraftFiles.swift) 处理缺失附件和副本 |
| 收件媒体 | [ChatMediaDownload](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaDownload.swift) 判断传输能力、获取指纹、发起下载并报告进度 | [ChatMediaCache](../Packages/ChatKit/Sources/ChatStorage/ChatMediaCache.swift) 校验普通文件、大小及可选指纹。缺失或损坏时通过闭包接收临时文件，校验和取消检查通过后才替换。失败保留旧副本 |
| 壁纸 | [展示扩展](../Demo/Demo/Features/Chat/Support/ChatWallpaperPresentation.swift) 解释文案、颜色和包内图像 | ChatPreferences 保留原有可编码字段。[ChatWallpaperStore](../Packages/ChatKit/Sources/ChatStorage/ChatWallpaperStore.swift) 保留导入标记、原子写入及主线程登记顺序。删除回收仍核对其他会话和在途引用 |

文件恢复使用 AVFoundation、ImageIO 和 UniformTypeIdentifiers。当前验收的是 iOS 源码不再需要 Demo 或 UIKit 类型，尚未验证其他平台。GRDB 的实际连接池关闭仍由账号环境协调，P7-D 保留退出写入等待和索引关停顺序。

### P7-D 账号与服务边界

[ChatDemoAssembly](../Demo/Demo/Features/Chat/Environment/ChatDemoAssembly.swift) 保留日常账号、测试参数、联系人、示例开关、模拟故障和可选语音回复。现有 Demo 入口仍预填联系人，示例消息仅在原有条件满足时导入。直接使用账号环境的指定初始化器可省略初始化闭包，空库首次发送由原有事务创建会话。

| 责任 | 现有目标内的边界 |
|---|---|
| 选择账号 | [ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) 接收宿主工厂，校验身份后再退出旧账号。保留请求令牌、失效通知、窗口切换和同账号复用。日常演示环境不复用为显式登录 |
| 创建后台 | [ChatAccountBackend](../Packages/ChatKit/Sources/ChatRuntime/ChatAccountBackend.swift) 仅供内部装配。本地工厂在初始化之后取得账号目录、序号下限和媒体存储。宿主只向模拟端传日志 URL、序号和可选语音闭包等配置。显式注入端不经本地工厂，沿用原鉴权和媒体回收策略 |
| 消费与恢复 | [ChatEventSubscription](../Packages/ChatKit/Sources/ChatRuntime/ChatEventSubscription.swift) 每次只读取一个事件流，正常断流先排空，授权过期优先通知。[ChatService](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) 按登录代次拒绝旧事件，分开判断重启自动重放与用户手动重试。入队事务、确认合并及回执推进仍归仓库 |
| 设置与退出 | [ChatEnvironment](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift) 按会话 ID 和窗口前序任务排队。会话代次随编辑一起提交。目录只负责联系人转换、乐观显示与失败回滚。并发关闭共享任务，先停服务，等窗口、设置队列与断开窗口写入结束，再关闭索引和连接池 |

[本轮验证](ChatModularizationChecklist.md#p7-d-服务与模拟端)覆盖单个宿主账号会话内的生命周期。账号工厂、后台策略和设置命令仍是内部实现。下文的公共客户端、不同客户端间的目录互斥及独立消费需另行验证。

**窗口交互约束**　[D6 复测](ChatModularizationChecklist.md#d6-双场景与滚动定位)补充了跨视口跳回末条的校准。自适应行高变化时，布局内部校正与用户主动滚动须分开处理。相关代码继续归界面层，服务不接收几何或滚动状态。 [E5 复核](ChatModularizationChecklist.md#e5-ipad-双窗口)补充了删除提交与主动跳转交错的规则。跳到末条后，之前的删除或分页回调不得恢复旧阅读位置。没有新定位请求时，删除仍应保留当前阅读消息或相邻项。P7-E14 将这条规则扩展到尚未提交的视口。主动跳转和下一次拖动都使早先的视口记录失效，未发生新操作时沿用原恢复路径。

### P7-E 宿主与界面边界

[阶段清单](ChatModularizationChecklist.md#p7-e-宿主与界面)记录同一 Demo 目标内的验收。下表区分可以复用的接口和仍属于宿主的实现。

| 入口 | 接口和所有权 | 保留的交互 |
|---|---|---|
| [会话目录](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift) | 通过 ChatService 订阅指定 ID 的收件箱和按需读取单行。账号环境按会话顺序登记设置、删除及失败处理 | 选中会话、未提交编辑和显示状态按窗口保存。读取失败仍提示，删除失败重新订阅 |
| [时间线](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift) | 服务提供锚点定位与订阅。[ChatSnapshots](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift) 只交付值，迭代器直接使用一份 GRDB 观察，保留去重与最新一帧缓冲。P7-E15 由每次登录独有的 `ChatSnapshotSession` 统一结束收件箱和时间线观察，单个窗口仍独立取消 | 用户翻页、末条跳转、锚点交接、输入提示和删除代次仍分开处理。取消不误报失败，错误不能替代为空数组 |
| [展示资源](../Demo/Demo/Features/Chat/Environment/ChatPresentation.swift) | 宿主提供语言解析器、当前区域、方向、附件和壁纸资源。展示时取当前语言，示例导入仍按开始时的语言准备，动态字体沿用原控件 | 资源缺失沿用原有回退，用户壁纸只从账号目录读取，数据层不持有 UIKit 资源 |
| [窗口策略](../Demo/Demo/Features/Chat/Environment/ChatWindowHost.swift) | ChatSection 注入标签活跃判断、前台窗口判断和媒体活动工厂。AppTabActivity 适配留在宿主，详情不直接创建语音房协调对象 | 同一场景中的录音和消息播放各有自己的活动。语音房仍由所属窗口的协调器控制，视频和聊天共用原音频串行队列 |
| [权限](../Demo/Demo/Features/Chat/Support/SystemPermissionProvider.swift) | 保留可注入的录音与转写权限，集中相册权限策略。保存请求添加权限，仅定位所选实况原件时才请求读取 | 取消后不触发权限申请，拒绝后不写相册或导出原件 |

**宿主保留项**　[ChatSection](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) 仍负责导航栈、选择和切换账号，SceneDelegate 交接窗口写入。自适应导航、LocalizedQuickLayoutHostingController、LocalizedButton、Localizer 和 AppLocalization 更新协议仍来自 Demo 或其依赖。显式导入数量下降不代表可以单独交付整套界面。当前未发现第二个整套聊天界面的消费方，建议 UI 继续留在宿主。

### 解除依赖的先后顺序

1. **先抽纯值。** P7-B 已将 DraftSegment 移入 [ChatDraftSnapshot](../Packages/ChatKit/Sources/ChatCore/ChatDraftSnapshot.swift)，DocumentDraft 和插入命令留在编辑器。ChatPreferences 的持久化标识与 UIKit 颜色、图像、文案分离。保留编码键、富文本样式位、原始空白和附件版本。未知载荷按现有错误路径处理。
2. **移出契约中的具体类型判断。** [能力推导](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift)先剔除 `.localMedia`，只按模块内的 `IMAccountMediaProvider` 恢复。默认和显式传入的内置模拟端都保留原行为。当前同一目标内可新增协议遵循，审查时须保持唯一实现。将来拆目标时仅允许包内装配使用，禁止向包外暴露此协议或授权参数。
3. **消除存储对服务和页面的依赖。** P7-C 已拆开下载缓存与网络编排，进度记录与 ChatOutbox 放在一起。P7-B 已将编解码及资源名校验集中到 [IMAttachmentCodec](../Packages/ChatKit/Sources/ChatCore/IMAttachmentCodec.swift)。[MockRemoteMedia](../Packages/ChatKit/Tests/MigrationTests/Support/MockRemoteMedia.swift) 与客户端共用无文件读写的 [ChatAccountDirectory](../Packages/ChatKit/Sources/ChatStorage/ChatAccountDirectory.swift)，继续分别传入原有根目录。该文件未来归入共用值层，不能因当前目录名引入 GRDB。数据库草稿桥接已上移，仓库只收值。P7-D 已将 QueuedChatSettings 移出视图模型，使用稳定会话 ID、变更集和删除代次，保留同会话串行顺序。
4. **先开库后装配。** 保留 [ChatEnvironment](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift) 的账号核验、建库、可选预填、读取序号下限、创建模拟端、订阅事件、连接和恢复顺序。后台描述只携带构建策略，包内工厂在账号就绪后才取得本账号的日志 URL 和序号下限。宿主提供可选语音回复，普通注入端拿不到这些路径。独立示例空库启动，无 `ChatContact.allCases` 或隐式示例灌入。
5. **最后隔离观察与界面。** ChatTimelineBinding 和 ConversationDirectory 消费带错误的值快照。窗口锚点、分页和选择仍各自维护，账户写入和事件消费仍共享。P7-E 已替换两处读取入口，保留现有视图生命周期。禁止新旧两套观察同时写入同一状态。

## P7-A5 最小公共 API

### 首个调用方需要什么

首轮只试验打开、订阅、发送文本、关闭和本机模拟工厂。以下签名与试验版本对应，省略实现。`ChatBackend` 在 ChatCore 中定义为 `Sendable` 的不透明描述，外部没有任意构造器。ChatMock 模块提供 `LocalChatMock`。ChatRuntime 提供客户端、快照与面向应用的错误。

```swift
// 每个窗口只持有订阅任务。宿主为同一账号共享一个客户端。
public actor ChatClient {
    public static func open(account: String, root: URL, backend: ChatBackend) async throws -> ChatClient
    public func messages(in conversation: String, limit: Int = 50) async throws -> ChatMessages
    // 成功仅表示消息和发件任务已经共同提交。返回本地 message_id。
    public func send(text: String, to conversation: String) async throws -> String
    public func close() async
}

// 工厂本身不打开数据库。实例化模拟端时才绑定账号日志。
public enum LocalChatMock {
    public static func backend(autoReply: Bool = true) -> ChatBackend
}
```

P7-F 将建订阅时的校验错误交给 `try await`。返回的 `ChatMessages` 遵循 `AsyncSequence`，直接映射原迭代器，保留一个最新帧缓冲和原取消路径。

| 调用 | 约定及现有实现对应点 |
|---|---|
| `open` | 宿主提供固定沙盒根 URL 和非空稳定账号。按规范化根目录、后台范围与账号串行开关，同一身份同时二次打开要拒绝，宿主复用现有客户端。失败或取消须释放已准备的资源，旧请求不能覆盖后一次登录 |
| `messages` | 每次调用建立独立观察，首帧包含当前最新 N 条，按时间线从旧到新排序，空会话返回空数组。后续发送完整有界快照，慢订阅者仅保留最新帧。非法上限或读取失败以错误结束。取消只撤销本订阅，不停发件队列。该接口不替换 Demo 的历史分页及锚点观察 |
| `send` | 校验空白正文和会话 ID。映射 [enqueue](../Packages/ChatKit/Sources/ChatStorage/ChatMessageRepository.swift) 的单条返回值，消息、任务与摘要同事务写入。观察可早于返回。外部按本地 ID 更新快照，禁止在回调后又插一行。文本入口不消费草稿，现有附件批次仍走带修订号及末条 clientID 的 `submit` |
| `close` | 宿主退出账号时统一调用。拒绝新提交，等待已登记的窗口保存和断开写入，停止连接、观察与后台任务，释放账号资源。并发调用等待同一次关闭。已提交任务下次可恢复，窗口消失只取消本窗口订阅 |
| `ChatMessageSnapshot` | `Sendable` 只读值，含 `id: String`、`conversation: String`、`direction`、`content`、`time: Int64` 和可选发件状态。内容区分文本、富文本、文案键和不带路径的附件摘要。方向为入站或出站，发件状态保持发送中、已送达、已读、失败。接收后台确认本身不产生送达回执 |
| `ChatClientError` | 候选分类为无效输入、账号冲突、已关闭、存储失败、后台不可用。取消沿用 `CancellationError`。入队后发生的后台错误由队列与快照表达，避免调用方因超时盲目再发。数据库错误不暴露 SQL、文件路径或凭证 |

不公开连接池、Row、仓库、ChatEnvironment、测试开关、文件租约、Demo 联系人及视图模型。重试、已读上报、设置、草稿、媒体批次和搜索仍由内部业务路径使用。将来出现独立调用需求时逐项增加，避免为首个示例承诺整套控制器接口。

### 可替换后台的边界

保留 [IMProvider](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) 的单账号契约。首轮内置模拟示例无需公开以下协议。若要让包外实现适配器，才同时开放下列协议、所需值的只读字段与显式构造，以及 `ChatBackend.init(transport: any IMProvider)`。此入口永远按外部来源处理。可先用内存替身验证，不依赖真实服务。

```swift
public protocol IMProvider: Sendable {
    var capabilities: IMCapabilities { get }
    var events: AsyncStream<IMEvent> { get }
    func connect() async throws
    func disconnect() async
    func send(_ request: IMSendRequest) async throws -> IMEnvelope
    func lookup(clientID: String) async throws -> IMEnvelope?
    func changes(after cursor: String?, limit: Int) async throws -> IMBatch
}
```

- `IMSendRequest` 保留会话、发送者、clientID、正文和 Unix 毫秒时间。正文支持文本、语义富文本、文案键、带类型和版本的自定义载荷。`MessageText.Run/Style` 保留原编码。远端资源只传标识，自动回复关联由模拟端处理。`IMEnvelope` 携带原请求、serverID、可选序号和时间。三种 ID 不可互换。
- 每个账号一个后台事件消费者。先订阅再连接，重连前检查原流是否结束。`IMEvent` 区分消息、送达、已读、输入中、连接、同步提示和授权失效。切换账号时旧流迟到事件不得访问新库。
- `IMBatch` 的游标不透明，首次请求传 `nil`。只有 `IMSyncFailure.cursorExpired` 进入检查点恢复。`IMFailure.offline` 等连接恢复，`rejected` 表示明确拒绝，`unknownResult` 先核对再按幂等能力决定能否重发。无查询能力时 `lookup` 报 `unsupported`，不能伪造查无记录。身份冲突或非法内容回滚整批，游标不前进。
- 按需保留 `IMAccountBinding`、`IMAuthentication`、`IMHistoryTransport`、两类回执协议以及媒体传输与校验协议。历史、鉴权和媒体能力按真实协议实现推导。首轮不公开凭证接口，也不要求模拟端实现所有可选能力。

## 数据及交互兼容条件

| 范围 | 必须保留的行为 |
|---|---|
| 存量账号 | [ChatDatabase](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift) 保留原哈希方法。`local-demo` 从 Application Support 下 `Chat/Local` 开始，登录账号从 `Chat/Sessions` 开始。已绑定范围先追加 `Providers/<范围哈希>`，再按账号定位。无范围沿用原路径。主库 v5 校验身份、版本和关键表，错库或未知版本停止打开，禁止自动清库 |
| 消息和恢复 | 主库、模拟日志分离。消息、未读、摘要、任务和对应检查点保持原事务边界。增量与回执游标分开。确认、推送、补拉按身份合并，删除后迟到事件不恢复旧内容。索引 v0 续建和 v2 复用保留现有检查，索引异常不得改写主库 |
| 多窗口 | 延续 [ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) 的退出等待与登录代次。每个窗口独立选中、滚动锚点、输入焦点和编辑器。会话删除再建后旧设置回调和旧阅读位置不写回。草稿按修订比较，发送失败保留草稿 |
| 媒体 | 文件准备与 SQL 事务分开。失败只清本次未提交且无引用的文件，已提交内容归账号所有。保护在途导入和其他窗口引用。清空记录保留壁纸，删除会话仅回收失去最后引用的本次候选。来历不清的文件保留。不得因更换工厂扩大普通媒体回收范围 |
| 界面和资源 | Demo 保留导航、返回、键盘与 Sheet 转场、附件预览焦点、输入法组合、长按菜单和语音房互斥。壁纸由资源提供者定位，用户壁纸归账号。预览测试素材留给 Demo。未来仅包自带资源用 `Bundle.module`，宿主文案解析、动态切换语言和缺失回退通过注入处理 |

## P7-A6 独立示例工程设计

### 构建与文件

P7-F 工程位于 `Examples/ChatStandalone/`，单独 Xcode 工程、共享 Scheme、独立 Bundle ID 和沙盒。从该目录引用本地包 `../../Packages/ChatKit`，只选 ChatCore、ChatRuntime、ChatMock。禁止链接 Demo、引用其源码和测试辅助、复制其资源、使用 `@testable` 或额外搜索路径。另在仓库外的临时消费工程复核一次，排除工作区隐式依赖。临时产物、日志和测试结果留在仓库外。

| 原设计文件或目标 | 责任 |
|---|---|
| `ChatStandalone.xcodeproj`、`AppDelegate.swift`、`SceneDelegate.swift` | 独立启动，无根工作区支持。各窗口连接共享账号协调器，分离窗口只释放自身观察 |
| `AccountCoordinator.swift` | 持有唯一客户端、登录代次和关闭任务。使用示例专属 Application Support 子目录，账号 A/B 可往返，进程重启使用相同根路径 |
| `ConversationViewController.swift` | 原生 UIKit 消息列表、文本输入和发送，按 ID 更新状态，显示空态、错误与重试入口。重试读取可重订阅，发送结果未知时禁止手动重复入队 |
| `ChatStandaloneTests` | 只从公开产品导入，使用临时根目录测试开关、订阅、隔离和取消。需要进程重启时再增加一条 UI 流程 |
| `README.md` | 说明最低系统、依赖、打开方式、数据目录、模拟回复和验收步骤。无需登录密钥、联网服务或用户相册权限 |

### 接入顺序

以下是两段调用示意。第一段由账号协调器执行，第二段由窗口的主线程任务执行。目录、代次检查、渲染和错误提示均由示例提供。

```swift
import ChatCore
import ChatRuntime
import ChatMock

// 账号协调器创建一次，切换时先等待旧客户端关闭。
let client = try await ChatClient.open(
    account: "sample-a", root: exampleRoot,
    backend: LocalChatMock.backend()
)
```

```swift
// 窗口保存观察任务，退页时取消。读取失败交给页面展示。
let snapshots = try await client.messages(in: "peer-1", limit: 50)
let observation = Task { @MainActor in
    do {
        for try await messages in snapshots {
            guard !Task.isCancelled, isCurrentSession() else { return }
            render(messages)
        }
    } catch is CancellationError {
        return
    } catch {
        guard !Task.isCancelled, isCurrentSession() else { return }
        showObservationError(error)
    }
}

// 用户触发后提交，返回值用于关联本地消息。
func sendGreeting() async throws -> String {
    try await client.send(text: "你好", to: "peer-1")
}
```

用户点击发送时调用 `sendGreeting()`，观察任务更新列表。页面离开调用 `observation.cancel()`，账号协调器退出时才执行 `await client.close()`。实际示例中 `isCurrentSession()` 需核对当前窗口、账号代次与会话。切换中禁用重复提交，若旧打开请求迟到，只关闭其持有的实例。首次发送由原仓库按需创建会话，不能依赖预置联系人。

1. **独立启动。** 用干净根目录打开 A，观察空列表。发送一条文本，看到一条外发和一次模拟回复。重开 A 后核对同一消息 ID、顺序与条数。
2. **窗口和切换。** 打开两个观察，取消一个，另一个仍能收发。切到 B 看不到 A 的历史，返回 A 后恢复。退出期间旧回调不改变新账号。
3. **故障恢复。** 在包内测试替身中模拟失联、丢确认及恢复，核对不重复发送。公开示例不提供篡改数据库或故障注入开关。
4. **可选完整 UI。** 无界面产品验证通过后再评估 `@MainActor`、`@available(iOS 26, *)` 的 `ChatUI.makeViewController(client:host:) -> UIViewController`。导航、资源、权限和媒体占用由 host 提供。更低系统继续走示例的轻量原生页面，Demo 保留现有入口判断。

示例遵循 Apple HIG 的[分栏](https://developer.apple.com/design/human-interface-guidelines/split-views)与[辅助功能](https://developer.apple.com/design/human-interface-guidelines/accessibility)要求。按容器宽度决定单栏或双栏，保留选中会话和系统返回行为。输入栏跟随键盘和安全区，支持动态字体与 VoiceOver。失败和发送中同时提供可读状态，避免仅靠颜色区分。

## E7 至 E12 复核后的约束

- 消息标识可来自外部。模拟端启动时仅从满足示例身份、会话和序号规则的记录计算序号起点。主库允许普通消息没有序号，不为此添加全局非空约束。
- 窗口负责阅读位置、预览代次和焦点，账号层负责在途写入和观察来源。切换窗口或账号时，先中止旧页面的交互和订阅，再等待已接收的本地操作。单个页面取消观察不能停止共享服务。
- 宿主继续装配本机模拟端。根包、目标、外部依赖和权限声明保持现状。当前审核只覆盖 Demo 内部边界和候选源码编译，跨目标访问控制与真实消费成本仍需独立试验。

## 何时进入下一步

仓库内迁移、Release 模拟器复核和[本地合并前审查](ChatPackagePreMergeReview.md)已完成。下一次正式审查前再核对主线增量。涉及工程、运行代码或工具链变化时，按影响复核模块依赖、故障隔离和对应场景。合并、对外发布、真实第三方 IM 接入各自独立决策。

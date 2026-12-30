# P7-H 至 J 聊天模块分阶段迁移方案

2026-12-29 · [决策](ChatPackageDecision.md) · [风险](ChatPackageRisks.md) · [实施总记录](ChatDatabaseAndIMImplementation.md)

**2026-12-30 P7-J 已在隔离环境复核测试与接口边界。** 现有 Demo 保留原实现，自有 SQLite、GRDB 7.12.0 及本机模拟后台不变。H4 至 H6 [迁移演练报告](ChatPackageRehearsal.md)已归档，暂缓正式拆包。隔离演练、正式替换和发布分别决策。

## J6 正式切换前的执行顺序

[隔离验收](ChatPackagePreflight.md)和[逐项归属](ChatPackageTestOwnership.md)以固定提交为基线。真实切换另行授权，按以下顺序执行。

1. 冻结待切换版本。比较最新主线、36 份原件、宿主接入差异、候选 44 份源码及依赖锁。若有新功能，先补全归属清单和相应用例。
2. 先准备测试资源和内部测试目标。将媒体展示留在应用，按目标落地旧协议测试夹具。使用正式工程设置替代生成脚本，普通应用不得导入内部服务或读取测试凭证。
3. 在一次可撤销的改动中接入本地产品、移除对应旧编译成员与旧构造路径。核对每个宿主的编译输入和测试声明，禁止两个实现同时写同一账号目录。
4. 停止写入并备份账号完整目录。保持 v5、账号键、媒体相对路径和模拟日志。先以副本验证双向重开和失败保全，再验证实际受影响的 UI。出现串库、数据丢失、重复发送、删除复活或交互回退时停止切换，按[回退步骤](#停止与回退)恢复。
5. 独立仓库、版本号、依赖区间、最低系统及二进制交付另行评审。此次不要求真实第三方 IM。

## I 阶段之后的准备

[普通宿主演练](ChatPackageHostAcceptance.md)已通过应用侧接入，H-W1 在回退样本中关闭。H4 的临时包身份和内部导入不再用于新演练。建议下轮在隔离目录继续以下工作。

1. 按测试逐项核对现有 DemoTests。存储、发送事务和模拟契约随实现进入包内测试，窗口、资源与交互留在宿主。核对新旧用例名称、断言和执行数，避免只靠跳过目标获得通过。
2. 确定模拟器故障注入的长期归属。保留中断发送、漏推、首发拒绝和预览资源缺失的覆盖。默认包不得读取 Demo 启动参数。
3. 复核 ChatCore 公开值、布局展示类型、账号任务与错误映射的必要性。确定最低工具链、系统和 GRDB 版本约束，记录哪些能力仅在较高系统可用。
4. 切换前重新核对最新基线、源码归属与锁文件。只按改动复测双窗口、键盘、焦点、阅读位置和回退样本。确认无重复实现、旧测试无缺失、异常可回退，再提请正式切换。发布单独评估。

## H1 统一账号标识规则

- [客户端](../Packages/ChatKit/Sources/ChatRuntime/ChatClient.swift) 在创建账号目录和后台之前校验输入。新账号要求宿主直接传入 Unicode NFC 形式的稳定键。比较 UTF-8 字节，不以 Swift 字符串相等判断规范化是否发生，不自动改写大小写、空格或旧账号。
- 旧账号必须按原字节打开。未绑定的新非 NFC 键返回 `invalidInput`。已有非 NFC 账号保留原目录，按规范拼写尝试另建账号、两个等价目录同时存在或库内绑定不符时返回 `storage`。拒绝后不合并、不改名、不清库。同一个可用目录重复打开返回 `accountInUse`。
- [存储层](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift) 在专属根目录中检查摘要子目录。未标记的既有库只读查询 user_id，以识别仅检查 NFC 和 NFD 两个路径会遗漏的混合拼写。新建与重开仍在主库事务中按原始字节核验绑定。摘要算法、v5 结构与旧目录名保持原状。
- 成功验证 NFC 账号后尝试写入空的 `.nfc-<目录摘要>` 文件。允许跳过对其他已确认规范目录的开库检查，当前目录仍要校验主库。标记写入失败时保留旧库核查路径。已标记目录缺少主库，或已有文件不足 SQLite 的 100 字节文件头时停止打开。文件头长度只是一项前置检查，不能证明库完整。
- 限制为可信的客户端专属根目录。扫描成本随目录数增加。未标记旧库无法读取时可能阻止同根的其他登录。旧库连主文件和标记都已缺失时，无法仅凭目录摘要还原身份。H4 演练前须核对目录清单和备份，不得直接对日常目录试跑。宿主登录复用必须匹配后台范围、根和账号原字节，现有 Demo 登录逻辑尚未替换。

## H2 固定文本接口与错误语义

- `messages` 和 `send` 共享单聊收件人校验。已关闭优先返回 `closed`，空白标识、本人或 Swift 判等的本人拼写均为 `invalidInput`。保留正文和数量上限校验。不得为这些请求建立观察、写消息或启动发件任务。
- 没有将全部 IMFailure 改为输入错误。真实断线、结果未知和恢复查询维持原路径。成功入队返回的 message_id 继续对应公开快照。时间线投影未改动，合并行投影留给实际整合时评估。

## H1 至 H3 实测记录

Xcode 27.3、Swift 6、Debug、iPhone 17 模拟器、iOS 27.3。仅使用随机临时数据和仓库外工程，模拟端无需凭证。最终两个结果合计 10 个独立用例通过、0 失败、0 跳过。重复执行只计一次。

| 阶段 | 实际证据 |
|---|---|
| H1 | [AccountIdentityTests](../Packages/ChatKit/Tests/ChatRuntimeTests/AccountIdentityTests.swift) 初始 4 例修正前均失败，修正后均通过。覆盖新键、占用、另一账号、混合旧拼写、等价双目录保留及库内字节错绑。追加损坏隔离测试时出现 1 次失败，截短文件被当成可打开库。增加主库缺失及最小长度保护后，含未标记旧库在内共 6 例通过 |
| H2 | [非法收件人](../Packages/ChatKit/Tests/ChatRuntimeTests/RecipientTests.swift) 和 [断线丢确认恢复](../Packages/ChatKit/Tests/ChatRuntimeTests/RecoveryTests.swift) 共 2 例通过。关库后只读核实会话、消息和发件任务均为 0。恢复样本是两次尝试、同一请求、一次确认查询 |
| H3 | 仓库外复制包和独立工程。仅在副本删除 ChatCore 的直接产品和导入，应用及测试链接成功。[roundTrip 和 windowsAndAccounts](../Examples/ChatStandalone/Tests/ChatClientTests.swift) 共 2 例通过。确认空库收发、重开 ID、两路取消隔离、并发关闭、账号切换和旧序列结束。另有两组外部模块负向类型检查按预期拒绝 |

复核包内用例时从候选包目录选择 `ChatKit-Package`，过滤 `-only-testing:ChatRuntimeTests`。消费验证在仓库外以 `ChatStandalone` Scheme 选择 `-only-testing:ChatStandaloneTests`。本机临时目录 `/private/tmp/qlk-h.gJdo4YSY` 中 `h1-before.xcresult` 和 `h12-final.xcresult` 是失败样本，`h12-final-legacy.xcresult`、`h3-final-legacy.xcresult` 为最终证据。未重跑 Demo UI、真机、完整媒体、性能与跨版本迁移。测试构建保留未使用 AppIntents 的元数据跳过提示。

## H3 确定源码归属和接入合同

现有 Demo 继续作为唯一生产来源。[40 份逐文件清单与接入合同](ChatPackageOwnership.md)登记了原件路径、基线、候选差异、目标归属、宿主调用和关联测试。以[逐文件清单](ChatPackageInventory.md)及 G1 实际差异为起点，重新同步主线后只带入已审查的增量。禁止直接用整个试验副本覆盖原件。

| 直接依赖的 Demo 文件 | 需要保留的能力及建议归属 |
|---|---|
| [ChatDemoAssembly](../Demo/Demo/Features/Chat/Environment/ChatDemoAssembly.swift)、[ChatSampleHistory](../Demo/Demo/Features/Chat/Environment/ChatSampleHistory.swift) | 宿主生成联系人、顺序、示例与资源。通过受限初始化接口提交值，避免宿主扩展包内仓储。新账号只引导一次，删除后不重复导入 |
| [ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift)、[ChatSplitViewController](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) | 宿主持有账号会话和窗口代次。切换时先移除旧页面，再等保存、断开写入和客户端关闭。旧打开结果无权覆盖最新登录 |
| [ConversationDirectory](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift)、[ChatTimelineBinding](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift) | 运行时提供目录快照、分页游标、阅读锚点、已读及删除代次。列表和详情各自取消，宿主保留滚动、选择及跳转状态。不能以最新 50 条替代历史分页 |
| [DatabaseDraftStore](../Demo/Demo/Features/Chat/Environment/DatabaseDraftStore.swift)、[ChatViewController](../Demo/Demo/Features/Chat/Controllers/ChatViewController.swift) | 运行时处理带修订号的保存、批量发送、失败回滚和文件归属。宿主负责编辑器、焦点、交互和权限。切换前等待已登记任务 |
| [MockRemoteMedia](../Demo/Demo/Features/Chat/Transport/MockRemoteMedia.swift)、[ChatLaunchBenchmark](../Demo/Demo/Features/Chat/Environment/ChatLaunchBenchmark.swift) | 隔离的模拟媒体端保留独立日志和目录。测试与压测使用专属工厂，不能获得日常账号目录。明确 Demo 是否仍须直接链接 GRDB |

此表覆盖 G4 选定的八个内部类型的命中点。还需审查共享消息模型、语音合成、适配器和测试的间接依赖。优先把包内数据库测试随实现迁入包测试目标。公开行为测试留在独立工程，UI 与场景测试留在 Demo。宿主所需的新能力逐项审查输入输出，避免公开仓储、SQL、原始目录、凭证和故障开关。

**正式交付前**，确认具体版本负责人和复用目标。本轮已验证运行时与模拟工厂的组合，接入方须通过 ChatMock 获得可用后台。

## H4 隔离演练与数据兼容

**2026-12-30 范围调整**　H4 执行单一源码演练，H5 执行旧库兼容及回退，H6 记录验收和拆包决策。原计划中的正式切换与发布各自保留为后续独立事项。

[编译清单及访问边界](ChatPackageRehearsal.md#h4-单一源码演练)证实两个宿主可以共享一份源码。完整 Demo 仍依赖包内身份，外部消费条件未满足。

在单独的临时工作副本模拟正式源文件归属。候选包从指定原件一次生成迁移差异，移除演练目标对原件的编译引用。检查 Build Phases 及同步目录，防止同一类型既在 App 又在包中编译。完整保留当前分支作为回退点。禁止通过绝对路径、符号链接、构建时复制或双写实现长期共享。

## H5 旧库兼容及回退

[三组回退和三组拒绝样本](ChatPackageRehearsal.md#h5-旧库兼容与回退)全部通过。对固定 v5 样本成立。其他版本、真实数据目录和并行跨进程访问仍受下列约束。

| 检查 | 最小验收证据 |
|---|---|
| 开库及路径 | 用合成账号覆盖 `Chat/Local`、`Chat/Sessions` 和已绑定的 `Providers/<范围摘要>`。保持原有账号摘要、v5 主库、mock.db 和媒体相对路径。示例的 Standalone 目录不并入产品 |
| 旧 → 新 → 旧 | 旧版写入文本、未读、草稿、媒体、壁纸和待发任务，关库后在隔离样本上由新版打开并写入。再次完整关闭后旧版重开。比较 ID、回执、发送任务、未读、游标、修订号及文件引用。旧版能读取新增记录才通过 |
| 异常及派生数据 | 错账号、未知版本、非空无版本库均拒绝且不清库。搜索库和文件索引可在其原有规则内恢复，禁止以重建索引替代恢复主库或模拟日志 |
| 模拟与权限 | 模拟日志和主库分开，普通外部适配器不能取得本机媒体权限。隔离测试保留提交后中断和提交回复后漏推两个故障时点，分别复验原跨进程用例 |

首次迁移只改变代码归属。保持 GRDB 7.12.0、表结构、载荷编码、检查点和文件路径。若必须升级数据库或修改身份映射，拆成独立决策，在证明可回退前暂停切换。

## H6 演练验收与拆包决策

[正式拆包决定](ChatPackageDecision.md#h6-正式拆包决策)为暂缓。保留 Demo 原件和隔离候选，下一步优先验证账号与观察接口能否在普通外部宿主运行。正式应用不得使用演练专用的包身份、测试导入或模拟进程开关。

## 后续正式切换与交互验收

只有另行批准正式迁移后才执行。以复核后的原件为基础，把已在普通宿主通过复核的变更作为一组可撤销的改动应用。包成为已迁移文件的唯一维护来源，Demo 同步取消旧源码成员关系和旧构造路径。未迁移的 UI 与宿主资源仍留原位。根 QuickLayoutKit 不引入聊天依赖。

先比较编译输入及公开符号。按改动选择验证，以下均为计划项。

- 账号与数据路径调整时验证重开、两路观察独立取消、旧登录失效、后台排队保存、A → B → A 和删除重建。涉及真实窗口时再选 iPad 双场景。
- 发件或模拟装配调整时验证 [testInterruptedSendRecoversOnceAcrossRelaunches 和 testMissedReplyReplaysOnceAcrossRelaunches](../Demo/DemoUITests/ChatDatabaseUITests.swift#L91)。仅在隔离模拟账号下执行。
- 页面接入调整时复核原生返回、输入法组合、键盘与 Sheet、附件预览焦点、连续发送、阅读位置和搜索定位。按容器和系统字号验证，保留标准滚动和辅助功能标签。参考 Apple HIG 的[布局](https://developer.apple.com/design/human-interface-guidelines/layout)和[辅助功能](https://developer.apple.com/design/human-interface-guidelines/accessibility)。
- 存储职责改变时按触发项验证草稿修订、资源引用、删除与清空的壁纸差异、索引异常恢复。具体用例见[验证选择表](ChatModularizationChecklist.md#按变更选择验证)。

## 后续版本、交付与复审

保留源码包形式，首个版本确定前不承诺 ABI。记录支持的 Swift 工具链、iOS、依赖区间和公开类型。先按 iOS 15 编译，在选定的最低系统和当前系统验证关键读写。无法获取最低运行环境时保留缺口。公开签名、错误语义、持久化格式与宿主接入说明分别记录版本变化。临时产品名及精确依赖策略经复核后再定稿。

从仓库外按接入说明重建一次，核对原 Demo 的编译输入、依赖锁和全部风险处理记录。只有在明确预算或依赖发生改变时重测体积和构建耗时。复审结果单独记录，发布、推送和合并均不在本方案授权范围内。

## 停止与回退

遇到身份不明、重复发送、旧状态写回、未引用判断错误或交互退化时，停止新登录和写入，撤销订阅，等待已接收任务和客户端关闭。保留现场及失败日志，先核对是否已经落盘。只在确认旧版能读取当前数据时回退代码和工程引用，使用原路径重新打开并核对最近一条消息。无法确认兼容时保持暂停，保全新写入和同一时点的完整目录，在隔离副本恢复验证。禁止直接覆盖在线库、删除数据、回放未知结果请求或并行启用两套客户端。

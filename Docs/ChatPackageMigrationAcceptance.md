# P7-L 至 Q 仓库内 ChatKit 迁移与复核验收

2026-12-30 · `codex/chat-standalone-trial` · [实施总记录](ChatDatabaseAndIMImplementation.md) · [阶段清单](ChatModularizationChecklist.md#p7-l-正式迁移) · [风险清单](ChatPackageRisks.md)

## P7-Q 读池优先级专项

2026-12-30 · [合并决策及 Squash 说明](ChatPackageMergeDecision.md) · [风险清单](ChatPackageRisks.md) · [测试入口](../Packages/ChatKit/Tests/MigrationTests/ChatRecoveryTests.swift#L293)

**结论**　L-W1 在离线媒体测试中可复现。将这条模拟前台切换账号的测试任务与现有账号切换测试的优先级对齐后，带探针与原依赖两轮都未再报告警告。只修正测试入口，不改业务逻辑、依赖、连接池容量或生产队列。未把这项观察外推到生产并发性能。

### Q2 对照条件

- 从 `5384e3f` 和锁定的 GRDB 7.12.0（`92a554cd0d5e8d67cb18993c6054e73fe42c066c`）提取临时副本。诊断副本仅改依赖定位和 GRDB 的测量代码。正式仓库、原始依赖缓存及锁文件均不含探针。
- 使用 Xcode 27.3、iPhone 18 Pro 模拟器、iOS 27.3（24C64）、arm64、Debug、ChatKit-Package，关闭用例并行，保留线程性能检查器。每轮仅选 `MigrationTests/ChatRecoveryTests/offlineMediaSurvivesSwitchRejectionAndLostConfirmation()` 与 `MigrationTests/ChatLegacyMediaTests` 下的旧媒体首次读取、重开及路径异常用例。
- 在 GRDB 的 Pool.get 内用单调时钟记录原信号量等待前后、取得元素后及调用归还前的时间。获取和归还时记录线程 QoS，归还时记录任务优先级。按连接池和借用区间统计重叠，保留原有 wait 和 signal。探针在归还后输出，测量值包含诊断和调度开销。

| 轮次 | 方法 / 实例 | 失败 / 跳过 | 运行时警告 | 离线媒体用例观测 |
|---|---:|---:|---:|---|
| 修正前临时副本 | 3 / 4 | 0 / 0 | 1 | 43 次获取全部为 User-initiated，17 次以该级别归还、26 次以 Default 归还 |
| 修正后同一探针 | 3 / 4 | 0 / 0 | 0 | 43 次获取及归还均为 User-initiated |
| 仓库原依赖复验 | 3 / 4 | 0 / 0 | 0 | 使用未修改的 GRDB 和实际工作区代码，不采集内部时间 |

两组探针各记录 69 次成功借用。旧媒体组各占 26 次，获取和归还均为 User-initiated。下表仅列离线媒体用例，每列 43 次。时间单位为毫秒。

| 测量项 | 修正前 | 修正后 |
|---|---:|---:|
| 同池同时借用峰值 / 默认上限 | 2 / 5 | 2 / 5 |
| 信号量调用耗时中位数 | 0.002125 | 0.001416 |
| 信号量调用耗时最大值 | 54.269250 | 0.006792 |
| 从取得元素到调用归还的中位数 | 0.374542 | 0.170708 |
| 从取得元素到调用归还的最大值 | 69.899083 | 1.805125 |

**解释边界**　检查器在首次 Default 归还后的下一次获取附近输出等待栈。GRDB 的异步 read 在内部等待队列取连接，在异步读取结束后归还。本次样本支持测试任务和取连接队列存在优先级差异，没有观察到 5 个读连接全部借出。单次极值可能含线程检查器采样和线程调度，不能据此判定主线程阻塞 54 毫秒、断言读池已满或计算产品提速。P6 的后台检索预建涉及 Utility，不能与本次 Default 归还直接归为同一原因。

### Q3 修正与结论

原用例虽已标记 @MainActor，但部分异步读操作完成时的任务优先级仍为 Default。参照同套件的 [账号切换用例](../Packages/ChatKit/Tests/MigrationTests/ChatAccountTests.swift#L278)，在测试入口创建并等待 userInitiated 任务，保留主执行器隔离。原操作、故障注入和断言体逐字对比一致。3 轮共用相同标识，去重只计 **3 个方法、4 个实例**。诊断副本编译时出现 GRDB 的 Sendable 提示，正式复验有跳过 AppIntents 元数据提取的构建提示，与运行时警告分开记录。

### Q4 至 Q5 审查收尾

[最终决策记录](ChatPackageMergeDecision.md)列出已审查版本、累计差异、评审状态、保留风险、Squash 正文和执行条件。重核原测试归属、46 项选择器、8 份媒体及 5 份锁，回归脚本单测 20/20。本轮未改产品源码或 UI，未重复运行完整 Demo UI、Release、真机及真实目录回退。先前通过和失败记录均按当时版本保留。

## P7-P 修复与第二次审查

2026-12-30 · [PR #7](https://github.com/astralchen/QuickLayoutKit/pull/7) · [回归源码](../Packages/ChatKit/Tests/ChatRuntimeTests/AccountClosureTests.swift) · [剩余风险](ChatPackageRisks.md)

### P1 修复前对照

在 `4825ea6` 上仅加入隔离回归测试。使用 Xcode 27.3、iPhone 18 Pro 模拟器、iOS 27.3、arm64、Debug，自有 v5 主库和本地模拟端。每次新建临时目录，不接触真实账号。修复前 3 个方法、4 个实例均按预期失败。异常空库被写入且录音丢失，成功与失败回调各等待约 3 秒仍未完成关闭，保留旧会话时模拟日志仍有打开的文件描述符。超时只用于测试报告，产品不靠超时释放锁。

### P2 至 P4 修复与复验

| 项目 | 变更与验收证据 |
|---|---|
| O-R1 · `b6473b9` | [开库](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift#L97)时，已有规范标记或 Media 目录就不能以空库初始化。持锁后先检查主库，GRDB 写连接在启用 WAL 前拒绝版本 0。新账号先正常建库、保存语音草稿，再备份原库并放入 VACUUM 生成的合法空库。`emptyRestorePreservesDraftMedia(marked:)` 在保留和移除标记两种情况下都得到 storage 错误，主库、录音、mock.db 字节不变。原有 v5 迁移事务和账号归属校验保持不变。 |
| O-R2 · `eafdbd9` | [设置队列](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift#L145)将写入及壁纸处理和宿主通知分开。两条队列各自保留窗口和会话顺序。关闭、离窗和显式保存列表对会话生成的任务只等写入，返回给宿主的任务仍等通知完成。`closeFromSettingsCallback(rejected:)` 覆盖成功和过期代次拒绝，回调内都能关闭，下一笔置顶保留，失败的别名未写入，通知顺序正确。 |
| O-R3 · `a1359cf` | [最终关库](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift#L208)先停服并等待写入，只对自建本地后台[结束事件流并关闭日志队列](../Packages/ChatKit/Sources/ChatMock/MockIMProvider.swift#L102)，最后交还目录锁。`finalCloseReleasesLogAndReconnectKeepsIt()` 在正常断线重连后可查询同一消息，保留旧会话强引用，用设备号和 inode 核对日志连接已释放，重开仍可查询，二次关库后也无该文件描述符。 |

### P5 定向验收

回归代码 `a9d4601`。P2 中间验证 11 方法、15 实例，P3 中间验证 1 方法、2 实例，均通过。最终版本增加无标记旧媒体对照，中间批次不重复累计。

| 范围 | 方法 / 实例 | 结果 |
|---|---:|---|
| ChatKit-Package · ChatRuntimeTests 全部、MigrationTests 下 ChatDatabaseTests、ChatLegacyMediaTests、ChatRecoveryTests/offlineMediaSurvivesSwitchRejectionAndLostConfirmation() | 18 / 25 | 全通过，1 条运行时警告 |
| MigrationTests · ChatAccountTests 下 concurrentCloseWaitsForAcceptedWrites()、delayedConnectCannotRestorePreviousAccount()、delayedConfirmationCannotFinishAfterStop() | 3 / 3 | 复用同一测试产物，全通过，无运行时警告 |
| DemoTests · ConversationDirectoryTests 下 twoRejectedWallpaperWritesReleaseSharedImport()、queuedSettingsSurviveLogout()、disconnectedWindowFlushesSettingsBeforeLogout()、queuedSettingsCannotSurvivePeerDeletion()，另有 ChatTimelineTests/stopEndsExistingAndDeferredSnapshots() | 5 / 5 | 共享图片回收、退出保存、离窗、跨窗口删除与观察终止均通过 |
| DemoUITests · ChatDatabaseUITests/testAccountRoundTripAcrossProcesses | 1 / 1 | 独立包名后缀 .P7P，A → B → A 三次启动，输入、发送、草稿恢复、消息唯一性与账号隔离均通过 |
| DemoTests · ConversationDirectoryTests 下 failedWallpaperWithQueuedEdit(action:)、wallpaperRollback(missing:) | 2 / 5 | `d50620b` 修正测试准备后单独执行，两组参数全部通过，无运行时警告 |

**最终统计**　按测试标识去重并采用最后一次执行结果，共 29 方法、39 实例通过，失败 0、跳过 0，运行时警告 1。包内 21 方法、28 实例，宿主含 UI 共 8 方法、11 实例。未将修复前对照、失败后重跑或往期结果重复计入。

**宿主首轮失败记录**　同一批宿主测试共 7 方法、9 实例，其中上述 6 个通过。另一个方法 failedWallpaperWithQueuedEdit(action:) 的 alias、photo、logout 三个参数均在导入第一张壁纸时得到 backendUnavailable。对照 `4825ea6`，测试直接取 service.value.repository 未调用 ready()，导入时还未建立观察，未经过正式宿主的就绪检查。相邻 wallpaperRollback(missing:) 存在相同遗漏。只补两处测试的 ready()，保留产品保护和全部原断言。

**L-W1 再现**　离线媒体恢复期间 Xcode 记录一次 User-initiated 等待 Default，栈为 GRDB 7.12.0 的 Pool.get 经 DispatchQueueActor 进入读池信号量等待。没有持有者调用栈或等待时长，无法据此认定由关库或模拟日志队列触发。模拟日志使用 DatabaseQueue。保留检查器和风险跟踪，不调整全局优先级。构建另有未链接 AppIntents 时跳过元数据提取的提示，不计入运行时警告。

### P6 复审边界

**第二次审查结论**　以 `f41b217` 为主线，重点复核 `4825ea6..d50620b`。O-R1、O-R2、O-R3 的复现路径均通过针对性回归，未发现新的阻断问题。保留 L-W1、L-W2 和真实目录回退限制，详见[剩余风险](ChatPackageRisks.md)。本轮不发布、不合并。

相对上轮审查核对 4 份运行源码、1 份测试替身、1 份新测试及 1 份宿主测试。未改公开签名、数据库结构、Demo 页面、权限、故障开关、依赖版本或工程配置。K-R1 保持原配置，包内测试直接依赖存储模块，宿主白盒测试仍依赖当前工具链。五份锁的依赖条目、八份媒体样本、46 项隔离选择器及迁移前测试归属核对通过。未重跑 Release、全量 UI、真机、性能基准或真实目录回退，未联调第三方 IM。

## P7-O 首次正式审查

2026-12-30 · [PR #7](https://github.com/astralchen/QuickLayoutKit/pull/7) · [审查意见](https://github.com/astralchen/QuickLayoutKit/pull/7#pullrequestreview-6556270988) · [风险清单](ChatPackageRisks.md)

**O 阶段结论为暂缓合并。** O 阶段的异常恢复与回调重入检查发现两项阻断问题和一项资源风险。N 阶段的结论仅适用于提交审查。当时三个问题均未修复，后续结果见[本轮复验](#p7-p-修复与第二次审查)。

### 范围与验证方法

- 对照主线 `f41b217` 和 PR 首版 `d40a7f7`，共 15 个提交、248 份文件。重新检查运行源码、账号开关顺序、主库迁移和媒体清理、宿主回调、编译条件和两个工程的测试依赖。
- 通过 git archive 从 PR 首版提取独立包，逐文件比较 Sources 一致。临时 ChatRuntimeTests 使用 iPhone 18 Pro 模拟器、iOS 27.3、Debug、独立随机目录和 LocalChatMock。未操作日常账号或连接真实 IM。临时验证代码未加入默认测试目标。
- 两份有效 xcresult 涵盖 2 个方法、3 个实例。正常关闭对照 1 个实例通过，回调内关闭和异常主库恢复各 1 个实例失败，跳过 0。初次编译空库用例漏写异步等待，在临时副本修正后运行，编译失败不计入执行数。两份结果包的运行时警告均为 0，控制台另有 SQLite 文件生命周期诊断。

### O-R1 已验证账号被当成新库并误删媒体

[行内讨论](https://github.com/astralchen/QuickLayoutKit/pull/7#discussion_r5094985664) · [账号核验及迁移](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift#L63) · [启动回收](../Packages/ChatKit/Sources/ChatStorage/ChatMediaRecords.swift#L29)

1. 在空目录使用 ChatSession 和 ChatDraftEditor 保存一笔语音草稿，等待关闭。确认规范账号标记存在，Media 下的文件与原字节一致。
2. 在同一临时根内把 Database 整目录移至备份。保留账号标记、媒体与模拟日志。用 SQLite VACUUM 创建无业务表、user_version 为 0 的有效空主库，实测 4096 字节。
3. 用同账号和根目录调用 ChatClient.open。预期拒绝打开、保留原文件。实际返回成功，空库变为 v5，先前的草稿媒体消失。

已有标记只在找不到主库时触发拒绝。规范账号通过长度检查后交给迁移，版本 0 且无业务表时仍走首次建库。新库没有草稿引用，启动回收将仍有恢复价值的文件判为孤立文件。原草稿记录缺失由测试模拟，重新打开额外造成了媒体删除。

**修复验收**　持锁后核实已有账号的主库状态。在建表、同步和回收前拒绝异常恢复，保留现场。验证空库、截断、错绑和缺失，逐项核对媒体字节、主库版本和模拟日志。全新账号仍能初始化，合法旧 v5 可读。

### O-R2 设置完成回调内关闭形成循环等待

[行内讨论](https://github.com/astralchen/QuickLayoutKit/pull/7#discussion_r5094985669) · [设置排队](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift#L114) · [关库等待](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift#L211)

在同样的空账号和可见联系人上用 enqueueSettings 修改别名。回调正常返回、等待任务完成后再关闭，可重开同账号。改为在成功回调中直接等待 session.close()，观察约 3 秒仍未返回，另一客户端重开得到 accountInUse。设置任务等待回调，关闭任务又等待该设置任务，目录锁无法归还。现有 Demo 的设置回调没有直接执行关闭，风险在公开异步接口允许的调用方式。

**修复验收**　分开持久化及文件处理与宿主回调的等待关系。保持关库前已接收写入的顺序和页面完成通知语义。覆盖成功与失败回调、同会话后续提交、并发关闭及原目录重开。不能靠缩短等待时间或提前释放目录锁规避。

### O-R3 旧会话仍持有模拟日志连接

[行内讨论](https://github.com/astralchen/QuickLayoutKit/pull/7#discussion_r5094985674) · [关闭路径](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift#L208) · [模拟端断线](../Packages/ChatKit/Sources/ChatMock/MockIMProvider.swift#L92)

O-R1 的附加观察，未另计用例。保持已关闭的 ChatSession 引用，检查当前临时目录的文件描述符，close 返回后仍有 mock.db 打开。旧会话通过完成的任务持有服务和模拟端，断线仅取消回复和监听。另一次正常关闭对照在清理临时目录时记录 SQLite 的 vnode unlinked 日志，未确认已造成损坏。

**修复验收**　区分临时断线与最终停服。等待必要的日志写入结束，最终释放模拟库连接后再交还目录锁。持有旧会话时验证旧连接释放、同账号重开和模拟日志可读，同时验证正常断线后仍可重连。

### 其余边界

K-R1 的包测试直接依赖与宿主测试传递可见性保持原配置。L-R1 的专用 SPI 仍受 Debug 和模拟器条件限制，普通工厂固定不注入故障。产品及相关配置相对 M 未变，沿用下文 M2 对照。保留 L-W1、L-W2 和真实目录回退限制。此次没有重复运行完整 UI、性能基准或设备归档，没有修改产品源码及交互。修复后按上述条件复验并进行第二次审查。

[P7-N 合并前审查与验收摘要](ChatPackagePreMergeReview.md#n5-验收摘要)重新核对以下结果包。L 与 M 的重复方法只计一次。

## P7-M 迁移后复核

2026-12-30 · [阶段清单](ChatModularizationChecklist.md#p7-m-迁移后复核) · [剩余风险](ChatPackageRisks.md)

**结论**　可以进入本地版本整理和 PR 准备。当前范围内未发现阻止仓库内使用的产品缺陷。M 阶段修正一处旧媒体重开测试，补齐构建产物检查，没有改变应用、库的运行源码、数据库或依赖。仍使用自有 v5 数据库和本机模拟后台。未推送、发布或合并。

### M1 累计范围与依赖

审查从本地及远端 main 的 `f41b217` 到 `18276d2`，覆盖 P7-F 至 L 的 9 个提交。按 Git 默认重命名识别共 246 份文件，新增 5,514 行、删除 1,324 行，含 51 项重命名。以上为 M 开始前的统计。检查了本地包、两个宿主、工程和工作区引用、测试和资源归属、回退工具、回归脚本与文档。未发现误交的数据库、构建缓存、测试结果或用户工程状态。

- 主库、偏好和媒体模型等旧路径已有包内归属。Debug 与 Release 的编译清单均为 Demo 372 份、ChatCore 11 份、ChatStorage 20 份、ChatRuntime 11 份、ChatMock 2 份。逐个比对文件路径和出现次数，排除派生源码。
- 根 QuickLayoutKit 清单和库源码未引入聊天。相对 main 新增包和独立示例的锁文件。五份锁文件的 pin 与迁移前 `329da28` 一致，聊天使用 GRDB 7.12.0（`92a554c`）。工作区选择本地包，无演练目录或临时工程依赖。
- [原始测试归属审计](../Experiments/ChatMigrationRehearsal/audit_tests.py)复核 167 份宿主原单测和 14 份迁入单测的方法及断言计数，55 份原 UI 文件逐字节一致。7 份共享测试辅助源码保留单一文件，8 份测试素材与宿主原件一致。回归脚本离线单测 20/20。这里的文件和方法核对不计入模拟器运行数。

### M2 Release 构建和 L-R1

Xcode 27.3（27C47），arm64、generic iOS Simulator，常规 Release build，未开启测试能力，未加演练宏。Demo 工作区和独立 ChatStandalone 工程均构建成功。目标图中 Demo 在聊天部分只直接选择 ChatCore、ChatRuntime、ChatMock，未引入包测试。独立示例使用单独构建目录，只通过本地包消费，未依赖 Demo。示例有 App Intents 元数据提取跳过提示。未做设备归档或性能测试。

[产物审计](../Experiments/ChatMigrationRehearsal/audit_api.py)以普通外部模块身份运行，使用相同 Demo 的 L 阶段 Debug 模拟器产物作正向对照，M 阶段新建 Release 产物作反向对照。先验证常规工厂和客户端能够编译，再逐行核对受限访问的编译错误。

| 检查 | Debug 模拟器 | Release 模拟器 |
|---|---|---|
| 三产品公开顶层类型，按 Core、Runtime、Mock 排列 | 24、10、1 | 24、10、1 |
| 普通导入访问内部类型、草稿版本和故障入口 | 10 项均拒绝 | 10 项均拒绝 |
| 显式导入 ChatSimulator，访问 FirstSendFault、testing、simulateMissingFile | 3 项允许 | 3 项均拒绝 |
| 逐一测试导入四个聊天模块及 GRDB | 5 项允许 | 5 项均拒绝 |
| 应用内 Mach-O 检查，排除测试插件 | 7 个文件，命中 11/11 个指定标记 | 1 个文件，命中 0/11，未发现测试插件或迁入测试资源包 |

复查首发拒绝、发件中断、漏推和缺件入口的编译条件及调用链。[宿主夹具](../Demo/Demo/Features/Chat/Environment/SimulatorFixtures.swift)和相应 SPI 受 Debug 与模拟器双重限制。Release 确实仍有内部 `MockIMProvider.Fault` 的 `reject`、`loseConfirmation` 名称。白盒测试用它们验证拒绝和确认丢失。[公开工厂](../Packages/ChatKit/Sources/ChatMock/LocalChatMock.swift)固定传入 `fault: nil`，包内不读取启动环境。保留这些内部测试行为。模拟器启动基准 `QLK_CHAT_LAUNCH_ACCOUNT` 另需 UUID 和已准备目录，不能选择发送故障。指定标记的扫描不代表清除了所有内部符号。

### M3 测试依赖和 K-R1

复查 DemoTests 直接选择的 GRDB 与三个产品，ChatStorage 由 ChatRuntime 引入。L 阶段 Debug 实际编译输入为 DemoTests 175、DemoUITests 55、MigrationTests 21、ChatRuntimeTests 3 份。M 阶段从正式包直接编译两个测试目标，单独验证宿主构建目录的模块可见性。当前工具链通过。ChatStorage 仍无独立产品，普通导入可解析模块名但不能使用内部存储实现。升级工具链时需重新验证传递可见性。两个宿主均不依赖白盒导入运行。

### M4 生命周期、异常保全和媒体日志

- 复核账号键与存储目录核验、排他锁、v5 主库检查、准备失败关池、登录替换、观察取消与待写入交接。账号关闭路径先停止服务，等已接收的保存和设置任务，关闭索引及主库后释放目录锁。宿主仍须在失败或退出后等待关闭。未改变原有输入栏、附件焦点、窗口协调和导航逻辑。
- 复核 [L5 隔离回退](#l5-验证记录)与 [L6 停写流程](#l6-交付与回退)。本轮仅重新执行残缺旧库保全和媒体相关测试。未对真实目录做备份、回退或并发写入试验。
- L-W2 复查 L 阶段 iPad 双窗口日志，6 条 `CVPixelBufferCreate -6680` 均为 RGBA。480×640、500×500、1280×590 各两条，与包内 live-photo.jpg、preview-image-01.jpg、preview-video-01.jpg 尺寸分别吻合。夹具显式创建缓冲区和 Live Photo 输出均指定 BGRA。仅凭尺寸和格式无法归因。原双窗口用例通过，未断言每个像素。保留风险，出现黑帧、缩略图缺失或播放失败时按这三组素材复核。

### M5 已修正的问题与最小回归

- `b87ae4e` 修正 [ChatLegacyMediaTests](../Packages/ChatKit/Tests/MigrationTests/ChatLegacyMediaTests.swift)。原有页面回读时第一份数据库仍开着，不能证明观察停止、连接池关闭后的重开行为。现在显式停止收件箱观察并关闭原池，用新实例回读完整时间线，再验证部分删除保留共享文件、删除最后引用后回收及外键完整性。未改变生产连接池、调度或检查器设置。
- iPhone 18 Pro 模拟器，iOS 27.3（24C64），ChatKit-Package Debug。执行 MigrationTests/ChatLegacyMediaTests 的 `oldFilesSurviveSweepAndRemainReadable(reopened:)` 两个参数和 `unsafeAndMissingPathsDoNotBlockOtherMessages()`，以及 ChatRuntimeTests/AccountIdentityTests 的 `truncatedLegacyFileIsNotBootstrapped()`。结果包共 **3 个方法、4 个实例通过，失败 0、跳过 0、运行时警告 0**。两个测试目标均有 App Intents 元数据跳过提示。L-W1 本轮未复现，未证明所有读池场景都无等待。
- `901214a` 补齐 M2、M3 的自动检查。未改生产逻辑，未重复运行 L 阶段 UI、双窗口、整套旧库或性能基准。未运行真机、最低系统、真实第三方 IM 或完整 UI 回归。

### M6 复现和后续决策

下列命令从仓库根目录执行。DD 指向 Demo 的构建目录，CACHE 指向与构建一致的 SwiftPM 依赖目录。Debug 对照使用标准 Demo 方案的 build-for-testing 产物。仅有 Release 目录时单独执行 Release 检查。

```bash
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" \
  -clonedSourcePackagesDirPath "$CACHE" -disableAutomaticPackageResolution -skipPackageUpdates \
  -jobs 5 COMPILER_INDEX_STORE_ENABLE=NO ARCHS=arm64 build
python3 -B Experiments/ChatMigrationRehearsal/audit_api.py "$DD" "$CACHE" --configuration Release --demo
python3 -B Experiments/ChatMigrationRehearsal/audit_api.py "$DD" "$CACHE" --configuration Debug --demo
python3 -B Experiments/ChatMigrationRehearsal/audit_tests.py
```

本机使用既有依赖缓存和已知工作区配置，构建时另传 `-skipMacroValidation -skipPackagePluginValidation`。独立示例改用 `-project Examples/ChatStandalone/ChatStandalone.xcodeproj -scheme ChatStandalone` 和独立目录。以上检查只覆盖模拟器产物。准备 PR 时重新确认主线增量和风险清单。若运行代码或工程发生变化，按受影响路径选择回归。正式发布、推送和合并分别等后续决定。

## L1 范围与回退点

迁移前只读查询 origin/main 为 `f41b2170751a2a2b1ffe35997af166cc86718d69`，与本地 main 一致。试验分支起点为同一提交。迁移前工作区干净，完整回退点为 `329da28`。保持原应用标识、账号目录、v5 数据结构、消息编码、模拟日志及媒体相对路径。无真实第三方 IM，无线上数据操作。

正式变更限当前分支。宿主与独立示例均通过相对路径消费仓库内的 [ChatKit](../Packages/ChatKit/Package.swift)。QuickLayoutKit 根产品与清单不依赖 ChatKit。仓库仍是一个工作区，未发布包、推送或合并。

## L2 测试目标与 K-R1

- `ea84a2b` 落实 [MigrationTests](../Packages/ChatKit/Tests/MigrationTests) 的直接模块依赖和资源声明。仅复制原素材中的 8 个测试文件，逐个比对内容一致。测试资源不随包产品交付。原 Demo 的完整媒体包继续用于界面展示。
- `7930888` 在 [Demo 工程](../Demo/Demo.xcodeproj/project.pbxproj) 将 GRDB 的直接产品引用从应用移到 DemoTests，测试同时直接选择三个聊天产品。ChatRuntime 的目标依赖包含 ChatStorage。宿主白盒测试经测试导入检查内部存储，未增加公开存储产品。新工具链变更可见性时优先把只依赖存储的检查移入包内。
- 7 份[共享测试辅助源码](../Packages/ChatKit/Tests/MigrationTests/Support)各保留一个文件，通过 SwiftPM 测试目录和 Xcode 同步组分别编入两个测试目标。测试用的旧适配器、注入式登录与模拟票据不会编入应用。样本导入测试复用正式的资源准备、持久化和释放路径。
- `93e04c3` 移除旧宿主差异、临时工程生成器及重复的测试夹具。保留基于固定 Git 对象的独立回退工具。历史演练步骤若需复现，使用 `329da28` 的完整工作副本。
- [工作区](../QuickLayoutKit.xcworkspace/contents.xcworkspacedata) 显式列出本地包，[Demo 共享方案](../Demo/Demo.xcodeproj/xcshareddata/xcschemes/Demo.xcscheme) 包含 DemoTests、DemoUITests、MigrationTests 和 ChatRuntimeTests。运行旧筛选命令时，迁入类使用 `-only-testing:MigrationTests/类名/方法名()`。原演练的 LegacyTests 只在临时兼容包内存在。

## L3 单一源码与编译输入

| 目标 | 实际源码份数 | 责任 |
|---|---:|---|
| ChatCore | 11 | 模型、公开语义及包内契约 |
| ChatStorage | 20 | v5 账号库、事务、搜索、媒体与恢复 |
| ChatRuntime | 11 | 客户端、会话、观察、草稿、发送和同步 |
| ChatMock | 2 | 本机模拟服务与日志 |
| Demo | 372 | 原 410 份扣除 36 份实现和 4 份模拟适配器，增加媒体草稿展示与模拟器夹具 |
| DemoTests | 175 | 原 167 份保留测试、7 份共享辅助文件与 1 份样本调用辅助文件 |
| MigrationTests | 21 | 14 份迁入测试和 7 份共享辅助文件 |
| ChatRuntimeTests | 3 | 账号标识、收件人和恢复验证 |
| DemoUITests | 55 | 原 UI 测试内容逐字节一致 |

按 Debug 模拟器的 SwiftFileList 核对路径与重复次数，剔除系统生成的资源访问器与本地化文件。试验包的 36 份同名实现和 8 份新增源码现为运行实现。生产构建不从 Git 提取旧源码，不运行迁移脚本，不创建第二套数据库。根包、工作区、Demo、本地包和独立示例的锁分别含 2、10、10、1、1 个条目，均与切换前一致。GRDB 为 7.12.0。

按迁移前 `329da28` 重新生成普通演练工程，剔除 ChatKit 模块导入行和文件首尾空白后，370 份应用源码及 167 份保留的原测试与演练版本一致。应用差异为 ChatDemoAssembly 的模拟器条件和新增的专用夹具。7 份辅助文件改为共享，SampleFixture 复用完整导入路径。没有批量改写其他 Demo 功能或替换系统手势。

## L4 宿主边界

[ChatDemoAssembly](../Demo/Demo/Features/Chat/Environment/ChatDemoAssembly.swift) 选择账号根、联系人、历史内容、语音回复与 LocalChatMock。[ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) 负责登录意图、窗口交接与退出。多个窗口共享 ChatSession，页面独立取消订阅。切换登录先移交页面待保存任务，再等待旧会话关闭。草稿队列与修订检查归 ChatDraftEditor，媒体导入展示、键盘、预览、阅读位置和手势归宿主。

**与临时演练的区别**　为让标准 Demo 测试方案直接复现原始 UI 故障路径，移除全局 CHAT_REHEARSAL 开关。仅 Debug 模拟器的 [SimulatorFixtures](../Demo/Demo/Features/Chat/Environment/SimulatorFixtures.swift) 通过 `@_spi(ChatSimulator)` 使用测试入口。首发拒绝需显式参数，中断和漏推按指定隔离账号注入，预览缺件限回归账号。包不读取宿主启动参数。Release 与设备构建不编入这些入口，普通调用方不能直接访问。SPI 依赖工具链，未作为公开兼容承诺。入口之外的应用源码只使用正常产品导入，不使用测试导入、手工包身份、GRDB 或 ChatStorage。

## L5 验证记录

Xcode 27.3、Swift 6、Debug、arm64、iOS 27.3 模拟器。使用专用结果目录、独立应用标识后缀和临时账号。未连接真实后台，未在日常账号目录执行迁移或还原。

- **包与回退**　首次编译发现共享重连方法重复，已移除测试原件中的重复定义。首轮有效运行 17 个方法、22 个实例全部通过。覆盖存储身份、中断与重连、旧媒体、配对媒体及三种目录的旧写新读、新写旧读。另有版本 0、99、5 的拒绝与保全样本。最终包副本定向复核 5 个方法、10 个实例通过，其中包含同一组 6 个回退与拒绝实例。不同结果的重复方法不叠加。
- **线程诊断**　旧媒体越界路径和首次重开样本分别在两次运行出现 GRDB Pool.get 优先级等待。将测试任务对齐用户发起级别并在重复打开前显式关闭先前的连接池。最终仅复测这两项，2 个方法、3 个实例通过，运行时警告 0。没有调整生产调度、GRDB 或关闭诊断。
- **普通接口**　基于最终包的 Debug 模拟器模块提取公开符号。ChatCore、ChatRuntime、ChatMock 顶层类型分别为 24、10、1，常规入口通过，9 个禁止访问项均拒绝。验证不包含 ABI 承诺、最低系统运行或真实 IM。
- **测试归属**　原始 181 份单测文件各有唯一归属。宿主 1340 个方法和 10917 次检查，迁入包 103 个方法和 781 次检查，UI 328 个方法和 2576 次检查。共享辅助函数按原文件归属计一次。20 项回归脚本离线测试通过，固定清单 46 项均能匹配。上述声明数量不代表执行数量。
- **编译**　修正模型成员、音频、设置与测试文件缺少的模块导入。初次目标图未发现包测试，已将包加入工作区并核对最终四个目标及 xctestrun。无效构建参数和失败的编译不计入验收。
- **正式方案**　在 iPhone 17 模拟器执行时，日志显示另一应用激活，出现按钮点击坐标无效与会话入口超时。中止本次运行，整组不计入通过数。改用空闲 iPhone 18 Pro 模拟器，以相同 xctestrun 和未修改的断言执行 16 个方法、19 个实例，失败 0、跳过 0、结果包运行时警告 0。9 个宿主方法、2 个包方法和 5 个 UI 方法均实际执行。覆盖组合输入焦点、媒体草稿保位、预览返回与缺件、重启恢复、漏推去重及重试原消息。控制台另有系统键盘及无障碍组件诊断，未发现 ChatKit 类重复加载、窗口转场不配对或约束冲突。
- **iPad 双窗口**　iPad Air 13 英寸（M4）模拟器使用临时多场景 Info.plist、随机账号与 `.P7LScenes` 标识，仅运行 DemoTests/ChatSceneTests/twoScenesHaveIndependentNavigation()。20.540 秒通过，覆盖独立导航、跨窗口草稿、发件保位与关窗重开。结果包运行时警告 0。控制台有系统键盘、触感和媒体日志，其中 `CVPixelBufferCreate -6680` 有 6 条，J 阶段同类日志有 7 条，不能据此判定媒体解码质量。
- **去重汇总**　按 rollback2、finalpkg、media、isolated、scenes 五份有效 xcresult 的测试标识与参数实例核对，合计 34 个不同方法、43 个实例通过，失败 0、跳过 0。前三组涉及分阶段调整，不能视为同一个最终二进制的全量测试。原 iPhone 17 中断结果单列，不纳入通过数。

iPad 验证沿用 [双场景脚本](../Scripts/test-chat-scenes.sh) 的临时配置和随机账号，选择上述单个测试方法。五份结果保留在本轮本机临时目录，未加入版本管理。

### 复现与选测

从仓库根执行以下只读核对和隔离准备。回退验证需要本地存在 `f41b217` 的完整 Git 对象。

```sh
python3 -B Experiments/ChatMigrationRehearsal/audit_tests.py
python3 -B -m unittest Scripts/test_chat_regression.py
compat=$(python3 -B Experiments/ChatMigrationRehearsal/prepare.py)
(cd "$compat" && xcodebuild -scheme ChatKit-Package -destination "platform=iOS Simulator,id=$PHONE" -parallel-testing-enabled NO -only-testing:LegacyTests test)
```

`PHONE` 取空闲 iPhone 模拟器 UDID。正式工程用 `QuickLayoutKit.xcworkspace` 的 Demo 方案执行 build-for-testing，设置独立 `-derivedDataPath` 和 `QLK_SCENE_TEST_SUFFIX=.P7L`。随后使用同一份 xctestrun 和 test-without-building，按风险选取以下标识。独立包模块生成后可运行 `python3 -B Experiments/ChatMigrationRehearsal/audit_api.py "$DD" "$CLONES"`。第二个参数对应自定义依赖检出路径，使用默认路径时省略。

| 测试目标 | 本次正式方案选取的方法 |
|---|---|
| DemoTests | ChatAudioAttachmentTests/realEditorDeletionAndMarkedTextPreserveFocusAndLayout()、ChatBootstrapTests/startsFreshAndKeepsNewEdits()、ChatDraftTests/sharedRestoredFileSurvivesDiscard(leased:)、ChatDraftTests/draftAfterConversationRemoval(reopenedByMessage:)、ChatFullscreenLayoutTests/containerResizePreservesBottomAndReadingPosition()、ChatMediaTests/draftReadyUpdateKeepsCellAndVisibleAnchor()、ChatStoredDraftTests/seedOnceAndContinueMockSequence()、ChatStoredInteractionTests/storedVoiceReply(succeeds:)、ConversationDirectoryTests/disconnectedWindowFlushesDraftBeforeLogout() |
| MigrationTests | ChatWindowTests/separateReadingWindowsShareCommittedMessages() |
| ChatRuntimeTests | AccountIdentityTests/legacyKeepsItsExactSpelling() |
| DemoUITests | ChatAttachmentPreviewUITests/testPhotoAndDocumentDraftReturnPreservesTextAndFocus、ChatAttachmentPreviewUITests/testQuickLookFallbackAndUnavailableFile、ChatDatabaseUITests/testInterruptedSendRecoversOnceAcrossRelaunches、ChatDatabaseUITests/testMissedReplyReplaysOnceAcrossRelaunches、ChatMessageMenuUITests/testFailureMenuRetriesSameMessage |

## L6 交付与回退

代码由本地包维护，后续不再同步两套聊天实现。正式工程若需退回，先停止所有账号写入与后台活动，等待草稿、设置和会话关闭。保存完整现场，包括主库、仍存在的 WAL 和 SHM、媒体、壁纸、模拟日志、账号标记及新增消息标识。用新数据副本验证 `329da28` 的旧 Demo 可读，再整体回退应用、测试与工程引用。旧程序不会遵守新锁，禁止与新版并行写同一目录。旧版不兼容时保留新旧两份现场，禁止直接覆盖或重放未知结果请求。

本轮不含真实用户目录备份和回退、真机、全部手势、VoiceOver、最低运行系统、Release 性能和真实服务联调。发布配置、默认产品依赖和残余风险复核见 [M 阶段](#p7-m-迁移后复核)。未对外发布、推送或合并。

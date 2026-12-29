# 聊天模块化验收报告

2026-12-29 · `codex/chat-modularization` · 基线 `e60277f` · E12 代码 `581c134` · E16 代码 `1a33e03`

## P7-E13 至 E18 修复与复审

[PR #6](https://github.com/astralchen/QuickLayoutKit/pull/6) · [首次审查](https://github.com/astralchen/QuickLayoutKit/pull/6#pullrequestreview-6542943479) · [验收清单](ChatModularizationChecklist.md#pr-6-审查与复验) · [风险清单](ChatModularizationRisks.md#pr-6-修复与复核条件)

### 修复前后对照

以 `f591222` 的运行时代码加两个正式测试为起点。iPhone 17 模拟器 iOS 27.3，Debug、arm64，固定锁文件、禁用并行测试。`red.xcresult` 中两个方法均失败，共 6 处断言失败。首次审查的临时诊断有 3 处失败，正式用例扩大了拖动接管和时间线检查范围，计数分开。

| 问题 | 修复前 | 修复后 |
|---|---|---|
| [PR6-R1](https://github.com/astralchen/QuickLayoutKit/pull/6#discussion_r5084243374) · `23537ee` | 提交遮挡变化后未贴底，下一轮拖动后首条阅读消息也被替换 | [主动跳转](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift#L954)及[开始拖动](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift#L484)丢弃未提交的旧位置。原有视口逻辑在提交时重新采样。没有新操作时继续按消息身份和偏移保位 |
| [PR6-R2](https://github.com/astralchen/QuickLayoutKit/pull/6#discussion_r5084243380) · `1a33e03` | 等待中的时间线未结束，收件箱旧迭代器及两个旧序列的新迭代器均返回了快照 | [停服](../Demo/Demo/Features/Chat/Services/ChatService.swift#L158)同步禁止登记、结束等待并取消观察。已排队的设置写入仍完成。重新登录同一账号时旧序列结束，新服务可以读取首帧 |

### E16 定向回归

`green.xcresult` 覆盖 iPhone 17 上的 8 个方法，全部通过。其中一个参数化方法包含两个实例，合计 9 个实例。

| 套件 | 方法与覆盖 |
|---|---|
| [ChatFullscreenLayoutTests](../Demo/DemoTests/ChatFullscreenLayoutTests.swift) | `jumpAndDragBeforeViewportCommit()`、`containerResizePreservesBottomAndReadingPosition()`。真实窗口内驱动无动画跳转、拖动开始回调与列表滚动，另验容器横竖尺寸变化。未注入物理触摸 |
| [ChatMessageDeletionTests](../Demo/DemoTests/ChatMessageDeletionTests.swift) | `deletionKeepsReadingAnchorWhenRowsAboveOrAnchorAreRemoved()`。删除上方、当前和末条消息，核对历史位置及跳转后连续三帧 |
| [ChatTimelineTests](../Demo/DemoTests/ChatTimelineTests.swift) | `stopEndsExistingAndDeferredSnapshots()`、`independentSnapshotsAndReadFailure()`、`incomingDuringAnchorObservation(count:)`（38、58）。覆盖无消息唤醒、延迟迭代、独立取消、删除代次错误与来信交接 |
| [ChatAccountTests](../Demo/DemoTests/ChatAccountTests.swift) | `concurrentCloseWaitsForAcceptedWrites()`、`expirationAndRelogin()`。覆盖并发关闭、排队写入及同账号重新登录 |

`ipad.xcresult` 在 iPad Pro 13 英寸（M5）、iOS 27.3 上运行 [twoScenesHaveIndependentNavigation()](../Demo/DemoTests/ChatSceneTests.swift)，1/1 通过，24.418 秒。按 E5 方式临时启用双场景，使用独立应用后缀和 UUID 账号。覆盖两批来信、分页衔接、跳回末条、另一窗口保位、草稿冲突、删除重建、断开重开与换号。

修复后两份结果包合计 9 个方法、10 个实例，0 失败、0 跳过、0 构建警告、0 运行时警告。控制台仍有系统键盘日志。修复前失败不计入通过数。本机证据目录为 `/private/tmp/qlk-pr6-e13/`。

### 第二次代码复核

**两项首次审查问题在已验证范围内均已修复，未发现新增阻塞项。** 本次只审查并更新 PR，暂不合并。附件预览曾偶发超时，继续按 E-R2 跟踪。

- [观察登记](../Demo/Demo/Features/Chat/Repositories/ChatTimeline.swift#L12)使用每次登录独有的实例。`@unchecked Sendable` 的共享可变状态只有观察登记表，由 `NSLock` 保护。异步调度的观察启动与停服互斥，锁外取消及唤醒。迭代器持有独立注销凭据，终止回调弱引用凭据，释放一个窗口不终止其他窗口。
- 每个迭代器由 GRDB 直接产生去重后的值，只缓冲最新一帧。等待前后分别检查任务取消与停服，防止缓冲尾帧泄出。服务停止正常结束迭代，调用方主动取消仍抛出取消错误，活动会话读取失败向上传递。仓储直接观察有自己的生命周期，页面继续使用服务入口。
- 复核 `ChatEnvironment.close` 先停服再等待保存、最后关库的顺序，以及离线重连、重新登录的不同边界。E8-R1 的示例筛选与续号代码未变。保留自有 SQLite / GRDB、模拟后台及宿主场景配置。
- 36 份运行时源码按 E10 的 Swift 6、iOS 15 模拟器目标和警告视为错误条件重新生成模块。174 份聊天源码与 Debug 编译清单一致，225 个本地化键与 `main` 一致。本轮未跑全量 UI、真机、Release 性能或独立包消费，未重复附件预览专项。

## 历史送审记录

**E12 分支送审结论**　现有 Demo 目标内的 P7-A 至 E 累计变更可进入分支审查。E8 确认的启动序号问题已经修复。未发现其他阻塞本轮交付的问题。附件预览曾出现一次关闭超时，仍按[剩余风险](ChatModularizationRisks.md)追踪。暂缓独立消费试验、发布和合并。

[实施记录](ChatDatabaseAndIMImplementation.md#p7-e7-至-e12-累计审查与版本整理) · [拆包方案](ChatModularizationPlan.md) · [验收清单](ChatModularizationChecklist.md#p7-e7-至-e12-累计验收) · [依赖清单](ChatPackageInventory.md)

## PR #6 首次正式审查

**首次审查结论为暂缓合并**。[送审版本](https://github.com/astralchen/QuickLayoutKit/pull/6) `2ee82e8` 的代码仍为 `581c134`。E12 的结果只涵盖当时选定的用例。当时两项时序问题均已复现，未对 `main` 做相同时序对照，不能据此判定首次引入版本。

- **E8-R1**　逐项比对 `ChatSampleImport`、删除保留字段与模拟端续号。只有序号非空、双端标识一致且完整匹配会话及 `seq - 1` 的示例才抬高起点。前缀相似或无序号的普通来信不计入。沿用 E12 的相似前缀与重开续号证据。
- **账号与取消**　登录请求代次、退出清理窗口及等待上次关闭的路径仍在。环境先停服务，等待窗口与设置等已接收的保存任务，再关闭索引和连接池。目录和时间线主动取消各自任务，迭代器在等待数据库前后检查任务取消。单窗口取消与服务整体停止的覆盖范围不同。
- **阅读位置**　原 E5 双窗口删除与 E9 末条跳转覆盖历史锚点。此次另测视口已捕获而布局尚未提交的间隙。现有修复只清理历史锚点，视口仍有独立的恢复路径。

### 新增时序诊断

iPhone 17 模拟器，iOS 27.3，Debug。构建成功，0 个构建错误和警告。两个临时 Swift Testing 方法均失败，3 处断言失败，0 跳过。诊断源码与结果包仅在本机临时目录保存。此次没有重复全量回归、iPad 双窗口、真机或 Release 测试。

| 诊断 | 复现步骤与实际结果 | 证据边界 |
|---|---|---|
| PR6-R1 · `jumpWhileResizing()` | 在模拟器 UIWindow 上展示 60 条消息，滚到索引 20。底部遮挡 70 pt 时调用 `prepareForViewportChange()`，无动画跳到末条并确认贴底，再把遮挡改为 134 pt。350 ms 后纵向偏移由 2395 跳至 5818 又退至 2395，目标底部为 5882 pt | [主动跳转](https://github.com/astralchen/QuickLayoutKit/blob/f591222e29390ddb53ba2f6f810f8b10ce0268ba/Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift#L950)未作废[视口恢复](https://github.com/astralchen/QuickLayoutKit/blob/f591222e29390ddb53ba2f6f810f8b10ce0268ba/Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift#L273)所用的位置。验证了单窗口组件时序，尚未测量实际键盘或多窗口触发频率 |
| PR6-R2 · `snapshotAfterStop()` | 隔离账号停用自动回复，保留收件箱序列及已消费首帧的迭代器。先排队设置手动未读，等待 `stop()` 返回再放行写入。重新调用 [observeInbox](https://github.com/astralchen/QuickLayoutKit/blob/f591222e29390ddb53ba2f6f810f8b10ce0268ba/Demo/Demo/Features/Chat/Services/ChatService.swift#L538) 如期被拒绝，但原迭代器和用旧序列新建的迭代器均收到手动未读 | [迭代器](https://github.com/astralchen/QuickLayoutKit/blob/f591222e29390ddb53ba2f6f810f8b10ce0268ba/Demo/Demo/Features/Chat/Repositories/ChatTimeline.swift#L12)只感知消费任务取消。验证范围为停服后、关库前，调用方未主动取消。时间线同构路径仅静态审查。未发现跨账号展示证据 |

## E7 范围和版本

`git ls-remote origin refs/heads/main refs/heads/codex/chat-modularization` 返回 main 的 `e60277f61c24a755b16c00a46a8fdd9f12e3f761`，没有同名远端模块化分支。本地 main、origin/main 和起始 HEAD 一致。

工作区初始有 92 项修改、2 项删除、16 项未跟踪，共 110 个路径，其中聊天实现 90、测试 14、文档 6。本轮另建本报告和风险清单。按 `git diff --no-renames` 统计，累计 112 个路径。默认重命名识别会合并草稿文件迁移的两个路径。没有改变包、工程、锁文件、资源、表结构、正式场景配置或外部依赖。

- [ChatDraftFiles](../Demo/Demo/Features/Chat/Storage/ChatDraftFiles.swift) 的恢复实现与原 Support 版本一致。页面存储协议和编辑队列归 [DatabaseDraftStore](../Demo/Demo/Features/Chat/Environment/DatabaseDraftStore.swift)。
- [ChatOutbox](../Demo/Demo/Features/Chat/Repositories/ChatOutbox.swift) 保留原 ChatUploadProgress 的编码字段及解码。上传进度与资源映射同事务提交，仍验证消息、尝试标识和任务状态。

## E8 数据和账号

| 审查对象 | 核对结果 |
|---|---|
| 数据库与媒体 | 保留账号目录算法、建库及迁移入口。草稿版本和删除代次分别校验，文件缓存校验后替换。示例预筛选后在写事务内复核，其他消息先到达时回滚本批副本 |
| 服务与模拟端 | 本机媒体能力来自模块内协议。普通事件串行处理，授权过期可中断等待。重试仍检查消息身份、查询状态和幂等能力。日常入口继续装配本机模拟端 |
| 账号生命周期 | 切换先撤下旧窗口，登录请求标识阻止旧结果覆盖。窗口断开移交写入，关闭任务等待已接收的设置、删除、草稿和断开窗口写入，再关索引与主库 |
| 观察取消 | 窗口各持有迭代器，取消前后检查任务状态。服务停止后拒绝新订阅，页面切换取消旧任务。读取错误可见，失效代次按会话重建处理 |

### E8-R1 示例序号起点

[示例仓库](../Demo/Demo/Features/Chat/Repositories/ChatSampleImport.swift)原查询按 `sample.v1.*` 前缀分组取最大序号。用内存 SQLite 执行原 SQL，示例序号为 1 的会话混入普通消息后返回 8，另一会话仅有无序号来信时返回 NULL。原代码按非可选 Int64 读取，存在重开失败风险。复现的是查询结果，未观察到用户数据损坏。

`581c134` 只统计非空序号、两端标识相同且符合会话与零基下标规则的示例记录。没有重写已有消息或清空数据库。新用例从真实仓库插入示例和两类普通来信，验证只返回 `a → 1` 且保留 b 的未读。原示例导入用例核对 98 条样本和后续模拟发送。修改示例命名时须同步调整读写规则和测试。

## E9 界面与宿主

按 Apple HIG 的[滚动](https://developer.apple.com/design/human-interface-guidelines/scroll-views)、[分栏](https://developer.apple.com/design/human-interface-guidelines/split-views)和[焦点](https://developer.apple.com/design/human-interface-guidelines/focus-and-selection)复核现有 UIKit 路径。场景与标签状态由宿主提供。保留原生滚动、返回和选区处理，没有为未复现的超时增加延迟、额外点击或强制聚焦。

- 跳到末条推进定位版本，旧快照无法覆盖新的阅读意图。无新定位时删除仍保留原消息或相邻项。E9 重跑单窗口删除及主动跳转。双窗口沿用 [E5 的首次失败与修复后记录](ChatModularizationChecklist.md#e5-ipad-双窗口)，本轮没有修改场景或定位实现。
- 图片关闭以及文档预览切后台再激活后，均不重新点击输入栏即可续写。会话退出、切换标签或来源失效时，预览代次校验阻止旧回调恢复焦点。后者为源码复核，未逐项重跑 UI。

## E10 依赖与编译

Demo Debug 实际 413 份 Swift 输入中，聊天占 174 份，工作树、编译输入和清单一致。共 26 个显式导入模块。Controllers、Views、ViewModels 无 GRDB 导入或直接仓库、数据库访问。数据库、仓库、存储和服务不导入 UIKit。宿主仍持有导航、本地化事务、音频和权限。核对 225 个 `imessage.`、`chats.` 前缀字符串及其出现次数与基线一致，包含辅助功能标识，不等于翻译键数量。

按 [C6 命令](ChatModularizationChecklist.md#c6-独立编译和模拟器验收)在 29 份输入上加入 Services 全部 5 份和 ChatEnvironment、ChatAccountSession。启用 `-D DEBUG` 及 `-enable-upcoming-feature` 的 InferIsolatedConformances、MemberImportVisibility、NonisolatedNonsendingByDefault。Swift 6、`arm64-apple-ios15.0-simulator`、警告视为错误，36 份源码生成模块成功。仅使用隔离 GRDB 模块和 SDK，未验证独立包链接、外部访问控制或 iOS 15 运行行为。

## E11 本地提交

| 提交 | 内容 |
|---|---|
| `b9da23b` | 语义模型、IM 契约、附件编解码和本机媒体范围 |
| `7fc46e7` | 草稿恢复、编辑桥接和示例导入 |
| `36d7a95` | 文案、资源包、壁纸存储与展示 |
| `1e3e684` | 媒体缓存、发件事务、观察类型与服务订阅 |
| `f5a88a6` | 账号生命周期、模拟端装配和窗口数据观察 |
| `eb0f05c` | 宿主窗口策略、媒体授权和界面本地化 |
| `a134d74` | 末条校准、删除与主动定位交错回归 |
| `581c134` | 示例序号筛选与新增回归 |

对照提交前源码快照核验全部 104 个实现和测试路径。按最终源码运行验证，未逐个重建中间提交。文档另行提交。

## E12 本轮模拟器证据

iPhone 17，iOS 27.3（24C64），arm64 Debug，`QuickLayoutKit.xcworkspace`，Demo Scheme。固定已有锁文件，关闭并行测试，单次 `xcodebuild test`。使用临时账号及包内素材。下表每行可作为一个 `-only-testing` 选择器。

| 完整标识 | 结果 |
|---|---|
| `DemoTests/ChatStoredDraftTests/sampleFloorIgnoresLookalikeMessages()` | 通过 |
| `DemoTests/ChatStoredDraftTests/seedOnceAndContinueMockSequence()` | 通过 |
| `DemoTests/ChatAccountTests/concurrentCloseWaitsForAcceptedWrites()` | 通过 |
| `DemoTests/ChatTimelineTests/independentSnapshotsAndReadFailure()` | 通过 |
| `DemoTests/ChatMessageDeletionTests/deletionKeepsReadingAnchorWhenRowsAboveOrAnchorAreRemoved()` | 通过 |
| `DemoUITests/ChatAttachmentPreviewUITests/testPhotoAndDocumentDraftReturnPreservesTextAndFocus` | 通过 |

`xcresulttool` 核对 6/6 通过，失败 0、跳过 0、构建和结果包运行时警告均为 0。控制台有模拟器系统组件日志。本机临时证据 `/private/tmp/qlk-e7.tmeP8l9e/review.xcresult` 和 `review.log` 不随仓库交付。

### 前序证据

| 阶段 | 当时记录 | 本轮使用范围 |
|---|---|---|
| [B6](ChatModularizationChecklist.md#b6-模拟器证据) | 17 个方法，18 个实例 | 载荷、协议能力与故障路径 |
| [C6](ChatModularizationChecklist.md#c6-独立编译和模拟器验收) | 22 个方法，34 个实例 | 事务、媒体及索引恢复 |
| [D6](ChatModularizationChecklist.md#d6-编译与模拟器证据) | iPhone 账号服务 29 个方法，34 个实例 | 登录、重连及旧回调 |
| [E6](ChatModularizationChecklist.md#e6-编译与复用) | 分轮 34 个方法，38 个实例 | 双窗口、语言、权限和交互 |

前序验证有交集，未累加到本轮。没有新增真机、全量 UI、Release 性能、十万行压测或真实 IM 联调。进入独立消费试验前仍需明确复用场景与授权。

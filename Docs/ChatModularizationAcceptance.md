# 聊天模块化验收报告

2026-12-29 · `codex/chat-modularization` · 基线 `e60277f` · 代码版本 `581c134`

**E12 分支送审结论**　现有 Demo 目标内的 P7-A 至 E 累计变更可进入分支审查。E8 确认的启动序号问题已经修复。未发现其他阻塞本轮交付的问题。附件预览曾出现一次关闭超时，仍按[剩余风险](ChatModularizationRisks.md)追踪。暂缓独立消费试验、发布和合并。

[实施记录](ChatDatabaseAndIMImplementation.md#p7-e7-至-e12-累计审查与版本整理) · [拆包方案](ChatModularizationPlan.md) · [验收清单](ChatModularizationChecklist.md#p7-e7-至-e12-累计验收) · [依赖清单](ChatPackageInventory.md)

## PR #6 首次正式审查

**当前结论为暂缓合并**。[送审版本](https://github.com/astralchen/QuickLayoutKit/pull/6) `2ee82e8` 的代码仍为 `581c134`。E12 的结果只涵盖当时选定的用例。下文两项时序问题均已复现，尚未修复，未对 `main` 做相同时序对照，不能据此判定首次引入版本。

- **E8-R1**　逐项比对 `ChatSampleImport`、删除保留字段与模拟端续号。只有序号非空、双端标识一致且完整匹配会话及 `seq - 1` 的示例才抬高起点。前缀相似或无序号的普通来信不计入。沿用 E12 的相似前缀与重开续号证据。
- **账号与取消**　登录请求代次、退出清理窗口及等待上次关闭的路径仍在。环境先停服务，等待窗口与设置等已接收的保存任务，再关闭索引和连接池。目录和时间线主动取消各自任务，迭代器在等待数据库前后检查任务取消。单窗口取消与服务整体停止的覆盖范围不同。
- **阅读位置**　原 E5 双窗口删除与 E9 末条跳转覆盖历史锚点。此次另测视口已捕获而布局尚未提交的间隙。现有修复只清理历史锚点，视口仍有独立的恢复路径。

### 新增时序诊断

iPhone 17 模拟器，iOS 27.3，Debug。构建成功，0 个构建错误和警告。两个临时 Swift Testing 方法均失败，3 处断言失败，0 跳过。诊断源码与结果包仅在本机临时目录保存。此次没有重复全量回归、iPad 双窗口、真机或 Release 测试。

| 诊断 | 复现步骤与实际结果 | 证据边界 |
|---|---|---|
| PR6-R1 · `jumpWhileResizing()` | 在模拟器 UIWindow 上展示 60 条消息，滚到索引 20。底部遮挡 70 pt 时调用 `prepareForViewportChange()`，无动画跳到末条并确认贴底，再把遮挡改为 134 pt。350 ms 后纵向偏移由 2395 跳至 5818 又退至 2395，目标底部为 5882 pt | [主动跳转](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift#L950)未作废[视口恢复](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift#L273)所用的位置。验证了单窗口组件时序，尚未测量实际键盘或多窗口触发频率 |
| PR6-R2 · `snapshotAfterStop()` | 隔离账号停用自动回复，保留收件箱序列及已消费首帧的迭代器。先排队设置手动未读，等待 `stop()` 返回再放行写入。重新调用 [observeInbox](../Demo/Demo/Features/Chat/Services/ChatService.swift#L538) 如期被拒绝，但原迭代器和用旧序列新建的迭代器均收到手动未读 | [迭代器](../Demo/Demo/Features/Chat/Repositories/ChatTimeline.swift#L12)只感知消费任务取消。验证范围为停服后、关库前，调用方未主动取消。时间线同构路径仅静态审查。未发现跨账号展示证据 |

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

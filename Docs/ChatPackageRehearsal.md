# P7-H4 至 H6 聊天模块迁移演练验收报告

2026-12-30 · `codex/chat-standalone-trial` · [拆包决策](ChatPackageDecision.md) · [风险清单](ChatPackageRisks.md) · [验收清单](ChatModularizationChecklist.md#p7-h-候选修正与迁移计划)

本报告记录 H 阶段的历史结果。[I 阶段验收](ChatPackageHostAcceptance.md)已使用普通宿主复验，调整了旧库回读测试优先级，并将兼容测试生成脚本更新至 44 份候选源码清单。

**结论为暂缓正式拆包。** 两个宿主可以在受控工程中各自编译同一套核心源码，原有 v5 样本可以回退。完整 Demo 仍需包内身份和内部接口。现有应用继续使用 Demo 原件、自有 SQLite 与本机模拟后台。此次未改变正式工程的构建输入、包产品、数据库或发布状态。

## H4 单一源码演练

### 隔离条件

以 `f41b2170751a2a2b1ffe35997af166cc86718d69` 的 Demo 和工作区 H3 候选为输入。工作区试验内容尚未提交，仅检出该提交无法重建候选包。使用 Xcode 27.3、Swift 6、Debug、arm64，iPhone 17 模拟器运行 iOS 27.3。四个包模块的编译目标均为 `arm64-apple-ios15.0-simulator`，独立 App 目标为 iOS 17，未获得 iOS 15 运行证据。只用临时目录与合成账号。

- 仓库外另建工作区，使用独立 DerivedData 和 `com.sondra.H456Trial`，本地包使用相对路径。将 [36 份原件](ChatPackageOwnership.md)移出副本的同步目录，原件没有参加新 Demo 编译。两个宿主都解析到同一个演练包路径，未使用源码链接、构建时复制、双写或双读。
- 对照两边实际的 `.SwiftFileList`，按标准化路径和出现次数逐项核对。根 QuickLayoutKit 没有新增聊天依赖。根、工作区、Demo 工程及独立工程的解析锁分别核对 2、10、10、1 个依赖条目，版本和修订一致，GRDB 为 7.12.0。
- 只在实验副本恢复原 Mock 的两个 Debug 模拟器故障点，限定 `-chat-database-session`。一个在客户端提交后暂停发送，一个在模拟日志写入回复后漏推。未把进程参数或故障开关加到仓库的候选包。

| 编译输入 | 演练结果 |
|---|---|
| Demo 应用 | 410 → 374，差集与 36 份原件完全一致 |
| ChatCore / ChatStorage / ChatRuntime / ChatMock | 两个工程各为 10 / 20 / 8 / 2，40 份路径一致，每个目标内没有重复项 |
| DemoTests / DemoUITests | 181 / 55 份测试源码均保留。12 份单测文件的 30 处 `Demo.Attachment` 限定改为 `ChatCore.Attachment`。编译文件数和运行用例数分开统计 |

### 正式接入仍受阻的原因

先后发现导入缺失、成员构造器默认只在模块内可用，以及测试直接限定原模块名。为区分行为兼容与接口可用性，只在诊断副本给 Demo 和 DemoTests 添加 `-package-name chatkit`，让它们以同包身份编译。测试目标还需 `@testable`。演练包有 16 份文件与 H3 候选不同，包含运行时和模拟端的包内可见性、媒体与设置等构造器、开库目录预检和故障注入。宿主另按 UTF-8 原字节比较复用账号。没有扩大仓库中候选包的公共接口。

独立示例保持普通外部身份。使用演练模块再执行一次无包身份的 `swiftc -typecheck`，`ChatClient` 与 `LocalChatMock.backend()` 可解析，以下六项分别报不可见。没有将诊断用参数或可见性调整当作正式接入方案。

| 依赖 | 正式迁移前的处理 |
|---|---|
| ChatEnvironment、ChatService | 让宿主只交付账号与生命周期意图，包负责开库、排队写入、停服、锁释放和旧订阅结束 |
| ChatMessageRepository、ChatDatabase | 向宿主提供草稿修订、设置、媒体及查询结果。仓储与 SQL 断言放到包内测试，禁止公开连接池和主库路径 |
| ChatTimeline | 提供稳定 ID、分页、锚点与删除代次。列表滚动、输入法和焦点仍由宿主处理 |
| MockIMProvider | 通过模拟工厂装配，隔离媒体权限及故障时点。保留跨进程行为验证，不公开内部模拟实现 |

独立工程 `ChatStandaloneTests` 的 `roundTrip()`、`windowsAndAccounts()` 通过，覆盖公开客户端收发、重开、观察取消和账号切换。示例只验证文本接口。Demo 仍使用原有宿主装配，无法从示例结果推导完整 Demo 已通过公开接口接入。

## H5 旧库兼容与回退

在另一份仓库外的 H3 包副本单独加入 LegacyTests，避免 Demo 的临时可见性及启动参数影响结论。旧版取自指定 Git 提交的 36 份原件，只编入测试模块。新版走 `ChatClient.open` 和 `LocalChatMock.backend(autoReply: false)`。同一进程分时访问同一路径，关闭连接后才交接。这里验证源码级回退，没有安装或降级真实用户应用。

1. 旧仓储和旧模拟端写入一条未读、一条带已读回执的消息、一项待发任务、媒体消息、带音频的草稿和自选壁纸。移除导入源，关库后备份整个账号目录，保留独立的 `mock.db`。
2. 新版在原目录恢复待发任务，新增一条文本，按时间线对比前三条原 ID 及新增 ID。关闭后再次打开，同步离线确认和游标，再完全关闭。没有通过恢复备份抹去新版写入。
3. 旧版直接读回四条文本及 ID、已读状态和未读数 1。发件任务为 0，模拟日志 4 条，旧待发请求仅出现 1 次。消息和回执游标分别为 4 和 3。旧版可恢复修订号 1 的草稿、媒体和壁纸字节，文件索引反查及对新增文本的搜索各命中 1 项。主库仍为 v5，完整性及外键检查通过。

| 参数化方法 | 样本 | 结果 |
|---|---|---|
| `rollback(path:)` | `Chat/Local`、`Chat/Sessions`、`Chat/Sessions/Providers/<范围摘要>` | 3/3，通过原路径回退。第三项由测试构建范围根，验证存储布局，未连接外部服务 |
| `preserveRejected(version:)` | 非空无版本、未知版本 99、v5 错绑账号 | 3/3，均返回 `storage`，原版本、账号和哨兵表内容保留，没有新建 mock.db |

**运行警告**　初轮及扩展轮均在 Local 样本看到一次 GRDB 读池线程优先级警告。扩展轮定位到 GRDB 7.12.0 的 `Utils/Pool.swift` 第 97 行，User-initiated 等待 Default。没有证据将其归因于具体宿主调用或判定为界面卡顿。保留告警，后续在串行低负载条件下单独采样。未修改依赖、优先级或诊断配置。

**适用范围**　附件使用合成字节验证持久化和引用，未验证音视频解码。样本验证了已有修订及原目录后向读取，未穷举所有格式、损坏磁盘、旧进程同时持锁、真实安装降级或最低系统。重新派生索引不能恢复丢失的主库或模拟日志。正式试切前仍须停写并备份完整目录，遇到异常按[停止与回退](ChatPackageMigrationPlan.md#停止与回退)执行。

### 复现旧库验证

仓库根目录运行下列命令。脚本读取固定提交中的旧文件和当前候选包，只在新建临时目录内写入。选用本机可用的 iOS 16 及以上模拟器。若切换了候选版本，需重新记录版本和结果。

```sh
trial=$(python3 Experiments/ChatMigrationRehearsal/prepare.py) && cd "$trial" &&
xcodebuild -scheme ChatKit-Package -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.3' \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  -parallel-testing-enabled NO -only-testing:LegacyTests test
```

[准备脚本](../Experiments/ChatMigrationRehearsal/prepare.py)重新生成的源码、测试、清单和锁文件已与实测副本逐一比对。[样本断言](../Experiments/ChatMigrationRehearsal/RollbackTests.swift)独立存放，未加入正式产品或候选包的构建输入。

## H6 验收与正式拆包决策

Demo 选择直接受影响的七项单测和三项 UI 测试，测试在同包身份的隔离副本上执行。保留 UIKit 生命周期、原生输入和辅助功能标识，未调整手势、键盘或预览转场来规避失败。

| 测试 | 验证目的 |
|---|---|
| ChatAccountTests 的 `switchAccountsKeepsDataAndJobsSeparate()`、`concurrentCloseWaitsForAcceptedWrites()` | 切换账号时的数据库、草稿、媒体、回执和任务隔离，关闭等待已入队写入 |
| ChatAdapterTests 的 `switchesBackendsWithoutSharingState()`、ChatProviderContractTests 的 `accountMediaAccessFollowsProvider()` | 使用本地替身验证后台范围及媒体权限 |
| ChatSearchIndexTests 的 `missingCheckpointRow()` | 受损搜索进度和索引恢复 |
| ChatFullscreenLayoutTests 的 `containerResizePreservesBottomAndReadingPosition()` | 容器变化时保留底部与阅读位置 |
| ChatAudioAttachmentTests 的 `realEditorDeletionAndMarkedTextPreserveFocusAndLayout()` | 编辑器删除、组合输入、布局与焦点 |
| ChatDatabaseUITests 的 `testInterruptedSendRecoversOnceAcrossRelaunches`、`testMissedReplyReplaysOnceAcrossRelaunches` | 终止重开后只恢复一次发送，漏推补回后不重复产生未读 |
| ChatAttachmentPreviewUITests 的 `testPhotoAndDocumentDraftReturnPreservesTextAndFocus` | 图片与文档预览、后台激活、关闭后继续编辑 |

**计数**　独立示例 2 项、回退套件 2 个参数化方法共 6 个实例、隔离 Demo 10 项。合计 14 个方法、18 个实例通过，失败 0、跳过 0。同一方法的初轮诊断不另计。没有运行完整 Demo 回归、iPad 真实双场景、最低系统、真机、性能专项或外部 IM 联调。

本机临时结果位于 `/private/tmp/qlk-h456.9iFL0XXD` 下的 `example.xcresult`、`rollback4.xcresult`、`demo1.xcresult`。按 `xcresulttool get test-results summary` 核对方法数，按 `get test-results tests` 核对参数实例和运行警告。Demo 和独立示例结果中均无运行警告。构建排错、负向类型检查不计作测试通过。临时目录不作为长期依赖。

**验收边界**　上述行为验证成立于试验条件。完整 Demo 通过普通产品接入的条件未满足。正式拆包按[H6 决策](ChatPackageDecision.md#h6-正式拆包决策)暂缓，继续以原工程为维护来源。

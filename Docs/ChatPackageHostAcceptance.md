# P7-I 普通外部宿主接入验收报告

> 以下为迁移前的阶段记录。P7-L 的正式归属及验证命令见[本地包迁移验收](ChatPackageMigrationAcceptance.md)。旧生成器与补丁可在迁移前提交 `329da28` 中复查。

2026-12-30 · `codex/chat-standalone-trial` · 基线 `f41b217` · [正式拆包决策](ChatPackageDecision.md#i6-正式拆包复核) · [剩余风险](ChatPackageRisks.md)

本页保留 I 阶段实测。当前生成器已在 [P7-J](ChatPackagePreflight.md) 恢复原 Demo 方案和宿主单测，故障演练改用编译条件。复现当前版本请使用 J 阶段步骤。

**完整 Demo 应用已通过普通外部宿主接入演练。** 隔离副本使用原有界面、资源、自有 SQLite 和本机模拟后台。原仓库 Demo 仍使用原件。完整应用可构建，定向交互已通过，尚未完成旧内部测试的整体迁移和全量交互验收。

## I1 定位并处理 H-W1

对 [H5 旧库样本](ChatPackageRehearsal.md#h5-旧库兼容与回退)的旧版准备、新版恢复与关闭、旧版回读分别加临时标记。Local 在旧版读取回执游标期间出现等待，位于消息游标断言之后、创建旧模拟端之前。调用栈指向 LegacyTests 的 GRDB 7.12.0 `Pool.get`，位置为 `GRDB/Utils/Pool.swift:97`。检查器报告用户发起级别线程等待默认级别线程。此证据能定位等待区间，不能确定每次连接持有者或用户界面的停顿时长。

| 对照 | 结果 |
|---|---|
| 阶段标记，原有两个游标断言 | 三路径 3/3，Local 有 1 条警告 |
| 尝试合并游标查询 | 3/3，仍有 1 条警告，撤回实验性合并 |
| [旧库回读任务](../Experiments/ChatMigrationRehearsal/RollbackTests.swift#L75)显式使用 userInitiated，与 GRDB 默认读任务一致 | 连续两轮各 3/3，均无运行时警告。最终兼容套件同样未再报告 |

只调整回退测试的校验任务。保留检查器、原有查询和断言，不改变数据库配置、连接池大小、应用调度或第三方源码。移除诊断标记。H-W1 在该路径关闭，未做真机性能推断。

## I2 登录与观察

- [ChatSession](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift)与原文本入口 ChatClient 共同使用账号目录校验及排他锁。各窗口共享登录，独立取消观察。退出时等待已接收的设置、草稿与断开窗口的写入，再关索引、主库和锁。准备失败也须关闭后才能重开。
- [ChatUpdates 与会话操作](../Packages/ChatKit/Sources/ChatRuntime/ChatSessionAPI.swift)交付语义值，区分关闭、输入错误、离线、冲突及结果未知，保留任务取消。等待登录不会把底层服务交给调用方。过期回调、登录意图与场景切换由宿主协调。
- [初始化入口](../Packages/ChatKit/Sources/ChatRuntime/ChatBootstrap.swift)接受联系人、可见列表、按需准备的历史与释放回调。空白、重复、本人或未逐字节匹配的可见键在写入联系人标记前拒绝。准备期间已有消息则保留新消息。普通入口不读取 Demo 进程参数。

## I3 分页、搜索与会话管理

[会话摘要和历史页](../Packages/ChatKit/Sources/ChatCore/ChatHistoryPage.swift)携带删除代次、未读和草稿，游标的存储字段限制在包内。保持原有锚点、读取上下文、已读、重试、转写、清空和搜索路径。恢复阅读位置时传入原代次。会话删除与设置共用顺序队列，清空消息保留壁纸。窗口保留选中项、阅读位置、确认、滚动和搜索跳转职责。

## I4 草稿、媒体与模拟端

[ChatDraftEditor](../Packages/ChatKit/Sources/ChatRuntime/ChatDraftEditor.swift)按编辑页绑定会话，共用保存、恢复与提交顺序。冲突时由宿主明确确认替换版本。提交前给窗口末条请求标识，失败撤销等待，成功推进修订。会话壁纸由 ChatWallpapers 按账号保存和定位。语音合成与示例资源来自宿主，模拟端复用只读媒体并生成独立回复身份。测试用字节样本验证复制和引用，不代表音视频解码验收。

## I5 完整应用与独立示例

Xcode 27.3，iPhone 17 模拟器，iOS 27.3，arm64，Debug，Swift 6。使用临时工作区、独立构建目录及 `com.sondra.P7ITrial`。保持 UIKit 原生输入、返回、辅助功能标识及原有 UI 测试断言。未修改原 Demo 源码、工程、根包或解析锁。

| 检查 | 结果 |
|---|---|
| 应用身份 | 普通导入 ChatCore、ChatRuntime、ChatMock。无手工包身份、测试导入、SPI、ChatStorage 或 GRDB 导入。最终工程移除了应用对 GRDB 的直接产品链接，保留工程解析引用 |
| 实际编译清单 | Demo 410 → 370，移出 36 份实现和 4 份旧契约夹具。DemoUITests 55/55 份源码保留。两个宿主的 ChatCore / ChatStorage / ChatRuntime / ChatMock 各为 11 / 20 / 11 / 2，普通模式 44 份源码逐份相同且各编译一次 |
| 编译反证 | 普通模块可访问 ChatClient 和 LocalChatMock。直接引用 ChatEnvironment、ChatService、ChatMessageRepository、ChatDatabase、MockIMProvider、ChatTimeline 得到 6 个预期错误。部分旧类型已被新 API 替换，此检查仅针对所列名称 |
| 依赖 | 根包、工作区、Demo 工程、独立工程的锁分别比较 2、10、10、1 个条目，版本与修订相同。ChatStorage 仍无独立产品 |
| 测试归属 | ExternalChat 方案只运行原黑盒 UI 测试。旧 DemoTests 源文件保留，未宣称该目标可以直接跨包编译。四份旧模拟适配器随 LegacyTests 编译，未执行全部旧契约测试 |

### 定向验证结果

| 结果包 | 覆盖 | 方法 / 实例 |
|---|---|---|
| finalapi | 包内账号、收件人、恢复 8 项。旧 → 新 → 旧 Local、Sessions、Providers 及异常保全 3 组 | 10 / 14 |
| consumer4 | [原文本入口](../Examples/ChatStandalone/Tests/ChatClientTests.swift)两项和[外部会话测试](../Examples/ChatStandalone/Tests/ChatSessionTests.swift)四项。覆盖目录互斥、两路观察首帧后单路取消、关闭重开、联系人拒绝后重开、翻页及锚点、搜索与未读、附件草稿冲突和发送、删除重建后拒绝旧设置 | 6 / 6 |
| demoapi | 普通包。testPhotoAndDocumentDraftReturnPreservesTextAndFocus 和 testAccountRoundTripAcrossProcesses，原生预览返回后输入及 A → B → A 重启隔离 | 2 / 2 |
| faults2 | 隔离故障副本。testInterruptedSendRecoversOnceAcrossRelaunches 和 testMissedReplyReplaysOnceAcrossRelaunches，中断发送和漏推跨多次重启各恢复一次 | 2 / 2 |

按 xcresult 汇总 **20 个方法、24 个实例通过，失败 0，跳过 0，最终四个结果包运行时警告 0**。诊断轮及重复构建不累计。首次移除直接链接时临时工程格式无效，修正后通过 plutil 与构建。强化取消用例时 Swift 6 拒绝跨任务传递迭代器，已改为第二个任务独占迭代器并用首帧信号同步。上述构建失败没有计入通过数。

先完成普通模式两条 UI，再移除应用直接 GRDB 链接并运行故障模式。最后收紧首批联系人输入校验后重跑独立接口测试，并恢复原样候选包完成普通工程构建和文件核对。未重复跑不涉及非法联系人输入的 UI 或旧库套件。构建中的 AppIntents 元数据跳过提示与线程检查器分开统计。

## I6 复现与决策

在仓库根目录执行，脚本从固定提交导出基线并打印新的临时工程路径。两种模式共用隔离 Bundle ID，按顺序运行并使用各用例的随机测试账号。

```sh
python3 -B Experiments/ChatMigrationRehearsal/prepare_demo.py
python3 -B Experiments/ChatMigrationRehearsal/prepare_demo.py --faults
python3 -B Experiments/ChatMigrationRehearsal/prepare.py
```

前两项打开输出目录中的 QuickLayoutKit.xcworkspace，选择 Demo 和模拟器（I 阶段方案名为 ExternalChat），分别运行表中对应的 UI 方法。独立工程在同目录 Examples/ChatStandalone，选择 ChatStandaloneTests。第三项按[回退步骤](ChatPackageRehearsal.md#复现旧库验证)选择 LegacyTests 和 ChatRuntimeTests。

生成脚本（基线 `329da28` 的 `prepare_demo.py`）仅向新目录应用宿主差异（基线 `329da28` 的 `ExternalHost.patch`）。普通模式不改变候选包。I 阶段使用临时故障差异，现已由[宿主夹具](../Demo/Demo/Features/Chat/Environment/SimulatorFixtures.swift)替代。首发失败和预览资源缺失开关本轮未单独执行。新目录已比对宿主源文件、工程、方案和夹具差异。停止试验只需停止运行临时工程。

**建议进入测试归属和公开接口收敛阶段，暂缓正式迁移。** 未覆盖全量 DemoTests、iPad 双场景、最低系统、真机、Release 性能及真实第三方 IM。原 Demo 仍为唯一生产来源。后续按[正式条件](ChatPackageDecision.md#i6-正式拆包复核)逐项收口。

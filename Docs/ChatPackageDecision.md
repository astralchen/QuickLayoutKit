# P7-G 至 L6 聊天模块正式拆包决策报告

2026-12-29 · `codex/chat-standalone-trial` · [风险清单](ChatPackageRisks.md) · [迁移方案](ChatPackageMigrationPlan.md) · [验收清单](ChatModularizationChecklist.md#p7-g-交付决策)

## L6 正式落地

**2026-12-30 已在当前分支正式接入仓库内 ChatKit。** 用户授权范围限本地源码包和 Demo 接入。见[迁移验收](ChatPackageMigrationAcceptance.md)。数据库、账号服务与模拟端由包维护，界面与系统交互由宿主维护。未授权独立仓库、公开版本、推送或合并。旧版切换依据仅用于回溯。

## K6 迁移前决定

**2026-12-30 仓库内本地包迁移准备通过，正式执行待授权。** [版本复核](ChatPackageMigrationDecision.md)以 `ac5519b` 为可复现基线。只考虑无界面聊天核心、自有存储、运行服务与本机模拟后台。保持原 Demo 为当前唯一生产实现。

正式替换按[切换清单](ChatPackageMigrationPlan.md#k5-正式迁移验收和异常回退)逐项验收，特别核对测试目标依赖、单一写入方与备份可恢复性。发布、独立仓库和第三方 IM 不包含在本决定内。以下阶段结论保留为历史记录。

## J6 正式迁移决策

**2026-12-30 继续保持隔离候选。** [验收记录](ChatPackagePreflight.md)已将内部测试归属、正式应用访问边界及故障配置分开核验。原始测试文件清单、普通产品消费和模拟故障机制已具备复现步骤。数据库及本机模拟端无需切换供应商。

- **进入正式迁移的条件**　另行确认迁移范围，在最新目标提交上核对固定基线差异、保留所有测试断言与资源、落实可撤销的单一源码归属。切换前备份完整目录并确认只有一个写入方。
- **当前限制**　内部测试通过测试导入使用候选模块。旧注入协议用 FixtureAccountSession 验证，应用本身只使用本机模拟端。尚未承诺发布 API、最低系统实机兼容或其他 GRDB 版本。
- **交付边界**　若后续批准，先按[单次切换计划](ChatPackageMigrationPlan.md#j6-正式切换前的执行顺序)落地仓库内本地包。版本发布、独立仓库和真实后台均单独决策。本轮不变更原工程和主分支。

## I6 正式拆包复核

**2026-12-30 决定先完成测试归属与 API 审查，暂缓正式拆包。** [普通宿主演练](ChatPackageHostAcceptance.md)已消除 H6 的应用编译权限阻塞。完整 Demo 与独立示例都能用同一套候选源码，旧库回退样本通过。已有证据支持继续准备无界面源码包。

| 条件 | I6 判断 |
|---|---|
| 应用消费与存储隔离 | 通过。主应用只选三个产品。数据库连接、仓储、具体模拟端与 IM 协议保持内部可见。自有数据库和本地模拟端满足当前范围 |
| 原有交互、账号与恢复 | 定向通过。普通路径与故障副本分开计数。旧 DemoTests 的内部依赖和专用模拟夹具尚未全部归属，正式替换前需补齐 |
| 可持续维护 | 待完成。原 Demo 仍为唯一生产实现。正式切换需按最新基线复核 36 份原件差异，在一次可回退变更中取消重复成员与临时适配补丁 |
| 发布条件 | 待定。复核导出类型、账号关闭义务、错误语义、最低系统和版本责任。真实第三方 IM 联调不作为本机模拟端交付前提 |

后续顺序见[迁移计划](ChatPackageMigrationPlan.md#i-阶段之后的准备)。本轮不迁移生产数据，不发布、不推送、不合并。下文保留 H6 与 G 的当时判断。

## H6 正式拆包决策

**暂缓正式拆包，保留现有 Demo 为唯一生产来源。** 2026-12-30 的[迁移演练报告](ChatPackageRehearsal.md)显示，两套工程的 40 份运行源码逐一相同，合成 v5 样本允许直接退回旧读写实现。完整 Demo 依赖同包编译权限、存储类型及测试故障入口，普通外部宿主无法按现有公共 API 复现这条路径。不能把诊断参数或整批扩大访问范围作为发布方案。

- 保留无界面源码包方向。独立文本应用优先使用 ChatRuntime 和 ChatMock。ChatCore 的直接产品声明暂留，ChatStorage 不作为公共产品。保留自有数据库、模拟后台及 GRDB 7.12.0。真实 IM 联调不作为前置条件。
- 下轮先用普通宿主验证账号开关、订阅取消和分页锚点，再按草稿、媒体、设置与搜索逐项补齐必要的语义接口。原生 UI、输入法和场景路由继续归宿主。内部 SQL 及故障测试随实现归属迁入包内。禁止通过公开仓储或传送数据库连接解决调用缺口。
- 重审条件为两个普通宿主使用同一套源文件、无需特殊编译身份、恢复故障可注入且有权限隔离、旧库回退及受影响的 Demo 交互均有对应结果。确认交付范围、负责人、最低运行系统和依赖兼容承诺。未具备条件前不更换编译输入、不发布。
- [G-R3](ChatPackageRisks.md) 仍阻止正式迁移。G-R4 的 v5 样本验收完成，真实切换与并发访问限制保留。GRDB 读池警告单独跟踪。

## G 阶段历史结论

**2026-12-30 后续进度**　[候选修复和宿主设计](ChatPackageMigrationPlan.md#h1-至-h3-实测记录)已完成。G-R1、G-R2 在候选包验收通过，当时 G-R3、G-R4 仍阻止正式切换。下方保留 G 阶段的历史观察与决策。

**建议暂缓正式拆包。** 保留本地无界面客户端及模拟后台的技术方向。当前 Demo 继续维护原件，独立工程限于验证。先处理账号标识和错误分类，再验证 Demo 能否通过有限的接口保留现有行为。不会因本报告自动启动迁移、发布或合并。

## G1 复用需求和审查范围

实际用途是让另一个 iOS 应用提供账号、私有目录及原生界面，复用自有 SQLite 数据库、文本收发、恢复和本机模拟。独立示例已经验证接入路径。尚无第二个产品的功能承诺，也未确定独立版本负责人。即使没有第二个产品，也可以由明确的独立交付需求支持立项。真实第三方 IM 联调不作为条件。

本次核对本地 `main`、`origin/main` 与 HEAD 均为 `f41b2170751a2a2b1ffe35997af166cc86718d69`。审查对象包括未跟踪文件。G 开始时有 3 份已修改文档、3 份新增文档、43 份包文件和 9 份示例文件。只看提交差异会漏掉整个试验。未重新查询网络远端。

| 比对范围 | 结果 |
|---|---|
| [候选包](../Packages/ChatKit/Package.swift) | 40 份运行源码共 5,856 行，另有清单、解析锁和一份包内测试。四份新增入口为 ChatBackend、ChatClient、ChatMessages、LocalChatMock |
| 36 份同名源文件 | 逐份对照 main。忽略新增的 ChatCore、ChatStorage 导入和 `package` 修饰，26 份相同，8 份只补显式构造器，另 2 份见下文。主库建表、事务及账号目录算法在前一组 |
| [时间线](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift#L196) | 补构造器及与正文同序的 message_id 数组。公开迭代器按数量检查并配对。正式实现宜将 ID 和正文放在同一个行投影中，避免将来两次排序不同但数量相同 |
| [模拟端](../Packages/ChatKit/Sources/ChatMock/MockIMProvider.swift) | 移除了两个模拟器启动开关。原 [跨进程测试](../Demo/DemoUITests/ChatDatabaseUITests.swift#L91) 仍依赖 QLK_CHAT_MISSED_REPLY 和 QLK_CHAT_HOLD_SEND。迁移时须在隔离测试装配中保留相同故障时点 |
| [独立工程](../Examples/ChatStandalone/README.md) | 检查工程、Scheme、Info.plist、解析锁、入口、页面、两份测试与说明。相对路径接入，无符号链接。当前包和示例构建输入逐字节匹配 F 阶段仓库外最终副本 |

## G2 依赖和公共 API

| 目标 | 文件数 | 直接依赖及判断 |
|---|---:|---|
| ChatCore | 10 | Foundation、CoreGraphics。对外只有 ChatBackend，语义类型和 IM 协议限包内 |
| ChatStorage | 20 | ChatCore、GRDB 和系统模块，包括媒体所需的 AVFoundation、ImageIO。无 UI 依赖，仍有媒体成本 |
| ChatRuntime | 8 | ChatCore、ChatStorage、GRDB。仅 [ChatEnvironment](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift) 导入 GRDB，准备失败和停服均直接关池。先将关闭职责下移再考虑删除直接依赖 |
| ChatMock | 2 | ChatCore、GRDB。可独立维护模拟日志，不读客户端主库。工厂只提供自动回复选项 |

四个运行目标无环。根包没有指向候选包的依赖。三个库产品在 SwiftPM 中分别可选，但包外只有 [LocalChatMock](../Packages/ChatKit/Sources/ChatMock/LocalChatMock.swift) 能构造可用的后台。仅选择运行时的应用不能自行构造后台。保持这个权限边界，不扩大本机文件访问能力。

**实际编译检查。** 复核 F 的公开符号图，顶层类型为 ChatBackend、ChatClient、ChatClientError、ChatMessages、ChatMessageSnapshot 和 LocalChatMock，存储目标零公开符号。用独立模块 OutsideClient、Swift 6、arm64 iOS 15 模拟器目标对已构建模块执行 `swiftc -typecheck`。仅显式导入 Foundation、ChatRuntime 和 ChatMock 的打开、观察、发送、按 ID 读取和关闭示例通过。另一份输入尝试直接构造 ChatBackend 或使用 IMProvider、ChatDatabase、ChatService、MockIMProvider，五处均按预期拒绝。该检查验证 Swift 可见性，未验证从工程移除 ChatCore 产品后的链接结果。

[公开客户端](../Packages/ChatKit/Sources/ChatRuntime/ChatClient.swift) 能完成文本消息事务入队、有界最新页观察和并发关闭。发送返回值仅表示已落盘，确认、送达、已读分开处理。观察保留独立取消和最新帧缓冲。默认 50、上限 10,000 是试验约定，未测上限内存。快照只给富文本纯文、文案键或附件类别。尚无目录、锚点分页、会话删除代次、草稿修订及批量媒体提交等对外能力。

## G3 恢复、一致性和交互证据

**本轮只新增一次模拟器诊断。** 在仓库外复制当前包和工程，临时替换副本中的无宿主测试文件。使用 Xcode 27.3、Swift 6.4.4、iPhone 17、iOS 27.3、Debug、随机根目录，关闭自动回复。运行 `ChatStandaloneTests/observePublicBoundary()`，xcresult 确认执行 1、通过 1、失败 0、跳过 0。断言覆盖普通会话入库和原账号重开。以下两项由日志记录，诊断成功不表示缺陷已修复。

| 编号 | 操作与结果 | 判断 |
|---|---|---|
| G-R1 | 以 U+00E9 打开账号，向 peer 写一条。保持客户端打开，再以 U+0065 U+0301 打开同一根目录。Swift 字符串判等为真，第二次打开成功且读到 0 条。按原拼写重开仍有 1 条，ID 一致 | [目录](../Packages/ChatKit/Sources/ChatStorage/ChatAccountDirectory.swift#L8)按原始 UTF-8 摘要隔离，[登录复用](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift#L40)使用字符串相等。实际文件锁分别生效。相同业务身份是否允许两种表示尚无明确约定，存在历史分散风险。未观察到原记录丢失 |
| G-R2 | 账号和会话 ID 相同，观察首帧为空，发送非空文本得到 `backendUnavailable`。同一客户端对普通会话发送正常 | [仓储](../Packages/ChatKit/Sources/ChatStorage/ChatMessageRepository.swift#L16)在入队前拒绝自发消息。客户端把 IMFailure.invalidContent 一并映射成后台不可用。应在入口区分无效收件人，避免调用方重连或重试 |

**既有证据。** 重新读取 F 的三份 xcresult，公开契约与重启 UI 共 3 项，包内断线及丢确认恢复 1 项，输入栏修正后另复验同一条 UI。均通过，未重计为 G 新增。F 的[仓库外启动和构建成本](ChatStandaloneAcceptance.md#f5-仓库外消费与成本)有效，未重复测量。Demo 对比 main 和 E16 代码 `1a33e03` 无变更，沿用 [E16 定向记录](ChatModularizationAcceptance.md#e16-定向回归)。未重跑 Demo、真机或完整手势回归。

## 界面审查 · ChatStandalone

### 结论

作为 iOS 原生文本消费示例，完成度良好。核心任务是让接入方确认本地收发、已读和账号上下文。复核依据为 [UIKit 页面代码](../Examples/ChatStandalone/App/ChatViewController.swift)、F 阶段最终 Release 截图和重启用例。没有据此推断完整 Demo 的手势体验。

### 改进项

**中等优先级 · 阅读位置。** 示例在每次快照时整表刷新，仅在接近末尾时跟随新消息。历史超过观察上限时，首条被移出窗口可能改变用户正在阅读的位置。这是代码审查发现的风险，当前两条消息的截图无法验证。参考 Apple HIG [Scroll views 的 Best practices](https://developer.apple.com/design/human-interface-guidelines/scroll-views)，保留系统滚动手势，自动滚动应帮助定位。若扩大示例用途，再验证回执交错、首条移出、用户拖动和主动跳转。正式宿主继续保留既有锚点和分页。

### 保留项

导航标题显示当前账号，消息含文字状态及可读辅助标签。输入栏跟随键盘布局指南，正文使用系统字体，F 复验覆盖输入框宽度和至少 44 点高度。保留这些行为。最大辅助字号、VoiceOver 实际朗读、深色外观、中文组合输入、附件预览后焦点和 iPad 多窗口未在 G 重测。

## G4 单一源码和兼容条件

[现有装配](../Demo/Demo/Features/Chat/Environment/ChatDemoAssembly.swift#L46)会引导联系人、导入示例、按系统版本配置语音回复。独立示例走空库。直接换成试验入口会遗漏这些行为。Demo 独立 Xcode 目标也无法直接使用包级类型。

排除上述 36 个原件后，对 Swift 文件按完整标识符扫描 ChatService、ChatEnvironment、ChatDatabase、ChatMessageRepository、ChatAccountBackend、MockIMProvider、ChatTimeline、ChatSnapshots。命中 10 份 Demo 业务源码、27 份 DemoTests。另有 25 份 DemoTests 直接导入 GRDB，两组有重叠。该统计仅定位调用点，未将文本命中当成编译错误数。逐项处理见[迁移方案](ChatPackageMigrationPlan.md)。

包声明 Swift tools 6.2，根包 6.3，均保留原工具版本。应用与包部署目标 iOS 15，工程测试目标 iOS 17。完整聊天 UI 沿用 iOS 26 可用性判断。当前实测仅 iOS 27.3 模拟器。Demo、包及示例的 GRDB 精确版本 7.12.0 和 revision 一致。首次迁移冻结数据库 v5、目录、载荷、游标和依赖版本，先完成同一份隔离数据的旧版写入、新版读写、旧版再读验证。

## G5 分项决定

| 对象 | 本次决定 | 重新评估条件 |
|---|---|---|
| ChatRuntime 与 ChatCore | 保留候选实现。优先评估以运行时为接入入口，暂不承诺单独的契约产品 | 关闭 G-R1、G-R2，验证宿主接口和产品选择。若要隐藏 Core 产品，先解决 ChatBackend 的公开类型归属及包外链接 |
| ChatStorage | 保留内部目标，自有 SQLite / GRDB 继续使用 | 内部统一开关库，兼容样本和回退验证通过。不单独发布数据库 API |
| ChatMock | 保留本机模拟工厂和独立日志，随客户端一起验证 | 保证测试故障、种子、语音和媒体权限不退化。无真实 IM 依赖 |
| UIKit 与独立示例 | 原有 UI 继续由 Demo 维护，示例只验证消费 | 有第二套具体 UI 需求时再决定复用范围。当前不提取 ChatUI |

## G6 最终决策和责任

**G6 当时仅建议做 P7-H1 至 H3 的修正与验证。** 当时以 F 为基线冻结试验副本。后续结果见[H6 正式拆包决策](#h6-正式拆包决策)。若停止试验，保留报告，另行决定是否移除副本。不得将两套代码作为长期版本独立演进。

建议由聊天模块维护方负责核心、数据兼容和版本记录，Demo 维护方负责宿主行为和交互验收，交付负责人确认支持范围与发布。以上是职责建议，尚未指定个人。重新决策需要明确交付需求和负责人、前四项阻塞风险关闭、迁移演练与回退证据齐备。正式迁移、发布、推送及合并分别等待授权。

本机临时证据位于 `/private/tmp/qlk-g.hZxqlyPh`。包括 `audit.py`、归一化差异、`Consumer.swift`、`Denied.swift`、`Examples/ChatStandalone/Tests/DecisionProbe.swift`、`probe.log` 和 `probe.xcresult`。临时目录可能回收，诊断步骤和结果已在本报告保留。

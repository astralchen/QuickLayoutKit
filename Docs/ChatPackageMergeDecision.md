# P7-Q · PR #7 最终合并决策记录

2026-12-30（北京时间） · [PR #7](https://github.com/astralchen/QuickLayoutKit/pull/7) · [实施记录](ChatDatabaseAndIMImplementation.md#p7-q1-至-q5-最终合并决策) · [验收报告](ChatPackageMigrationAcceptance.md#p7-q-读池优先级专项) · [风险清单](ChatPackageRisks.md)

## Q6 正式合并结果

**已合并。** 2026-12-30 15:00:19（北京时间），GitHub 返回 MERGED。[正式提交 0abf103](https://github.com/astralchen/QuickLayoutKit/commit/0abf103ba72432810c0bac8106b856a8f3eab79a) 采用下文的 Squash 中文标题及正文。Q1 至 Q5 保留合并前的版本快照。

| 核对项 | 执行结果 |
|---|---|
| 最终增量 | 在 5384e3f 后追加测试修正 086cb8a 及决策文档 818a64d。共 6 份文件，新增 141 行、删除 3 行。最终候选共 24 个提交、250 份文件，新增 6,312 行、删除 1,343 行 |
| 合并前状态 | PR 正文已更新并回读。基线仍为 f41b217，锁定来源 818a64d。非草稿，MERGEABLE / CLEAN，三条讨论全部解决。检查运行、提交状态记录及 Actions 运行均为 0，未将空状态计作 CI 通过 |
| 正式结果 | 唯一父提交为 `f41b2170751a2a2b1ffe35997af166cc86718d69`。最终试合并提交 `d46bc2a84c2aa861d002ba3741b794074f7d0b38`、候选和正式提交的文件树均为 `08b902480b5f4645fcdb8ed8ee8e0b96d4b984a8` |
| 同步与保留 | 本地 main 与 origin/main 同步至 0abf103。保留本地及远端 codex/chat-standalone-trial 于 `818a64dbef3619b8529eaccbd35861341e41b7f2`。未发布版本 |
| 验证范围 | 复核原依赖结果包与测试源码，运行源码树相对第二次审查未变。合并后核对提交、文件树和差异格式，不重复运行模拟器。保留[原风险边界](ChatPackageRisks.md) |

## Q1 远端版本与累计差异

以下数据对应远端已审查版本，均不含 Q 阶段本地增量。

| 核对项 | 结果 |
|---|---|
| 基线 | 本地 main、origin/main、远端 main、PR 基线和共同祖先均为 [f41b217](https://github.com/astralchen/QuickLayoutKit/commit/f41b2170751a2a2b1ffe35997af166cc86718d69) |
| 来源 | 本地 HEAD、上游跟踪引用、远端 codex/chat-standalone-trial 及 PR 头均为 [5384e3f](https://github.com/astralchen/QuickLayoutKit/commit/5384e3ffd7931de4d760dd73b333885ce0c17fb7)。领先 22 个提交，落后 0 个，合并提交 0 个 |
| GitHub 试合并 | 临时提交 `1a2f8a734ffa8e746d0536943148146ba8d8708c` 的父提交依次为上述基线和来源。结果树与来源树均为 `27137e6beef6fa3f162731102c875b6eb87422c4`，不能用该临时提交代替正式 Squash 提交 |
| 合并状态 | OPEN，非草稿，MERGEABLE / CLEAN。仓库允许 Squash，未开启自动合并及合并后自动删除分支。查询时 main 未受保护，适用分支规则为空 |
| 评审与检查 | [首次审查](https://github.com/astralchen/QuickLayoutKit/pull/7#pullrequestreview-6556270988)的 3 条讨论均已回复并解决。[第二次审查](https://github.com/astralchen/QuickLayoutKit/pull/7#pullrequestreview-6556464218)绑定 5384e3f，状态 COMMENTED，未取得正式批准。检查运行、提交状态记录和 Actions 运行均为 0，空状态汇总显示 pending，未计作 CI 通过 |

对 `git diff main...5384e3f` 按重命名目标目录统计，共 **249 份文件，新增 6,174 行、删除 1,343 行**。以下涵盖 [F 至 N 阶段整理](ChatPackagePreMergeReview.md)、O 阶段审查和 P 阶段修复。

| 目录 | 新增 | 修改 | 重命名 | 删除 | 复核内容 |
|---|---:|---:|---:|---:|---|
| Demo | 3 | 117 | 0 | 3 | 原库、偏好及媒体模型迁入包。窗口和导航、输入、权限、图片预览仍由宿主管理。22 份聊天 Views 排除 import 和空行后内容一致，DemoUITests 未变 |
| Packages | 28 | 0 | 51 | 0 | 44 份运行源码。ChatCore、ChatRuntime、ChatMock 为产品，ChatStorage 限包内。移出 Demo 的 36 份实现逐一核对唯一归属，4 份测试适配器只进测试支持目录 |
| Examples | 10 | 0 | 0 | 0 | 独立 iOS 文本示例、工程、测试及接入说明。完整媒体交互仍以 Demo 验收为准 |
| Experiments | 4 | 0 | 0 | 0 | 固定基线回退工具、API 和测试归属审计，未向 Demo 引入第二套实现 |
| Scripts | 0 | 4 | 0 | 0 | 回归清单、测试目标及性能脚本。回归脚本单测 20/20，46 项隔离选择器中包内 28 项、宿主 18 项 |
| QuickLayoutKit.xcworkspace | 0 | 1 | 0 | 0 | 工作区接入本地包。根 Package.swift、Package.resolved、Sources 与 Tests 不变 |
| Docs | 15 | 13 | 0 | 0 | 实施、迁移、审查、验收及风险材料 |
| 合计 | 60 | 135 | 51 | 3 | 五份依赖锁的条目分别与 K 阶段一致，GRDB 仍为 7.12.0。八份测试媒体与原件逐字节一致，累计差异未发现数据库、构建缓存或用户工程状态文件 |

## Q2 至 Q3 读池评估与必要修正

[独立对照](ChatPackageMigrationAcceptance.md#p7-q-读池优先级专项)复现了离线媒体测试的默认任务优先级和 GRDB 获取队列之间的差异。修正仅作用于该测试入口，保持步骤、断言、生产任务、读池容量、依赖和检查器不变。原依赖定向复验 3 方法、4 实例通过，无运行时警告。未发现需要改动产品调度的证据。

## Q4 合并依据与保留风险

- [O-R1 至 O-R3](ChatPackageMigrationAcceptance.md#p2-至-p4-修复与复验)已完成异常空库保全、设置回调内关库、最终释放模拟日志及临时断线重连验证。P 阶段去重 29 个方法、39 个实例通过，包含跨进程 A → B → A。Q 的 4 个实例均与已有用例重叠，不与 P 或 L、M 阶段相加。
- K-R1 保留工具链升级时复验宿主测试传递导入的要求。L-R1 沿用 M 阶段的 Release 模拟器检查，P、Q 未改故障编译条件。Q 未重跑 Release、全量 UI、真机或性能基准。
- L-W1 的已复现测试路径通过复验。生产高并发等待仍需按场景诊断。L-W2 的 iPad 像素缓冲区日志缺少归因，出现黑帧、缺图或播放失败时追查。L-R2 仅验证隔离副本的兼容与回退。
- 范围限仓库内本地包、自有 v5 数据库与本地模拟后台。最低系统、设备归档、长期对外 API 承诺和真实账号目录切换不在本次验收范围。

## Q5 Squash 中文提交说明

建议标题

```text
将聊天核心、自有数据库与模拟后台迁入仓库内 ChatKit 本地包（#7）
```

建议正文

```text
统一 Demo 和独立 iOS 示例的聊天实现，保留宿主的窗口、输入、预览及权限交互。
提供 ChatCore、ChatRuntime 和 ChatMock，保持 ChatStorage 在包内，不改变根产品依赖。

保留账号目录、v5 主库、消息编码与媒体路径，完善账号互斥、观察取消和关库交接。
拒绝异常空库覆盖已有账号，分离设置持久化与宿主通知，最终退出时释放本地模拟日志。
保留断线重连、失败重试、草稿恢复和跨窗口设置顺序。

迁移白盒测试和隔离资源，补充外部宿主、旧库回退、媒体恢复及故障入口验证。
同步实施方案、验收证据和已知风险，继续使用自有数据库及模拟后台。
```

### 执行前复核与回退

1. 获授权后提交并推送 Q 阶段测试和文档，更新 PR。核对 `5384e3f` 之后只有预期增量，重新获取实际 PR 头、基线、试合并树、检查和讨论状态。基线或产品变更时按差异重新评审并按需补测。
2. 若出现新阻断意见、检查失败、合并冲突、账号串库、数据丢失或交互回退，暂停合并。确认满足条件并获合并授权后，锁定复核过的最新头提交执行 Squash。保留来源分支，不发布版本。
3. 合并后核对正式提交的唯一父提交为执行时主线，文件树与最终试合并树一致，再快进同步本地 main。仅有测试与文档变化且运行源码树一致时，无需重复完整回归。
4. 需要回退时先停止写入并完成关库，保存最新主库、WAL、SHM、媒体、壁纸、模拟日志和账号标记。在最新副本验证迁移前实现可读，再整体回退代码。旧程序不遵守新锁，禁止并行写入或用旧备份覆盖新数据。

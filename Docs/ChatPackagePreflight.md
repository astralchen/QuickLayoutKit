# P7-J 正式迁移前隔离验收

> 以下为迁移前的阶段记录。P7-L 的正式归属及验证命令见[本地包迁移验收](ChatPackageMigrationAcceptance.md)。旧生成器与补丁可在迁移前提交 `329da28` 中复查。

2026-12-30 · `codex/chat-standalone-trial` · 固定基线 `f41b217` · [测试归属和兼容策略](ChatPackageTestOwnership.md) · [风险](ChatPackageRisks.md) · [切换与回退](ChatPackageMigrationPlan.md#j6-正式切换前的执行顺序)

本轮仅在仓库外生成临时工程。使用自有 SQLite、GRDB 7.12.0、本机模拟后台、随机账号及包内媒体。原 Demo、根包、工作区和依赖锁保持原状。使用 Xcode 27.3、Swift 6、Debug、arm64 和 iOS 27.3 模拟器。测试按风险选取，未执行真机、Release 性能、最低系统、全量 UI 或真实第三方 IM 联调。

## J1 与 J2 编译和测试归属

- 从固定提交核对 181 份单测文件。14 份编入 MigrationTests，167 份保留在 DemoTests，旧文件没有重复或缺失。原 55 份黑盒测试逐字节一致。方法声明和检查调用按文件核对，详见[归属表](ChatPackageTestOwnership.md#j2-隔离包内测试)。
- 原 Demo 方案的 build-for-testing 通过。按 SwiftFileList 逐项核对，演练应用共 372 份源码，包含从 410 份中移除 36 份实现与 4 份适配器后留下的 370 份，以及宿主媒体展示和模拟器夹具各 1 份。DemoTests 为 167 份原文件加 8 份辅助文件。MigrationTests 为 14 份原文件加 6 份辅助文件，另有 SwiftPM 生成的资源访问器。DemoUITests 为 55 份。
- 两个宿主和包测试分别编译 11 / 20 / 11 / 2 份 ChatCore、ChatStorage、ChatRuntime、ChatMock 源码，各路径一次。普通应用不使用手工包身份、内部存储导入、测试导入或 SPI。宿主测试仍使用测试导入。根包、工作区、Demo、独立示例和候选包分别核对 2 / 10 / 10 / 1 个依赖条目，版本和修订未变。
- 初次尝试将 ChatStoredDraftTests 搬入包时发现它需要宿主示例导入，已移回宿主。补齐跨文件的语义导入、共享 SQL 完整性检查、重连辅助方法、测试语音合成和草稿排队入口。保留原断言及错误分类检查。构建失败和无效构建参数均不计作测试执行。

## J3 与 J4 故障隔离和接口检查

默认工程和带故障条件的工程分别生成。临时包清单及宿主编译条件共同控制调试入口，默认候选包未定义该条件，仓库内不再使用更改候选源码的故障补丁。宿主差异文件仍用于生成临时 Demo。默认包及演练包的运行源码相同。

第一次查看独立示例产物时发现引用了启用调试条件的临时包，能访问故障入口。该结果只作正向对照。重新从默认工程构建后，公开符号图显示 ChatCore、ChatRuntime、ChatMock 各有 24、10、1 个顶层类型。对 iOS 15 编译目标类型检查普通接入示例通过。外部访问 ChatDatabase、ChatService、ChatMessageRepository、IMProvider、MockIMProvider、MediaDraftPresentation、FirstSendFault、simulateMissingFile 和草稿 version 共 9 项均按预期被拒绝。类型检查和符号图不能证明最低系统运行、接口语义或二进制兼容。

## J5 定向验收与复测

### 包及默认消费

| 结果包 | 方法 / 实例 | 结果与范围 |
|---|---:|---|
| migrate2 | 14 / 15 | 14 组迁入测试各选代表方法，发送中重连覆盖两个参数。全部通过，模拟后台切换有 1 条线程警告 |
| api | 12 / 16 | 8 项原包内测试、2 项迁入测试、旧库回退与拒绝各 3 组。全部通过，迁入账号切换有 1 条线程警告 |
| switch1、switch2 | 每轮 2 / 2 | 两项切换各复核两轮，均通过且无运行时警告。与前两行重叠，不额外累计 |
| normal | 6 / 6 | 默认包普通产品消费，文本收发、账号隔离、独立观察、分页搜索、附件草稿、设置删除重建通过。排除带故障条件的首次独立示例运行 |

**J-W1** 两条等待分别发生于 MigrationTests 的 switchesBackendsWithoutSharingState 和 switchAccountsKeepsDataAndJobsSeparate。检查器报告 GRDB Pool.get 用户发起级别等待默认级别线程。H-W1 的 LegacyTests 旧版读回本轮未再报告。新演练只给这两项模拟登录校验显式匹配 userInitiated，仍在 MainActor 执行原有操作。不关闭检查器、不改连接池或应用调度。复测只表明当前样本未复现，不能推断系统所有读池等待已经消失。

包内初次测试和默认示例构建后，为宿主薄适配测试将草稿队列入口和语音持久化帮助方法调整为模块内可见。最终完整宿主构建包含这两处调整。外部公开声明不变。实际运行数按阶段归属，不声称所有结果来自同一二进制文件。

### 宿主和交互

| 结果包 | 方法 / 实例 | 证据 |
|---|---:|---|
| host | 11 / 15 | 原账号引导、组合文字与焦点、草稿删除重建、共享附件释放、损坏版本拒绝、容器变化后保位、媒体草稿锚点、样本只导入一次、模拟语音成功和回退、壁纸写入失败、关闭窗口后等待草稿落盘 |
| faults | 5 / 5 | 原 UI 用例 testPhotoAndDocumentDraftReturnPreservesTextAndFocus、testQuickLookFallbackAndUnavailableFile、testInterruptedSendRecoversOnceAcrossRelaunches、testMissedReplyReplaysOnceAcrossRelaunches、testFailureMenuRetriesSameMessage 全部通过 |
| scenes | 1 / 1 | iPad Pro 13 英寸（M5）模拟器，按[原场景脚本](../Scripts/test-chat-scenes.sh)生成临时多场景清单、独立标识和随机账号。仅选择 twoScenesHaveIndependentNavigation()，18.908 秒通过，覆盖独立导航、旧草稿冲突、对端窗口发件时阅读锚点及关窗重开 |

宿主测试使用启用演练条件的完整 Demo。故障只在相应的测试账号和启动选项下触发。其余场景使用正常模拟行为。应用的控制器、导航、菜单、输入、键盘、预览和辅助功能标识仍由宿主维护，未通过修改 UI 测试手势、超时或焦点断言获得通过。

**去重合计 49 个方法、58 个实例通过，失败 0、跳过 0。** iPhone 17 和 iPad Pro 13 英寸（M5）均为 iOS 27.3 模拟器。主计数取 migrate2、api、normal、host、faults、scenes 六个 xcresult，前两个合计报告 2 条运行时警告。两轮切换复验均为 0 条。未将重复切换、配置对照或先前阶段的结果累加。没有把原文件或方法声明数当作实际执行数。

## J6 复现与判断

仓库根目录执行下列命令，输出均在新临时目录。需要固定基线仍可通过 Git 读取。

```sh
normal=$(python3 -B Experiments/ChatMigrationRehearsal/prepare_demo.py)
faults=$(python3 -B Experiments/ChatMigrationRehearsal/prepare_demo.py --faults)
package=$(python3 -B Experiments/ChatMigrationRehearsal/prepare_tests.py)
python3 -B Experiments/ChatMigrationRehearsal/audit_tests.py "$faults" "$package"
```

1. 用 normal 输出目录的 Examples/ChatStandalone/ChatStandalone.xcodeproj 构建 ChatStandalone，运行 ChatStandaloneTests。可在 Apple Silicon 上执行 `python3 -B Experiments/ChatMigrationRehearsal/audit_api.py "$DD"`，DD 指向该独立示例的默认 Debug 模拟器 DerivedData，使用默认 SourcePackages 布局。不要指向 faults 的构建目录。
2. package 输出的 ChatKit-Package 方案包含 ChatRuntimeTests、LegacyTests 和 MigrationTests。按变更选取[代表用例](ChatPackageTestOwnership.md#j2-隔离包内测试)。旧库夹具从原提交读取，候选包使用当前源码。
3. 在 faults 输出的 QuickLayoutKit.xcworkspace 中选择 Demo 方案，先 build-for-testing，再按表选择 DemoTests 和 DemoUITests。双场景仅在 iPad 模拟器使用单独的 Info.plist 和标识后缀，不改变日常宿主。每次切换配置使用独立结果路径，核对 xcresult 的实际执行数、跳过和运行时警告。
4. [测试归属检查](../Experiments/ChatMigrationRehearsal/audit_tests.py)与[默认产品检查](../Experiments/ChatMigrationRehearsal/audit_api.py)分别独立运行。符号数检查只提供变更提示，不能替代公开签名逐项审查。

**结论为固定基线的迁移前定向验收通过。** 可进入正式迁移决策。原 Demo 仍是唯一生产实现。正式迁移需另行确认并核对最新基线、测试目标、唯一源码归属及回退备份。当前没有发布承诺。详见[决策](ChatPackageDecision.md#j6-正式迁移决策)与[风险清单](ChatPackageRisks.md)。

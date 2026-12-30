# P7-L 仓库内 ChatKit 正式迁移验收

2026-12-30 · `codex/chat-standalone-trial` · [实施总记录](ChatDatabaseAndIMImplementation.md) · [阶段清单](ChatModularizationChecklist.md#p7-l-正式迁移) · [风险清单](ChatPackageRisks.md)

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

本轮不含真实用户目录备份和回退、真机、全部手势、VoiceOver、最低运行系统、Release 性能和真实服务联调。下一轮优先审查发布配置、默认产品依赖和残余风险。未对外发布、推送或合并。

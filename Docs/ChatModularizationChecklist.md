# 聊天模块拆包阶段验收清单

2026-12-30 · [拆包实施方案](ChatModularizationPlan.md) · [实施总记录](ChatDatabaseAndIMImplementation.md#p7-a-拆包准备) · [既有风险](ChatReliabilityRisks.md#p6-h-修复后的边界)

勾选仅表示该条列出的范围已经完成。P7-A 验收设计与基线，P7-B 至 P7-E 分别验收契约、自有存储、账号服务及宿主界面的内部解耦。P7-F 仅验收隔离试验，P7-G 已完成交付评估，正式切换暂缓。真实第三方 IM 联调不在清单内。

## P7-A 设计验收

- [x] **A1 基线**　工作区干净时拉取远端 main，`git ls-remote` 核对远端提交及分支名占用情况。以 `origin/main` 新建 `codex/chat-modularization`，不跟踪 main。创建时本地 main、origin/main、HEAD 同为 `e60277f61c24a755b16c00a46a8fdd9f12e3f761`。
- [x] **A2 清点**　[逐文件核对](ChatPackageInventory.md)覆盖 12 个目录、163 份 Swift、26 个显式模块、四份锁及两组资源。Git、磁盘、文档和已有模拟器编译输入的聊天路径差异为零。与 P3-G 相比 38 份 Swift 有修改，逐文件导入差异为零。
- [x] **A3 复用价值**　[复查调用方](ChatPackageReview.md#p7-a3-复用价值)，确认多个入口属于同一 Demo，视频仅共用音频队列。区分契约、带存储的客户端和整套 UI 三类交付成本。17 个传输声明在其他 27 份聊天源码和 20 份测试文件中出现。
- [x] **A4 拆包边界**　[六组受限输入检查](ChatPackageReview.md#p7-a4-隔离检查与依赖方向)中两组通过，四组分别暴露具体模拟端、文档编辑类型、媒体存储及仓库依赖。已记录输入、退出码、目标方向和处理顺序。保留有意缺失依赖的结果。
- [x] **A5 接口设计**　[最小公共 API](ChatModularizationPlan.md#p7-a5-最小公共-api)逐项对照现有账号环境、发送事务、时间线状态及 IM 契约。标明本地 ID 与远端身份、关闭与取消、未知结果及本机媒体权限。未导出符号。
- [x] **A6 示例与决策**　[独立工程设计](ChatModularizationPlan.md#p7-a6-独立示例工程设计)包含依赖、目录、接入顺序、账号隔离和重启场景。仅文档差异，保留模拟后台，无建包、建工程、迁移或主线合并。

**A 阶段验证边界**　使用模拟器 SDK 执行原文件类型检查，复用已有 GRDB 模块。未运行模拟器、真机、Demo 构建或 UI 回归，未编译提案中的接口。现有代码、工程配置、资源和依赖均不变。后续如修改业务路径，按下方触发条件补测。

## P7-B 契约与语义值

2026-12-29 · `codex/chat-modularization` · `e60277f` 上的工作区改造 · [B 阶段实施记录](ChatDatabaseAndIMImplementation.md#p7-b-im-契约及语义模型解耦)

- [x] **B1 编码基线**　[固定样本](../Packages/ChatKit/Tests/MigrationTests/ChatSemanticContractTests.swift)包含请求、格式位、空白与换行、草稿片段顺序、附件身份及 v1 原始 JSON。未知草稿版本报 `invalidContent`，未知附件版本报 `unsupported`。改造前两个样本方法和两项能力测试 4/4 通过。改造后保留同一组样本。
- [x] **B2 草稿边界**　[DraftSegment](../Packages/ChatKit/Sources/ChatCore/ChatDraftSnapshot.swift) 原样迁入快照文件。五个消息值文件加快照可独立检查，未带入 ComposerModel、DocumentDraft、TextKit 控制器。模拟器覆盖混合片段恢复、相对路径和重启修订保护。
- [x] **B3 媒体语义**　[IMAttachmentCodec](../Packages/ChatKit/Sources/ChatCore/IMAttachmentCodec.swift) 统一载荷头、编解码、资源名和远端 ID 校验。保留严格解码与容错读取的区别。验证损坏 JSON、路径、未知版本、包内混合素材、配对传输和未知载荷推迟回收。账号目录只抽出原有计算规则。
- [x] **B4 能力控制**　[IMProvider](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) 不再引用 MockIMProvider。外部伪造能力位的负例在改造前后均通过。新增 [账号装配测试](../Demo/DemoTests/ChatProviderContractTests.swift) 分别验证默认、显式注入本机模拟端和冒充本机的适配器。远端替身仍走上传和下载。
- [x] **B5 独立检查**　下表五组均以原文件通过。模拟器覆盖可选能力、未知结果恢复、幂等与非幂等重试、游标过期和账号切换。
- [x] **B6 复核**　[清单](ChatPackageInventory.md)与本次构建聊天输入均为 165 份，导入集合逐文件一致。未增加 `public`、`open` 或 `package` 声明。工程、锁、数据库结构、页面、导航及发送状态转换规则均未变。当前继续单一 Demo 目标。

### B5 独立检查输入

在 `Demo/Demo/Features/Chat` 目录按 [G2 命令](ChatPackageReview.md#实测文件边界)执行 `swiftc -typecheck -parse-as-library`，Swift 6、arm64 iOS 15 模拟器编译目标。五值指 Models 中 MessageText、Message、Attachment、AudioAttachment、MediaAttachment。前两组不传 GRDB 搜索路径，后三组仅补充已有 GRDB 和 SQLite 模块路径。没有编译 Demo 模块或使用替身来填补缺失类型。

| 组 | 源文件组合，省略 .swift | 退出码 |
|---|---|---:|
| 契约 | MessageText + IMProvider | 0 |
| 语义 | 五值 + ChatDraftSnapshot、IMProvider、IMAttachmentCodec | 0 |
| 本机模拟 | 五值 + IMProvider、IMAttachmentCodec、MockIMProvider | 0 |
| 模拟适配器 | 本机模拟组 + ChatAccountDirectory、IMMediaFingerprint、MockRemoteMedia、MockAdapter、MockServerIM、MockVendorIM | 0 |
| 建库 | Database 下 ChatDatabase、ChatAccountDirectory、ChatSchema | 0 |

### B6 模拟器证据

iPhone 17，iOS 27.3（24C64），arm64 Debug。`QuickLayoutKit.xcworkspace`，Demo Scheme，固定依赖版本、关闭并行测试。两轮均使用 `xcodebuild test` 并核对 `xcresulttool`。本机结果目录为 `/private/tmp/qlk-p7b.JpGkFTyt/`，临时结果不纳入仓库。

| 结果包 | 通过方法 | 通过实例 | 失败 | 跳过 | 运行时警告 |
|---|---:|---:|---:|---:|---:|
| baseline.xcresult | 4 | 4 | 0 | 0 | 0 |
| regression.xcresult | 17 | 18 | 0 | 0 | 0 |

后者包含前者的四个方法，不能将两轮相加。最终构建 0 错误、0 警告。以下为最终 DemoTests 定向选择，按每一行的套件和方法组成 `-only-testing:DemoTests/套件/方法`。

| 套件 | 方法 |
|---|---|
| ChatSemanticContractTests | `messageAndDraftV1()`、`attachmentV1()` |
| ChatProviderContractTests | `optionalCapabilitiesRequireTransport()`、`mockResumesAcrossConversations()`、`accountMediaAccessFollowsProvider()`、`restartAfterLookupFailureReconcilesWithoutReplay()`、`retryReconcilesBeforeReplay(idempotent:)`（两种参数） |
| ChatDatabaseTests | `opensReopensAndIsolatesAccounts()` |
| ChatDraftTests | `allAttachmentKindsAndRichTextRoundTripWithoutAbsolutePaths()`、`controllerSavesMixedSegmentsAndRestoresControllersWithSameOrder()` |
| ChatStoredDraftTests | `revisionProtectsEditsAcrossSendAndRestart()` |
| ChatRemoteMediaTests | `uploadsPairedMediaAndReplaysOnce()`、`mixedMessagesRoundTripWithBundledResources()` |
| ChatMediaRecoveryTests | `unknownPayloadDefersSweep()` |
| ChatAdapterTests | `switchesBackendsWithoutSharingState()` |
| ChatSynchronizationTests | `expiredCursorReplaysWithoutDuplicateUnread()` |
| ChatComposerFocusTests | `typingSwitchesActionsWithoutLosingFocus()` |

控制台有系统启动测量、键盘和语言资源提示。混合草稿控制器用例出现图片解码日志，[该用例的占位文件](../Demo/DemoTests/ChatDraftTests.swift#L464)使用三个字节，只检查复制与顺序。包内真实素材的混合消息和配对传输另行通过。本阶段没有运行全量 UI、真机、性能专项或真实 IM。类型检查不代表独立包已经构建。

**B 阶段结束时的边界**　当前只有 MockIMProvider 遵循模块内部的 IMAccountMediaProvider，未来不得向外部适配器开放。ChatMediaDownload 的文件操作与服务编排、ChatOutbox 的进度扩展、草稿环境桥接和会话设置命令仍待 C、D 阶段处理。MockVoiceReply 仍由宿主提供语音合成和本地化，未计入独立模拟组。

## P7-C 自有存储

2026-12-29 · `codex/chat-modularization` · [实施记录](ChatDatabaseAndIMImplementation.md#p7-c-自有数据库及存储层解耦) · [职责划分](ChatModularizationPlan.md#p7-c-存储边界)

- [x] **C1 开库**　核对 ChatAccountDirectory、ChatDatabase 与 ChatSchema。使用隔离临时账号验证 v5 重开、不同账号隔离、错账号拒绝、外键和完整性。非空异常库版本 0、3、4、5、99 均被拒绝并保留原表及版本，损坏文件未被清空。未读取日常聊天目录。
- [x] **C2 发件箱**　上传进度值并入 [ChatOutbox](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift)，服务传递完整 SendAttempt。新增 [冲突回滚测试](../Packages/ChatKit/Tests/MigrationTests/ChatServiceTests.swift) 验证媒体路径冲突时任务 JSON 同时回滚，下一次领取后旧令牌失效。补测批量写入失败、离线、取消、重启、内容变化和资源过期。
- [x] **C3 草稿与示例**　上移编辑页任务链、覆盖确认及示例资源准备。删除代次与修订号仍同快照读取。示例预检后若有新消息，写事务拒绝过期导入，交由媒体批次回滚。[新增用例](../Demo/DemoTests/ChatStoredDraftTests.swift) 验证保留新消息和未读、无示例序号、原件保留且账号目录没有遗留副本。另验示例只导入一次、清空不重填、模拟序号延续、混合编辑恢复和跨窗口草稿冲突。
- [x] **C4 文件**　下载调度与本地缓存分离，保留校验后替换与取消清理。壁纸编码、展示、文件保存分离。覆盖下载取消与恢复、损坏缓存、缺失草稿引用行、在途导入、异常重开、清空与删除的最后引用回收，以及包内壁纸渲染。
- [x] **C5 分页与索引**　复核排序三元组、首页 38、步长 20、窗口上限 238。验证重开翻页与 38、58 条边界的交错收件。核对 v0 检查点、v2 复用和关闭等待。验证检查点缺行修复及取消后重开续建、收件。未更改索引调度、优先级或 SQL，未重复压力测试。
- [x] **C6 依赖与回归**　存储候选集 29 份原文件通过独立模块编译。Demo 408 份源码中聊天占 169 份，和工作树、[逐文件清单](ChatPackageInventory.md)一致。工程、包清单、依赖锁和表结构保持原样，无新增公开声明。

### C6 独立编译和模拟器验收

改造前按存储目录、依赖值和原 Support/ChatDraftFiles.swift 检查，编译器首先在 ChatDraftRepository.swift 报缺失 ChatEnvironment。C3 处理后受限输入类型检查通过。C4 加入媒体缓存与指纹后，`-D DEBUG` 检查通过。C6 将 GRDB 的 Swift 模块、模块映射与生成头文件单独复制到临时目录，只保留 SQLite 头文件路径，与系统 SDK 一起执行下列检查。编译成功且无警告，输出留在临时目录。未链接或发布独立包。

```sh
# 在仓库根目录设置 DD 为已有 Demo 构建目录，O 为本次独立临时目录，均使用绝对路径。
mkdir -p "$O/grdb"
cp -R "$DD/Build/Products/Debug-iphonesimulator/GRDB.swiftmodule" "$O/grdb/"
cp "$DD/Build/Intermediates.noindex/GeneratedModuleMaps-iphonesimulator/"GRDB{.modulemap,-Swift.h} "$O/grdb/"
cd Demo/Demo/Features/Chat
xcrun swiftc -swift-version 6 -emit-module -emit-module-path "$O/standalone.swiftmodule" \
  -warnings-as-errors -parse-as-library -module-name ChatStorageAudit \
  -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios15.0-simulator \
  -module-cache-path "$O/cache" -I "$O/grdb" \
  -I "$DD/SourcePackages/checkouts/GRDB.swift/Sources/GRDBSQLite" \
  Database/*.swift Repositories/*.swift Storage/*.swift \
  Models/{MessageText,Message,Attachment,AudioAttachment,MediaAttachment,ChatDraftSnapshot,ChatPreferences}.swift \
  Transport/{IMProvider,IMAttachmentCodec,IMMediaFingerprint}.swift
```

**运行结果**　iPhone 17 模拟器，iOS 27.3（24C64），arm64 Debug。`QuickLayoutKit.xcworkspace` 的 Demo Scheme，固定现有依赖、关闭并行测试。一次 `xcodebuild test` 覆盖 12 个套件、22 个方法、34 个实例，全通过。`xcresulttool` 核对失败 0、跳过 0、构建错误 0、构建警告 0、运行时警告 0。本机临时结果为 `/private/tmp/qlk-p7c.Xs7h9Acf/storage.xcresult`。以下方法按 `-only-testing:DemoTests/套件/方法` 选择。

| 套件 | 方法 |
|---|---|
| ChatDatabaseTests | `opensReopensAndIsolatesAccounts()`、`rejectsUnexpectedFiles(version:)` |
| ChatBootstrapTests | `damagedLocalFileRemainsIntact()` |
| ChatServiceTests | `uploadProgressRollsBackWithResourceConflict()`、`batchRollsBackAndRetryPreservesIdentity()` |
| ChatRemoteMediaTests | `resumesOnlyUnfinishedResources(mode:)`、`repairsCacheOnlyAfterVerifiedDownload()` |
| ChatStoredDraftTests | `incomingDuringSamplePreparationPreservesUnread()`、`seedOnceAndContinueMockSequence()`、`revisionProtectsEditsAcrossSendAndRestart()`、`sweepProtectsDraftManifestWithoutResourceRow()` |
| ChatDraftTests | `draftAfterConversationRemoval(reopenedByMessage:)`、`controllerSavesMixedSegmentsAndRestoresControllersWithSameOrder()` |
| ChatTransferTests | `resumeDownload(cancel:)` |
| ChatRecoveryTests | `removingConversationReclaimsOnlyUnreferencedWallpaper()` |
| ChatMediaRecoveryTests | `interruptedWallpaperImportOnReopen(injected:)`、`pendingWallpaperWaitsForValidReferencesAndIdleImport()` |
| ConversationDirectoryTests | `everyBundledWallpaperRendersAndRestoresByIdentity()` |
| ChatTimelineTests | `pagesRemainStableAfterNewMessagesAndReopen()`、`incomingDuringAnchorObservation(count:)` |
| ChatSearchIndexTests | `missingCheckpointRow()`、`cancelDuringBuildThenReopenAndReceive()` |

**验证范围**　控制台仍出现混合草稿用例三字节占位文件的图片解码提示，测试检查的是恢复顺序和状态。真实包内壁纸渲染另行通过。未运行全量 UI、双 Scene UI、真机或 Release 性能专项。P6 的 [G-01、E-W1 与索引抽查边界](ChatReliabilityRisks.md#p6-h-修复后的边界)继续保留。下一步关注服务对 QueuedChatSettings 的依赖、账号开关和模拟端装配顺序。

## P7-D 服务与模拟端

2026-12-29 · [装配边界](ChatModularizationPlan.md#p7-d-账号与服务边界) · [实施记录](ChatDatabaseAndIMImplementation.md#p7-d-聊天服务账号生命周期及模拟后台装配解耦)

- [x] **D1 账号范围**　先校验绑定、定位目录并准备主库，再执行可选的宿主初始化，读取序号下限并创建本地模拟端。空库无联系人时成功首发，重开后模拟日志序号为 1，主库只有一条已确认消息。Demo 示例重开及切换后台隔离通过。
- [x] **D2 事件订阅**　单个订阅持有读取和顺序消费任务，授权过期可直接停服。验证流尾排空、仅替换已结束的订阅、下载中过期、断线与发送交错、删除后迟到确认。
- [x] **D3 发件任务**　保留原入队事务和发送标识。核对批次回滚、失败重试、查询失败重开、幂等与非幂等重试、账号切换后原任务恢复。
- [x] **D4 设置命令**　会话目录映射稳定 ID，账号环境登记变更和删除代次，共用同会话前序任务。覆盖设置与删除交错、断开窗口写回、共享壁纸回滚及置顶与壁纸两个顺序。
- [x] **D5 生命周期**　登录通过宿主工厂创建环境。验证额外订阅取消、开库失败后可重试、延迟建连、过期重登、A → B → A 及并发关闭等待窗口保存。账号切换时旧服务拒绝新操作。
- [x] **D6 依赖及验收**　两组受限输入通过，默认模拟和注入替身均经模拟器验证。现有 Demo 目标的 411 份输入包含 172 份聊天源码，与磁盘和[清单](ChatPackageInventory.md)一致，仍为 26 个显式导入模块。

### D6 编译与模拟器证据

使用本地模拟器 SDK、Swift 6、arm64 iOS 15 模拟器目标和锁定的 GRDB 模块，以 `-parse-as-library -emit-module -warnings-as-errors` 分别编译。均退出 0，产物只在临时目录。两组共用部分值和协议，文件数不能相加作为模块规模。

| 输入 | 排除范围 |
|---|---|
| 账号服务 36 份，启用 DEBUG。C6 的 29 份加 Services 全部 5 份及 ChatEnvironment、ChatAccountSession | 无 ChatDemoAssembly、ChatSampleHistory、编辑器、页面、联系人枚举或具体模拟后台 |
| 模拟端 14 份。MessageText、Message、Attachment、AudioAttachment、MediaAttachment、ChatAccountDirectory、IMProvider、IMAttachmentCodec、IMMediaFingerprint、MockIMProvider、MockAdapter、MockServerIM、MockVendorIM、MockRemoteMedia | 无客户端主库、仓库、Storage、Services、环境和 MockVoiceReply。模拟日志继续用 GRDB |

**iPhone 17 · iOS 27.3 · Debug**　`runtime.xcresult` 29/29 个测试方法，5 个方法各含两个参数组合，合计 34 项。失败、跳过、构建警告和结果包运行时警告均为 0。启动控制台有模拟器 CA 测量和 PointerUI 服务提示。

| 测试组 | 已执行方法 |
|---|---|
| ChatAccountTests | `firstSendWithoutBootstrap()`、`failedOpenAllowsNextLogin()`、`concurrentCloseWaitsForAcceptedWrites()`、`refreshCoalescesAndDistinguishesRejection()`、`staleRefreshCannotAffectNewLogin(rejected:)`、`delayedConnectCannotRestorePreviousAccount()`、`expirationAndRelogin()`、`switchAccountsKeepsDataAndJobsSeparate()`、`delayedConfirmationCannotFinishAfterStop()`、`stoppedServiceRejectsWork()` |
| ChatAdapterTests | `switchesBackendsWithoutSharingState()` |
| ChatProviderContractTests | `accountMediaAccessFollowsProvider()`、`restartAfterLookupFailureReconcilesWithoutReplay()`、`retryReconcilesBeforeReplay(idempotent:)`、`typingIsSharedAndClearedOnDisconnect()` |
| ChatServiceTests | `stoppedServiceRejectsLateConversationActions()`、`batchRollsBackAndRetryPreservesIdentity()` |
| ChatStoredDraftTests | `seedOnceAndContinueMockSequence()` |
| ChatSynchronizationTests | `streamFinishesAfterPendingEvents()`、`reconnectReplacesOnlyFinishedSubscription()` |
| ChatTransferTests | `expirationDuringLiveDownload()` |
| ChatReconnectTests | `reconnectDuringSend(stillOffline:)` |
| ChatReceiptTests | `deletedBeforeAck(sequenced:)` |
| ConversationDirectoryTests | `twoRejectedWallpaperWritesReleaseSharedImport()`、`disconnectedWindowFlushesDraftBeforeLogout()`、`queuedSettingsSurviveLogout()`、`disconnectedWindowFlushesSettingsBeforeLogout()`、`queuedSettingsCannotSurvivePeerDeletion()`、`concurrentPinAndWallpaper(photoFirst:)` |

### D6 双场景与滚动定位

结果包及构建日志位于本机临时目录 `/private/tmp/qlk-p7d.EHh7mpB2`。使用 [隔离脚本](../Scripts/test-chat-scenes.sh) 的临时清单、随机账号和 `com.sondra.Demo.ChatScenes` 应用标识，复核源清单多场景为关闭、测试包为开启。iPad Pro 13 英寸 M5 模拟器，iPadOS 27.3，Debug。

| 结果包 | 范围和诊断 |
|---|---|
| `scenes.xcresult` | 首轮 4/5，0 跳过。`firstInsertThenRecreate()`、`hiddenConversationKeepsVersionOnFirstDraft()`、`settingsRejectReplacementEntry()`、`delayedActionsAfterRecreation()` 通过。`twoScenesHaveIndependentNavigation()` 删除跨窗口消息后，批量来信前的底部准备条件超时 |
| `navigation.xcresult` | 只跑失败项，0/1。临时等列表连续三帧稳定仍失败。定位后纵向偏移从 7724 变到 8147，内容高度 9593.5，视口高度 1376。提醒和动画已结束，仍未满足原来的 88 点底部条件。撤回额外等待，仅保留位置信息 |
| `bottom.xcresult` | 只跑失败项，0/1。尝试在所有无动画末条定位后统一校准一次，偏移仍从 8017.5 变到 8115，后续自适应布局仍影响最终位置。已撤回该尝试 |
| `alignment.xcresult`、`trace.xcresult` | 每轮只跑失败项，均为 0/1。跨视口跳转后延续贴底仍在首次尺寸校正时失效。临时几何和调用栈确认 UIKit 在写 `contentSize` 期间同步调用 `setContentOffset(_:animated:)`，原逻辑提前撤销跟随。临时输出已移除 |
| `sizing.xcresult` | 0/1。只在单次尺寸写入时保护跟随状态不够，仍停在原偏移 |
| `layout.xcresult` | 修正后只跑 `twoScenesHaveIndependentNavigation()`，1/1，22.953 秒，0 跳过。原超时和断言未变，覆盖连续来信、锚点、草稿确认、删除重建、关窗重开、实际发送及切换账号。未把首轮和复测合记为一次 5/5 |

[ConversationView](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift) 仅在无动画向下跳转距离超过当前视口高度时，复用[首屏的底部跟随](../Demo/Demo/Features/Chat/Views/Chat/ConversationInitialPresentation.swift)，使内容高度后续变化时仍贴住底部。诊断中的视口高 1376、底部边距 80，内容高度从 9030 变到 9496，预期底部从 7734 变到 8200，实际仍停在 7734。现在用布局深度覆盖 `layoutSubviews` 与 `contentSize` 的嵌套更新，UIKit 在布局内修正偏移时保留跟随，等新高度生效后对齐。触摸、拖动和减速期间不启用。新拖动、回顶部、辅助功能滚动、程序定位或下一次列表快照会交还位置控制权。保留原有动画、收发文本的首帧定位和历史锚点。未放宽断言或增加超时。现有证据不能确定问题由哪一版引入。

**iPhone 补充回归**　恢复常规单场景构建，iPhone 17 iOS 27.3 的 `viewport.xcresult` 4/4，0 跳过，0 构建和结果包运行时警告。覆盖 `ChatHistoryTests/normalEntryKeepsEveryVisibleFrameAtBottom()`、`ChatHistoryTests/historyInsertionKeepsAnchorAndSendingStillReachesBottom()`、`ChatMessageDeletionTests/deletionKeepsReadingAnchorWhenRowsAboveOrAnchorAreRemoved()`、`ChatFullscreenLayoutTests/containerResizePreservesBottomAndReadingPosition()`。

iPad 最终复测结果包无编译或运行时警告，控制台有系统键盘渲染和窗口切换时的 `UIKeyboardImpl` 快照提示。没有改动键盘管理、场景配置或测试启动脚本。本轮未覆盖真机、完整 UI、Release 性能和跨 Swift Package 目标的访问控制。

## P7-E 宿主与界面

2026-12-29 · [实施记录](ChatDatabaseAndIMImplementation.md#p7-e-宿主与界面层解耦) · [依赖方向](ChatModularizationPlan.md#p7-e-宿主与界面边界)

- [x] **E1 可取消观察**　目录和时间线通过账号服务取值，单个订阅取消不终止另一窗口的订阅。交接时再到达 38、58 条消息的两档锚点用例通过，失效代次和读取错误不会被当成空会话。删除失败回滚时保留其他窗口的编辑。
- [x] **E2 资源与语言**　中、英、阿拉伯语气泡和双向点击命中，动态字体、全部包内壁纸及缺失素材回退通过。用户壁纸路径和标识保持原状。
- [x] **E3 宿主职责**　保留宿主导航、场景断开、同窗口语音房互斥与共享音频队列。验证录音、识别和相册拒绝，取消实况原件读取时不申请权限，拒绝后不导出。未调用真实授权流程。
- [x] **E4 iPhone**　25 个不同方法均有通过记录，计入参数组合共 29 项。覆盖输入法、深分页、连续发送、键盘、返回、Sheet、语言切换和预览焦点。各轮结果分别列在下方。
- [x] **E5 iPad**　隔离验证双窗口阅读、新增、删除重建及旧操作。首次 4/5，修复后单独复测导航 1/1，另在 iPhone 验证 4 项定位回归。
- [x] **E6 可用性**　复核 iOS 15 部署下限、iOS 26 聊天入口、依赖清单和独立交付需求，UI 继续留在宿主。

### E4 iPhone 定向验证

iPhone 17，iOS 27.3，Demo Debug，arm64，固定锁文件，串行运行。各轮结果包位于本机临时目录 `/private/tmp/qlk-p7e.pYvHLiwI`。以下为筛选方法，Swift Testing 使用完整签名。宿主测试使用临时账号，附件 UI 使用包内样本。

| 测试组 | 方法 |
|---|---|
| ChatTimelineTests | `independentSnapshotsAndReadFailure()`、`incomingDuringAnchorObservation(count:)` |
| ChatDeepPagingTests | `moveBackWhileReceivingAndSend()` |
| ConversationDirectoryTests | `inboxPublishesOnlyChangedEntries()`、`deleteRollbackPreservesOtherEditor()`、`queuedSettingsCannotSurvivePeerDeletion()`、`directoryFailuresPresentMatchingAlerts()`、`missingHostResourcesKeepWallpaperFallback()`、`everyBundledWallpaperRendersAndRestoresByIdentity()`、`layoutHysteresisAndDynamicType()` |
| ChatTextDetectionTests | `localizedDetectedBubblesRenderInBothDirections(language:)` |
| ChatRichTextTests | `bubbleRescalesEveryStyleForDynamicType()` |
| ChatAudioLifecycleTests | `startingCaptureResetsPlaybackEvenWhenPermissionIsDenied()` |
| ChatAudioTranscriptionTests | `deniedSpeechPermissionDoesNotRequestMicrophoneOrProduceText()` |
| ChatAttachmentSaveTests | `deniedPhotoAccessDoesNotSubmitTransaction()` |
| ChatLivePhotoTests | `cancelledOriginalLookupStopsBeforeRequestingLibraryAccess()`、`deniedOriginalLookupSkipsExport()` |
| FloatingWindowControllerTests | `mediaRequestsAreScopedToTheirRoomWindowAndRespectManualExpansion()` |
| ChatStoredInteractionTests | `storedVoiceReply(succeeds:)` |
| ChatEquivalentReplyTests | `mixedBatchAndConsecutiveSendsReplyInOrderWithIndependentIdentities()` |
| ChatAudioAttachmentTests | `realEditorDeletionAndMarkedTextPreserveFocusAndLayout()` |
| ChatFullscreenUITests | `testFullScreenThroughKeyboardAndBack` |
| ChatAttachmentPreviewUITests | `testPhotoAndDocumentDraftReturnPreservesTextAndFocus`、`testPhotoSheetPullDownPreservesDraftAndReopens` |
| AppNavigationTests | `tabDirectionChangesPreserveSelectedChatAndDraft()` |

- `observations.xcresult` 通过 19 个方法，含参数化共 23 项。深分页因开关关闭跳过，随后只对选定方法启用 `QLK_CHAT_SCALE=1`，300 条消息的翻页、收信与发送通过，未启动十万行专项。
- `interaction.xcresult` 通过 4/5，含深分页、组合输入、全屏键盘发送与返回、照片 Sheet 短拖回弹和下拉重开。图文预览首次在图片关闭后等待按钮消失超时，位置为 ChatAttachmentPreviewUITests.swift 第 877 行。该次合成点击约 16 秒，同期主机一分钟负载超过 600。保留首次失败，不以负载推断根因。
- `preview.xcresult` 用同一构建 `test-without-building` 通过 2/2。图文预览复测通过，图片关闭、文档切后台再返回后均能直接续写。另验证语言切换保留选中会话、模型、草稿、选区和焦点。没有改代码、超时或断言。以上三个结果包均无运行时警告，控制台仍有系统键盘、语言资源等日志。

### E5 iPad 双窗口

[隔离脚本](../Scripts/test-chat-scenes.sh)以临时 Info.plist、`.ChatScenes` 应用标识后缀和 UUID 账号运行 `DemoTests/ChatSceneTests`。不改源码中的单场景配置。

| 测试组 | 方法 |
|---|---|
| ChatSceneTests | `firstInsertThenRecreate()`、`hiddenConversationKeepsVersionOnFirstDraft()`、`settingsRejectReplacementEntry()`、`delayedActionsAfterRecreation()`、`twoScenesHaveIndependentNavigation()` |

**删除后主动定位**　iPad Pro 13 英寸（M5），iOS 27.3。`scenes.xcresult` 首轮 4/5，前四项通过。双窗口导航在 ChatSceneTests.swift 第 59 行失败。第一批来信前，阅读窗口主动跳到末条，纵向偏移已到 7734，随后退回 2056。与 D6 的行高变化不同，这次已经回到了历史区域。

[单窗口回归](../Demo/DemoTests/ChatMessageDeletionTests.swift)先验证删除上方消息和当前锚点时保留阅读位置，再删除末条，在列表完成回调前主动跳到底部，要求新末条连续三帧可见且保持贴底。`jump-before.xcresult` 首轮列表尺寸为零，未到新增断言。原构建 `jump-repro.xcresult` 在新增断言失败，原删除断言通过。测试现在先驱动窗口布局并要求首屏就绪，未延长等待。

[ConversationView](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift)在已有列表项目且确定跳到末条时推进阅读位置版本，清除旧分页锚点。此前无动画跳转不会保留动画标志，删除快照的延迟回调仍能恢复跳转前的阅读位置。沿用原有版本判断，不更改列表动画、距离阈值、快照顺序或手势策略。

| 测试组 | 方法 |
|---|---|
| ChatMessageDeletionTests | `deletionKeepsReadingAnchorWhenRowsAboveOrAnchorAreRemoved()` |
| ChatHistoryTests | `historyInsertionKeepsAnchorAndSendingStillReachesBottom()`、`normalEntryKeepsEveryVisibleFrameAtBottom()` |
| ChatFullscreenLayoutTests | `containerResizePreservesBottomAndReadingPosition()` |

**修复后验证**　iPhone 17 上 `jump-fixed.xcresult` 4/4 通过，含上述新增断言、历史插入后发送、首屏逐帧贴底及容器变化。iPad 沿用相同隔离配置和新 UUID，`navigation.xcresult` 仅复测 `twoScenesHaveIndependentNavigation()`，27.246 秒通过。覆盖两批来信、翻页、阅读锚点、新消息提醒、草稿冲突、删除重建、断开重开及切换账号。未修改双窗口用例或超时。

### E6 编译与复用

**合计**　对照测试日志、结果包及上述方法清单，iPhone 29 个、iPad 5 个不同方法均有通过记录。34 个方法含参数展开共 38 项。各轮失败、跳过均单独记录，未将其计入通过数。修复后只重跑相关项，没有在最终构建重跑全部 34 个方法。8 份运行结果包均无运行时警告，涉及构建的 6 轮无编译警告。控制台仍有模拟器系统键盘与场景切换日志。附件关闭首轮超时的原因未确认。

首次构建在 Swift 6 的 `NonisolatedNonsendingByDefault` 下诊断迭代器跨隔离域访问。`next()` 与底层迭代器采用一致的 `@concurrent` 语义后通过，未添加非安全并发豁免。36 份运行时源码用 Demo 对应的 Swift 6 隔离、导入可见性选项和 `-warnings-as-errors` 独立编译通过，目标 `arm64-apple-ios15.0-simulator`。Demo 保留 iOS 15 部署下限，聊天入口和详情保留 iOS 26 可用性判断。未实测低版本系统。

[逐文件清单](ChatPackageInventory.md)与实际 Debug 编译输入一致。聊天源码中 225 个以 `imessage.` 和 `chats.` 开头的不同字符串及出现次数与 `e60277f` 一致。UI 依赖宿主语言事务、导航基类、场景和音频协调，暂无第二个完整消费方或独立发布需求。继续保留 Demo 内部边界。不做 Release 性能、全量 UI、真机或真实第三方 IM 联调。

## P7-E7 至 E12 累计验收

2026-12-29 · [验收报告](ChatModularizationAcceptance.md) · [风险清单](ChatModularizationRisks.md) · [实施记录](ChatDatabaseAndIMImplementation.md#p7-e7-至-e12-累计审查与版本整理)

- [x] **E7**　只读核对远端 main、分支基线、累计文件、两项迁移和各入口锁文件。未增加工程引用或目标。
- [x] **E8**　核对主库事务、账号隔离、在途操作、独立观察取消和模拟端启动。[E8-R1](ChatModularizationAcceptance.md#e8-r1-示例序号起点) 已修复，新增回归通过。
- [x] **E9**　复核双窗口历史证据。iPhone 删除后跳转、图片和文档焦点定向验证通过。首次预览关闭超时未确定原因，保留 E-R2。
- [x] **E10**　174 份源码与 Debug 输入及依赖清单一致。36 份运行时源码以 Swift 6 重新编译通过，未增加公开声明。
- [x] **E11**　[按功能整理本地提交](ChatModularizationAcceptance.md#e11-本地提交)，104 个实现及测试路径与提交前快照一致，未推送或合并。
- [x] **E12**　[6 个定向用例](ChatModularizationAcceptance.md#e12-本轮模拟器证据) 通过。前序结果单列，不累计复用项。已记录未覆盖范围及风险触发条件。

## PR #6 审查与复验

- [x] 推送模块化分支并创建 [PR #6](https://github.com/astralchen/QuickLayoutKit/pull/6)，核对文件范围，复核 E8-R1、账号生命周期、观察取消及阅读位置，记录[两项诊断失败](ChatModularizationAcceptance.md#新增时序诊断)。
- [x] **E13**　在首次送审代码上固化两项正式用例，验证两项失败及 6 处断言，详见[对照表](ChatModularizationAcceptance.md#修复前后对照)。
- [x] **E14**　PR6-R1 在主动跳转及拖动时清理未提交的视口记录，保留无操作时的阅读位置。
- [x] **E15**　PR6-R2 将两类观察绑定至本次登录，停服后唤醒等待者，禁止旧序列重新登记。独立取消和排队保存仍有效。
- [x] **E16**　[定向复验](ChatModularizationAcceptance.md#e16-定向回归)覆盖 iPhone 17 上的 8 个方法和 iPad 双窗口的 1 个方法，共 10 个实例。36 份运行时源码独立编译通过。
- [x] **E17**　按功能拆分修复，更新实施记录、验收证据、观察契约和[剩余风险](ChatModularizationRisks.md#pr-6-修复与复核条件)。远端版本及两条讨论的处理记录以 PR 为准。
- [x] **E18**　完成[第二次代码复核](ChatModularizationAcceptance.md#第二次代码复核)。两项在已验证范围内通过，未发现新增阻塞项。正式审查见 [PR #6 的审查记录](https://github.com/astralchen/QuickLayoutKit/pull/6)。暂不合并。

## P7-E19 至 E21 合并决策

- [x] **E19**　核对本地、远端及 PR 版本，确认基线、候选、13 个提交、112 份补丁及试合并树。[远端核对记录](ChatModularizationAcceptance.md#e19-远端版本与累计差异)
- [x] **E20**　复核 PR6-R1、PR6-R2、4 份锁文件及 E-R2、E-R4、E-R5、E-R6。确认 Demo 子树与验收版相同，重读已有结果包，未重复执行测试。[风险接受范围](ChatModularizationAcceptance.md#e20-修复依赖与剩余风险)
- [x] **E21**　记录合并建议、执行前复核条件和回退方式，准备 [Squash 中文提交说明](ChatModularizationAcceptance.md#e21-squash-中文提交说明)。
- [x] **E22**　[PR #6](https://github.com/astralchen/QuickLayoutKit/pull/6) 已通过 Squash and merge 合入 `main`，正式提交 `12484d9`。本地主线已快进同步，文件树与最终候选一致，本地和远端模块化分支均保留。[合并结果核验](ChatDatabaseAndIMImplementation.md#p7-e22-正式合并与结果核验)

## P7-F 独立消费试验

2026-12-29 · [方案](ChatStandaloneTrial.md) · [验收证据](ChatStandaloneAcceptance.md) · [风险](ChatStandaloneRisks.md) · [运行方式](../Examples/ChatStandalone/README.md)

- [x] **F1** 从远端 `main@f41b217` 建立无跟踪试验分支。独立包、相对路径工程、独立 Bundle ID。现有产品未引入聊天包。
- [x] **F2** 独立解析 GRDB 7.12.0。验证 Swift 6、iOS 15 编译目标、公开边界、全新目录构建及真实依赖图。测试目标单独使用 iOS 17。未声称 iOS 15 实机通过。
- [x] **F3** 空库首帧、发送返回 ID、模拟回复、顺序与末页限制、重开恢复、实际终止和重启应用去重通过。修正输入框过窄后复验布局和收发通过。
- [x] **F4** 两路观察独立取消、重复打开拒绝、并发关闭、旧序列失效、A → B → A 隔离通过。包内断线重试及丢确认恢复通过。
- [x] **F5** 仓库外去锁重新解析，构建 Release，对照空宿主体积并记录首次和增量成本。负载波动限制见报告。
- [x] **F6** 核对旧工程、四份原锁、Demo 和根包编译边界。复用 E16 历史证据，未重复启动 Demo。新增文件限于试验、示例及文档。

## P7-G 交付决策

2026-12-29 · [正式拆包决策](ChatPackageDecision.md) · [剩余风险](ChatPackageRisks.md) · [分阶段迁移方案](ChatPackageMigrationPlan.md)

本节勾选表示决策和检查完成。G 阶段结束时 G-R1 至 G-R4 阻止正式切换，最新进度见下方 H 阶段。尚未批准迁移、发布或合并。

- [x] **G1** 核对主线和包含未跟踪文件的完整试验输入。明确独立文本调用场景、平台与建议维护职责。正式交付需求和负责人仍待落实。
- [x] **G2** 核对四目标依赖、六个公开顶层类型及构造权限。外部调用通过类型检查，五项受限访问均按预期拒绝。未开放 SQL 和本机媒体入口。
- [x] **G3** 复核 F 既有三份结果和 Demo E16 历史证据。G 仅新增独立诊断 `observePublicBoundary()`，1 项通过、0 失败、0 跳过。记录两项待修正行为，详见[诊断结果](ChatPackageDecision.md#g3-恢复一致性和交互证据)。
- [x] **G4** 逐份核对 36 个同名源文件。定位 10 份业务调用和 27 份测试调用，制定单一源码切换、版本兼容及旧 → 新 → 旧演练与回退判据。演练尚未执行。
- [x] **G5** 决定保留无界面客户端与本机模拟候选，存储维持内部目标。完整 UIKit 聊天功能继续由 Demo 维护。
- [x] **G6** 记录暂缓理由、职责、重新评估条件和后续 H1 至 H6 顺序。真实第三方 IM 联调不是当前前提。

## P7-H 候选修正与迁移计划

2026-12-30 · [源码归属与宿主合同](ChatPackageOwnership.md) · [验证与下一步](ChatPackageMigrationPlan.md#h1-至-h3-实测记录) · [风险清单](ChatPackageRisks.md)

H1 至 H3 的候选包与独立宿主在 iPhone 17、iOS 27.3 模拟器共 10 项通过，0 失败、0 跳过。H4 至 H6 见[迁移演练报告](ChatPackageRehearsal.md)。勾选表示本阶段演练或决策完成。正式切换和发布仍未批准。

- [x] **H1** 统一账号键和旧目录保护。六项验证覆盖两种拼写、混合旧键、占用、双目录、错绑、截短主库、已标记库缺失和另一账号隔离。
- [x] **H2** 统一收件人及错误校验，关库后检查无效请求没有会话、消息、发件任务。两项验证包含断线与丢确认恢复。
- [x] **H3** 完成 40 份文件归属和宿主接入设计。仓库外双产品组合的公开收发与账号测试两项通过，内部接口负向编译按预期拒绝。正式交付责任人仍待确定。
- [x] **H4** 两个工程编译同一套 40 份源码，Demo 排除 36 份原件，保留所有测试文件。普通外部宿主无法访问 6 个内部类型，同包身份的诊断副本仅验证现有行为。
- [x] **H5** 固定旧版源码生成 v5 样本。3 条路径回退、3 组异常拒绝均通过，保留 GRDB 读池告警 H-W1。
- [x] **H6** 核实 14 个方法、18 个实例通过，失败及跳过均为 0。完成[暂缓正式拆包的决定](ChatPackageDecision.md#h6-正式拆包决策)。

**正式迁移前未通过的条件**　普通 Demo 宿主无需诊断编译参数即可使用完整语义接口，包内测试具备独立的故障注入方式，交付责任及最低系统支持范围明确。真实第三方 IM 无需联调。

## P7-I 普通宿主接入

2026-12-30 · [证据与复现](ChatPackageHostAcceptance.md) · [正式拆包复核](ChatPackageDecision.md#i6-正式拆包复核)

- [x] **I1** 旧版回读区间定位 H-W1，保留两个游标断言，检查器开启，两轮各 3/3 无警告。
- [x] **I2** 普通账号登录、目录互斥、两路观察首帧后单路取消、关闭后旧订阅失效及同目录重开通过。
- [x] **I3** 首批联系人拒绝后重开、分页无重叠、锚点、搜索上下文、已读、删除及旧设置拒绝通过。
- [x] **I4** 附件草稿修订冲突、跨会话拒绝、复制与发送、关闭排队、壁纸清空保留与删除回收通过。
- [x] **I5** 两个普通宿主各编译 44 份相同源码。完整应用不借用包身份，核对六个负向引用。普通 UI 两项和故障副本 UI 两项通过。
- [x] **I6** 最终合计 20 个方法、24 个实例，失败 0、跳过 0、运行时警告 0。记录原单测归属、接口稳定、兼容与切换风险。验收不含正式迁移与发布。

## P7-J 迁移前隔离验收

2026-12-30 · [验收报告](ChatPackagePreflight.md) · [测试归属及接口](ChatPackageTestOwnership.md) · [风险](ChatPackageRisks.md)

- [x] **J1** 固定基线 181 份原单测文件均有唯一归属，逐文件核对方法名和检查次数。55 份 UI 测试源码逐字节一致。
- [x] **J2** 包内迁入 14 份，宿主保留 167 份。两个测试目标均完成编译，迁入的 14 组各运行代表用例。旧库双向重开和拒绝保全通过。
- [x] **J3** 淘汰故障源码补丁。中断、漏推、首发重试、缺失预览均通过原 UI 断言。默认包无法访问故障入口。
- [x] **J4** 收回 3 个展示类型及格式版本写入权。普通应用公开图 35 个顶层类型，正常使用通过，9 项越界访问按预期拒绝。最低运行系统保留缺口。
- [x] **J5** 宿主 11 个方法、15 个实例和 5 条原 UI 路径通过。多窗口及阶段警告按[实测汇总](ChatPackagePreflight.md#宿主和交互)单列。
- [x] **J6** 已核对编译输入、依赖锁、测试归属、兼容边界和[切换条件](ChatPackageDecision.md#j6-正式迁移决策)。仅完成隔离验收，正式切换、发布与主线合并均未执行。

## P7-K 版本整理与决策

2026-12-30 · [复核报告](ChatPackageMigrationDecision.md) · [后续切换条件](ChatPackageMigrationPlan.md#k5-正式迁移验收和异常回退)

- [x] **K1** 远端 main、本地 main、跟踪引用及试验起点一致。未发现远端同名分支。
- [x] **K2** 审查累计源码、工程、脚本、测试和遗留文件。修正源码归属漏检与工程补丁空白告警。三组异常输入按预期停止。
- [x] **K3** 核对四目标、三产品、五份锁文件与 181 份原单测及 55 份 UI 测试。宿主测试的 GRDB 依赖列入 K-R1。
- [x] **K4** 按功能拆分本地中文提交。从干净克隆重建三套演练输入，逐文件比对一致，原 Demo 和根工程零差异。
- [x] **K5** 更新依赖、单一源码、账号停写、备份恢复、交互验证和异常回退要求。未将后续正式切换事项勾选为已验收。
- [x] **K6** 完成迁移前决策。授权后可开始仓库内本地包接入。当前仍为候选，未迁移、发布、推送或合并。

## P7-L 正式迁移

2026-12-30 · [正式接入与验收](ChatPackageMigrationAcceptance.md) · [风险](ChatPackageRisks.md)

- [x] **L1** 复查远端 main、当前试验版本与回退点。无主线增量，保留 `329da28` 的完整工程和 `f41b217` 的旧库原件。
- [x] **L2** 明确包内和宿主测试的目标依赖，保留 7 份共用夹具及 8 份必要媒体。按旧文件逐项核对 181 份单测、55 份 UI 测试及原断言。
- [x] **L3** 44 份运行源码只编入 4 个包目标。Demo 移出原有 36 份实现与 4 份适配器，根包清单和 5 份依赖锁不变。
- [x] **L4** 完成本地产品接入，保留原应用标识和宿主装配。核对实际编译输入、4 个测试目标及普通 API 正反验证。
- [x] **L5** 已复核旧库回退与保全、目标选择、旧媒体及正式宿主路径。有效结果去重 34 个方法、43 个实例，失败和跳过均为 0。按[验证记录](ChatPackageMigrationAcceptance.md#l5-验证记录)区分有效运行、环境中断与未覆盖项。
- [x] **L6** 分组整理中文提交和历史文档，保留回退工具与风险清单。完成范围限当前分支的本地包接入。

## P7-M 迁移后复核

2026-12-30 · [迁移后复核](ChatPackageMigrationAcceptance.md#p7-m-迁移后复核) · [风险](ChatPackageRisks.md)

- [x] **M1** 核对本地和远端主线、F 至 L 变更、正式源码归属、工程引用、依赖锁及残留文件。
- [x] **M2** Demo 与独立示例 Release 模拟器构建均通过。核对普通导入、显式 SPI 及 11 个指定故障标记，区分启动基准与内部枚举。
- [x] **M3** 复核 K-R1。35 个公开顶层类型，10 项普通访问被拒绝，5 项测试导入在 Debug 可用、常规 Release 不可用。
- [x] **M4** 审查账号锁与关闭、待写入交接、异常保全和 L-W2 双窗口媒体日志。现有证据不足以确认解码故障。
- [x] **M5** 修正旧媒体重开顺序。iPhone 18 Pro 模拟器 3 个方法、4 个实例通过，无失败、跳过和运行时警告。L-W1 保留跟踪条件。
- [x] **M6** 同步验收范围和剩余风险。准备用于后续 PR 的本地版本，未发布、推送或合并。

## P7-N 合并前审查

2026-12-30 · [审查记录与验收摘要](ChatPackagePreMergeReview.md) · [剩余风险](ChatPackageRisks.md)

- [x] **N1** 主线与远端版本一致，审查起点无未提交修改，无需合入 main。
- [x] **N2** 复核累计差异、产品和测试目标、依赖、存储生命周期与宿主交互边界。
- [x] **N3** 校正接入说明和中文注释，核实兼容工具、资源和测试辅助源码用途。
- [x] **N4** 区分已通过的工程配置与需按条件复查的读池、媒体日志、真实目录风险。
- [x] **N5** 核对 L、M 六份历史结果和 46 项隔离清单。脚本单测 20/20，未重复运行模拟器。
- [x] **N6** 准备本地 PR 材料，明确审查重点、验证范围和回退要求。未执行远端写入。

## P7-O 首次正式审查

2026-12-30 · [PR #7](https://github.com/astralchen/QuickLayoutKit/pull/7) · [首次正式审查](ChatPackageMigrationAcceptance.md#p7-o-首次正式审查)

- [x] **O1** 核对主线、分支与工作区，确认未有同来源分支的开放 PR。
- [x] **O2** 推送当前分支，核对上游引用一致。
- [x] **O3** 创建正式 PR，核对首版提交及六份材料。
- [x] **O4** 审查账号生命周期、存储、媒体、测试目标与模拟器故障入口。
- [x] **O5** 完成最小范围隔离复现，记录 1 个通过实例、2 个失败实例以及模拟库连接观察。
- [x] **O6** 提交正式审查意见，更新实施记录和风险清单。审查流程已完成，合并条件尚未满足。

以下三项已在 [P7-P](#p7-p-修复与复审) 定向复验。

- [x] **O-R1** 已验证账号遇到异常空库时拒绝初始化，媒体和模拟日志保全。
- [x] **O-R2** 在设置回调中关闭不会循环等待，已接收写入保序，同账号可重开。
- [x] **O-R3** 最终关闭释放模拟库连接，临时断线仍可重连。

## P7-P 修复与复审

2026-12-30 · [验收报告](ChatPackageMigrationAcceptance.md#p7-p-修复与第二次审查) · [风险清单](ChatPackageRisks.md)

- [x] **P1** 隔离复现空库误初始化、两种回调关闭超时与日志连接未释放，修复前 4 个实例均失败。
- [x] **P2** 复核新账号、旧库与异常空库，对比主库、草稿媒体和日志字节。
- [x] **P3** 分离持久化和通知，核对回调重入、后续编辑及同账号重开。
- [x] **P4** 核对最终关库、保留旧引用、临时重连和新会话查回日志。
- [x] **P5** 核对包、宿主、并发退出和跨进程账号切换。补齐壁纸测试就绪步骤，最终去重 29 方法、39 实例通过，L-W1 继续跟踪。
- [x] **P6** 整理中文提交，复核三项问题的证据、测试归属、依赖和剩余风险，形成 [PR #7](https://github.com/astralchen/QuickLayoutKit/pull/7) 第二次审查结论。

## P7-Q 最终合并决策

2026-12-30 · [决策记录](ChatPackageMergeDecision.md) · [读池验收](ChatPackageMigrationAcceptance.md#p7-q-读池优先级专项) · [风险清单](ChatPackageRisks.md)

- [x] **Q1** 核对远端版本、249 份累计差异、试合并树和 PR #7 状态。
- [x] **Q2** 隔离复现 L-W1，区分异步读取归还优先级、读池占用和检查器开销。
- [x] **Q3** 仅调整离线媒体测试任务，对照同一探针并用仓库原始依赖复验。
- [x] **Q4** 复核历史修复、依赖、审查意见及未覆盖范围，记录剩余风险。
- [x] **Q5** 形成合并建议、[Squash 中文说明](ChatPackageMergeDecision.md#q5-squash-中文提交说明)和回退条件。
- [x] **Q6** 已推送测试与决策文档，更新 PR #7 并锁定 818a64d 完成 Squash 合并。main 已快进同步至 [0abf103](https://github.com/astralchen/QuickLayoutKit/commit/0abf103ba72432810c0bac8106b856a8f3eab79a)，[父提交及文件树核验通过](ChatPackageMergeDecision.md#q6-正式合并结果)。保留开发分支，未发布。

## 按变更选择验证

下表按风险列出可选用例。迁入包的 14 组类使用 `MigrationTests/`，其他宿主单测及 UI 测试分别使用 `DemoTests/` 和 `DemoUITests/`，Swift Testing 保留参数标签与括号。每次只选命中风险的最小集合。新增的公共调用、取消或权限边界如无对应断言，再补定向用例。

| 触发条件 | 优先选择 | 期望 |
|---|---|---|
| 仅文档 | 路径、锚点、空白、Git 范围和计数检查 | 不启动模拟器 |
| 能力推导或注入 | `ChatProviderContractTests/optionalCapabilitiesRequireTransport()`、`ChatAdapterTests/switchesBackendsWithoutSharingState()` | 不能凭声明获得权限，后端命名空间隔离。用 `ChatProviderContractTests/mockResumesAcrossConversations()` 核对内置端，补充外部伪造本机位的负例 |
| 回执、重试或恢复 | `ChatProviderContractTests/retryReconcilesBeforeReplay(idempotent:)`、`ChatProviderContractTests/restartAfterLookupFailureReconcilesWithoutReplay()` | 先核对再重放，未知结果不重复提交 |
| 主库或草稿 | `ChatDatabaseTests/opensReopensAndIsolatesAccounts()`、`ChatStoredDraftTests/revisionProtectsEditsAcrossSendAndRestart()` | 原目录重开，保留较新编辑 |
| 媒体或索引 | `ChatMediaRecoveryTests/interruptedWallpaperImportOnReopen(injected:)`、`ChatSearchIndexTests/missingCheckpointRow()` 或 `ChatSearchIndexTests/cancelDuringBuildThenReopenAndReceive()` | 只选相应子系统，保护文件和检查点 |
| Scene 或会话代次 | `ChatSceneTests/firstInsertThenRecreate()`、`ChatSceneTests/settingsRejectReplacementEntry()` 或 `ChatSceneTests/twoScenesHaveIndependentNavigation()` | 按需用支持多窗口的模拟器，跳过不算通过 |
| 跨进程持久化 | `ChatDatabaseUITests/testAccountRoundTripAcrossProcesses` 或 `ChatDatabaseUITests/testInterruptedSendRecoversOnceAcrossRelaunches` | 需要真实重启路径时再运行 |

**证据格式**　每阶段记录提交或工作区差异、触发项、SDK 与目标、命令或完整测试标识、实际执行数、通过、失败、跳过、未跑及原因。参数化用例区分方法和实例。零执行、仅构建或旧结果均不能计为运行通过。

**暂停与回退**　出现账号串库、权限扩大、重复发送、已提交文件丢失、删除后旧状态写回或交互回退时停止后续迁移。保留失败样本，恢复上一阶段的单一路径，不双写，不删库。沿用 [P6-H 风险记录](ChatReliabilityRisks.md#p6-h-修复后的边界)跟踪并发、壁纸及索引边界。E-W1 只在调度变更或重现时采样。真实 IM 与真机压力专项均不计入本次通过项。

# 聊天维护分支阶段验收与剩余风险

2026-12-25 · P4-J 至 P4-N · `codex/chat-maintenance` · [总实施方案](ChatDatabaseAndIMImplementation.md) · [维护记录](ChatMaintenance.md) · [数据库指南](ChatDatabaseGuide.md)

## P4-N 最终合并决策

**建议接受 [PR #3](https://github.com/astralchen/QuickLayoutKit/pull/3) 当前候选版本，获授权后采用 Squash and merge。** 这批变更集中在 Demo 聊天维护，压缩为一次提交便于追踪和整体回退。2026-12-25 北京时间核对时 PR 仍开放，未批准、未启用自动合并、未合入 `main`。以下统计以远端候选提交为准，不含本地决策记录。

### N1 远端版本与差异

| 核对项 | 结果 |
|---|---|
| 基线 | 本地及远端 `main`、PR 基线和共同祖先均为 [316df36](https://github.com/astralchen/QuickLayoutKit/commit/316df361a459ef77106dd356623547578a3b7daf)。 |
| 候选 | 本地及远端 `codex/chat-maintenance`、PR 头提交均为 [cab29a8](https://github.com/astralchen/QuickLayoutKit/commit/cab29a8216f5391fea868648b05ce04357703ec7)。相对基线领先 15 个提交、落后 0 个。 |
| [完整差异](https://github.com/astralchen/QuickLayoutKit/compare/316df361a459ef77106dd356623547578a3b7daf...cab29a8216f5391fea868648b05ce04357703ec7) | 40 个文件，新增 2,318 行、删除 128 行。含 21 个聊天源码文件、1 个本地化文件、10 个宿主测试文件、2 个 UI 测试文件、6 份文档。逐文件增删数一致，补丁分段不同的会话目录已核对全文。 |
| 内容核验 | GitHub 试合并的两个父提交与上表一致，结果树与候选树相同，均为 `7044fe95d4f7293f532b060c28eed25513a6bed8`。该树可供后续合并结果比对。 |
| 范围 | 框架源码与测试、包声明、锁文件、工程及场景配置无差异。工作区及 Demo 的 10 项依赖未变。沿用 v5 主库、默认 `MockIMProvider` 及外部 IM 注入点，聊天仍在 Demo 内。 |

### N2 合并条件与验收依据

- GitHub 返回 `OPEN`、非草稿、`MERGEABLE`、`CLEAN`。仓库允许 Squash，未设置合并后自动删除分支。未查到适用于 `main` 的强制审查或检查规则。
- [首次审查](https://github.com/astralchen/QuickLayoutKit/pull/3#pullrequestreview-6504986766)发现的 [L-R1](https://github.com/astralchen/QuickLayoutKit/pull/3#discussion_r5053132535) 已修复并解决，未解决讨论 0/1。[第二次审查](https://github.com/astralchen/QuickLayoutKit/pull/3#pullrequestreview-6505097897)对应当前候选，结论为无新增合并阻断项。两次审查均为 `COMMENTED`，无 `APPROVED` 记录，候选提交无 GitHub 检查结果。
- 复核 [M3](#m3-设置删除与关库) 和 [M4](#m4-列表与系统场景) 留存的结果摘要。旧版复现 0/1，修复后 iPhone 14 为 8/8、iPad 双场景为 1/1，0 跳过，结果包无运行时警告。自 [fc44cec](https://github.com/astralchen/QuickLayoutKit/commit/fc44cecced70953dc95473801f31b78ccefbb2cc) 至候选仅改动三份文档，本轮只核对差异、文档和已有证据，未重新构建或运行模拟器。
- [现有剩余风险](#m5-发布与剩余风险)建议继续跟踪，涉及快速多窗口操作、异常中断、高负载连发、缓存成本和历史媒体警告。维持模拟后台及默认单场景。历史批次与本轮定向覆盖分别统计。

### N3 Squash 提交说明

仓库默认会汇总各次提交消息。执行时可直接使用以下标题和正文，避免重复列出阶段日志。

```text
修复聊天跨窗口设置写回与退出保存，优化输入和长文布局 (#3)

- 按账号和联系人协调设置与会话删除，退出前等待已接收的设置和草稿写入。
- 区分加载、保存和删除失败提示，保留仍被引用的壁纸并清理失败导入。
- 修复首次进入聊天时的返回和附件预览关闭后的焦点恢复，结束会话时停止缩略图加载。
- 减少目录重复刷新、输入栏布局和长消息测量，保留阅读位置与回执顺序。
- 补充跨窗口、会话管理和输入交互回归测试，记录性能对照及验收边界。

保留 v5 数据库、模拟后台和外部 IM 接口，沿用现有 Demo 目标及依赖版本。
```

**执行边界**　合并前重新核对基线、候选提交、讨论与检查状态。如版本变化，先核对增量，按影响补测。合并后应核对实际提交唯一父节点及文件树，并保留维护分支。若需回退，通过独立 PR 撤销实际的 Squash 提交，保留账号目录。代码回退不能恢复已经删除的数据库记录或媒体文件。

## P4-M 跨窗口删除与第二次审查

### M1 复现 L-R1

2026-12-25，从 [386d49b](https://github.com/astralchen/QuickLayoutKit/commit/386d49b85a8af3e7bf15141aa83915af6d3a0202) 开始。先将 [L3 的复现步骤](#l3-验收证据与剩余风险)放进测试目标，产品代码保持原样。两个 `ChatSection` 共享同一账号。通过临时触发器暂停第一笔备注，在同一目录排入第二笔设置，另一窗口删除该会话，断开编辑窗口并立即退出。服务停止后再放行，重登时会话已隐藏。入队新消息后，断言读到旧备注“删除前”和置顶开启。**1 个测试失败，2 个断言失败**。

### M2 写入顺序

- [账号环境](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift)在主线程接收操作时记录同一联系人的上一笔任务。[会话目录](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift)的设置与整会话删除同时等待本窗口、同账号同联系人的前序任务。每次只引用先前已登记的任务，两个窗口交叉操作也不会互相等待成环。
- 删除成功由原事务清除设置、隐藏会话并按引用回收原图。删除失败仍从主库恢复已提交的设置。保留断开窗口移交任务、停服后完成已接收的本地写入、关库前等待的顺序。
- 共享范围限于同一账号环境，当前只有五个本地联系人，每个联系人保留一个末尾任务。消息收发、回执和草稿沿用原路径。清空记录也会增加 `generation`，本次没有以它作为拒写条件。

### M3 设置、删除与关库

iPhone 14 模拟器，iOS 26.5，Debug，隔离账号。7 个宿主测试方法通过。参数化方法按 1 个方法计数。

| 用例 | 实际核对 |
|---|---|
| [queuedSettingsCannotSurvivePeerDeletion](../Demo/DemoTests/ConversationDirectoryTests.swift) | 复用 M1 的触发器和停服顺序。删除后会话隐藏，独占壁纸文件已回收。新消息重建后无旧备注、置顶、免打扰、手动未读或照片壁纸。新备注写入成功，清空记录后备注保留且末条消息为空。 |
| directoryFailuresPresentMatchingAlerts | 注入删除失败。删除窗口恢复另一窗口刚提交的备注，保存、删除、读取失败提示分别匹配。 |
| queuedSettingsSurviveLogout、disconnectedWindowFlushesSettingsBeforeLogout | 普通退出和断开后退出均能保存第二笔编辑。另一个账号读不到旧备注，停服后新请求仍被拒绝。 |
| concurrentPinAndWallpaper、twoRejectedWallpaperWritesReleaseSharedImport | 换图与置顶按两种顺序提交都保留字段。两个窗口共享的新图全部提交失败后才回收。 |
| [removingConversationReclaimsOnlyUnreferencedWallpaper](../Packages/ChatKit/Tests/MigrationTests/ChatRecoveryTests.swift) | 清空、共享和回滚保留原图，最后一个引用删除后回收，未关联文件保持不变。 |

### M4 列表与系统场景

- [iPhone 列表交互](../Demo/DemoUITests/ConversationNavigationUITests.swift)通过。长按置顶、未读筛选、标为已读、取消删除、确认删除和从联系人重新打开空会话均符合预期。与 M3 同批，结果包共 8/8。原始日志有两条 UI 测试进程启动测量事件上报失败提示。
- [iPad Pro 13 英寸（M5）双场景](../Demo/DemoTests/ChatSceneTests.swift)通过 1/1。用 [隔离脚本](../Scripts/test-chat-scenes.sh)临时开启多场景，验证共享主库、独立导航、草稿冲突、消息与阅读位置同步、删除后另一窗口退出详情、场景销毁重建、切换账号和重登。此项验证系统场景生命周期，M1 的事务交错由 iPhone 的双目录测试控制。
- 两台模拟器均为 26.5，Debug，锁定依赖。修正后共 **9/9**，0 跳过，结果包运行时警告均为空。iPad 原始日志另有启动测量、CoreText、RTI 和键盘快照提示，未见转场不配对或约束冲突。本轮未重跑全量 UI、真机、Release 性能或外部 IM 联调。

### M5 发布与剩余风险

[修复提交 fc44cec](https://github.com/astralchen/QuickLayoutKit/commit/fc44cecced70953dc95473801f31b78ccefbb2cc) 已推送到 `codex/chat-maintenance`。[L-R1 讨论](https://github.com/astralchen/QuickLayoutKit/pull/3#discussion_r5053192988)已回复验证结果并标记解决。

| 项目 | 状态及后续 |
|---|---|
| L-R1 跨窗口删除 | 已解决。顺序以目录接收编辑的时间为准。将来新增绕过目录的设置或整会话删除入口时也要共享这一顺序。 |
| 多窗口和关库 | 默认单场景。开启多场景前仍需覆盖快速连续导航、尚未收到删除通知时新发起的操作。强制终止进程、存储故障不在正常退出保证内。 |
| 性能及历史提示 | 继续跟踪高负载连发、长文缓存总成本、预览前后台时序、缩略图释放、原生粘贴和实况照片解码警告。详见 [J6](#j6-剩余风险与合并建议) 和 [K5](#k5-分批验收与剩余风险)。 |

### M6 第二次正式审查

复核 [PR #3](https://github.com/astralchen/QuickLayoutKit/pull/3) 相对 `main` 的 `316df36` 的全部差异。至修复提交，维护侧独有 14 次提交，40 个文件。远端与本地逐文件增删行数一致，补丁分段不同的会话目录已核对文件全文。后续提交只更新文档。

1. 复查两个入队入口、断开与退出的等待关系、事务失败回滚、隐藏后重建及照片引用检查。两条前序依赖均在启动异步操作前确定，未发现循环等待。
2. 复查首次返回、预览关闭代次、缩略图关闭、输入状态与长文缓存失效条件。相关实现相对首次审查未变化。既有 UI 测试仍要求一次返回、一次关闭后直接续写。历史结果不计入本轮 9 项。
3. 对照框架源码、依赖锁、工程和应用清单。维持 v5 主库、`MockIMProvider`、外部适配入口及单场景配置。

**结论**　L-R1 已验证关闭，未发现新增合并阻断项。可进入合并决策。本次为代码复核意见，未执行批准或合并。

## P4-L 维护版本与 PR 审查

### L1 版本范围

2026-12-25，审查起点为 `codex/chat-maintenance` 的 `a374ff4`。GitHub、本地和跟踪分支的 `main` 均为 `316df36`。此时维护侧独有 11 次提交，已包含主分支的全部提交。共 40 个变更文件，新增 2,091 行、删除 121 行。后续文档提交单独计数。

| 范围 | 文件数 | 审查内容 |
|---|---:|---|
| Demo 聊天源码 | 21 | 账号与窗口、设置与壁纸、时间线、输入栏、预览、缩略图、消息布局 |
| 本地化 | 1 | 目录加载、设置保存和会话删除三项提示，含英文、简体中文和阿拉伯文 |
| 宿主与 UI 测试 | 10 + 2 | 数据一致性、生命周期、布局和导航，含 Sheet 联合拖动及文档预览前后台时序 |
| 文档 | 6 | 开发入口、实施方案、数据库指南、历史合并记录、维护记录和验收报告 |

工作区锁定的 10 个依赖逐项核对通过。框架源码、工程、依赖清单、锁文件、数据库迁移、传输接口和默认场景配置未改。保留 v5 主库、`MockIMProvider` 和第三方或自建后台注入点，聊天继续在 Demo 目标内。

### L2 生命周期与交互

- [缩略图加载器](../Demo/Demo/Features/Chat/Support/MediaImageLoader.swift)仅在会话结束或页面附件目录整体清理时关闭。已关闭的加载器拒绝新解码，单个文件失效、换页及内存告警保留后续加载能力。
- [预览关闭](../Demo/Demo/Features/Chat/Controllers/ChatViewController+AttachmentPreview.swift)校验预览代次和页面生命周期。预览正常关闭才恢复原来的编辑状态。UI 用例仍要求只点一次关闭且能直接续写。Sheet 用例保留控制器拖动和输入框在窗口内的实际坐标断言。
- [排队设置](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift)只能由目录构造，停服后允许已接收的本地写入完成。新服务请求仍受登录检查约束。账号退出收集断开和存活窗口的写入，随后关闭连接池。同一窗口按序提交，跨窗口顺序见下文。
- [长文测量](../Demo/Demo/Features/Chat/Views/Chat/MessageBodyTextView.swift)复用宽度时比较正文和属性、建议宽度、展示环境与方向。高度仍由当前视图测量。未改变消息与回执提交顺序。

### L3 验收证据与剩余风险

本轮在 iPhone 14 模拟器（iOS 26.5，Xcode 27.3，Debug）串行核对隔离账号。两批均无跳过和结果包运行时警告。没有重复执行完整 UI、Release 性能或真机测试。

| 证据 | 结果 | 口径 |
|---|---|---|
| L 既有定向回归 | 5/5 通过 | 双窗口共同导入失败回收、壁纸失败与后续编辑（备注、照片、退出）、停服拒绝迟到操作、停服后发送确认、长文属性与宽度失效 |
| L 跨窗口删除专项 | **0/1，两个断言失败** | 重建会话后出现删除前的备注和置顶。见 L-R1。 |
| [K5 集成验收](#k5-分批验收与剩余风险) | 历史分批去重 19/19 | 复核了四份测试结果的计数，保留中途失败和修正记录。覆盖键盘、Sheet、预览焦点及导航。 |
| [J5 系统场景](#j5-验证记录) | 历史分批去重 20/20 | 当时覆盖系统场景断开和重登，未组合另一个窗口删除与旧窗口排队设置。 |

**L-R1 · 首次审查发现，M 阶段已修正**　[目录设置队列](https://github.com/astralchen/QuickLayoutKit/blob/386d49b85a8af3e7bf15141aa83915af6d3a0202/Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift#L247-L263)只等待本窗口的前一笔操作。[另一窗口的删除](https://github.com/astralchen/QuickLayoutKit/blob/386d49b85a8af3e7bf15141aa83915af6d3a0202/Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift#L295-L308)可以先于旧编辑提交。[删除事务](../Packages/ChatKit/Sources/ChatStorage/ChatConversationActions.swift)清除了设置并隐藏会话，迟到的编辑仍可通过 [commitQueuedSettings](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) 写回。下一条新消息让同一会话重新可见时，旧备注和置顶也随之出现。验证使用两个共享账号的 `ChatSection`，未启用系统多场景。默认 Demo 为单场景。此次未复现已删除的消息正文恢复。

1. 暂停窗口 A 的第一笔备注事务，在 A 排入第二笔备注“删除前”和置顶。
2. 窗口 B 请求删除同一会话，断开 A 并立即退出。待服务停止后放行首笔写入。
3. 重新登录同一账号，先验证目录中已无此会话。再发送一条新消息重建会话。
4. 预期备注为空且未置顶。实测 `alias == "删除前"`、`pinned == true`。同一测试中的两个断言失败。

建议按账号和会话统一排序设置与整会话删除，或在写事务中核验专用于整会话删除的版本。保留清空记录时的有效设置和正常退出时已排队的写入。补测删除后重建、删除失败、普通退出及新编辑，兼顾待提交壁纸文件的归属。现有历史清空也会增加 `generation`，直接用它拒绝全部旧写入可能误丢有效设置。

[首次审查的临时复现代码](https://github.com/astralchen/QuickLayoutKit/blob/386d49b85a8af3e7bf15141aa83915af6d3a0202/Docs/ChatMaintenanceAcceptance.md#l3-验收证据与剩余风险)已整理为[正式回归测试](../Demo/DemoTests/ConversationDirectoryTests.swift)。修复与验证结果见 [M3](#m3-设置删除与关库)。

**其余风险**　沿用 [J-R2 至 J-R7](#j6-剩余风险与合并建议) 的高负载连发、长文缓存成本、异常中断、粘贴和实况照片历史告警、验证范围及多窗口快速导航。J-R1 已完成本次主分支集成验证。K-R1 的缩略图释放和预览前后台时序继续观察。详细限制见 [K5](#k5-分批验收与剩余风险)。

### L4 与 L5 发布记录

已推送 `codex/chat-maintenance`，创建非草稿 [PR #3](https://github.com/astralchen/QuickLayoutKit/pull/3)。首推版本 `252d750` 相对基线 `316df36` 有 12 次提交、40 个变更文件。PR 和本地各文件增删行数一致。目录文件的补丁分段不同，已核对同一提交下的文件全文。后续补充审查记录仅更新文档。

### L6 正式审查结论

**建议暂缓合并，先修正 L-R1。** 审查范围为 PR #3 相对 `316df36` 的全部差异。发现 1 项已复现的中优先级数据一致性问题，涉及同一账号多个窗口交叉编辑与删除。默认单场景降低了触发范围。其余已审查路径未发现新增的合并阻断项。GitHub 可自动合并只说明无 Git 冲突。

修正后用 [L3 的复现顺序](#l3-验收证据与剩余风险)检查旧备注与置顶均不恢复，确认删除后新设置可以保存、清空记录仍保留设置、删除失败不丢设置、普通断开和退出不丢已接收写入。保留原账号和存活窗口隔离，避免用停止全部写入的方式规避问题。

## P4-K 主分支同步与集成验收

### K1 版本与依赖

2026-12-25 从 `codex/chat-maintenance` 的 `849be69` 开始，工作区干净。GitHub、本地 `main` 与 `origin/main` 均指向 [316df36](https://github.com/astralchen/QuickLayoutKit/commit/316df361a459ef77106dd356623547578a3b7daf)。相对共同基线 `07f2bb6`，维护分支独有 9 次提交，主分支独有 1 次提交。复核 [J1 的 10 个依赖](#j1-分支与依赖)，检出提交均与工作区锁文件一致，依赖工作区干净。构建禁用自动解析。

### K2 合并方向与影响

在维护分支执行 `git merge --no-ff main`，生成合并提交 `5a22427`，父提交依次为 `849be69`、`316df36`。无冲突，合入 4 个文件，新增 98 行、删除 8 行。核验 `main` 是合并提交的祖先，合并时聊天源码与第一父提交完全一致，框架源码与第二父提交完全一致。未修改主分支、依赖、工程或默认场景配置。

- [SheetLayout](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/Presentation/Sheet/SheetLayout.swift) 和 [SheetPresentationController](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/Presentation/Sheet/SheetPresentationController.swift) 将键盘展开高度纳入手势插值和落点选择，保留配置的档位和标识。
- [QuickLayoutKeyboard](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/QuickLayoutKeyboard.swift) 在同一窗口、同一键盘事件内复用已确认的停靠状态，布局时重新计算相交高度。新通知触发重新判定。
- [聊天页](../Demo/Demo/Features/Chat/Controllers/ChatViewController.swift)关闭框架自动键盘避让，由页面协调输入栏与底部遮挡。[照片面板](../Demo/Demo/Features/Chat/Controllers/PhotoPickerController+SheetHost.swift)承载系统选择器。分别复核框架自定义 Sheet 和聊天系统面板，避免遗漏其中一条路径。

### K3 键盘、Sheet、输入栏与预览

Xcode 27.3（27C47），Debug，iPhone 14 专用模拟器，iOS 26.5（23F77）。首批 `integrated` 使用合并提交 `5a22427`，K3、K4 共用一次构建，串行运行。聊天 UI 以测试账号打开数据库，文档和图片使用测试素材。

[中档 Sheet UI 对照](../Demo/DemoUITests/PresentationKeyboardUITests.swift)在两种实现中分别输入两次 x、收起键盘，核对文字保留、位置恢复及原档位。以下为输入框在窗口中的实测值，单位为点。

| 实现 | 打开后顶部 Y | 编辑时顶部 Y | 编辑时宽 × 高 | 收键盘后顶部 Y |
|---|---:|---:|---:|---:|
| UIKit | 456.89 | 113.00 | 358 × 34 | 456.89 |
| QuickLayoutKit | 456.94 | 113.00 | 358 × 34 | 456.94 |

- 框架宿主验证 75% 自定义档位展开、拖动插值、停靠判定重置、容器缩放和中档动画。初次合入的插值测试没有同时经过实际输入框布局，后续在[同一方法](../Demo/DemoTests/SheetPresentationTests.swift)中用已有测试手势驱动控制器，比较窗口坐标中的输入框底边与键盘上沿。
- [输入栏](../Demo/DemoTests/ChatFullscreenLayoutTests.swift)核对输入至 8 行时末行和光标可见、发送按钮不遮挡，分别从键盘显示和隐藏状态打开照片面板。[UI 操作](../Demo/DemoUITests/ChatAttachmentPreviewUITests.swift)覆盖多行输入、删除、发送后收回、照片面板短拖回弹、上下切换档位、关闭与重开、切回键盘。
- 图片预览正常关闭，文档预览切后台再激活后关闭，两条路径都能在原文末尾直接续写 `Keep draft next`。[离开聊天的反向检查](../Demo/DemoTests/ChatAttachmentPreviewTests.swift)要求预览退出期间重新开始编辑次数为 0，原草稿仍在。

### K4 关键聊天路径与缩略图

[会话导航](../Demo/DemoUITests/ConversationNavigationUITests.swift)验证首次进入 Alex 后单次返回、创建会话、发送、搜索、重开。宿主覆盖连续状态刷新时回执替换，以及窗口断开后立即退出时的草稿和排队设置。

首批断言全部通过，但文档预览离开后原始日志对同一临时 `file-thumbnail-*.png` 记录了 9 次 `CreateWithURL` 文件不存在。该文件属于页面副本。此前清理只取消当时的请求和缓存，仍被持有的加载器可以再次接受请求。没有证据将这个问题归因于主分支改动。

[会话结束](../Demo/Demo/Features/Chat/Controllers/ChatViewController.swift)和[页面附件目录整体清理](../Demo/Demo/Features/Chat/Support/AttachmentStore.swift)时调用 [closeThumbnails()](../Demo/Demo/Features/Chat/Support/MediaImageLoader.swift)，先拒绝新请求，再取消在途任务并释放缓存。调用幂等。单个文件失效、暂时离屏及内存警告仍允许后续加载。原图读取、草稿文件租约、回执和数据库结构保持不变。

[生命周期测试](../Demo/DemoTests/ChatMediaPipelineTests.swift)在文件仍存在时向两个会话请求同一文件的新尺寸。已删除会话不新增解码、不回填，存活会话正常收到结果，退出账号后也不能重新排队。

### K5 分批验收与剩余风险

| 批次 | 范围 | 实际结果 |
|---|---|---|
| `integrated` | 合并后 K3 12 项、K4 5 项 | 17/17 通过，宿主 11、UI 6。日志另有 9 次同一缩略图读取失败。 |
| `followup` | 关闭缩略图加载后，增加生命周期与共享缓存检查，增强 Sheet 用例 | 4/6 通过。缩略图读取错误降至 0。联合拖动和文档预览各 1 个方法失败，详见下文。 |
| `drag` | 自定义 Sheet 联合拖动 | 1/1 通过。 |
| `focus` | 预览切回前台后关闭并续写、离开聊天无焦点回抢 | 2/2 通过。 |

- 首版联合测试的输入框按自身高度在 34 点的布局框内居中，拖动时测到约 6 点偏差。改为填满布局框，在拖动前添加基准断言。使用模拟手势驱动已有控制器，下移 4、32 点时分别检查面板位移和输入框底边，键盘对齐容差维持 1 点。松手后检查回弹、焦点及原始档位，收键盘后恢复原尺寸。
- 文档预览首次通过，补测时刚报告 `runningForeground` 就断言关闭按钮可点击，失败于点击前。改为最多等 5 秒，要求原按钮存在且可点击。保留前后台检查、单次关闭、键盘出现、草稿保留和不重新点击输入框就能续写的断言。未修改预览业务逻辑。
- 按各方法最后一次结果去重，19/19 通过，宿主 13、UI 6。各批均无跳过、无结果包运行时警告。原始日志有 RTI 输入会话和测试启动时的调试器版本查询提示。检查照片面板重开后切回键盘的截图，原有两张缩略图、草稿和发送按钮均在键盘上方。

| 跟踪项 | 本轮状态与后续动作 |
|---|---|
| J-R1 键盘与 Sheet | 对 `316df36` 的 iPhone 竖屏集成验证通过。若后续主分支再次修改相关代码，按新差异复核。 |
| K-R1 缩略图与预览 | 已验证会话释放、在用会话继续加载及两种焦点路径。保留文件缺失日志与前后台时序观察，若再现，先核对文件归属和场景状态。 |
| J-R2 至 J-R7 | 延续 [J6 记录](#j6-剩余风险与合并建议)的高负载连发、缓存成本、异常中断、历史粘贴与解码、验证范围和多窗口快速操作。未重复跑性能、完整 UI、iPad 双场景、真机和外部 IM。 |

### K6 审查建议

可以进入维护分支推送和 PR 审查准备阶段。提交审查前重新核对远端主分支是否前进，审查时重点检查缩略图关闭边界及两处测试时序。当前保持默认 `MockIMProvider`、v5 主库及 Demo 内部实现。未推送、未创建 PR、未将维护分支合入 `main`。下方保留 J 阶段历史基线。

## J1 分支与依赖

GitHub 与本地 `main` 核对时均为 [316df36](https://github.com/astralchen/QuickLayoutKit/commit/316df361a459ef77106dd356623547578a3b7daf)。共同基线为 PR #2 合入后的 [07f2bb6](https://github.com/astralchen/QuickLayoutKit/commit/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1)。本轮从 `96b3a8c` 的干净工作区开始，未引入主分支提交。

| 核对方式 | 审查起点结果 |
|---|---|
| `git diff main...96b3a8c` | 维护侧独有 8 次提交，34 个文件，新增 1686 行、删除 96 行。33 个修改，新增 1 份维护记录。 |
| `git diff 96b3a8c...main` | 主分支独有 1 次提交。涉及 SheetLayout、SheetPresentationController、QuickLayoutKeyboard 和 SheetPresentationTests。 |
| `git diff main 96b3a8c` | 两端快照共 38 个不同文件。主分支的 4 个文件与维护侧无路径交集，键盘和 Sheet 行为仍有集成关联。 |

| 类别 | 文件数 | 新增 / 删除 | 核查内容 |
|---|---:|---:|---|
| Demo 聊天源码 | 19 | 361 / 88 | 设置、队列、订阅、控制器、输入栏、气泡与布局 |
| 本地化 | 1 | 69 / 0 | 仅新增加载、保存设置、删除会话三项失败提示。英文、简体中文、阿拉伯文均已填写，既有条目未变。 |
| 宿主测试 | 7 | 603 / 2 | 目录、预览、输入焦点、媒体、消息状态、同步、文本识别 |
| UI 测试 | 2 | 28 / 2 | 首次返回与附件预览后的继续输入 |
| Markdown | 5 | 625 / 4 | 聊天入口、总方案、数据库指南、原合并记录、维护记录 |

逐一比较共同基线、维护端和主分支的包清单、锁文件及 Xcode 工程，内容一致。测试目录按工作区 `Package.resolved` 验证每个检出版本和工作树。一个旧的 QuickLayoutKit 构建缓存中 StickyPagerKit、SVGAView 与锁定版本不一致，未用于验收。取本机 Demo 匹配的 10 个依赖创建独立构建目录，禁用自动解析，未清理或改写其他项目缓存。

| 依赖 | revision 前缀 | 依赖 | revision 前缀 |
|---|---|---|---|
| AppLocalization | `f5a7ea314` | GRDB.swift | `92a554cd0` |
| ListKit | `888d0ad2d` | QuickLayout | `77e11654c` |
| StickyPagerKit | `0cd1f3c22` | SVGAView | `39464c8a0` |
| swift-protobuf | `0c8bd809d` | swift-syntax | `479928653` |
| VAPView | `a8130260a` | ZIPFoundation | `e7048f056` |

## J2 代码与遗留文件

- `64396da` 归档原合并结果和维护边界。原 PR 的历史验收按当时版本保留。已核对本轮相关 Markdown 的本地文件链接。
- `836c15c`、`d1e5da2` 涉及本地编辑排队、失败回滚、壁纸引用和目录去重。相同列表内容可省略界面通知，已提交基线及删除回调仍需更新。
- `7fe1fa2` 涉及原生返回按钮、预览关闭时的选区和焦点、离屏输入提示。保留可见性生命周期和预览代次判断。
- `37723b3`、`14ccfa4`、`b533c4b`、`96b3a8c` 涉及同步编辑、发送按钮、正文测量和气泡布局。保留高度变化与附件处理，未更改数据库顺序、回执时机、分页及底部跟随。
- 排查版本控制文件及未跟踪文件，未发现本轮需清理的测量探针、堆采样代码、日志、临时数据库、冲突副本或测试结果包。忽略项为本地构建缓存、用户配置和系统元数据。保留仍有当前库读取调用的 `ChatLegacyMedia`、协议适配测试和模拟后台示例。没有删除开发分支或历史验收文件。

## J3 数据一致性与生命周期

| 边界 | 审查结论 |
|---|---|
| 数据库与 IM | v5 主库、派生索引和媒体目录仍按账号隔离，默认传输为 `MockIMProvider`。外部 IM 由宿主注入，协议、迁移、服务端消息身份及回执顺序不变。 |
| 退出与设置 | [目录](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift)在编辑时创建不可变变更并排队。停服后仍可完成已接收的本地变更，新请求继续受登录状态约束。目录按字段回滚，保留其他编辑和草稿。 |
| 壁纸与附件 | 只回收确认无引用的本次导入文件。引用查询失败保留文件，清空记录和删除会话仍按原有语义处理。预览主动关闭时保留草稿，离开页面时禁止旧回调恢复焦点。 |
| 消息和页面缓存 | 离屏只暂停输入提示。页面结束取消订阅、清理缩略图和文件租约。长文缓存保留最近 12 项中最多 6 条合格消息，属性版本共享长度限制，正文视图弱引用记录。保留真实高度测量和系统识别。 |
| 窗口断开 | 原实现先从账号注销窗口，随后结束详情。账号退出枚举仍注册的窗口，可能漏掉已断开窗口的草稿和设置。B-04 由静态风险升级为已复现问题。 |

## J4 B-04 修正

[复现测试](../Demo/DemoTests/ConversationDirectoryTests.swift)在真实页面的草稿队列中临时挂起一笔占位操作，保留数据库可写，输入新草稿后直接断开窗口并退出。原版在放行前已经完成退出，重登原账号读不到最后的正文。两个失败断言来自同一个测试。该问题发生在断开窗口与退出重叠的路径，默认 Demo 未启用系统多场景。

- [ChatSection](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift)将账号退出和窗口断开的本地清理集中在一起。断开时撤销旧回调和订阅，收集目录队尾与各详情的草稿操作，交给原账号。保留正常换号的导航和弹窗清理，不向断开的窗口发送导航指令。
- [ChatEnvironment](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift)串接各断开窗口的等待任务，原有操作继续在各自的队列执行。退出时先停止收发，再等所有相关写入任务返回，最后关闭索引和连接池。窗口断开不会停止其他窗口的收发，任务返回仍可能包含存储失败。
- [双场景用例](../Demo/DemoTests/ChatSceneTests.swift)补充重建场景再次编辑、销毁、直接退出、重登回读，测试不主动等待草稿任务。默认 Info.plist 及应用标识保持原样。

## J5 验证记录

Xcode 27.3，Debug，iOS / iPadOS 26.5，锁定依赖，串行执行。iPhone 14 使用专用模拟器和隔离账号。iPad Pro 13 英寸（M5）通过 [test-chat-scenes.sh](../Scripts/test-chat-scenes.sh) 临时启用系统多场景，测试包标识为 `com.sondra.Demo.ChatScenes`。默认 Demo 保持单场景。按 `.xcresult` 的测试方法计数，参数化输入不重复计数。

| 批次 | 设备与范围 | 结果 |
|---|---|---|
| jRed | iPhone，修复前仅运行断开窗口草稿复现 | 0/1，提前关闭和草稿丢失两项断言失败 |
| jFix | iPhone，重跑复现、断开与常规退出两条设置路径、切换账号、停服后拒绝新操作 | 5/5 通过 |
| jVerify | iPhone，目录通知、删除重建、壁纸回滚与共享、离屏输入提示、缩略图和长文记录释放、回执、输入焦点、预览退出。UI 验证首次返回和新建会话发送、搜索、重开 | 9 个宿主方法和 2 个 UI 方法，11/11 通过 |
| jLayout | iPhone，零宽过渡与有效宽度恢复、横向滚动范围（左右布局方向与 0、1、60 条消息共 6 组参数）、阅读锚点 | 3/3 通过 |
| jPad、jPadRetry、jTrace | iPad，系统窗口独立导航、草稿冲突、删除与重开、账号切换、断开立即退出 | 同一方法各 1/1 通过。控制台诊断和处理见下文。 |
| jPadFinal、jTab | iPad，核对场景激活、标签页切换与详情展示时序 | 同一方法各 1/1 通过，最终 jTab 未见转场不配对和零宽布局诊断。 |

**控制台复核**　iPad 首跑的测试摘要没有运行时警告，原始日志中仍出现 1 次 `NavigationHost` 转场不配对和 2 次组合布局诊断。容器宽度与右侧内边距均为 1032 点，消息组没有可用宽度。[时间线](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift)现在按实际容器宽度忽略这种过渡值，保留上一次有效几何和阅读锚点。场景用例在换号前同时核对页面已挂载和列切换已结束，断开后仍直接退出。补充测试的局部函数首次与已有变量同名，`jPadFix` 编译失败、未运行测试，改名后重建。

`jPadRetry`、`jTrace` 和 `jPadFinal` 各通过 1/1，未再出现零宽布局诊断。临时记录将 `NavigationHost` 警告定位在重建场景第一次打开 Alex 期间，早于后续换号和退出。仅等新场景进入前台且转场协调器为空，仍出现 1 次警告。移除临时标记，最后只复测该场景，增加旧标签页已离开窗口的条件。

**修正后合计**　分批去重 20/20 个方法通过，iPhone 19 个、iPad 1 个，含 18 个宿主方法和 2 个 UI 方法。最终各组结果包无跳过、无运行时警告。`jTab` 原始日志未再出现转场不配对和无效布局，仍有 CoreText 字体替代、RTI 输入会话和键盘快照提示。只调整测试导航次序，应用导航逻辑未变。未将修正前的失败或重复诊断批次计入通过数。

## J6 剩余风险与合并建议

| 跟踪项 | 影响与证据 | 后续处理 |
|---|---|---|
| J-R1 主分支键盘与 Sheet 变更 | J 阶段尚未包含 `316df36`，后续见 [K5](#k5-分批验收与剩余风险)。 | 合并决策前先将当时最新的主分支同步至维护侧，检查键盘展开时下拖 Sheet、输入栏遮挡、预览后焦点与返回。 |
| J-R2 高负载连发 | [P4-I](ChatMaintenance.md#i5-低负载-release-对照)记录低负载下第二条可见 P50 从 116.01 降至 87.10 毫秒。较高负载时最慢仍为 348.27 毫秒。普通短文主对照 P95 增加 1.24 毫秒。 | 对用户可复现的慢样本同时记录主机负载、回执和重算次数。保留原回执时机，暂不扩大缓存。 |
| J-R3 页面内存 | P4-I 采样的正文快照折算量由 7.0 增至 18.5 KiB，未含属性对象。多页面可分别持有缓存。 | 保持每页上限。若增加可保留的会话数，先验证长文与媒体共同占用。 |
| J-R4 写入失败与中断 | 正常关库等待已排队操作。磁盘故障、进程被终止、冲突仍可能导致保存失败。引用不明的壁纸会保留。 | 继续按修订号和数据库引用恢复，避免扫描删除不确定文件。 |
| J-R5 历史交互与系统告警 | [P3-Q](ChatDatabasePreMergeReview.md#p3-q-最终合并决策)记录原生粘贴历史超时及两条实况照片线程优先级警告。本次没有重测这些场景。 | 出现同类问题时按专项目录复测，保留历史结论。 |
| J-R6 验证边界 | 本轮仅覆盖模拟器和模拟后台，未运行全量 UI、真机、Release 性能重测或外部 IM。 | 接入真实服务商、启用多场景或改变包边界前分别评估。继续保留 Demo 内部实现及现有接口。 |
| J-R7 快速导航 | 隔离多场景测试在旧标签页未离开时打开详情，曾触发转场不配对。调整测试时序后单次通过，未修改应用导航。 | 若启用多场景，补测实际快速点按标签页和会话的连续操作。 |

**验收建议**　B-04 在正常退出路径已修复。当前定向回归通过，可继续在维护分支进行下一轮主分支集成验证。保留模拟后台和现有工程结构，本次未同步主分支代码、未推送、未合并。

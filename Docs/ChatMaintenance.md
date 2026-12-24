# Demo 私聊维护记录

2026-12-24 · 基线 [`07f2bb6`](https://github.com/astralchen/QuickLayoutKit/commit/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1) · [开发入口](../Demo/Demo/Features/Chat/README.md) · [正式合并结果](ChatDatabasePreMergeReview.md#p4-a1-正式合并结果)

当前使用账号隔离的 v5 数据库和 `MockIMProvider`，保留外部 IM 适配接口。聊天入口要求 iOS 26，代码仍在 Demo 目标内。维护时先找具体受影响的路径，再决定验证范围。

## 资料与脚本清单

### 日常入口

| 需求 | 入口与范围 |
|---|---|
| 排查数据或文件 | [数据库指南](ChatDatabaseGuide.md)与[建表代码](../Demo/Demo/Features/Chat/Database/ChatSchema.swift)。主库决定引用关系，派生索引和模拟服务日志各有用途。 |
| 查看后台约定 | [IM 接入指南](ChatIMIntegrationGuide.md)涵盖账号范围、可选能力、回执、错误和恢复。默认后台在 [ChatEnvironment](../Demo/Demo/Features/Chat/Environment/ChatEnvironment.swift) 内创建。 |
| 选取用例 | [回归脚本](../Scripts/test-chat-regression.py)读取 [ChatRegression scheme](../Demo/Demo.xcodeproj/xcshareddata/xcschemes/ChatRegression.xcscheme)。用 `--list` 查看分组，`--test` 仅接受 UI 主清单中的方法。宿主单项用 Xcode 的完整测试标识。 |
| 修改选择器或报告解析 | [脚本自测](../Scripts/test_chat_regression.py)验证清单与结果处理。改业务代码时无需重复执行脚本自测。 |

在仓库根目录可只列清单，以下命令都不会启动模拟器。

```sh
python3 Scripts/test-chat-regression.py --list
python3 Scripts/test-chat-regression.py --profile host --list
```

P4-A 静态清点得到 UI 102 项，分为 chat 37、menu 21、pad 2、preview 38、save 1、smoke 3。宿主 493 个方法，包括 P3-P 新增的两个粘贴方法。P3-O 的 491/491 是此前完整执行结果，不能据清单将其改写为 493/493。手机 `ui` 和 `full` 不含 iPad 组。粘贴与相册用例会影响设备状态，按脚本说明使用专用模拟器。

### 专项工具

| 入口 | 何时使用 |
|---|---|
| [隔离清单](../Scripts/chat-isolated-tests.txt) | 46 个指定宿主方法，存储 10、媒体 13、契约 23。用于隔离验证，独立于自动发现的宿主清单。 |
| [双场景](../Scripts/test-chat-scenes.sh) | iPad 多窗口生命周期发生变化时使用，脚本生成独立的场景清单和应用标识。 |
| [性能基准](../Scripts/test-chat-performance.sh) | 数据量、深分页或启动出现性能问题时按需运行 Release 基准。 |
| [媒体基准](../Scripts/media-benchmark/README.md)与[配对素材生成器](../Scripts/make-live-photo-fixture.swift) | 用于媒体专项。保留现有样本、测量脚本和[历史结果](../Scripts/media-benchmark/results)，日常回归不重新生成样本。 |
| [房间公屏验证](../Scripts/verify-public-chat.sh) | 面向 RoomPK、公屏消息与关注交互。私聊修改不默认执行此脚本。 |

### 历史材料与仍在使用的文件

- [实施方案](ChatDatabaseAndIMImplementation.md)按阶段保存执行记录。17 份 `ChatRegression*Results.md` 中，[P0 报告](ChatRegressionP0Results.md)的表格仍由脚本解析。移动文件或改变列格式时先核对 `inventory()`。其余报告保留各轮结果，查最近一次完整 UI 回归看 [P3-O](ChatRegressionP3OResults.md)，原生粘贴修复后看 [P3-P](ChatDatabaseAndIMImplementation.md#p3-p--r7-原生网址粘贴与第四次审查)。
- [拆包评估](ChatPackageReview.md)及[逐文件清单](ChatPackageInventory.md)记录 P3-G 的依赖快照。出现第二个实际调用方后再评估。原[自适应 UI 规格](ChatUIDesignSpec-2026-11-04.md)和[移动 IM 数据库设计参考](mobile_wechat_database_design_field_comments.md)保留为设计资料，当前行为以 Demo 源码及相应验收记录为准。

## P4-B1 模块职责与维护边界

基线包含 163 个聊天 Swift 文件。按目录核对源码和引用，重点沿启动、收发、目录、草稿和退出路径阅读实现。B1 至 B4 保留静态审查时的判断，后续处理见 [P4-C 实施记录](#p4-c-实施记录)。

| 入口 | 谁负责什么 | 后续修改时注意 |
|---|---|---|
| [ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) 与 ChatEnvironment | 会话协调登录意图和窗口，环境决定账号根目录、开库、适配器和关闭顺序。 | 区分窗口断开、临时断网和结束登录。共享账号连接不能随某个详情关闭。 |
| [ChatService](../Demo/Demo/Features/Chat/Services/ChatService.swift) 与 [IMProvider](../Demo/Demo/Features/Chat/Transport/IMProvider.swift) | 服务协调订阅、重连、补拉、待发和已读补报。适配器负责通信，按协议声明额外能力。 | 同一 actor 在等待期间可重入。保持登录标识、断线代次和补拉完成代次各自的含义，避免把它们合并为一个在线标记。 |
| [ChatMessageRepository](../Demo/Demo/Features/Chat/Repositories/ChatMessageRepository.swift) 与 [ChatDatabase](../Demo/Demo/Features/Chat/Database/ChatDatabase.swift) | 仓储负责事务和消息身份，数据库负责连接池、账号与版本检查。 | 不将发件、草稿版本、回执或媒体引用拆成独立的页面写入。 |
| [ChatSection](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) 与 [ConversationDirectory](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift) | 每个场景管理导航、详情缓存和目录。设置先更新窗口，再按字段排队提交。 | P4-C 已将失败后的单联系人回读封装到仓储的 `inboxRow`。删除会话仍排在同窗口的设置写入之后。 |
| [ChatTimelineBinding](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift)、[ChatViewModel](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel.swift) 与 [ConversationView](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift) | 绑定层转换数据库快照，模型生成呈现信息，视图处理滚动、阅读位置和命中。 | 详情按联系人缓存。先测离屏订阅和界面刷新次数，有实测开销再改，避免破坏切回会话时的阅读位置。 |

## P4-B2 数据库与 IM 调用链

| 场景 | 关键路径与检查结果 |
|---|---|
| 首次进入 | `ChatEnvironment.launchEnvironment` 选择默认账号或隔离环境。开库后创建仓储和后台，`ChatService.start` 订阅、连接、补拉并恢复待发。默认模拟服务先补拉再清理媒体，避免误删未收到的语音回复。 |
| 发出消息 | [编辑器提交](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Interaction.swift) → `ChatTimelineBinding.submit` → [DatabaseDraftStore.submit](../Demo/Demo/Features/Chat/Repositories/ChatDraftRepository.swift) → `ChatService.submit/send` → `enqueue`。消息、发件任务和有版本条件的草稿清除同事务提交。随后 [发件队列](../Demo/Demo/Features/Chat/Repositories/ChatOutbox.swift)领取任务，由后台确认。入队成功和远端确认是两个时间点。 |
| 接收与恢复 | 事件和增量补拉经服务、仓储进入主库。重连在同步后恢复待发，重复恢复请求按断线代次协调。回执补拉失败保留游标，[本机已读](../Demo/Demo/Features/Chat/Repositories/ChatReadState.swift)和远端补报分开处理。 |
| 列表与详情 | [ChatTimeline](../Demo/Demo/Features/Chat/Repositories/ChatTimeline.swift) 的 `inbox` 按联系人读取摘要，`timeline` 按窗口读取详情。两者均对输出去重并仅缓冲最新快照。它们需要不同数据，不能据订阅数量判定重复查询。 |
| 清空与删除 | [删除事务](../Demo/Demo/Features/Chat/Repositories/ChatConversationActions.swift)保留消息去重身份。删除整个会话才清理设置、背景、草稿并使旧草稿版本失效。清空记录保留壁纸。 |

### P4-B 静态审查结论（修复前）

**1. 已确认的提示错误，优先修正。** [目录](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift#L265)的观察失败、设置回滚和删除失败共用 `observationFailed`。[窗口](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift#L56)固定使用 [imessage.draft.restoreFailed](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Localizable.xcstrings#L14189)，简体中文为“草稿无法恢复”。用户设置壁纸或删除会话失败时会得到与操作无关的提示。建议携带失败操作类型，分别提供目录读取、设置保存和会话删除文案，保留真正的草稿恢复提示。验证三种失败的提示映射，加一条模拟器可见提示检查。

**2. 退出时排队设置可能未提交，先定向复现。** [目录写入](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift#L225)等待前一笔后才调用 `ChatService.update`。[关闭流程](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Environment/ChatEnvironment.swift#L128)先停止服务，再等待窗口返回的任务。如果第二笔此时才进入 [update](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Services/ChatService.swift#L581)，会被 `requireSession` 拒绝。退出时目录已清空待提交状态，失败回调可能提前返回。等待任务结束不能证明写入成功。[已有 logout 场景](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/DemoTests/ConversationDirectoryTests.swift#L421)直接重置目录，未覆盖这一整条关闭路径。

建议先在隔离账号暂停第一笔写入，排入第二次改备注，走实际 `session.logout()`，释放第一笔后重开旧账号检查最终值，并确认新账号无旧数据。若复现，将退出前已接收的本地写入与停用后的新请求分开，保留旧服务拒绝网络操作的保护。普通 Demo 启动没有主动换号步骤。

**3. 新壁纸原图可能在保存失败后遗留。** [应用壁纸](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Controllers/ChatBackgroundController.swift#L179)先由 [storePhoto](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Models/ChatPreferences.swift#L60) 落盘，再排队更新数据库。[设置事务](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Repositories/ChatSettingsRepository.swift#L79)成功后只检查被替换的旧图，失败回滚没有处理本次新写入的文件。启动清理只覆盖 `Media/`。建议用有效新图触发写入事务失败，检查文件、旧图和数据库引用。若复现，回收范围只限本次创建且确认无人引用、没有待提交使用的文件，禁止扫描清理整个目录。

**4. 多窗口断开后立即退出存在等待空档，按需验证。** [disconnectWindow](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift#L92)先解除窗口注册，再结束详情并触发草稿保存。紧接着退出时，[账号关闭](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift#L88)仅向仍注册的窗口收集任务。[现有双场景测试](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/DemoTests/ChatSceneTests.swift#L210)显式等待了草稿操作。默认 [Info.plist](../Demo/Demo/Info.plist) 关闭多场景，待调整该能力时，再用专项配置验证关闭窗口后立即退出并重开草稿，不额外等待测试对象。

B 阶段后三项为静态推断。C 阶段已复现其中的排队设置和壁纸遗留问题，详见下文。P3 留下的原生粘贴偶发超时和两条实况照片线程优先级警告继续按[原记录](ChatDatabasePreMergeReview.md#p3-q-最终合并决策)跟踪。

## P4-B3 中文注释与命名审查

现有注释已解释发件入队、断线代次、媒体引用和草稿版本冲突。后续修改对应代码时，建议优先补齐以下契约，避免在实现尚未验证时写入过强的保证。

| 位置 | 建议写清的约定 |
|---|---|
| `ConversationDirectory.observationFailed` | 明确错误来自观察、设置保存还是会话删除。改为带操作类型的回调时同步调整名称，区分数据回滚与提示展示。 |
| `ChatSection.leaveAccount`、`ChatEnvironment.close(after:)` | 说明返回的任务涵盖设置与草稿，标明停止接收新操作的时点、等待范围和失败处理。任务完成与事务成功应分别描述。 |
| `ChatTimelineBinding.submit` | 说明末条客户端 ID 用于识别当前窗口发出的消息，任务成功表示本地入队，送达状态随后由观察更新。 |
| `ChatWallpaperStore.storePhoto` | 说明成功返回时只写入文件，数据库引用尚未提交。后续若引入失败清理，应标明新文件的所有权和移交时点。 |

## P4-B4 遗留代码与文件去留

| 对象 | 结论 |
|---|---|
| 旧存储和模拟发送 | 应用源码未找到旧 `ChatDraftStore`、`MessageSending` 或 `ChatTestViewModel` 引用。[MessageSending](../Demo/DemoTests/MessageSending.swift) 与[模拟回复](../Demo/DemoTests/ChatTestViewModel+Replies.swift)位于测试目录，保留独立渲染用的 `ChatImmediateActions`。 |
| [ChatLegacyMedia](../Demo/Demo/Features/Chat/Storage/ChatLegacyMedia.swift) | [时间线](../Demo/Demo/Features/Chat/Repositories/ChatTimeline.swift#L70)仍需读取当前库中仅有关联表的媒体。保留该实现及[专项用例](../Demo/DemoTests/ChatLegacyMediaTests.swift)，不引入旧库迁移。 |
| `MockVendorIM`、`MockServerIM` | 保留[适配器契约测试](../Demo/DemoTests/ChatAdapterTests.swift)和指南示例使用的模拟实现。默认启动继续创建 `MockIMProvider`。 |
| 启动参数和诊断 | 隔离账号参数受 DEBUG 保护，启动基准限模拟器，模拟发送暂停限 Debug 模拟器。保留有明确调用方的入口。 |
| 仅检出声明的符号 | 对照 Demo、测试和 Scripts 中的 Swift 引用，逐一核对文字扫描只命中一次的方法。6 个候选均为系统委托回调，涉及录音、Quick Look、滚动、编辑和转场，不能依据文本命中数删除。 |

本轮没有确认可安全删除的业务文件。保留历史报告、工具和原分支。

## P4-C 实施记录

2026-12-24，基于 `codex/chat-maintenance` 的 `64396da`，继续使用 v5 主库和 `MockIMProvider`。复现使用 iPhone 14、iOS 26.5 模拟器上的独立目录和临时 SQLite 触发器。触发器只由[测试代码](../Demo/DemoTests/ConversationDirectoryTests.swift)创建。分阶段统计见[实施方案](ChatDatabaseAndIMImplementation.md)。

| 问题 | 处理与验证 |
|---|---|
| B-02 退出时排队设置 | 暂停第一笔备注，第二笔排队后退出。修复前重开只看到第一笔。现在[目录](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift)在接收时生成不可变编辑，重置时解除环境绑定，关闭连接池前等待原账号队列。修复后重开看到第二笔，新账号没有该备注。直接调用已停止的服务仍被拒绝。 |
| B-01 失败提示 | [窗口](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift)按读取、设置保存和删除分别提示。模拟器窗口实测三种失败，中文、英文、阿拉伯语资源均已补齐。草稿恢复路径保留原提示。 |
| B-03 失败遗留新图 | 修复前，旧图与记录已回滚，但新文件仍存在。现在[账号环境](../Demo/Demo/Features/Chat/Environment/ChatEnvironment.swift)共享新图登记。[设置仓储](../Demo/Demo/Features/Chat/Repositories/ChatSettingsRepository.swift)在数据库写队列确认没有引用后，仅由最后一个失败的使用者回收新图。已有图、无关文件及仍在排队的共享图均受保护。 |
| B-04 多窗口断开后立即退出 | 保留待验证。两个目录共享壁纸的用例未模拟系统销毁 Scene 和账号退出交叠。默认场景配置未变化。 |

清理范围见[媒体与退出](ChatDatabaseGuide.md#媒体与退出)。不扫描历史文件，不对进程中断前的未提交文件作回收保证。以后若只修改上述某一条路径，优先运行对应方法，按改动范围增补验证。

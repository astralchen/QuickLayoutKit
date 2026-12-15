# QuickLayoutKit 聊天模块数据库化及 IM 架构实施方案

分支 `codex/chat-database-im`，起点 `183302e`。本页同时记录范围、验收标准和实测结果。下表中的目标只有通过对应验证后才算完成。补测要记录设备、系统、测试范围、失败和跳过项。

**当前进度（2026-12-15）**　P0、P1-A 至 P1-G 已有分阶段验证记录。P1-G 的模拟通信、附件中断和单窗口、双窗口定向回归通过。会话列表性能波动见 [G5](#p1-g5--2026-12-15-聊天交互与性能回归)。默认入口和模拟 IM 继续沿用。[后续工作计划](#后续工作计划)正在执行 P1-H 双入口完整回归和切换评估。

## P0 追加实施与追踪

从 `4153e3a` 继续。保留原入口，对照测试使用相同的 ChatRegression scheme、应用操作和交互断言。下表记录本轮最新进度，首轮记录保留当时的验证范围。

| 阶段 | 工作内容 | 进度 |
|---|---|---|
| P0-A | 让 ChatRegression 全部用例可选择数据库入口，补齐样例、翻页和重试 | 28 项单元测试、3 项 UI 通过 |
| P0-B | 混合媒体、语音合成及回退、预览、键盘、侧滑取消 | 45 项单元通过，UI 见 P0-D |
| P0-C | 旧目录、UserDefaults、个人背景的一次性导入及冲突保护 | 63 项通过，使用隔离数据 |
| P0-D | 原入口、数据库入口的全套结果和故障复测 | 本阶段两组各 94 项通过、7 项共同失败 |
| P0-E | 修复系统选择器实况资源包导入 | 25 项单元测试通过，双入口各 3 项 UI 通过 |
| P0-F | 恢复系统文本识别操作，保留消息菜单 | 21 项单元测试通过，双入口各 9 项 UI 通过 |
| P0-G | iPhone 14 真机隔离测试和包内媒体 | 9 个套件，41 项通过，0 失败，0 跳过 |

**2026-12-14 验收结果**　按每个方法的最后一次完整验证统计，[101 项模拟器 UI 对照](ChatRegressionP0Results.md)在原入口和数据库入口各通过 101 项。结果来自多轮定向复测和不同设备，未在最终版本一次性重跑全套。真机的 41 项单独统计。默认入口保持不变，数据库仍通过开发开关启用，通信继续使用模拟服务。

### P0-A · 回归入口与数据准备

所有测试共用原有 Xcode scheme。先给 SIMULATOR_ID 赋值，再分别执行以下命令。第二次执行时，测试进程向应用传入独立账号。每个 XCUIApplication 实例使用一个 UUID，同一实例启动多次保留数据。测试运行日志需包含「聊天回归使用数据库入口」。没有这个标记的结果不计为数据库入口。

```sh
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme ChatRegression -destination "id=$SIMULATOR_ID" -parallel-testing-enabled NO test
TEST_RUNNER_CHAT_REGRESSION_DATABASE=1 xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme ChatRegression -destination "id=$SIMULATOR_ID" -parallel-testing-enabled NO test
```

- 101 个用例包括附件预览 38、音频卡片 9、草稿 3、全屏 6、键盘及历史和文本检测 19、消息菜单 22、会话导航 3、系统窗口缩放 1。系统窗口缩放需要 iPad。相册写入项延续原有显式开关。
- 已提交的菜单、视频、文件及媒体组测试样例先入库，编辑中的预览草稿仍通过输入栏导入。普通样例包含最近 38 条和早期 60 条，每次向前读取 20 条。中文故障演练只让首次较早页读取失败，重试成功后才扩大窗口。长按菜单和失败图标都交由同一重试入口处理。
- 首次编译发现包内资源导入器需要 iOS 17，已给调试样例补上可用性判断。iPhone 17 Pro 模拟器 iOS 26.5 通过 ChatHistoryTests、ChatStoredDraftTests、ChatServiceTests 共 28 项单元测试。
- 同一台模拟器的三项数据库 UI 用例通过。混合媒体草稿经重启恢复后可预览和发送。中文分页实际出现失败、重试、更早记录、到达开头和发送成功五个检查点。长按失败消息可以原位重试，重试后不再显示「重新发送」。日志确认三次均走独立数据库账号。

### P0-B · 混合发送与模拟语音

- 文档发送复用原有校验，跳过纯空白片段，拒绝重复附件和无效文件。短会话不额外显示历史结束提示。草稿、预览、取消返回及键盘继续使用原 UI。
- 模拟服务通过可注入的语音回复接口调用 AudioController。每条语音单独使用临时目录，将合成文件保存为账号内资源。声线或文件生成失败时复用原件并分配新的附件身份。进程恢复时先补拉再回收孤立文件，防止刚生成但未显示的回复被误删。
- iPhone 17 Pro 模拟器 iOS 26.5 的 ChatStoredInteractionTests、ChatMediaPersistenceTests、ChatAudioAttachmentTests、ChatEquivalentReplyTests、ChatServiceTests、ChatTimelineTests、ChatDraftTests、ChatMessageStatusTests 共 45 项通过。新用例验证合成成功与失败回退、重开后文件内容、顺序、补拉前文件保护、混合文档校验。可控合成器使用测试字节，不能证明真机声线和录音质量。

### P0-C · 本机数据导入

- 单独使用 Debug 参数 `-chat-database-local` 启动时，固定账号 `local-demo` 首次开库自动读取 Application Support/ChatDrafts、ChatWallpapers 和标准 UserDefaults 的 `chat.preferences.<联系人原始 ID>`。新库位于 Application Support/Chat/Accounts 下的账号摘要目录。未提供该参数时继续使用原入口。指定测试账号时优先进入隔离的开发库。
- 原 Demo 没有登录账号归属记录，因此只允许这一个本机入口绑定旧数据。正式多账号接入仍需由宿主提供账号归属。按联系人提交偏好、草稿引用和完成标记。保留原始目录和偏好，不覆盖数据库中已有的新设置、草稿或清空边界。若壁纸损坏、附件不全或旧偏好无法解析，当前联系人不标记完成，修复源文件后重启可继续。移除启动参数可回到原流程，数据库新写入不会反向同步到旧存储。
- iPhone 17 Pro 模拟器 iOS 26.5 共 15 个套件 63 项通过。ChatLegacyMigrationTests 通过正式建库函数读取隔离的 UserDefaults 套件和临时目录，使用随包 JPEG 和 Live Photo 配对文件，覆盖重复启动、跨目录隔离、保留清空状态、坏偏好中断与重试、已有内容优先。ChatStoredDraftTests 另测缺失及损坏壁纸。未对用户真实文件执行迁移。
- 初次测试编译中 Swift Testing 宏无法展开带尾随闭包的可选断言。将候选数组和取首项断言拆开后，构建及复测通过。

### P0-D · 双入口回归

**截至 P0-D 的对照结果** 原入口首轮 76 项通过、21 项失败、4 项跳过，数据库首轮 81 项通过、17 项失败、3 项跳过。按每个方法最后一次结果统计，两组均为 94 项通过、7 项失败、0 项跳过。剩余的 6 项系统文本操作及 1 项相册实况导入在两组均失败。未发现仅在数据库入口失败的用例。后续修复及验证见 P0-E 至 P0-G。

- 2026-12-14 在 iOS 26.5 串行执行每套 ChatRegression。原入口首轮为 iPhone 14 上的 `4153e3a`，数据库入口首轮为 iPhone 17 Pro 上的 `7deea45`。首轮硬件和相册内容不同，不能把结果差异直接归因于数据库。复测使用本轮实现及更新后的测试代码，原入口无数据库参数。按测试方法统计，同一用例的多处断言失败只算一项。完整记录见[双入口逐项对照](ChatRegressionP0Results.md)。
- 两台首次录音时都出现了麦克风提示，XCTest 在下一项才处理弹窗。系统照片选择器的首次使用说明也会遮住网格。测试复用同一套面板坐标换算与说明关闭流程，依据输入栏中可见的真实缩略图位置点击，继续检查进入预览、退出及删除。
- 横屏大字菜单测试改为进入会话后旋转，校验实际窗口宽高，再长按可见媒体。方向和辅助功能开关在 XCTest 清理回调中恢复，防止一次点击失败影响下一项。原入口首轮中断时，单独按初始日志恢复了模拟器的减弱动态效果和降低透明度，均核实为关闭。
- 媒体和音频混发时，编辑器可见部分有时仅 30 点高。原来的固定点击位置会打开音频预览。改为按正文、卡片和发送按钮的实际位置点击空白区。阿拉伯语大字模式下，键盘弹出后先用系统快捷键将光标移到附件末尾，再验证键盘删除音频后仍保留照片。相册测试继续要求 3 张照片、录音、文字发送后能看到分开的回复和至少 6 点间隔。链接卡片加载后尺寸会变化，删除测试用右上角相对坐标，仍要求删除后正文和键盘保留。
- iPad Pro 13 英寸 M5 模拟器 iPadOS 27.2 从上一次留下的窄窗启动时，先用系统窗口按钮放大。通过拖动窗口角缩到单栏，再展开核对草稿与会话选中。两种入口的窗口缩放和横屏窄照片面板均复测通过。
- 录音、保存与预览只验证模拟器流程。相册写入测试须显式设置 `TEST_RUNNER_CHAT_MENU_PHOTOS_WRITE=1`，会在测试相册新增实况和 GIF 各一项。请使用专用模拟器。粘贴用例需先读取和还原原始剪贴板，已有跨应用内容时可能卡在系统授权弹窗。复测改用未存放用户数据的新模拟器。

### P0-E · 实况资源包导入

2026-12-14 在模拟器复现。PHPicker 同时交付 `com.apple.live-photo-bundle` 和 `public.jpeg`，包内包含照片、配对视频与元数据，但用于判断普通实况对象的 `UTType.livePhoto` 返回不匹配。旧代码于是取了静态 JPEG。

- [LivePhotoImportRequest](../Demo/Demo/Features/Chat/Support/LivePhotoImportRequest.swift) 优先处理系统声明的配对包。在临时目录回调结束前只复制唯一一组普通图片和视频文件，忽略符号链接。用 PhotoKit 验证可重建后交给原有草稿流程。复制失败、重建失败或取消时清理副本。对象型实况和已有的原件恢复流程仍可用。包导入路径不请求额外相册权限。
- iPhone 14 模拟器 iOS 26.5 的 ChatLivePhotoTests、ChatLegacyMigrationTests、ChatMediaPersistenceTests、ChatStoredInteractionTests 共 25 项通过。新增用例验证包与静态图同时提供、临时目录释放、配对重建、异常文件及写入冲突。
- 同一模拟器的原入口和数据库入口分别运行 3 项 UI，均通过。系统相册导入后验证实况标记、按住播放、松开恢复、循环和来回播放的实际画面变化。另测草稿转消息以及普通图片和 GIF 不显示实况标记。未在真机读取个人相册。

### P0-F · 系统识别操作和消息菜单

- iOS 17 起，[消息正文](../Demo/Demo/Features/Chat/Views/Chat/MessageBodyTextView.swift)原先在消息菜单启用时一律拒绝 UIKit 的文本项菜单。现在保留 HTTP、HTTPS、邮件和普通文字的消息菜单，其他带协议的识别项交给 UIKit。文字选择模式仍使用系统编辑菜单。
- 排查时曾放开长按手势，导致普通网址长按没有显示消息菜单，已撤回该尝试。金额换算也曾两次未显示，最终版本两组均按原断言看到系统换算结果。保留测试的交互步骤与断言。
- iOS 26.5 模拟器上，iPhone 17 Pro 的 ChatTextDetectionTests、ChatMessageMenuTests、ChatMessageMenuPreviewTests 共 21 项通过。iPhone 14 原入口、iPhone 17 Pro 数据库入口各通过 9 项 UI，包含日期、航班、金额、电话、快递、单位换算，以及单击网址打开浏览器、长按网址显示消息菜单、文字复制删除取消与选择。原入口首次为 8 项通过，长按网址用例在进入会话等待输入框时超时，尚未执行长按。用同一构建单独复测通过。数据库组逐项核对启动标记。

### P0-G · iPhone 14 真机隔离验证

- 2026-12-14，iPhone 14 真机 iOS 27.2.1，Xcode 结果包确认 9 个套件 41 项通过，0 失败，0 跳过。范围限临时库、独立偏好、测试替身和包内资源。没有在真机上录音、读写系统相册或迁移个人聊天数据。
- ChatLegacyMigrationTests、ChatMediaPersistenceTests、ChatStoredInteractionTests、ChatProviderContractTests 覆盖隔离迁移、媒体持久化、消息交互及模拟通信约定。ChatTextDetectionTests、ChatMessageMenuTests、ChatMessageMenuPreviewTests 验证识别与菜单逻辑。ChatWindowTests 只选两个订阅窗口共享提交结果与草稿文件复用。此处没有启动两个系统窗口。
- ChatLivePhotoTests 选取 9 项，覆盖包内配对文件重建与导出、实况标记、资源包优先级、失败和取消清理、循环与倒放帧、保存后重开及预览菜单。真机未执行系统选择器或完整 UI 回归。

## P1-A · 百万条消息基准

[ChatScaleTests](../Demo/DemoTests/ChatScaleTests.swift) 只在模拟器编译，须显式启用。测试在独立临时目录建库，退出清理，不读取现有账号。1,000 个会话中主会话 10 万条，其余共 90 万条。写入后校验会话、消息、文本和主会话总量，再重开数据库。中文短文本约每十条命中一次「聊天」。

### 复跑

第一次 Release 构建未能运行测试。DemoTests 中 16 个文件引用了仅 Debug 提供的预览数据。以下命令仅为这次基准排除这些测试文件，应用代码保持 Release 优化，开启测试访问。未修改工程的默认构建设置。先在仓库根目录设置专用模拟器的 `SIMULATOR_ID`，执行后检查日志包含两组首次耗时和 20 次 P95，不能把未启用时的跳过计为通过。

```sh
fixtures=$(git grep -lE 'VoiceRoomPreviewData|ConversationPreviewData|appendSavePreviewAttachment|applyPreviewFixture|AttachmentSavePreviewFixtures' -- 'Demo/DemoTests/*.swift' | sed 's|.*/||' | tr '\n' ' ')
TEST_RUNNER_QLK_CHAT_SCALE=1 xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo \
  -configuration Release -destination "id=$SIMULATOR_ID" -parallel-testing-enabled NO \
  -jobs 4 ENABLE_TESTABILITY=YES "EXCLUDED_SOURCE_FILE_NAMES=$fixtures" \
  '-only-testing:DemoTests/ChatScaleTests/millionMessages()' test
```

### 计时口径

- 重开连接时系统仍可能缓存文件。首次取页单独记录。首次索引耗时包含派生库创建、已有消息的全量索引与第一次检索。均不计入后续 P95。
- 连续测 20 轮，每项升序取第 19 个样本。首页读最新 38 条，历史用首页游标读更早 20 条，文本事务含待发送任务，会话列表计时到首次订阅返回全部 1,000 行。检索包含新消息索引和返回 50 条匹配结果，并检查首个结果是本轮新写入的消息。
- 只测本地数据层。未测真实进程冷启动、界面绘制、真实设备存储、媒体混合负载或网络。Demo 的 `UIApplicationSupportsMultipleScenes` 仍为关闭，两个数据库订阅和 iPad 单窗口缩放不能证明双 Scene 同时运行。

### 2026-12-14 · 优化前

iPhone 17 Pro 模拟器 iOS 26.5，Release。三轮分别新建临时库，后两轮复用同一构建，同时执行 ChatSearchIndexTests 和 ChatWindowTests。五项功能及万条基准用例两轮均通过。下表单位为毫秒，首次建索引列单独使用秒。

| 轮次 | 重开 | 首次取页 | 首次建索引含检索（秒） | 首页 P95 | 历史 P95 | 写入 P95 | 检索 P95 | 列表 P95 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 预算 | — | — | — | 50 | 30 | 20 | 200 | 50 |
| 1 | 7.12 | 0.74 | 86.85 | 1.27 | 0.24 | 9.02 | 153.78 | 13.42 |
| 2 | 7.54 | 1.07 | 86.23 | 4.82 | 0.44 | 2.10 | **316.31** | **168.47** |
| 3 | 148.63 | 1.71 | 97.59 | 11.05 | 0.69 | 12.10 | **359.63** | 43.54 |

百万条用例首轮通过，后两轮失败。检索两次超预算，列表一次超预算。首次搜索先在主库为每条可见消息建立索引任务，再逐批改写派生库并删除主库任务。搜索常用词时还会逐个读取其他会话的命中内容来过滤会话。

## P1-B · 优化索引构建和会话过滤

2026-12-14。调整 [ChatSearchIndex](../Demo/Demo/Features/Chat/Repositories/ChatSearchIndex.swift) 及[升级与重建测试](../Demo/DemoTests/ChatSearchIndexTests.swift)。只改变可重建的 search.db。主库仍为 v4，现有聊天列表和搜索界面不变。

- 首次启用先安装触发器，取得当时的最大行号。每批按主键读最多 2,000 条，将可检索内容直接写到派生库，复用预编译语句。首次扫描无需在主库生成百万条任务。扫描期间的新变化仍走每批 200 条的增量任务，按任务版本确认。重建结束前版本保持 0，意外退出后下次从头构建。
- search.db v2 增加行号与会话映射。先由 FTS5 返回命中行号，按行号检查所属会话，避免取回其他会话的正文。保留全文相关度、同分时的行号倒序和主库可见性复核。映射与全文记录同事务更新。v1 升级在事务内从原索引补齐映射，降级再升级时丢弃过期映射。未知版本拒绝覆盖。
- iPhone 14 模拟器 iOS 26.5 的 Debug 验证共 9 个套件，41 项通过。覆盖建库与迁移、实况、接口约定、检索、服务、持久化交互、时间线和多订阅。升级用例验证跨会话同词、同分顺序、升级前待处理的增删和降级残留，另测中断后重建保留发送任务。独立数据库账号 UI 另有 3 项通过，分别检查进程重启后消息唯一、后台草稿恢复后发送、设置往返与清空后草稿保留。
- iPhone 17 Pro 模拟器 iOS 26.5 的 Release 验证使用 P1-A 相同条件，另选 ChatDatabaseTests、ChatSearchIndexTests、ChatServiceTests、ChatTimelineTests 和 ChatWindowTests。前两轮复用同一构建，第三轮纳入降级兼容分支并重新构建。每轮均使用新的临时库。三轮均为 6 个套件、17 项通过，0 失败，0 跳过。

| 轮次 | 重开 | 首次取页 | 首次建索引含检索（秒） | 首页 P95 | 历史 P95 | 写入 P95 | 检索 P95 | 列表 P95 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 预算（毫秒） | — | — | — | 50 | 30 | 20 | 200 | 50 |
| 1 | 3.50 | 0.88 | 8.31 | 0.49 | 0.24 | 0.69 | 70.19 | 14.94 |
| 2 | 6.48 | 2.36 | 13.30 | 1.34 | 0.32 | 0.74 | 84.63 | 26.05 |
| 3 | 7.41 | 1.21 | 10.32 | 1.16 | 0.22 | 2.21 | 68.10 | 14.30 |

三轮的 5 项 P95 均达标。 首次建索引仍需数秒，若增加消息搜索页面，应提供构建进度和取消操作。列表读取的实现未变，不能把先前的延迟波动归因于索引，也不能用模拟器结果推断真机性能。

## 后续工作计划

按 P1-C 至 P1-H 顺序推进。每阶段先记录基线和失败复现，再实施并复测。提交时同步更新本表及对应阶段记录，注明代码版本、设备和系统、测试入口、通过／失败／跳过数量、仍可复现的问题和回退验证。首次失败与后续复测分开记录。新增代码注释使用中文。

| 阶段 | 状态 | 本阶段交付 | 完成条件 |
|---|---|---|---|
| P1-C 数据保护 | C1 至 C4 定向验证通过 | 旧媒体兼容、写入失败回滚、异常退出恢复 | 旧库可读，原件不丢，失败可重试，已提交记录不重复 |
| P1-D 多窗口 | D1 至 D6 隔离验收通过 | 同账号共享服务，每个窗口保留自己的选择、阅读位置和编辑状态 | 两个实际窗口的并发编辑、关闭与重开验证通过 |
| P1-E 性能 | E1 至 E5 模拟器验收通过 | 应用冷启动、深分页、搜索进度与取消 | 三轮 Release 基准达标，另有 UI 耗时、锚点和取消恢复记录 |
| P1-F 账号生命周期 | F1 至 F4 模拟器验收通过 | 注销、切换、重新登录和旧回调隔离 | A → B → A 跨进程验证无串号、无重复订阅 |
| P1-G 通信契约 | G1 至 G5 模拟器定向验收通过，列表耗时继续跟踪 | 模拟后台和受限适配器的故障演练 | 两种适配器通过各自能力对应的同一组契约测试 |
| P1-H 切换评估 | H1 已建基线，分组验证中 | 同一版本双入口完整回归、风险清单及回退演练 | 有逐项对照和明确切换结论，单独记录未覆盖场景 |

### P1-C · 先保护旧媒体，再验证失败恢复

**基线**　2026-12-14，`ba94f3b`，iPhone 14 模拟器 iOS 26.5，Debug。下列 5 个套件共 15 项通过，0 失败，0 跳过。已核对 Xcode 结果包。仅使用隔离测试数据，未操作真机。

```sh
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO \
  -only-testing:DemoTests/ChatDatabaseTests -only-testing:DemoTests/ChatLegacyMigrationTests \
  -only-testing:DemoTests/ChatMediaPersistenceTests -only-testing:DemoTests/ChatStoredDraftTests \
  -only-testing:DemoTests/ChatSearchIndexTests test
```

**已确认的缺口**　既有 v3 升级用例检查文本、外键和行号，媒体重开用例使用新版写入路径。另用内存 SQLite 载入仓库的 v3 建表与 v4 迁移 SQL，分别构造只有旧关联表记录的图片、语音、视频和文件。升级后外键与完整性检查通过，4 条消息仍在，但[时间线查询](../Demo/Demo/Features/Chat/Repositories/ChatTimeline.swift)返回的 4 条记录均缺少当前解码所需的正文或新版附件载荷。[启动清理](../Demo/Demo/Features/Chat/Storage/ChatMediaRecords.swift)使用的两处查询均返回 0 条引用。仅验证了 SQL 查询结果，未执行文件删除。需要在真实仓库方法和临时文件上验证显示失败及误回收风险。

| 顺序 | 实施与测试 | 验收依据 |
|---|---|---|
| C1 | 在 ChatDatabaseTests 和 ChatMediaPersistenceTests 建立带包内原件及缩略图的 v3 临时库，先复现上述缺口。另测已升至 v4 但仍有旧记录的库。 | 记录迁移前后文件摘要、引用、消息 ID 和顺序。先测启动清理，再测列表、详情分页、定位及重开。 |
| C2 | 先让清理识别旧关联表和共享引用，再补读取兼容。核对旧资源 ID 与实际路径的区别，拒绝越界路径。缺件时保护其余消息，保留可恢复的原始记录。 | 可用原件能预览，坏记录不阻断整页。删除一条仍保留共享文件，最后一个引用释放后可回收。反复启动不重复导入。 |
| C3 | 用临时目录和故障注入分别模拟复制或移动失败、磁盘空间不足、数据库事务失败、文件落盘后进程中断。覆盖图片、实况配对、混合附件和草稿。 | 失败后原始输入、草稿与旧文件完好，消息、摘要和发件任务无半批次。重启只清理孤立副本，解除故障后重试只产生一批消息。 |
| C4 | 重跑上述套件及新增用例、ChatLivePhotoTests、ChatServiceTests、ChatStoredInteractionTests。运行 ChatDatabaseUITests 和数据库设置清空保留草稿用例，再做原入口媒体预览对照。 | 单独记录预览、重启、发送、清空和回退结果。若仍可能误删资源，暂停旧数据导入和受影响的清理路径，保留源目录供恢复。 |

#### C1 · 2026-12-14 复现旧媒体回收与读取失败

[ChatLegacyMediaTests](../Demo/DemoTests/ChatLegacyMediaTests.swift) 用包内 JPEG、CAF、MP4、PDF 和视频缩略图创建临时 v3 库。两条图片消息共享一个原件，资源 ID 与文件名不同。初次构建修正 Swift Testing 与 Demo 的 Attachment 类型重名。iPhone 14 模拟器 iOS 26.5 在修复前运行一个参数化用例，直接升级和 v4 重开均失败。每组有 5 处文件内容校验失败及一次分页 unsupported，共 12 处问题。仅删除了隔离库中的测试副本。

#### C2 · 2026-12-14 旧媒体兼容与保护

[启动清理](../Demo/Demo/Features/Chat/Storage/ChatMediaRecords.swift) 同时检查旧关联表、媒体组、实况配对、缩略图、消息载荷与草稿。仅回收受管理的普通文件，保留共享原件和子目录。删除消息同步清除旧图片、视频关联。[旧媒体读取](../Demo/Demo/Features/Chat/Storage/ChatLegacyMedia.swift) 在同一数据库快照内按需补读，使用消息身份派生稳定 UUID，支持旧语音转写。缺少时长的音视频按文件预览。缺件或路径不安全时仅该条显示已有的本地化提示，不覆盖原记录。没有重写旧库或改变主库版本。

iPhone 14 模拟器 iOS 26.5，Debug。基线 5 套件加 ChatLegacyMediaTests、ChatTimelineTests，首轮 18 项通过，补充路径测试后 19 项通过。C1 两组均按原断言通过，覆盖文件内容、消息顺序、列表、分页、上下文、重开、共享保留及最终回收。另测子目录、越界、绝对路径、符号链接、缺件恢复和迟到转写。这里验证读取结果和文件，页面预览另见 C4。

#### C3 · 2026-12-14 写入失败与异常退出恢复

[ChatMediaStorage](../Demo/Demo/Features/Chat/Storage/ChatMediaStorage.swift) 允许在单个实例替换复制与移动操作，默认仍使用 FileManager。[ChatMediaRecoveryTests](../Demo/DemoTests/ChatMediaRecoveryTests.swift) 将文字、PDF 和实况配对组成同一批次。在配对视频写入时注入部分复制、空间不足、移动失败三种错误，另用数据库触发器在更新会话摘要时拒绝事务。检查失败后的原件内容、暂存目录、草稿修订号和引用、消息、任务及摘要，解除故障后同批重试，再开库检查只有三条消息和三个发送任务。另在隔离库保留 .part 文件与已落盘未提交的副本，重新开库清理两次，确认已提交语音和发件任务仍在。

iPhone 14 模拟器 iOS 26.5，Debug。初次构建因并发闭包捕获 FileManager 而失败，改为在闭包内使用默认实例。ChatMediaRecoveryTests、ChatStoredDraftTests、ChatMediaPersistenceTests、ChatLegacyMediaTests 和 ChatServiceTests 共 14 项通过。这里模拟空间不足及中断后的文件状态，未填满真实磁盘或在写入中途强杀应用。

#### C4 · 2026-12-14 双入口定向回归及真机验证

验证代码包含 `ff885d0` 和 `99ba6a4` 的实现。通过 Xcode 结果包核对。各轮存在相同方法，数字分别记录，均无跳过。

| 环境 | 范围 | 结果 |
|---|---|---|
| iPhone 14 模拟器 iOS 26.5，Debug | 19 个单元测试套件与 7 项数据库 UI | 首轮 160/161，UI 7/7，单元 153/154 |
| 同一模拟器、同一构建，移除数据库回归环境变量 | ChatHistoryTests 与 4 项原入口 UI | 24/24，历史 20/20，UI 4/4 |
| 同一模拟器、同一构建，恢复数据库回归环境变量 | 首轮全部 19 个单元测试套件 | 154/154 |
| iPhone 14 真机 iOS 27.2.1 | ChatDatabaseTests、ChatLegacyMediaTests、ChatMediaPersistenceTests、ChatMediaRecoveryTests | 9/9，含两种旧库状态及四个写入故障分支 |

- 首轮 ChatHistoryTests.normalEntryKeepsEveryVisibleFrameAtBottom 在首屏可见后多帧偏离底部，62 处断言属于同一个用例。历史套件单独复测、19 套件整体复测均通过。未修改页面布局、滚动逻辑或断言，原因未确定，P1-H 继续关注。复测日志另有链接预览子资源 TLS 错误，未造成测试失败，外网可用性未验收。
- 两种入口均跑 ChatAttachmentPreviewUITests 的 testBundledResourcesPreview、testPDFAndAudioFileUseCustomPreview、testLivePhotoBadgeMenuAndDraftToMessage，以及 ChatDraftUITests.testMixedMediaDraftRestoresAfterRelaunchAndCanPreviewAndSend。数据库组核对每个方法的启动标记，另用独立账号跑 ChatDatabaseUITests 两项与 ChatSettingsUITests.testDatabaseSettingsRoundTripAndClearKeepsDraft。覆盖包内图片、HEIC、视频、PDF、音频、实况及混合草稿预览发送，重启消息唯一、草稿恢复及清空保留。UI 使用原有样例，旧库兼容由 C1、C2 的仓库测试验证。未在本阶段重跑完整 101 项。
- 首次真机构建缺少测试目标签名团队，使用命令行沿用此前团队后通过，未修改工程签名。仅用指定设备的临时账号和包内资源，未访问系统相册、录音或导入个人数据。原入口仍为默认值，可移除调试参数并重启回退。测试未进行数据库向原存储的反向迁移。
- 复跑 19 个套件时，在上方基线命令的 test 前加入以下 14 个 `-only-testing:DemoTests/<套件名>` 选项。ChatLegacyMediaTests、ChatTimelineTests、ChatMediaRecoveryTests、ChatLivePhotoTests、ChatServiceTests、ChatStoredInteractionTests、ChatRecoveryTests、ChatMessageDeletionTests、ChatHistoryTests、ChatProviderContractTests、ChatWindowTests、ChatMediaTests、ChatDraftTests、ChatAudioAttachmentTests。

### P1-D · 同账号多窗口

以下各项都在 `codex/chat-database-im` 上逐步增加断言。D1 至 D5 对应 `a274163`、`c60f122`、`9a3f2eb`、`04e4783`、`105577d`。每次从新账号执行完整的累计场景，单轮 1 项集成测试，失败 0、跳过 0。各轮不能相加当作独立用例数。

#### P1-D1 · 2026-12-15 隔离双窗口

iPhone 14 模拟器 iOS 26.5 的 ChatWindowTests、ChatStoredDraftTests、ChatRecoveryTests、ConversationDirectoryTests、ChatTimelineTests 基线为 22/22。使用 [隔离脚本](../Scripts/test-chat-scenes.sh) 在 iPad Pro 13 英寸 M5 模拟器 iPadOS 27.3 运行 [ChatSceneTests](../Demo/DemoTests/ChatSceneTests.swift)。仓库根目录执行 `Scripts/test-chat-scenes.sh "$IPAD_SIMULATOR_ID"`。脚本生成临时清单、独立应用标识 com.sondra.Demo.ChatScenes 和随机测试账号。正常构建沿用原标识、原清单。首次构建发现 Swift Testing 不接受给整个套件标注系统版本，移到辅助方法与测试入口后通过 1/1。核实两个系统会话 ID、独立根控制器和跨 Tab 导航。以下 D2 至 D6 使用同一流程逐步扩充场景测试。

#### P1-D2 · 2026-12-15 同账号共享与窗口释放

复用 ChatEnvironment 的账号缓存。场景断开时停止该目录和各详情的消息、输入状态订阅，保留其他窗口的服务连接和发件队列。iPad 双 Scene 集成测试 1/1 通过。两侧账号环境、ChatService、GRDB 连接池分别为同一实例，目录和详情是不同实例，两个窗口都实际读到 Alex 首页 38 条。关闭后继续收发另在 D6 验证。

#### P1-D3 · 2026-12-15 选择、焦点与阅读位置

窗口失活时保存本页草稿和阅读位置，激活时恢复锚点并按可见性检查已读。数据库多场景仅在对应窗口和输入栏接收键盘显示通知。原入口及普通单窗口保留原处理。iPad 双 Scene 集成测试 1/1 通过。一侧向前翻页至 58 条，在第 18 个列表项附近阅读。另一侧保留 38 条并在 Alex 和 Lin 之间切换。验证阅读消息仍可见、选中互不影响、详情复用和输入框第一响应者互斥。

#### P1-D4 · 2026-12-15 草稿冲突与明确替换

同账号各窗口保留独立输入。旧修订的保存、发送都会回滚，冲突提示仅出现在当前编辑页。取消后保留输入，明确替换时仍按提示对应的版本比较写入，不能覆盖弹窗期间的新修改。替换只保存，不自动发送。补齐中、英、阿拉伯语文案。iPad 双 Scene 测试两轮各 1/1 通过，覆盖实际提示归属、拒绝过期发送、二次修改及最终修订号只增加一次。复测调用与确认按钮相同的处理方法，未模拟点按系统弹窗。

#### P1-D5 · 2026-12-15 跨窗口收发与删除

发送前分配批次末条消息的客户端标识。多场景观察到其他窗口的发送时，按消息身份保持阅读位置，必要时扩大分页范围。目录只对主库中实际移除的会话通知各自窗口释放详情、撤销未提交编辑。iPad 双 Scene 测试通过 1/1。通过共享服务发出消息，两个窗口收到同一条消息与模拟回复，历史阅读消息仍可见。删除单条消息和清空记录同步生效，Alex 编辑页及主库草稿均保留。两侧打开 Lin，一侧删除会话后另一侧关闭旧详情，切回 Alex 仍复用各自的页面。

#### P1-D6 · 2026-12-15 关闭、重开与单窗口回归

iPad 双 Scene 首轮 1/1 通过。输入后立即请求系统销毁第二个场景，等待场景断开、系统会话移除及原详情清理。存活窗口继续发送并收到模拟回复，已关闭的详情不再更新。再请求新场景，确认新会话标识和初始 Tab，在新窗口手动进入 Alex 后恢复最后一次编辑和消息，已删除的 Lin 不再出现在目录。这里验证的是独立窗口重新读取持久化内容，不包含自动重建已关闭窗口的导航栈。

复查发现直接将新消息标记为翻页会跳过新消息提醒。已分开处理收信通知和列表定位，从可见项提取阅读锚点。补充断言后双 Scene 复测 1/1 通过，失败 0、跳过 0。验证历史阅读时出现新消息提醒、清空后消失，以及新窗口从恢复的输入栏触发发送后两个存活窗口各有一条对应消息，主库草稿已清除，已关闭页面不再更新。

**单窗口回归与故障复现**

- iPhone 14 模拟器 iOS 26.5 在补充提醒前后两轮各 108/108 通过。iPad Pro 13 英寸 M5 模拟器 iPadOS 27.3 单窗口使用系统拖柄切换单双栏，草稿保持测试通过 1/1。
- iPhone Duo 模拟器 iOS 27.3 首轮 101/103，长文本首帧呈现尺寸与长历史发送后贴底各失败一项。单独复跑 102/103，长文本尺寸未再复现。两项定向诊断 1/2，确认发送已读而列表距底部约 895 点，发送气泡不可见。两项都使用原有单窗口测试，未判定为双窗口引入。首帧尺寸偏差的后续验证见下文。
- 文本插入需要贴底时，先定位末项，再用布局后的实际内容高度校准。手指正在拖动或跟踪时跳过校准。保留原等待时长及回执、位置和可见性同时成立的要求，失败日志增加几何和可见项索引。Duo 定向复测 2/2，21 套件复测 103/103。

- 恢复常规配置时再跑两项定向测试，贴底通过，短文本首帧尺寸未通过（1/2）。增加诊断后，换行和富文本也捕获到尺寸差异。一次记录中 TextBubbleView 的呈现尺寸仍为 107 × 39 点，布局已为 413 × 171 点，动画键为空。原用例每 10 毫秒轮询，可能读到复用视图上一帧。改用已有 CADisplayLink 探针，在发送前订阅刷新，从新正文与呈现层出现时开始检查，至少 8 帧且覆盖 175 毫秒。保留 0.5 点容差，不等待布局与呈现尺寸相等。Duo 对短文本、多行、自动换行和富文本各重复 4 次均通过。此项只调整测试采样及诊断，不能据此断言所有设备都不会出现瞬时偏差。

| 校准后验收 | 测试范围 | 通过 | 失败 | 跳过 |
|---|---|---:|---:|---:|
| iPhone 14 · iOS 26.5 | 21 个套件 103 项，另有跨 Tab 草稿、后台重启、发送持久化、混合媒体预览与发送、设置和清空保留草稿 5 项 UI 测试 | 108 | 0 | 0 |
| iPhone Duo · iOS 27.3 | 同一组 21 个套件 | 103 | 0 | 0 |
| iPad Pro 13 英寸 M5 · iPadOS 27.3 | 单窗口系统缩放与草稿 | 1 | 0 | 0 |
| iPad Pro 13 英寸 M5 · iPadOS 27.3 | 隔离双 Scene，覆盖 D1 至 D6 的连续场景 | 1 | 0 | 0 |

最后一次仅更改测试采样后，Duo 和 iPhone 14 各重新运行 21 套件，均为 103/103，失败和跳过均为 0。UI 与双 Scene 的结果采用同一业务代码下的最近一轮，表中未重复计数。普通 Debug 构建复核为 `com.sondra.Demo`，产物和源清单的 `UIApplicationSupportsMultipleScenes` 均为 `false`。

双 Scene 测试在宿主内调用 UIKit 场景 API、控制器和输入栏动作，使用模拟 IM。未进行并排窗口的手动拖放、真机多窗口或系统权限测试。回退到普通入口时直接使用 Demo 的标准构建，移除隔离启动参数即可，不迁移测试账号。

### P1-E · 冷启动、深分页和索引恢复

以 `43e1784` 为起点，沿用 P1-A 数据规模、首次与热查询分开计时、20 个样本取第 19 项的口径。普通 Demo 与模拟 IM 继续使用原入口。以下各阶段分别记录测试、失败复现和修复后结果。

#### P1-E1 · 2026-12-15 基线与复跑入口

[Release 性能脚本](../Scripts/test-chat-performance.sh) 默认连续执行三轮，保留每轮的日志和结果包。任何一轮超预算都会使脚本最终返回失败。缺少百万行 P95 输出时直接报错，防止把跳过或零测试当成通过。

iPhone 17 Pro 模拟器 iOS 26.5，使用 `43e1784` 业务代码的 Release 产物。首次启动未建立测试连接，复跑在准备中被终止，均无有效指标。模拟器重新启动后，复用同一组已编译应用和测试包，6 套件 17/17 通过，失败 0、跳过 0。准备 10.89 秒，重开 8.30 毫秒，首次取页 3.40 毫秒，首次建索引含检索 10.40 秒。首页、历史、写入、检索、列表 P95 依次为 2.37、1.18、2.54、126.20、30.58 毫秒。此轮与其他编译任务重叠，单列为基线。

期间共享工作区修改了 SwiftPM 锁文件，首次分页构建因 SwiftProtobuf 插件指纹变化未启动测试。后续使用临时工作区引用当前源码和 `43e1784` 锁文件，隔离构建目录，维持 QuickLayout `c0e7774`、StickyPagerKit `0cd1f3c`、SwiftProtobuf 1.41.0 等原版本。没有跳过插件校验或覆盖工作区依赖改动。

#### P1-E2 · 2026-12-15 双向游标与阅读锚点

详情页原来每翻一页从最新消息重新多读 20 条，第 499 次扩展会请求 10,018 条，超过仓库的 10,000 条上限。现在保留首页 38 条和十页历史，最多 238 条。达到容量后用排序分区、序号、本地行号组成的游标移动边界。向下滚动补回新页，深处收信保留当前位置及未读状态，点击新消息或自行发送回到最新页。

[深分页用例](../Demo/DemoTests/ChatDeepPagingTests.swift) 从最新向前遍历十万条消息，每 20 条比对连续身份，末页检查游标终止。另取末条为 100,000、50,000、250 的窗口，用真实 UICollectionView 来回翻页。最早窗口只剩 230 条，验证还能原路返回。每次至少采样五个屏幕刷新帧，检查同一条消息可见且偏移小于 2 点。另测超过容量后收到新消息、下一页、跳回最新和主动发送。

首次编译清单未包含新增启动探针，重新生成后编译成功。iPhone 14 模拟器未启动测试宿主，未计通过。iPhone Duo 模拟器 iOS 27.3 的 Debug 选用 ChatDeepPagingTests、ChatHistoryTests、ChatSearchIndexTests、ChatTimelineTests、ChatWindowTests，32/32 通过，失败 0、跳过 0。5,000 页共 6.40 秒，P95 2.91 毫秒，六次往返最大偏移 0 点。日志出现临时数据库被移除时连接未关的警告，已在结束观察和账号服务后显式关闭测试连接池。

#### P1-E3 · 2026-12-15 索引进度、取消和并发收信

[ChatSearchIndex](../Demo/Demo/Features/Chat/Repositories/ChatSearchIndex.swift) 的 matching 可选报告扫描行号上界、批次提交位置、增量更新与就绪状态。进度为行号水位，删除后会有空号。取消调用方 Task 后在批次边界检查，未完成的首次扫描保留版本 0，下次打开重建。增量任务仍按版本确认。没有新增搜索页面或改动原会话列表过滤。正在进行的 SQLite 语句可执行完毕，取消不会返回半成品。

[ChatSearchIndexTests](../Demo/DemoTests/ChatSearchIndexTests.swift) 新增 30,000 条历史的构建中断用例。首批 2,000 条落盘后取消，校验未完成版本与行数，删除旧消息并重新开库。在重建进度推进时并发合入同一条入站消息两次。首个常用词检索返回 50 份唯一结果，新消息排在首位，删除项缺席，索引队列清空且发送任务保留，热查结果一致。Duo 上该用例和 E2 的 32 项合跑通过，iPhone 17 Pro 模拟器 iOS 26.5 的 Debug 复测 21 套件 104/104 通过。

#### P1-E4 · 2026-12-15 Release 进程启动与深分页

使用 iPhone 17 Pro 模拟器 iOS 26.5。预演中指定设备构建时 Xcode 未找到目标，改用通用模拟器构建，再固定同一份 Release 测试清单串行运行。脚本只筛选测试源文件，应用使用 Release 配置并开启可测试性。

[启动探针](../Demo/Demo/Features/Chat/Environment/ChatLaunchBenchmark.swift) 仅在模拟器上识别本轮 UUID 与准备标识。宿主先在独立目录写入并核对 1,000 个会话、100 万条文本，Alex 占 10 万条。沿用 Demo 对已知联系人的过滤，列表中匹配 3 人。1,000 个会话的查询另计，界面没有同时渲染 1,000 行。[启动测试](../Demo/DemoUITests/ChatLaunchBenchmarkUITests.swift) 每次启动新进程并自动进入 Alex，等待最新 38 条呈现、末条可见、草稿恢复完成、转场结束且输入框可用。每轮计时后实际点击、输入并删除字符，确认应用终止后再启动。准备、UI 测试、清理各 1/1 通过，失败 0、跳过 0。

| 轮次 | 发起启动至场景就绪 ms | 加载目录 ms | 进入详情至数据到达 ms | 数据到达至可编辑 ms | 合计 ms |
|---|---:|---:|---:|---:|---:|
| 1 | 3045.55 | 2207.29 | 883.56 | 61.73 | 6198.13 |
| 2 | 1290.92 | 1174.23 | 602.15 | 174.71 | 3242.01 |
| 3 | 1387.40 | 1868.31 | 692.71 | 67.47 | 4015.89 |

按系统单调时钟从调用 `XCUIApplication.launch()` 前起算，中位数 4.02 秒。包含测试调度和自动进入会话，不含预置数据、辅助功能轮询或键盘操作，未清空系统文件缓存。页面时长保留为后续对照，不能套用数据库 P95 预算。

Release 深分页 2/2 通过，失败 0、跳过 0，临时库清理未复现连接警告。仓库遍历 5,000 页共 1.225 秒，20 条查询 P95 为 0.36 毫秒，无重行或缺行。界面另在三处来回翻页，按末条序号记录。下表耗时覆盖翻页到至少五帧的观察区间，不能视为单帧渲染时长。

| 区间 | 先向前再返回的末条序号 | 前翻 / 返回 ms | 最大锚点偏移 |
|---|---|---:|---:|
| 最新 | 100,000 → 99,980 → 100,000 | 230.68 / 315.60 | 0 点 |
| 中间 | 50,000 → 49,980 → 50,000 | 183.93 / 215.69 | 0 点 |
| 最早 | 250 → 230 → 250 | 176.46 / 186.91 | 0 点 |

在独立的 iOS 26 及以上模拟器上复跑，脚本会打印各轮日志和结果包所在目录。

```bash
Scripts/test-chat-performance.sh "$SIMULATOR_ID" deep
Scripts/test-chat-performance.sh "$SIMULATOR_ID" launch
Scripts/test-chat-performance.sh "$SIMULATOR_ID" 3
```

需要复用同一份产物时，先用 `build` 模式构建，再把 `QLK_PERFORMANCE_TESTRUN` 设为该产物的 `.xctestrun` 绝对路径。可用 `QLK_PERFORMANCE_WORKSPACE` 和 `QLK_PERFORMANCE_DERIVED_DATA` 指定隔离工作区与构建目录。切换源码或依赖后重新构建。

#### P1-E5 · 2026-12-15 三轮复测与交互回归

阶段提交依次为 E1 `4f41d36`、E2 `328db7f`、E3 `853d70a`、E4 `cb0022c`。本节记录 E5 验收。沿用 E1 的隔离依赖和 E4 的同一份 Release 产物，iPhone 17 Pro 模拟器 iOS 26.5 串行执行三轮。每轮运行 ChatScaleTests 的 millionMessages、ChatDatabaseTests、ChatSearchIndexTests、ChatServiceTests、ChatTimelineTests、ChatWindowTests，各 18/18 通过，失败 0、跳过 0。五项分别统计，每轮独立判定。

| P95 项目（毫秒） | 第 1 轮 | 第 2 轮 | 第 3 轮 | 上限 |
|---|---:|---:|---:|---:|
| 首页 38 条 | 0.79 | 0.54 | 0.57 | 50 |
| 历史 20 条 | 0.29 | 0.44 | 0.25 | 30 |
| 文本写入与待发事务 | 0.84 | 1.11 | 2.30 | 20 |
| 增量索引与常用词检索 | 81.02 | 81.95 | 73.10 | 200 |
| 1,000 个会话列表 | 19.36 | 19.35 | 16.90 | 50 |

| 首次操作 | 第 1 轮 | 第 2 轮 | 第 3 轮 |
|---|---:|---:|---:|
| 准备数据（秒） | 7.73 | 7.83 | 8.37 |
| 重开（毫秒） | 4.39 | 3.60 | 3.86 |
| 首次取页（毫秒） | 1.30 | 0.41 | 1.11 |
| 首次建索引含检索（秒） | 7.81 | 7.97 | 8.87 |

Debug 交互回归按结果包核对，两组均失败 0、跳过 0。

- iPhone 17 Pro 模拟器 iOS 26.5 共 109/109 通过。其中 21 套件 104 项，另有 5 项 UI 测试覆盖跨 Tab 草稿、后台重启恢复、消息跨进程持久化、混合媒体草稿重启后预览与发送、设置保存和清空记录保留草稿。
- iPad Pro 11 英寸 M5 模拟器 iPadOS 27.3，按 `Scripts/test-chat-scenes.sh` 的独立应用、临时多场景清单和随机账号配置使用隔离工作区，ChatSceneTests 双窗口 1/1 通过。保留普通 Demo 的单窗口配置。

三轮数据库指标均在预算内。首次全量索引和进程启动耗时仍需单独关注。普通入口及模拟 IM 保持原配置，未迁移用户数据。此次只验证模拟器与原锁定版本，未验证变更后的依赖组合或真机性能。完整双入口对照和切换回退演练按 P1-H 实施。

### P1-F · 账号生命周期与隔离

#### P1-F1 · 2026-12-15 停止服务及迟到确认

从 `c02dc51` 开始。沿用 P1-E 的隔离工作区、当前源码和原锁定依赖，不改动共享工作区的工程配置与依赖更新。Debug 基线在 iPhone 17 Pro 模拟器 iOS 26.5 执行 ChatServiceTests、ChatProviderContractTests、ChatRecoveryTests、ChatStoredInteractionTests、ChatLegacyMigrationTests，共 14/14 通过，失败 0、跳过 0。

[ChatAccountTests](../Demo/DemoTests/ChatAccountTests.swift) 在 iPhone Duo 模拟器 iOS 27.3 先复现旧服务退出后仍能重连、重新启动和写消息。首跑 1 项失败，8 处断言不符。修复后服务只归一次登录，重复停止共享断开与登出任务。授权失效事件终止服务，普通断线仍允许重连。已经提交的发送保留附件归属，迟到确认不能结束旧任务。新增挂起确认再停止的用例，与基线五套件在 Duo 合跑 16/16 通过，失败 0、跳过 0。

#### P1-F2 · 2026-12-15 登录、授权过期与数据归属

在 F1 `cb18c92` 上新增 [ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift)。宿主复用 `ChatEnvironment.session`，用 `login(account:transport:credential:)` 登录或切换，用 `logout()` 退出。默认仍用模拟服务。凭证只交给实现 IMAuthentication 的适配器。登录失败保持未登录，旧环境按实例校验失效事件。退出保留账号目录，结束事件消费、输入状态、索引及主库连接。旧 Demo 导入只由固定本机入口触发。

首次编译因测试读取闭包缺少显式 throws 失败，修正后在 iPhone Duo 模拟器 iOS 27.3 运行 F1 六套件及 ChatStoredDraftTests、ChatMediaRecoveryTests、ChatMediaPersistenceTests、ChatSearchIndexTests、ChatDatabaseTests，34/34 通过，失败 0、跳过 0。覆盖授权过期、错误凭证、重复登录、A → B → A 同会话标识下的消息、未读、草稿、壁纸、音频、检索、旧回执与发件队列恢复，另测延迟附件提交被拒后回收副本。

基线和合跑都出现临时 SQLite 文件仍被占用的清理警告。单独复查时误用旧 Release 清单，执行 0 项，已排除。改用本次 Debug 产物，ChatAccountTests 4/4 通过，失败 0、跳过 0，未复现该警告。

#### P1-F3 · 2026-12-15 同步切换窗口与保存编辑

从 F2 `a5b8c5e` 接入 [ChatSection](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift)。各窗口独立创建目录、详情和输入框。关闭窗口只解除对应订阅。切换时撤下旧页面、停止媒体和菜单操作，等待已排队的草稿与设置保存，再关闭账号库。单窗口草稿保存错误按账号目录区分。未登录时不能打开会话，也不会回到旧 Demo 存储。

iPad Pro 11 英寸 M5 模拟器 iPadOS 27.3，沿用隔离双 Scene 脚本的配置，扩展 [ChatSceneTests](../Demo/DemoTests/ChatSceneTests.swift)。首跑 1 项失败，历史首条可见消息在模型更新时不可见，换号后原窗口未显示新详情并出现转场警告。改为固定长度列表头部移动时按消息身份恢复，并取消换号时自动收起详情的动画。第二轮仍有阅读可见性和原窗口列表就绪两处失败。测试据此区分数据更新和列表完成呈现，先等待键盘与弹窗布局完成，收信后仍检查同一消息。新详情在前台重开的场景操作，两个窗口都检查账号和目录。

使用两个新隔离账号连续复测，每轮 1/1 通过，失败 0、跳过 0。覆盖原有关闭重开、冲突处理、发送、跨窗口收信和删除，另测两个窗口同步换号、关闭窗口不再绑定、B 无旧记录、主动登出后无法选择联系人、回到 A 恢复防抖中草稿及同一条消息只出现一次。

#### P1-F4 · 2026-12-15 迟到建连、跨进程切换与交互回归

从 F3 `afc1abb` 补测正在连接时换号。测试适配器故意忽略取消，直到 B 登录后才让 A 建连完成。旧服务检查登录状态，断开迟到的连接，A 的登录任务以取消结束，当前账号仍为 B。

[跨进程 UI 测试](../Demo/DemoUITests/ChatDatabaseUITests.swift) 通过 `-chat-database-session` 指定两个随机账号，使用同一联系人连续启动 A → B → A。前两次分别实际发送文字、输入另一段未发送草稿、回到列表并进入后台，确认进程终止后再启动。最后一次核对 A 的草稿内容和消息数量，B 的消息不得出现在 A。进程内切换另由 F2 与 F3 验证，日常入口没有增加登录界面。

在 iPhone 17 Pro 模拟器 iOS 26.5 上按 Debug 配置串行复跑 P1-E5 的回归集合，并加入 ChatAccountTests、ChatDeepPagingTests 和跨进程 UI 用例。开启 `TEST_RUNNER_QLK_CHAT_SCALE=1` 仅选深分页套件，不运行百万行性能基准。深分页 5,000 页共 3.96 秒，20 条查询 P95 为 1.66 毫秒，六次界面翻页锚点最大偏移 0 点。

复跑核心用例时，在仓库根目录设置专用模拟器的 `SIMULATOR_ID` 和 `IPAD_ID`。双窗口使用独立应用标识与临时多场景清单。

```bash
TEST_RUNNER_QLK_CHAT_SCALE=1 xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo \
  -configuration Debug -destination "id=$SIMULATOR_ID" -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -only-testing:DemoTests/ChatAccountTests \
  -only-testing:DemoTests/ChatDeepPagingTests -only-testing:DemoUITests/ChatDatabaseUITests test
Scripts/test-chat-scenes.sh "$IPAD_ID"
```

首次整组运行 117 项中 116 项通过，失败 1、跳过 0。数据库设置用例在清空确认弹窗消失后立刻读取按钮，当时按钮仍可用。删除事务与详情订阅异步执行，测试改为最多等待 5 秒确认该按钮存在且禁用，保留后续空列表、草稿、重启和发送断言。两种入口的设置用例独立复测 2/2 通过，失败 0、跳过 0。iPhone Duo 模拟器 iOS 27.3 单独执行最终 5 项账号测试全部通过，无临时数据库清理警告。

复核发现双窗口收信时 ChatViewController 已经将历史阅读交由翻页锚点处理。F3 临时增加的通用收信定位逻辑已撤回，沿用 P1-E 的 ConversationView 实现。

最终 iPhone 17 Pro 模拟器 iOS 26.5 串行复测 117/117 通过，失败 0、跳过 0。其中 23 个套件 111 项，另有 6 项 UI 测试，覆盖跨标签草稿、跨账号重启、后台恢复、文字持久化、混合媒体预览发送和设置清空保留草稿。十万条消息的 5,000 页遍历耗时 2.47 秒，P95 为 0.65 毫秒，六次观察最大偏移均为 0 点。整组日志仍有临时数据库释放顺序警告，留作测试清理跟踪，单独的账号测试未复现。

最终 iPad Pro 11 英寸 M5 模拟器 iPadOS 27.3 独立双 Scene 复测 1/1 通过，失败 0、跳过 0，未复现转场警告。以上均为原锁定依赖下的模拟器定向结果。未接入真实鉴权或相册、录音，未在真机或变更后的依赖组合上验收。完整双入口对照和回退演练留到 P1-H。

### P1-G · 通信契约和故障恢复

#### P1-G1 · 2026-12-15 无序号排序和重叠分页

从 `ddc3406` 开始，使用 P1-E 隔离工作区、当前源码及原锁定依赖。iPhone Duo 模拟器 iOS 27.3，Debug 运行 ChatProviderContractTests、ChatServiceTests、ChatRecoveryTests、ChatAccountTests、ChatTimelineTests、ChatMediaPersistenceTests，基线 18/18 通过。加入无序号迟到与同毫秒重叠页，首次 2/3 通过，1 项失败，顺序、邻居、摘要与可见已读边界共 4 处不符。

[主库](../Demo/Demo/Features/Chat/Database/ChatDatabase.swift) 在 v4 上用单独事务一次性补齐虚拟排序列和分页索引，保留原有列约束、版本和消息行号。按会话序号、无序号时的首次服务端时间、尚未确认时的本地时间取排序值。同一分区内相同排序值按本地行号排列。旧无序号会话同步重新投影摘要。首次打开已有大库时需要构建一次索引，未改变样例导入、默认入口和聊天界面。

新增 v4 重复安装、完整性与外键检查。原六套件加 ChatDatabaseTests、ChatLegacyMediaTests、ChatDeepPagingTests、ChatSearchIndexTests，开启 `TEST_RUNNER_QLK_CHAT_SCALE=1`，32/32 通过，失败 0、跳过 0。十万条消息 5,000 页共 2.70 秒，P95 为 0.96 毫秒。

#### P1-G2 · 2026-12-15 连续序号缺口、重复页和重连

在 G1 `57c660a` 上建立两种能力的分页用例。首次 iPhone Duo 模拟器 iOS 27.3 上 ChatProviderContractTests 3/4 通过。参数化测试中连续序号缺口未回补，两类服务都未响应断线后的恢复事件。全局增量与历史使用不同游标，同一页重复消息只计一次未读。连续序号服务用 [ChatSequenceRecovery](../Demo/Demo/Features/Chat/Repositories/ChatSequenceRecovery.swift) 在消息事务内推进会话水位，缺口经 IMHistoryTransport 查询，未填完的缺口保留到下次同步。无序号服务只按增量同步。重复游标直接报错，不提交异常页。

首轮修复后合跑 26/27 通过。自动重连和显式重连同时恢复发件队列时，第二个调用可能过早返回，导致重开后检查点断言失败。同步和发送现分别等待同一在途任务，补查或补发请求由当前任务继续消费。新增 MockIMProvider 独立历史接口测试，覆盖已越过缺口的全局游标、跨页重叠、已删除消息重放。基线六套件加 ChatDatabaseTests、ChatStoredInteractionTests，复跑 28/28 通过，另单跑 ChatServiceTests 和 ChatProviderContractTests 9/9 通过，均失败 0、跳过 0。

#### P1-G3 · 2026-12-15 确认丢失、乱序回执和删除

从 G2 `db28c99` 扩充 [ChatProviderContractTests](../Demo/DemoTests/ChatProviderContractTests.swift)。iPhone Duo 模拟器 iOS 27.3，首次 4/6 通过，2 项失败。只有幂等能力时重开触发重复提交，只有查询能力时未查询，结果未知期间收到的已读被忽略。

服务先补拉并按客户端身份查询在途请求。只有同时声明幂等和查询、查询正常返回未找到时才允许自动重放。查询失败、身份不符或能力不足时留存原尝试身份。明确拒绝仍可按原交互重试。未知状态下保留回执，确认前不提前展示已读，迟到送达不能覆盖已读。已删除请求的迟到确认和关联回复只补齐去重身份及序号，不恢复内容、未读或会话。G2 八套件加 ChatMessageStatusTests 和 ChatMessageDeletionTests，43/43 通过，失败 0、跳过 0。

#### P1-G4 · 2026-12-15 附件上传中断和迟到回调

从 G3 `a01eacd` 接入可选 IMMediaTransport。未实现该接口时保持本地模拟行为。上传适配器按账号和不可变资源名幂等处理文件，业务请求只携带资源名与远端标识的对应关系，不能把沙盒绝对路径作为远端标识。各资源完成后 [ChatUploadProgress](../Demo/Demo/Features/Chat/Services/ChatUploadProgress.swift) 在发送任务中持久化进度，同时核对消息身份及尝试标识。删除任务或切换账号后拒绝旧结果。

原件、缩略图、配对视频逐项处理。上传尚未完成和消息可能已提交分别恢复。前者可以继续未完成资源，后者按 G3 核对，受限服务不自动重发未知消息。重试使用原客户端身份，适配器还需负责将资源映射转换成远端允许的消息格式。

iPhone Duo 模拟器 iOS 27.3，G3 十套件加 ChatMediaRecoveryTests、ChatLegacyMediaTests、ChatStoredDraftTests，52/52 通过，失败 0、跳过 0。文件与缩略图用隔离字节，受限上传适配器实际读取副本，消息提交到 Mock 日志。三个分支分别测试缩略图上传中断后重连、挂起时删除、挂起时停止并重开数据库。重连和重开只补缩略图且各提交一次，删除分支提交零次，三个分支最终均无发送任务。没有访问系统相册或远程存储。

#### P1-G5 · 2026-12-15 聊天交互与性能回归

基于 G4 `fbed71f`。首次启动命令误用已有的 P1-F 结果路径，Xcode 拒绝写入，未运行测试，未计入结果。P1-F 临时命令行日志被截断，原始结果包仍在，已核对 117/117 并另行导出逐项清单。G 组改用独立目录，按结果包核对如下。

| 环境 | 项目 | 通过 | 失败 | 跳过 |
|---|---|---:|---:|---:|
| iPhone 17 Pro 模拟器 iOS 26.5，Debug | P1-F4 同一组 23 个套件，含本次通信测试及深分页 | 119 | 0 | 0 |
| 同上 | 跨标签、跨账号、后台重启、文字、混合媒体、设置和清空保留草稿 | 6 | 0 | 0 |
| iPad Pro 11 英寸 M5 模拟器 iPadOS 27.3，Debug | 隔离双 Scene 关闭、重开、阅读锚点、收信、删除和切换账号 | 1 | 0 | 0 |

iPhone 整组 125/125。十万条历史消息完整遍历 5,000 页共 3.82 秒，20 条查询 P95 为 1.65 毫秒，最新、中间、最早区间来回六次最大偏移均为 0 点。合跑仍有 P1-F 已记录的临时 SQLite 文件释放顺序警告。测试用例耗时含模拟器调度，未按 UI 性能预算判定。

Release 首轮沿用 P1-E5 的六个套件和五项预算，iPhone 17 Pro 模拟器 iOS 26.5 通过 20/21，失败 1、跳过 0。会话列表 P95 为 102.22 毫秒，超出 50 毫秒上限，其他四项达标。首次复跑安装后卡在启动 Demo，关闭专用模拟器后 Xcode 报启动失败，没有基准样本。随后重新生成通用模拟器 Release 测试清单，并重启同一台模拟器。

使用 `Scripts/test-chat-performance.sh "$SIMULATOR_ID" 3`，通过 `QLK_PERFORMANCE_TESTRUN` 固定上述产物。每轮独立建立 1,000 个会话、100 万条文本，主会话 10 万条。前五项各取 20 次的 P95（毫秒），后四项独立计时。第一组串行复跑分别为 20/21、20/21、21/21，跳过均为 0。前两轮仍为会话列表超预算，整组判失败。

| 测量项目 | 首轮 | 复跑 1 | 复跑 2 | 复跑 3 | 上限 |
|---|---:|---:|---:|---:|---:|
| 首页 38 条 | 2.66 | 1.26 | 2.12 | 0.70 | 50 |
| 历史 20 条 | 1.22 | 1.10 | 0.72 | 0.26 | 30 |
| 文本写入及待发事务 | 3.30 | 2.31 | 2.10 | 0.88 | 20 |
| 增量索引和常用词检索 | 188.86 | 199.12 | 178.78 | 77.92 | 200 |
| 1,000 个会话列表 | 102.22 | 68.35 | 59.51 | 15.55 | 50 |
| 准备数据（秒） | 12.28 | 7.37 | 8.04 | 7.23 | — |
| 重开（毫秒） | 5.27 | 3.60 | 10.97 | 3.52 | — |
| 首次取页（毫秒） | 1.89 | 2.56 | 0.50 | 0.36 | — |
| 首次建搜索索引含检索（秒） | 10.12 | 9.08 | 8.08 | 8.10 | — |

同一份产物继续串行复跑。第二组分别为 21/21、20/21、21/21，中间一轮列表超出上限 0.92 毫秒，整组判失败。宿主负载回落后第三组三轮各 21/21，五项均达标。两组均无跳过。期间没有修改代码、数据量和预算。

| 测量项目 | 复跑 4 | 复跑 5 | 复跑 6 | 复跑 7 | 复跑 8 | 复跑 9 | 上限 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 首页 38 条 | 0.50 | 1.73 | 0.84 | 0.73 | 0.50 | 0.41 | 50 |
| 历史 20 条 | 0.24 | 0.29 | 0.32 | 0.34 | 0.27 | 0.25 | 30 |
| 文本写入及待发事务 | 0.70 | 1.76 | 0.82 | 1.73 | 0.60 | 0.60 | 20 |
| 增量索引和常用词检索 | 68.37 | 100.70 | 74.36 | 75.84 | 71.93 | 66.35 | 200 |
| 1,000 个会话列表 | 14.73 | 50.92 | 17.28 | 18.91 | 14.58 | 14.00 | 50 |
| 准备数据（秒） | 6.84 | 8.25 | 8.69 | 9.70 | 7.95 | 7.30 | — |
| 重开（毫秒） | 3.91 | 4.94 | 10.06 | 4.73 | 3.91 | 4.65 | — |
| 首次取页（毫秒） | 0.99 | 0.48 | 1.58 | 1.28 | 0.78 | 0.37 | — |
| 首次建搜索索引含检索（秒） | 7.63 | 8.34 | 8.72 | 9.35 | 8.17 | 7.58 | — |

G1 至 G4 分别为 `57c660a`、`db28c99`、`a01eacd`、`fbed71f`。P1-G 通信契约和定向交互通过。十轮有效样本中会话列表四轮超过预算，宿主负载与结果同步波动，未隔离出单一原因。P1-H 切换评估需跟踪列表耗时，补测已有百万行 v4 库首次构建时间线索引的开库成本。本轮新建库的搜索索引时间仅覆盖搜索功能。尚未验证真实服务、真机和工作区内另行更新的依赖。

可在仓库根目录复跑通信故障用例，当前验证使用 P1-E 所述临时工作区和原依赖锁文件。正式接入前仍需核对远端资源权限、服务端时钟、历史保留策略以及凭证刷新。

```bash
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo -configuration Debug \
  -destination "id=$SIMULATOR_ID" -parallel-testing-enabled NO -disableAutomaticPackageResolution \
  -only-testing:DemoTests/ChatProviderContractTests -only-testing:DemoTests/ChatServiceTests \
  -only-testing:DemoTests/ChatAccountTests -only-testing:DemoTests/ChatRecoveryTests test
```

### P1-H · 双入口完整回归与切换评估

#### P1-H1 · 2026-12-15 固定样本与两种入口

从 `0b593f7` 开始，沿用 P1-E 隔离工作区和依赖。只修改测试、脚本和文档。普通 Demo 使用单窗口配置，应用标识 `com.sondra.Demo`，启动开关和默认值不变。重新执行 Demo Debug 的 `build-for-testing`，应用和 UI 测试二进制 SHA-256 前 12 位分别为 `37ce61374436`、`9f22c9a31353`。使用同一份产物副本，临时测试清单中的单元测试宿主标识从上次双窗口构建遗留的 `.ChatScenes` 恢复为普通 Demo 标识。双窗口另用独立配置。Package.swift 和 Sources 均未引用 GRDB。

[双入口回归脚本](../Scripts/test-chat-regression.py) 对照 ChatRegression 的选例、源码含跨文件扩展和 [P0 方法清单](ChatRegressionP0Results.md)。共 101 个方法，分为首屏和粘贴 3、输入和历史等 37、预览 37、菜单 21、相册写入 1、iPad 2。用 Demo 测试清单按方法串行执行，每个方法保留原语言、方向、字号及样例。原入口不得有数据库标记，数据库入口用独立 UUID 并在各方法的 XCTest 日志中核对启动标记。缺失、跳过、未匹配标记或宿主失败均不会判整组通过。

iPhone 14 专用模拟器 iOS 26.5 (23F77)。首次样例导入和测试安装阻塞，重启后重新导入应用内 preview-video-01、preview-image-03 和 04、live-photo 照片和配对视频。仅在本次新建的模拟器设置照片和麦克风权限。原入口首次宿主未启动，未执行用例。首次有效运行 2/3，RTL 大字粘贴等待首页集合超时，日志记录应用终止，时间与设置模拟器权限重叠。数据库入口 3/3，逐项有标记。新增语言切换双入口选择、四次跨进程回退检查和百万行旧库升级探针，运行结果按后续阶段记录。

在全新的专用模拟器上复跑时，先导入以上样例，使用同一份普通 Demo Debug 测试清单并为每次运行指定新输出目录。首次使用应让预览组先运行，借助原有取消勾选用例处理系统「私密访问照片」说明，再测录音与选图组合。最后一组会保存测试实况与 GIF，应在依赖原相册顺序的用例之后执行。

```bash
python3 Scripts/test-chat-regression.py --list
python3 Scripts/test-chat-regression.py --run "$TESTRUN" --device "$PHONE" --output "$OUT/phone" \
  --group smoke --group preview --group chat --group menu --group save --allow-save
python3 Scripts/test-chat-regression.py --run "$TESTRUN" --device "$PAD" --output "$OUT/pad" --group pad
```

#### P1-H2 · 2026-12-15 iPhone 双入口对照

用 H1 固定产物按组串行执行。原入口不传账号，数据库入口用同一测试方法注入测试账号。先跑输入与历史组，原入口 32/37，数据库入口 31/37，均无跳过，标记分别为 0、37。两组的中、英、阿拉伯语历史首屏和分页、中文失败重试、草稿与全屏交互通过。

两组有四项录音与选图组合及金额换算未通过。失败的辅助功能快照中，系统「私密访问照片」说明遮住网格。原入口金额截图显示正文可选中，菜单仅见复制、查询和翻译。数据库入口另有一次图文交错测试首条文字下缘 176.33 点，首张链接卡顶部 86.33 点，位置断言不成立。只读核对本轮测试库，行号 4 至 8、序号 1 至 5 依次是 Alpha、附件、Beta、附件、Gamma。数据库顺序正确，单凭数据库不能证明画面顺序。预览组的取消勾选用例随后关闭了说明页，且完成两次选中和取消。

#### P1-H2 补充 · 大字号录音提示

双入口串行 UI 回归仍使用 H1 冻结包。另在 iPhone 17 Pro 模拟器 iOS 26.5 运行独立单元测试，44 个聊天及会话测试类和 ApplicationTests 中的 32 个聊天方法，包含十万条深分页，不含单列的双窗口、百万行和真实 Speech 模型安装。首轮 405/409，失败 4、跳过 0。四项单独复测均失败。

键盘截图显示有光标但未弹出软件键盘，布局引导高度仅 34 点。以本次会话参数关闭硬件键盘并禁用剪贴板同步后，转写播放保留输入、超过五行时的光标和换行边距按原断言通过。剩余的 RTL 提示测试此前只调用刷新方法，离屏视图没有继承 UIKit 方向。将两种草稿放进真实窗口，从宿主提供方向和辅助功能字号，再核对文字、操作按钮、草稿和选择范围。

测得提示底边为 79.67 点，超过 60 点输入栏。单独限制编辑容器后上缘仍为 -2 点。合跑 11 项的三次排查各 9/11。修复只在显示提示时让不可见占位文字服从提议高度，并将操作区固定为提示的 44 点高度。真实窗口复跑 11/11、整组 409/409 通过，失败 0、跳过 0。随后改为连续三帧高度稳定再取草稿基线，复跑 11/11 通过，定向日志无窗口转场警告。整组仍有测试窗口转场、临时 SQLite 释放和外链预览子资源警告。修复后应用二进制摘要前缀 `52b774a23f9a`，双入口 UI 单列补测。

#### P1-H2 补充 · 最终单元清单核对

最终单元测试包 `4771d8dd0d33` 两次重跑在跨进程读取原剪贴板时出现系统授权提示，在粘贴阶段中断。未确认读取，未把未完成的整轮当作通过。新建空白 iPhone 17 Pro 模拟器 iOS 26.5，单独运行 ChatPasteTests、ChatRecordingHintTests 和上述三个软件键盘用例，27/27 通过。另跑除 ChatPasteTests 外的相同清单，393/393 通过。按三个结果包的 `nodeIdentifier` 逐一比对，27 项中粘贴 16 项、重复 11 项，去重后 409 个方法与之前的完整一轮完全一致，失败 0、跳过 0。

#### P1-H2 补充 · 旧库升级和首组性能跟踪

iPhone 17 Pro 模拟器 iOS 26.5，Release，通过 `Scripts/test-chat-performance.sh "$SIMULATOR_ID" upgrade` 独立运行 1/1，失败 0、跳过 0。在临时库写入百万条带序号的文本并还原 G1 之前的 v4 列与索引，再用真实开库方法升级。核对版本、总行数、外键、索引字段和首屏 38 条消息的原行号。首次开库 2,176.98 毫秒，取页 7.65 毫秒，再次开库 10.43 毫秒，取页 0.48 毫秒。未计样例生成时间。已有大库构建索引会带来一次性延迟，不涵盖大量无序号摘要重算或实机低存储情况。

首组 Release 固定产物与 G5 同预算，另一台模拟器同时在跑 UI，数据库测试本身串行。三个独立结果包为 21/21、20/21、21/21，跳过均为 0。第二轮列表超预算，整组判失败。该构建早于大字号提示布局修复，数据库代码相同。

| 测量项目 | 第 1 轮 | 第 2 轮 | 第 3 轮 | 上限 |
|---|---:|---:|---:|---:|
| 首页 38 条 | 0.62 | 0.74 | 2.08 | 50 |
| 历史 20 条 | 0.38 | 0.40 | 0.30 | 30 |
| 文本写入及待发事务 | 2.03 | 1.23 | 1.89 | 20 |
| 增量索引和常用词检索 | 72.69 | 75.49 | 103.22 | 200 |
| 1,000 个会话列表 | 15.65 | 209.54 | 45.81 | 50 |
| 准备数据（秒） | 7.30 | 9.47 | 8.20 | — |
| 重开（毫秒） | 4.28 | 5.78 | 6.01 | — |
| 首次取页（毫秒） | 0.69 | 2.39 | 1.39 | — |
| 首次建搜索索引含检索（秒） | 7.90 | 8.56 | 10.27 | — |

### P1-D 至 P1-H · 实施顺序与验收范围

1. **P1-D 多窗口。** D1 至 D6 隔离验收通过。后续回归继续使用独立配置验证双 Scene，单窗口缩放单列。普通 Demo 保留原入口和单窗口配置。
2. **P1-E 性能。** E1 至 E5 模拟器验收通过。沿用 P1-A 的数据量、P95 预算和计时口径。另测进程启动至首屏可操作时间，在十万条会话的中段、末段和最早页检查重复、漏行及滚动跳动。验证索引构建中取消、重启续用或重建、并发收信和常用词搜索。将数据库耗时与页面绘制分开，保留超预算轮次。
3. **P1-F 账号。** F1 至 F4 模拟器验收通过。从 ChatEnvironment 和 ChatService 的创建、启动、停止入手。模拟授权过期、用户退出、旧账号的迟到回执与附件回调。检查消息、草稿、未读、壁纸、媒体、搜索及待发送任务的账号归属。关闭一个窗口不应注销其他窗口。沿用隔离账号，旧 Demo 数据仍只归固定本机入口。
4. **P1-G 通信。** G1 至 G5 模拟器定向验收通过。继续使用模拟服务与受限测试适配器，不引入真实 SDK 或凭证。通过 ChatProviderContractTests 和 ChatServiceTests 覆盖序号缺口、无序号排序、分页重叠、断线补拉、确认丢失、回执乱序、上传中断和删除后迟到回复。核对消息去重、未读计数和回执只前进。服务缺少幂等或查询能力时，结果未知不得自动重复发送。
5. **P1-H 回归和切换评估。** 固定同一提交、系统版本、语言与媒体样例，串行运行两种入口的 ChatRegression。按设备适用范围分配 iPhone、Duo、iPad，补齐小屏、语言切换、金额识别和窗口用例。沿用[逐项对照](ChatRegressionP0Results.md)的测试方法清单，另记本轮首跑、补测、跳过及数据库入口标记。追加独立数据库与设置 UI 测试。用测试账号移除启动参数后重启，验证原入口仍可用，再切回验证数据库内容保留。

**切换边界**　P1-H 只输出评估结果。回到原入口不会将数据库新增数据反向写回旧存储。正式切换前应明确账号归属、增量数据保留和回退方案。真机限 iPhone 14 隔离测试与包内资源，录音和系统相册继续单列为未验收项。真实 IM 联调、正式数据迁移和旧路径删除均不在本轮计划内。

## 首轮结论

已分阶段提交数据库与模拟 IM 的首轮实现。调试入口可运行，默认入口继续使用原流程。阶段 8 和 9 仅完成下表注明的部分，发布前检查项仍然有效。所有新增业务实现都在 Demo 内。没有接入真实 IM 服务，也没有迁移用户正式数据。

## 目标与边界

让 Demo 私聊在没有网络、账户密钥和第三方 SDK 时完整运行。用自有数据库管理消息、会话、未读、草稿、设置和媒体引用。保持 UIKit 的布局、键盘、菜单、预览、滚动锚点、导航和语言切换。语音房公屏、视频模块、真实后台、APNs、云备份及正式密钥管理另立项目。框架根 Package.swift 不依赖聊天模块。

- [v3 数据字典及迁移设计](mobile_wechat_database_design_field_comments.md)
- [独立 GRDB / SQLCipher 验证工程](../Experiments/DatabaseDesignValidation/README.md)
- [现有交互规格](ChatUIDesignSpec-2026-11-04.md)

## 里程碑

| 阶段 | 状态 | 范围与交付 | 通过条件 |
|---|---|---|---|
| 0 | 定向基线通过 | 固定旧版本行为和测试入口 | 留下可复跑的基线、已知失败和环境 |
| 1 | 数据库通过，已记录 iPad 基线问题 | Demo 独立依赖、账号目录、v3 基线与 v4 迁移 | 建库、重开、升级、回滚、隔离、外键和完整性通过 |
| 2 | 文本收发通过 | 仓库、发件队列、通信契约与 Mock | 无 UI 发送、回复、重试、回执、重复及乱序合并 |
| 3 | 调试入口文本通过 | 联系人、会话、文本、富文本、历史分页 | 重启保留状态，列表与详情一致，滚动锚点稳定 |
| 4 | 媒体存储定向通过 | 持久化媒体、有序组、资源租约 | 重开原件、配对视频、封面、语音及转写，安全回收共享资源 |
| 5 | 草稿及导入定向通过 | 草稿、偏好、背景、旧数据及一次性示例导入 | 迁移可重入，失败保留原件，发送不覆盖新编辑 |
| 6 | 删除与恢复定向通过 | 删除、清空、恢复、离线补拉 | 迟到回调不复活删除项，重启无重复，无悬空任务 |
| 7 | 数据层检索定向通过 | FTS5、文件反查及定位 | 中文检索、转写更新、删除过滤、派生库重建 |
| 8 | 多订阅、隔离双 Scene 与 P1-E 模拟器性能验收通过 | 多 Scene、性能及设备回归 | 同账号数据同步，选择和阅读位置独立，性能实测 |
| 9 | 替代适配器定向通过，未切换默认路径 | 更换测试适配器、清理旧路径 | 统一契约复测，无密钥离线 Demo，完整交互回归 |

每阶段先运行领域测试，再按影响面复跑原有单元与 UI 测试。发现新增回归先修复再切换默认路径。阶段 3 至 5 未贯通时，受控开发入口用于集成验证，默认路径须能完整发送和恢复现有内容。不能把旧路径的通过结果作为新路径已通过的证据。

## 本轮如何验收

使用 QuickLayoutKit.xcworkspace 的 Demo scheme，选择 iOS 26 及以上模拟器。在 Run 的 Arguments Passed On Launch 中按需加入下列参数。使用新的模拟账号可以从干净数据开始，重复使用同一账号可检验跨进程恢复。

| 运行方式 | 参数 | 预期 |
|---|---|---|
| 默认入口 | 不添加参数 | 使用原有会话、草稿与样例行为 |
| 旧数据自动导入 | `-chat-database-local` | 固定本机账号，只读原目录，详见 P0-C |
| 独立测试账号 | `-chat-database-session qa-alice` | 初始有三个空会话，重启保留自己的数据 |
| 样例及媒体 | 在账号参数后追加 `-chat-database-samples` | 导入未清空的空会话，重启不重复 |
| 模拟首发失败 | 在账号参数后追加 `-imessage-fail-first-send` | 本次进程首次传输明确失败，点击重试复用原身份 |
| 账号隔离 | 将账号名改为 `qa-bob` | 不显示 qa-alice 的消息、背景或草稿 |

数据库入口只在 Debug 开放。模拟账号名请避开联系人 ID。回到原入口只需移除上述参数并重启，不需要删除或覆盖任何数据。调试文件在应用容器 `Application Support/Chat/Development/<账号 SHA256>/` 下，主库在 Database/main.db，模拟端独立使用 mock.db，持久化附件与背景分别位于 Media、Wallpapers。两个派生库按需创建。当前数据库未加密，只使用测试数据。

### 接入点

| 代码 | 责任 |
|---|---|
| [ChatEnvironment](../Demo/Demo/Features/Chat/Environment/ChatEnvironment.swift) | 创建账号服务、选择模拟或外部适配器、隔离旧数据来源 |
| [ChatDatabase](../Demo/Demo/Features/Chat/Database/ChatDatabase.swift) | 开库、版本迁移与连接配置 |
| [IMProvider](../Demo/Demo/Features/Chat/Transport/IMProvider.swift) | 第三方 SDK 或自建服务共同实现的收发协议，另有登录、历史、回执、媒体扩展接口 |
| [ChatService](../Demo/Demo/Features/Chat/Services/ChatService.swift) | 账号事件订阅、离线补拉、发件队列及确认 |
| [ChatMessageRepository](../Demo/Demo/Features/Chat/Repositories/ChatMessageRepository.swift) | 消息身份、事务、未读和会话投影 |
| [ChatTimelineBinding](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift) | 把查询结果交给原有页面，维护当前窗口的历史加载状态 |
| [ChatSearchIndex](../Demo/Demo/Features/Chat/Repositories/ChatSearchIndex.swift) | 全文索引、按版本确认索引任务、文件反查 |

要验证外部适配器，在创建 ChatEnvironment 时通过 transport 注入 IMProvider，给每种服务分配独立的测试账号目录。优先验证断线补拉、客户端消息 ID、后台 ID 和序号的映射，再接凭证、上传下载及回执。真实适配器必须将媒体资源名转换成有权限的远端资源标识。当前模拟传输只支持单机使用。

### 后续复跑

先将 SIMULATOR_ID 设置为本机可用模拟器的 UDID。下面的命令包含新增套件、相关旧单元测试及两种入口的设置测试。原始交互基线命令在阶段 0 记录中。

```sh
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo -destination "id=$SIMULATOR_ID" -parallel-testing-enabled NO test \
  -only-testing:DemoTests/ChatDatabaseTests \
  -only-testing:DemoTests/ChatServiceTests \
  -only-testing:DemoTests/ChatTimelineTests \
  -only-testing:DemoTests/ChatStoredDraftTests \
  -only-testing:DemoTests/ChatMediaPersistenceTests \
  -only-testing:DemoTests/ConversationDirectoryTests \
  -only-testing:DemoTests/ChatRecoveryTests \
  -only-testing:DemoTests/ChatMessageDeletionTests \
  -only-testing:DemoTests/ChatMessageStatusTests \
  -only-testing:DemoTests/ChatSearchIndexTests \
  -only-testing:DemoTests/ChatWindowTests \
  -only-testing:DemoTests/ChatLegacyMigrationTests \
  -only-testing:DemoTests/ChatStoredInteractionTests \
  -only-testing:DemoTests/ChatProviderContractTests \
  -only-testing:DemoUITests/ChatDatabaseUITests \
  -only-testing:DemoUITests/ChatSettingsUITests/testDatabaseSettingsRoundTripAndClearKeepsDraft \
  -only-testing:DemoUITests/ChatSettingsUITests/testSettingsRoundTripAndClearKeepsDraft
```

### 下次切换前的工作

按[后续工作计划](#后续工作计划)推进 P1-C 至 P1-H。真机导入回滚、真实服务授权刷新、媒体上传下载、远程已读与跨设备同步需在相应设备和服务可用时另行验证。

## 数据边界

```mermaid
flowchart LR
    V[Scene 及聊天界面] -->|命令| S[账号级聊天服务]
    S --> R[仓库及事务]
    R --> DB[(main.db)]
    DB -->|观察查询结果| V
    S <-->|请求及事件| P[IMProvider]
    P --> M[本地模拟]
    P -.-> T[第三方 SDK]
    P -.-> C[自建 HTTP 或 WebSocket]
    R --> F[媒体持久化目录]
    DB --> J[持久化任务]
    J --> I[可重建索引]
```

- 账号持有连接池、通信、同步服务和任务处理器。切换账号取消旧订阅并校验代次。Scene 独立持有目录选择、导航、键盘、菜单、正在输入、阅读位置。退出页面只结束展示工作。
- 数据库写入串行，查询和文件准备离开主线程。事务中禁止等待网络及媒体解码。跨并发域只传业务值。页面只保存已加载的消息窗口。
- 主库按账号分目录。search.db 和 file_index.db 可删除重建。强一致数据全部在主库提交。派生任务可以重复执行，结果返回前回查主库有效性。
- 版本 v3 按已有主库 39 张表冻结。v4 保留历史身份和索引，支持媒体组、语音波形、语义文本、草稿修订号、附件关系、手动未读及清空边界。结构版本、旧数据导入和示例初始化各有独立标记。未知或损坏的库应报错，禁止自动覆盖。
- 账号、联系人、会话使用稳定业务 ID。message_id 对应消息，local_id 对应本机行号，client_msg_id 在重试时不变。查询客户端身份、会话内后台身份和序号，若命中多个不同记录，整批回滚并核对。消息确认、回执、入站阅读分开记录。
- 沿用 (sort_bucket, sort_seq, local_id) 复合游标，首页 38 条，再向前每页 20 条。查询返回原始 ID 和真实状态。收到确认后按 ID 保持阅读锚点。历史分页、远端增量游标、会话连续序号分别管理。无连续序号的服务需实现独立排序和补拉策略。

## 写入与恢复

1. 提交时捕获发送批次、编辑版本及附件身份。按文档顺序校验所有载荷，准备文件后，在主库一次提交消息、内容、资源关系、发件任务、会话摘要和对应版本的草稿消费。失败时保留输入和原件。
2. 账号服务领取任务，执行传输，在新事务中按尝试身份确认。失败重试保留原时间及身份。若结果未知，先查询或同步，缺少幂等保证时禁止盲目重发。收到消息只增加一次未读，送达与已读只前进。阅读条件保留“当前活动且最新入站气泡可见”。
3. 同一会话的手动未读与真实未读分离。摘要优先显示非空草稿，草稿编辑不改变最后消息时间。删除最后消息时回退上一条。清空保留草稿和设置，删除会话清理二者并隐藏入口。保留必要身份、代次及清除边界，拒绝旧请求和重放。
4. 编辑器继续使用 300 ms 防抖。附件就绪、清空、离开页面、切换会话及进入后台立即提交。草稿按修订号写入，旧任务不能覆盖新编辑。导入旧 draft.json、UserDefaults、壁纸及 historyCleared 后校验，成功前保留源数据。旧进程已丢失的内存消息无法找回。
5. 临时文件由页面管理。持久化文件先暂存、校验并转入账号目录，再提交相对路径。回滚或重启时检查孤立文件。所有消息、草稿和预览租约均释放后才可物理删除。混合媒体保留顺序、缩略图和 Live Photo 配对视频。语言切换仅重新解析系统和示例语义。
6. 全文检索覆盖文字、富文本、文件名、链接和语音转写。索引使用主库 local_id，按会话过滤，定位时查询目标附近窗口。缓存清理不能影响持久化原件。

## 通信契约与故障演练

连接、收发、事件、凭证、历史、回执和媒体通过业务协议隔离。统一确认包含客户端 ID、后台 ID、时间、可选序号。额外能力按适配器声明，不能把后台接受当成对方送达。模拟服务不直接修改客户端主库或页面。默认沿用约 250 ms 发送、300 ms 已读和 900 ms 回复准备，保留同类附件回复、语音合成回退和首次失败参数。

测试要覆盖离线重连、延迟、明确失败、ACK 丢失、推送重放、乱序、回执先到、分页重叠、历史缺口、上传中断、进程重启、资源缺失及会话删除后迟到回复。使用第二套受限适配器验证不支持撤回、查询或连续序号时的行为。真实服务能力需接入后单独验收。

## 上线前验证清单

- [ ] 文字、富文本、混合附件、Live Photo、文件、链接、语音、波形与转写重启恢复。
- [x] 同账号多窗口并发编辑、过期版本拒绝与明确替换（P1-D）。
- [ ] 失败重试、强制退出、磁盘写入失败和切换账号的综合回归。
- [ ] 草稿、背景、置顶、免打扰、备注、未读、清空和重建会话。
- [ ] 消息菜单、键盘、取消侧滑、历史加载、预览、聊天设置和分栏切换。
- [ ] iPhone 小屏、iPhone 14、Duo、iPad 多窗口，另测真机语音、相册和 Live Photo。模拟器与真机分别记录。
- [x] Release 冷热测试分开测量，目标 1,000 会话、单会话 10 万、全库 100 万行。首屏 38 条及会话列表 P95 ≤ 50 ms，历史 20 条 ≤ 30 ms，文本事务 ≤ 20 ms，常用词检索 ≤ 200 ms。分开记录数据库与 UI 耗时。
- [ ] 运行 Demo 的聊天单元测试、ChatRegression（含历史分页）及独立的数据库和设置 UI 测试。检查 Swift Package 自身未引入 GRDB。

## 实施记录

### 2026-12-14 · 阶段 0

在 183302e 原始应用产物、iPhone 14 模拟器（iOS 26.5）上，Swift Testing 共 137 项通过。套件为 ChatDraftTests、ChatHistoryTests（含分页扩展）、ChatLivePhotoTests、ChatMediaTests、ChatMessageDeletionTests、ChatMessageStatusTests、ChatRichTextTests、ConversationDirectoryTests。

另有 4 项 UI 测试通过。分页用例属于 ChatKeyboardUITests，首次按文件名筛选时未选中，已使用原 xctestrun 单独补跑。以下是同范围复测命令，替换目标设备 ID 即可。

```sh
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo -destination "id=$SIMULATOR_ID" -parallel-testing-enabled NO test \
  -only-testing:DemoTests/ChatMessageStatusTests \
  -only-testing:DemoTests/ChatMessageDeletionTests \
  -only-testing:DemoTests/ChatHistoryTests \
  -only-testing:DemoTests/ChatDraftTests \
  -only-testing:DemoTests/ConversationDirectoryTests \
  -only-testing:DemoTests/ChatMediaTests \
  -only-testing:DemoTests/ChatLivePhotoTests \
  -only-testing:DemoTests/ChatRichTextTests \
  -only-testing:DemoUITests/ConversationNavigationUITests/testCreateSendSearchAndReopen \
  -only-testing:DemoUITests/ChatDraftUITests/testDraftSurvivesBackAndRelaunchThenSendingClearsIt \
  -only-testing:DemoUITests/ChatSettingsUITests/testSettingsRoundTripAndClearKeepsDraft \
  -only-testing:DemoUITests/ChatKeyboardUITests/testHistoryPaginationChineseWithRetry
```

这组用例不等于完整 ChatRegression。旧代码将页面退出视为发送结束，迁移时要单独覆盖账号任务的存活和显式删除后的取消。

### 2026-12-14 · 阶段 1

仅 Demo 链接 GRDB 7.12.0，工作区和独立项目分别锁定依赖。主库支持新建、外部 v3 文件升级、v4 重开、拒绝错误账号和未知版本。使用 WAL 连接池，提供连接配置入口。当前使用系统 SQLite，未启用 SQLCipher。派生库 DDL 已保留，阶段 7 启用。

- iPhone 14 模拟器 iOS 26.5 共 54/54 项通过。包括 ChatDatabaseTests 三项及 ChatDraftTests、ChatHistoryTests、ChatMessageStatusTests、ConversationDirectoryTests。
- iPad Pro 13 英寸 M5 模拟器 iOS 27.2 同范围 53/54 项通过，三项数据库测试全部通过。ChatHistoryTests.historyInsertionKeepsAnchorAndSendingStillReachesBottom 在第 224 行超时。使用 183302e 的原始 xctestrun 单独复测历史套件为 19/20，同一断言失败。保持原断言，后续跟踪。
- 初次默认缓存下载 GRDB 的可选 SQLiteCustom 子模块时出现检出冲突。独立 DerivedData 可以正常解析完整依赖并运行 iPad 测试。iPhone 本次构建使用进程级 Git 选项跳过可选子模块。未修改机器全局配置，未验证 iOS 15 运行时。

### 2026-12-14 · 阶段 2

加入账号服务、独立 mock.db 日志、IMProvider 契约、主库消息事务与发件队列。调用方可以注入其他 IMProvider。模拟投递、回执、自动回复异步产生；重复确认与增量补拉按客户端 ID、后台 ID、会话序号合并。离线任务保留，结果不确定时先按客户端身份核对。当前自动回复为文字，附件在下一阶段扩展。

iPhone 14 模拟器 iOS 26.5 共 21/21 项单元测试通过，覆盖 ChatServiceTests、ChatDatabaseTests、ChatTimelineTests、ChatMessageStatusTests 及 ChatMessageDeletionTests。含批次回滚、失败重试、确认丢失、断线恢复、重复推送、身份冲突回滚、乱序到达、跨进程所需的日志重开和无页面自动回复。仍需在阶段 6 和 9 完成中断任务及其他适配器验证。

### 2026-12-14 · 阶段 3

仅 Debug 增加启动参数 `-chat-database-session <独立账号名>`，同名模拟账号重用数据库。正式入口及常规测试未传参数时仍使用原有聊天流程，不能用来证明数据库路径的覆盖。调试入口初始提供 Alex、小林、小陈三个空会话，不读取正式设置、原有草稿或样例媒体。当前联系人展示仍依赖 ChatContact，待后续适配动态目录。

- iPhone 14 模拟器 iOS 26.5 的 ChatDatabaseUITests.testTextMessagePersistsAcrossProcessRestart 通过。真实点击发送后结束 App 进程，再次启动确认同一条文字只有一条、输入框为空。
- ChatTimelineTests 两项通过。验证 38/20 复合游标、同时间插入、重开保留本地身份、列表观察和可见已读边界。当前 UI 扩大观察窗口读取较早记录，后续需结合性能测试改为局部更新。

### 2026-12-14 · 阶段 4

账号目录以随机资源名保存原件，数据库记录有序媒体项、配对文件、音频及转写。发送时持有页面文件租约，文件准备失败会丢弃本批新文件。当前只在下次开库时回收无引用文件。模拟语音回复复用录音，语音合成和预览交互仍需回归。

- 阶段 3 接入后，在 iPhone 14 模拟器 iOS 26.5 复跑阶段 0 的默认入口，137 项单元测试和 4 项 UI 测试全部通过。
- iPad Pro 13 英寸 M5 模拟器 iOS 27.2 共 94/94 项通过，套件为 ChatDatabaseTests、ChatServiceTests、ChatTimelineTests、ChatMediaPersistenceTests、ChatMediaTests、ChatAudioAttachmentTests、ChatLivePhotoTests。另有数据库入口的文字发送跨进程 UI 测试 1/1 通过。本次集成构建也包含阶段 5 的草稿接线。

### 2026-12-14 · 阶段 5

数据库入口使用独立草稿队列。保存和发送校验修订号，消息、发件任务和草稿消费一起提交。数据库驱动置顶、静音、备注、手动未读和背景。ChatLegacyImport 接收指定的旧目录和偏好快照，按联系人写入一次性标记，保留源文件。本阶段未从正式入口自动读取 UserDefaults 或执行迁移。后续本机调试入口见 P0-C。

- iPhone 14 模拟器 iOS 26.5 在导入示例前共 118/118 项通过，包含阶段 4 的七个套件及 ChatStoredDraftTests、ChatDraftTests、ConversationDirectoryTests。数据库入口的草稿退后台后重启、继续发送和已发消息跨进程检查共 2/2 项 UI 测试通过。
- 在 Debug 启动参数 `-chat-database-session <账号>` 后追加 `-chat-database-samples` 可导入原有示例。iPad Pro 13 英寸 M5 模拟器 iOS 27.2 的数据库、收发、时间线、媒体落盘、草稿迁移、目录六个套件共 25/25 项通过。覆盖示例去重、清空后不复活、后续模拟序号、旧壁纸缺失后重试、保留新备注、音频恢复及过期写入回滚。
- 示例中的普通文本与富文本取导入时语言，动态切换仍需补齐。长时间反复修改带大附件的草稿可能产生多份临时副本，需在性能阶段优化。

### 2026-12-14 · 阶段 6

删除单条消息保留身份、回退摘要并撤销发送任务。清空记录保留草稿和设置，过滤清空边界之前的历史缺口。移除会话递增草稿修订号并隐藏入口，新来信重新显示。模拟回复携带关联身份，已删除的原消息不能触发旧回复。

iPhone 14 模拟器 iOS 26.5，阶段 0 八个套件加 ChatDatabaseTests、ChatServiceTests、ChatTimelineTests、ChatMediaPersistenceTests、ChatStoredDraftTests、ChatRecoveryTests 共 155/155 项通过。覆盖迟到回执与回复、清空补拉、移除会话及中断任务恢复。另有原入口 4 项和数据库入口 2 项 UI 测试全部通过。无序号服务的清空边界依赖服务端与本地的时钟一致性，正式接入需换成后台游标。

### 2026-12-14 · 阶段 7

首次搜索时创建 search.db 及主库的索引任务触发器。中文按字切分并绑定短语，每批 200 条，按本机行号写入并按任务版本确认。搜索时校验主库可见性，context 按实际复合游标返回前后消息。file_index.db 按查询路径从资源表和磁盘更新，未做全量预热。没有改变现有列表搜索交互，尚未增加消息搜索页面。

iPad Pro 13 英寸 M5 模拟器 iOS 27.2 的 ChatSearchIndexTests、ChatRecoveryTests、ChatMessageDeletionTests、ChatMessageStatusTests 及阶段 5 的六个套件共 42/42 项通过。实测中文短语、富文本、文件名、链接、转写变更、命中定位、会话隔离、删除过滤、文件丢失和移除 search.db 后重建。

### 2026-12-14 · 阶段 8

优化了同一编辑页的草稿附件复用。只复用上一轮成功保存的不可变资源，附件被移除或发送成功后释放映射。ChatWindowTests 覆盖双订阅的独立分页窗口、关闭一个订阅后继续接收、反复保存时复用同一文件，以及热查询计时。

iPhone Duo 模拟器 iOS 27.2 上与阶段 9 合跑共 47/47 项单元测试通过。Debug、单会话 10,000 条，20 次样本的 P95 为首页 38 条 2.31 ms、历史 20 条 1.42 ms、文本写入 1.68 ms、中文检索含增量更新 10.78 ms。计时不含首次建索引及页面渲染。这是小规模开发基准，尚未完成 Release 百万行、真实双 Scene 窗口或真机验收。

### 2026-12-14 · 阶段 9

ChatEnvironment 支持注入 IMProvider，ChatService 提供账号内独立的输入状态订阅及按需索引。测试替身不提供幂等发送、身份查询或连续序号，先模拟确认丢失，手动重试时继续等待同步，再用补拉完成确认。未知结果保留尝试身份，避免再次发送。

iPhone Duo 模拟器 iOS 27.2 在阶段 7 的十个套件上增加 ChatWindowTests 和 ChatProviderContractTests，共 47/47 项通过。已验证不同窗口接收同一输入状态、断线清除状态、无序号的单条确认和受限能力下的防重。真实第三方及自建后台均未接入。完整 ChatRegression、真实多窗口、跨账号登录登出、上传中断及正式迁移验收前保留旧路径。

### 2026-12-14 · 跨阶段回归

| 模拟器 | 单元测试 | 原入口 UI | 数据库入口 UI |
|---|---|---|---|
| iPhone 14，iOS 26.5 | 18 个套件 170/170 | 6/6，阶段 0 的 4 项及 Live Photo 收发标记、文本菜单复制选择与删除 | 2/2，退后台草稿恢复并发送、已发文字重启去重 |
| iPhone Duo，iOS 27.2 | 12 个套件 47/47 | 1/1，设置与清空 | 分次通过 3 项，设置与清空、已发文字重启去重、退后台草稿恢复并发送 |

- iPhone 14 的 18 个套件包括阶段 0 的 8 个、ChatAudioAttachmentTests 和本轮新增的 9 个。UI 用例在原基线上追加 ChatAttachmentPreviewUITests.testLivePhotoMessageBadges、ChatMessageMenuUITests.testTextCopyDeleteCancelAndSelection 及 ChatDatabaseUITests。该轮构建早于最后一次设置按钮刷新与 Duo 测试调整。Debug 万条消息热查询基准同上，P95 依次为 2.04、1.36、2.26、10.46 ms。
- 会话目录和详情观察顺序不固定，详情删除后补一次设置按钮刷新。Duo 使用同一套断言分别验证两个入口的备注、静音、置顶、壁纸、清空取消与确认、重启和草稿发送。数据库入口使用独立账号及真实包内示例。
- Duo 首次退后台测试失败。将后台挂起纳入检查后仍失败，日志显示应用保持前台。现在仅在按主屏幕按钮后仍处于前台时切换到系统设置，不修改任何选项。单独重跑确认已进入后台，终止进程、重开草稿、发送和输入框清空全部通过。未删除原有内容断言。
- 上述是不同阶段和设备的定向结果，存在重复用例，不应相加。iPad 的历史锚点基线失败仍在阶段 1 记录中。首轮未执行全套 ChatRegression 或真机验证。追加的模拟器和真机结果见 P0-D 至 P0-G。

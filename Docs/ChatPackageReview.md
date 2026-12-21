# QuickLayoutKit 聊天模块独立 Swift Package 评估

2026-12-21，基线 `codex/chat-database-im` 的 `4d4af0d`。本轮审查拆分的收益、边界与成本，保持 Demo 目标、v5 数据库、默认模拟后台和三个依赖锁不变。[逐阶段验收记录](ChatDatabaseAndIMImplementation.md#p3-g--依赖关系与复用价值审查)与[逐文件清单](ChatPackageInventory.md)配套使用。

## G1 文件归属与实际调用方

### 构建边界

- [根清单](../Package.swift) 使用 Swift tools 6.3，平台 iOS 15，唯一对外产品是 QuickLayoutKit。三个库目标的路径都在 `Sources/QuickLayoutKit` 下，聊天文件不在其中。根包直接声明 QuickLayout，UIKit 目标有自己的 Resources。
- [Demo 工程](../Demo/Demo.xcodeproj/project.pbxproj) 的 App 目标使用 Swift 6、默认 nonisolated、最低 iOS 15，两个测试目标最低 iOS 17。F6 的 arm64 模拟器 Demo.SwiftFileList 共 400 行，聊天目录占 163 份 Swift 源文件、12 个一级子目录，另有 1 份 README。源码集中在 Views 51、Support 41、Controllers 18，合计 110 份，Support 内也有非视图工作。
- [清单](ChatPackageInventory.md)按文件去重得到 26 个导入模块名。96 份导入 UIKit，50 份 QuickLayoutKit，46 份 QuickLayout，31 份 AppLocalization，18 份 GRDB，3 份 ListKit。各列有重叠，含条件编译。两个 GRDB 限定导入计入统计。TextAttachment.swift 在 DEBUG 段重复的三个模块各算一次。

### 外部调用及同模块依赖

| 方向 | 可核对的调用点 | 复用判断 |
|---|---|---|
| App → 聊天 | [AppTabBarController](../Demo/Demo/App/AppTabBarController.swift)、[MainRouter](../Demo/Demo/Features/Main/MainRouter.swift) 构建 ChatSplitViewController，[SceneDelegate](../Demo/Demo/App/SceneDelegate.swift) 取 ChatSection | 同一产品的多个入口和窗口，共享一个宿主 |
| 启动 → 聊天 | [AppDelegate](../Demo/Demo/App/AppDelegate.swift) 与 SceneDelegate 写入或读取 ChatLaunchBenchmark | 模拟器压测入口，仍归宿主 |
| 视频 → 聊天目录中的工具 | [VideoDetailViewController](../Demo/Demo/Features/Video/Controllers/VideoDetailViewController.swift) 与 [AudioPreparation](../Demo/Demo/Features/Chat/Support/AudioPreparation.swift) 使用 [AudioSessionOperationQueue.shared](../Demo/Demo/Features/Chat/Support/AudioSessionOperationQueue.swift) | 已有复用价值的是同一条音频串行队列。保留单实例，避免视频依赖整个聊天产品或复制队列 |
| 聊天 → 宿主 | [ChatSplitViewController](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) 使用宿主导航类型，[ChatViewController](../Demo/Demo/Features/Chat/Controllers/ChatViewController.swift) 持有 RoomFloatingWindowCoordinator.MediaActivity | 直接移动目录会留下反向依赖，需把导航和媒体互斥协调交给宿主 |
| 聊天 → 通用辅助 | Localization、LocalizedButton、Localizer、LocalizedQuickLayoutHostingController、CollectionReadingAnchor、OperationScope、LatestTask | 同一 target 内无需显式 import，清单上的框架数低估实际耦合 |

在仓库内按类型声明与跨目录引用交叉检索，逐项复核上述入口。未找到第二个生产 App 使用聊天账号库、ChatService 或 IMProvider 的证据。VoiceRoom 的公屏有自己的展示模型，键盘示例复用了文案键，测试宿主以 `@testable import Demo` 验证行为。这些都不能证明已有第二个聊天产品。仓库外的潜在调用方未做假设。

### 依赖版本

[工作区锁](../QuickLayoutKit.xcworkspace/xcshareddata/swiftpm/Package.resolved)与 [Demo 工程锁](../Demo/Demo.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved)的 10 项 pin 一致。聊天直接使用 GRDB 7.12.0、ListKit `888d0ad`、AppLocalization `f5a7ea3`、QuickLayout `77e1165` 及本仓库 QuickLayoutKit。工程还链接其他功能的产品，不能据此把 StickyPagerKit、VAPView 或 SVGAView 算作聊天的直接依赖。

[独立根包锁](../Package.resolved)只有 QuickLayout `150570f` 与 SwiftSyntax 602.0.0。两个解析上下文的 QuickLayout 提交不同。若将来独立交付，需分别验证独立解析和宿主解析，声明实际导入的产品，并核对重复模块与版本约束。此次不对齐锁文件，不将 Demo 依赖加入根包。

**复核方法**　以 `git ls-files Demo/Demo/Features/Chat` 为基线，与目录递归查找的 Swift 文件及本次 Debug 编译清单中该路径前缀的行做集合比较。按文件提取导入模块并去重。再从聊天和宿主两侧检索类型名、扩展和资源路径。文本检索无法证明运行时调用频率或所有隐式依赖，只有实际编译及集成能证明新目标可用。

## G2 数据库、模型和存储

[ChatDatabase](../Demo/Demo/Features/Chat/Database/ChatDatabase.swift) 按账号计算目录、启用外键并持有 GRDB DatabasePool。空库在事务内建表、写入账号并设为 v5。重开核对版本、关键表、字段及账号。未知版本或错误归属不能静默删库。[ChatSchema](../Demo/Demo/Features/Chat/Database/ChatSchema.swift) 的 main 定义 42 张业务表，search 定义 FTS5 虚表，files 定义文件索引表，后两者属于派生库。表数量不代表已有同等数量的业务功能。

### 实测文件边界

使用当前 F6 的 GRDB 模块、iOS 模拟器 SDK、Swift 6 和 arm64 iOS 15 目标，对原始源文件执行 `swiftc -typecheck -parse-as-library`。未复制或改写 Swift 代码，未创建目标。以下负例故意省略其他目录，用于定位必需依赖。表中列出最先核对的阻塞点，不代表全部错误。

| 单独输入 | 结果 | 对拆分的意义 |
|---|---|---|
| Database 两文件 | 通过 | 首轮漏掉 GRDBSQLite 模块搜索路径，按现有依赖补齐后通过。候选层能开库，但仍绑定当前业务表和 GRDB |
| Models 下 Attachment、AudioAttachment、MediaAttachment、Message、MessageText 五文件 | 通过 | 消息及附件值类型有较好的独立性。仍要区分本地化键、文件 URL 与远端资源标识 |
| 上述五文件加 ChatDraftSnapshot | 缺 DraftSegment | 再加入 ComposerModel 后缺 DocumentDraft，定义在 [DocumentController](../Demo/Demo/Features/Chat/Controllers/DocumentController.swift)。草稿不能直接随消息模型移动 |
| Models 全部 16 文件 | 缺 Localization 等 | [ChatPreferences](../Demo/Demo/Features/Chat/Models/ChatPreferences.swift) 混合可存储枚举、UIKit 颜色、宿主本地化和 Bundle.main 壁纸 |
| Database 两文件加 ChatMessageRepository | 缺 IMBody、IMSendRequest、IMEnvelope 等 | 仓库承担收发身份与落库，未定义独立于 IM 的持久化输入 |
| Database、Repositories、Storage、Models 四目录共 31 文件 | 缺 IMBody、IMFailure 等 | 仅移动数据目录无法闭合依赖，媒体编码及会话写入依赖传输模型 |

复核命令模板如下。DD 指向已构建 Demo 的 DerivedData，最后两个参数是数据库正例，用表中对应源文件集合可以复核其他边界。

```sh
chat=Demo/Demo/Features/Chat
xcrun swiftc -typecheck -parse-as-library -swift-version 6 \
  -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target arm64-apple-ios15.0-simulator -module-name ChatAudit \
  -I "$DD/Build/Products/Debug-iphonesimulator" \
  -I "$DD/Build/Intermediates.noindex/GeneratedModuleMaps-iphonesimulator" \
  -I "$DD/SourcePackages/checkouts/GRDB.swift/Sources/GRDBSQLite" \
  "$chat"/Database/*.swift
```

### 持久化约束

- [ChatDraftRepository](../Demo/Demo/Features/Chat/Repositories/ChatDraftRepository.swift) 同文件还有 iOS 26 的 DatabaseDraftStore，并依赖 Support 中的 ChatDraftFiles、ChatDraftStoring 等。若抽出快照，应先让快照只依赖可编码的文字、标识、附件元数据，编辑器和预览状态由宿主转换。
- [ChatSampleImport](../Demo/Demo/Features/Chat/Repositories/ChatSampleImport.swift) 读取 ViewModels 中的 ChatContact 并调用页面附件仓库和样例历史。示例填充应由宿主装配，避免数据库层回调页面。
- 消息、附件关系、任务与检查点需要同一事务。文件系统不能参加 SQLite 事务，需保留暂存、失败撤销、共享引用与草稿保护、启动回收和重新打开的顺序。主库和文件路径不能随模块名改变。迁移应验证旧账号、错误账号、未完成任务、已删除消息和索引重建，见[维护指南](ChatDatabaseGuide.md)。
- 可复用的候选是值类型与受控的存储接口。独立暴露连接池、GRDB Row、SQL 表或整套 v5 迁移会把实现细节变成调用方必须跟随的兼容承诺。

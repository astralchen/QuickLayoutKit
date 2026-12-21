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

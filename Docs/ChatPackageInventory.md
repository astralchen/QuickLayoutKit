# 聊天模块文件与直接依赖清单

> 以下为迁移前的阶段记录。P7-L 的正式归属及验证命令见[本地包迁移验收](ChatPackageMigrationAcceptance.md)。旧生成器与补丁可在迁移前提交 `329da28` 中复查。

**P7-E12 核对**　代码 `581c134` 的 174 份路径与显式导入逐项匹配本表，Demo 实际编译输入仍为 413 份。本轮额外修正示例序号查询并扩展已有测试文件，没有新增运行时依赖。见[版本与验证记录](ChatModularizationAcceptance.md)。

P7-E6 于 2026-12-29 核对 Debug 模拟器实际编译清单。413 份 Demo Swift 输入中，聊天占 174 份，新增 ChatPresentation 和 ChatWindowHost。显式导入 GRDB 的文件从 18 份降至 16 份，AppLocalization 从 31 份降至 2 份。保留 26 个导入模块。直接导入数只描述文件边界，宿主基类和控件仍会间接依赖本地化框架。见 [E 阶段验收](ChatModularizationChecklist.md#p7-e-宿主与界面)。

**P7-D6 历史基线**　2026-12-29 核对 Debug 模拟器的 411 份 Demo 编译输入，其中聊天占 172 份。新增后台构建策略、事件订阅和宿主装配三个文件，均只显式导入 Foundation。目录总览和逐文件表已同步，历史数字仅用于对照。[D6 验收](ChatModularizationChecklist.md#p7-d-服务与模拟端)另行核对同目标内的隐式依赖。

**P7-C6 历史基线**　Debug 模拟器的 408 份 Demo 编译输入中，聊天占 169 份。工作树、编译清单与下表逐文件一致，已排除移动前的旧路径。与 B6 相比，发件进度并入 ChatOutbox，草稿恢复文件迁入 Storage，新增草稿桥接、宿主示例、媒体缓存、壁纸文件和展示扩展五份文件。完整存储检查见 [C6 验收](ChatModularizationChecklist.md#c6-独立编译和模拟器验收)。

**P7-B6 历史基线**　Demo 的新 Debug 模拟器编译输入共 404 份，聊天占 165 份。逐路径核对工作树（含新增文件）、编译输入与下表，新增账号目录规则、附件编解码两个文件，ChatDatabase 的 CryptoKit 引用转入目录规则。无新增外部模块。

**P7-A2 历史基线**　2026-12-29 以 `e60277f` 复核。配套阅读[依赖与复用评估](ChatPackageReview.md)、[拆包实施方案](ChatModularizationPlan.md)和[阶段验收清单](ChatModularizationChecklist.md)。现有文件仍由 Demo 编译。

对照 P3-G 的 `4d4af0d`，`git diff --name-only 4d4af0d e60277f -- Demo/Demo/Features/Chat` 涉及 38 份 Swift 和 1 份 [README](../Demo/Demo/Features/Chat/README.md)。变化分布为 Controllers 10、Repositories 9、Views 7、Support 4、Environment 2、Services 2、ViewModels 2、Models 1、Storage 1。逐文件比对，163 个 Swift 路径及每份文件的显式导入集合均与旧清单一致。

在 [Features/Chat](../Demo/Demo/Features/Chat) 下，Git 跟踪集、磁盘递归结果、下表和已有 P6-H Debug 模拟器 `Demo.SwiftFileList` 的聊天路径集合一致。缓存中 Demo 总输入为 402 份，P3-G 当时为 400 份。此次未重新构建，缓存仅作路径交叉检查。资源、外部入口及测试均不占聊天源码数。

按 Swift 文件统计显式导入，同一文件可命中多个模块。限定导入按模块归并，例如历史版本中仅导入 GRDB.AsyncValueObservation 的文件也计入 GRDB。条件编译的导入保留。此表无法反映同模块隐式引用、扩展方法和运行时资源查找。

## P7 外部依赖与宿主资产

- 共 26 个导入模块，除总览所列外还有 Foundation 84 份、SwiftUI 3 份等。[根包](../Package.swift)只交付 QuickLayoutKit，聊天目录不属于三个库目标。Demo 与工作区锁的 10 个 pin 一致，GRDB 7.12.0、QuickLayout `77e1165`、AppLocalization `f5a7ea3`、ListKit `888d0ad`。独立根包锁的 QuickLayout 为 `150570f`，视频转场实验工程锁为 `c0e7774`。四份锁按各自构建入口保留，不能用 Demo 的一次解析代替独立消费验证。
- 按 Git 跟踪文件实际字节数统计，`ChatWallpapers.bundle` 有 18 项、4,691,390 字节。`AttachmentPreviewResources.bundle` 有 40 项、113,903,960 字节，属于示例素材。两者均不随核心发布。`Localizable.xcstrings` 的 `imessage.` 和 `chats.` 前缀各有 137、65 个键，含其他页面共用键，迁移前按使用点再核对。
- 按 [回归脚本](../Scripts/test-chat-regression.py)相关文件名前缀在 DemoTests 统计 63 份候选文件，除 `ChatTestAvailability.swift` 外 62 份使用 `@testable import Demo`。这是测试宿主依赖计数，不能据此推算测试方法数或公共 API 覆盖率。
- 复查时分别对照 `git ls-files`、磁盘和编译输入，逐文件对 `import` 去重，再搜索跨目录类型、`extension`、`Bundle.main` 和宿主工厂。若源码或目标归属变化，重新生成对应构建输入，旧缓存不能充当新工程验收。

## 目录总览

| 目录 | Swift | UIKit | QuickLayoutKit | QuickLayout | GRDB | ListKit | AppLocalization |
|---|---:|---:|---:|---:|---:|---:|---:|
| [Database](#database) | 3 | 0 | 0 | 0 | 1 | 0 | 0 |
| [Repositories](#repositories) | 10 | 0 | 0 | 0 | 10 | 0 | 0 |
| [Storage](#storage) | 6 | 0 | 0 | 0 | 2 | 0 | 0 |
| [Models](#models) | 16 | 0 | 0 | 0 | 0 | 0 | 0 |
| [Transport](#transport) | 9 | 0 | 0 | 0 | 2 | 0 | 0 |
| [Services](#services) | 5 | 0 | 0 | 0 | 0 | 0 | 0 |
| [Environment](#environment) | 8 | 3 | 0 | 0 | 1 | 0 | 1 |
| [ViewModels](#viewmodels) | 6 | 1 | 0 | 0 | 0 | 0 | 0 |
| [Controllers](#controllers) | 18 | 18 | 8 | 6 | 0 | 2 | 1 |
| [Views](#views) | 51 | 51 | 39 | 39 | 0 | 1 | 0 |
| [Animations](#animations) | 1 | 1 | 0 | 0 | 0 | 0 | 0 |
| [Support](#support) | 41 | 24 | 3 | 1 | 0 | 0 | 0 |
| 合计 | 174 | 98 | 50 | 46 | 16 | 3 | 2 |

## Database

| 源文件 | 显式导入模块 |
|---|---|
| [ChatAccountDirectory.swift](../Packages/ChatKit/Sources/ChatStorage/ChatAccountDirectory.swift) | CryptoKit、Foundation |
| [ChatDatabase.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift) | Foundation、GRDB |
| [ChatSchema.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSchema.swift) | 无 |

## Repositories

| 源文件 | 显式导入模块 |
|---|---|
| [ChatConversationActions.swift](../Packages/ChatKit/Sources/ChatStorage/ChatConversationActions.swift) | Foundation、GRDB |
| [ChatDraftRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDraftRepository.swift) | Foundation、GRDB |
| [ChatMessageRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMessageRepository.swift) | CryptoKit、Foundation、GRDB |
| [ChatOutbox.swift](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift) | Foundation、GRDB |
| [ChatReadState.swift](../Packages/ChatKit/Sources/ChatStorage/ChatReadState.swift) | Foundation、GRDB |
| [ChatSampleImport.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSampleImport.swift) | Foundation、GRDB |
| [ChatSearchIndex.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSearchIndex.swift) | Foundation、GRDB |
| [ChatSequenceRecovery.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSequenceRecovery.swift) | Foundation、GRDB |
| [ChatSettingsRepository.swift](../Packages/ChatKit/Sources/ChatStorage/ChatSettingsRepository.swift) | Foundation、GRDB |
| [ChatTimeline.swift](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift) | Foundation、GRDB |

## Storage

| 源文件 | 显式导入模块 |
|---|---|
| [ChatDraftFiles.swift](../Packages/ChatKit/Sources/ChatStorage/ChatDraftFiles.swift) | AVFoundation、Foundation、ImageIO、UniformTypeIdentifiers |
| [ChatLegacyMedia.swift](../Packages/ChatKit/Sources/ChatStorage/ChatLegacyMedia.swift) | CryptoKit、Foundation、GRDB、UniformTypeIdentifiers |
| [ChatMediaCache.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaCache.swift) | CryptoKit、Foundation |
| [ChatMediaRecords.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaRecords.swift) | Foundation、GRDB |
| [ChatMediaStorage.swift](../Packages/ChatKit/Sources/ChatStorage/ChatMediaStorage.swift) | Foundation |
| [ChatWallpaperStore.swift](../Packages/ChatKit/Sources/ChatStorage/ChatWallpaperStore.swift) | Foundation |

## Models

| 源文件 | 显式导入模块 |
|---|---|
| [Attachment.swift](../Packages/ChatKit/Sources/ChatCore/Attachment.swift) | Foundation |
| [AttachmentPreviewModel.swift](../Demo/Demo/Features/Chat/Models/AttachmentPreviewModel.swift) | Foundation、UniformTypeIdentifiers |
| [AudioAttachment.swift](../Packages/ChatKit/Sources/ChatCore/AudioAttachment.swift) | Foundation |
| [ChatDraftSnapshot.swift](../Packages/ChatKit/Sources/ChatCore/ChatDraftSnapshot.swift) | Foundation |
| [ChatPreferences.swift](../Packages/ChatKit/Sources/ChatCore/ChatPreferences.swift) | Foundation |
| [ComposerModel.swift](../Demo/Demo/Features/Chat/Models/ComposerModel.swift) | Foundation |
| [MediaAttachment.swift](../Packages/ChatKit/Sources/ChatCore/MediaAttachment.swift) | CoreGraphics、Foundation |
| [MediaFailure.swift](../Demo/Demo/Features/Chat/Models/MediaFailure.swift) | Foundation |
| [MediaStackPolicy.swift](../Demo/Demo/Features/Chat/Models/MediaStackPolicy.swift) | CoreGraphics、Foundation |
| [MediaStrings.swift](../Demo/Demo/Features/Chat/Models/MediaStrings.swift) | Foundation |
| [Message.swift](../Packages/ChatKit/Sources/ChatCore/Message.swift) | Foundation |
| [MessageMenu.swift](../Demo/Demo/Features/Chat/Models/MessageMenu.swift) | Foundation |
| [MessagePresentation.swift](../Demo/Demo/Features/Chat/Models/MessagePresentation.swift) | Foundation |
| [MessageText.swift](../Packages/ChatKit/Sources/ChatCore/MessageText.swift) | Foundation |
| [PlaybackState.swift](../Demo/Demo/Features/Chat/Models/PlaybackState.swift) | Foundation |
| [RecordingPolicy.swift](../Demo/Demo/Features/Chat/Models/RecordingPolicy.swift) | Foundation |

## Transport

| 源文件 | 显式导入模块 |
|---|---|
| [IMAttachmentCodec.swift](../Packages/ChatKit/Sources/ChatCore/IMAttachmentCodec.swift) | Foundation |
| [IMMediaFingerprint.swift](../Packages/ChatKit/Sources/ChatStorage/IMMediaFingerprint.swift) | CryptoKit、Foundation |
| [IMProvider.swift](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) | Foundation |
| [MockAdapter.swift](../Packages/ChatKit/Tests/MigrationTests/Support/MockAdapter.swift) | Foundation |
| [MockIMProvider.swift](../Packages/ChatKit/Sources/ChatMock/MockIMProvider.swift) | Foundation、GRDB |
| [MockRemoteMedia.swift](../Packages/ChatKit/Tests/MigrationTests/Support/MockRemoteMedia.swift) | Foundation、GRDB |
| [MockServerIM.swift](../Packages/ChatKit/Tests/MigrationTests/Support/MockServerIM.swift) | Foundation |
| [MockVendorIM.swift](../Packages/ChatKit/Tests/MigrationTests/Support/MockVendorIM.swift) | Foundation |
| [MockVoiceReply.swift](../Demo/Demo/Features/Chat/Transport/MockVoiceReply.swift) | Foundation |

## Services

| 源文件 | 显式导入模块 |
|---|---|
| [ChatAccountBackend.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatAccountBackend.swift) | Foundation |
| [ChatEventSubscription.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatEventSubscription.swift) | Foundation |
| [ChatMediaDownload.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaDownload.swift) | Foundation |
| [ChatMediaTransfers.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatMediaTransfers.swift) | Foundation |
| [ChatService.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) | Foundation |

## Environment

| 源文件 | 显式导入模块 |
|---|---|
| [ChatAccountSession.swift](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) | Foundation |
| [ChatDemoAssembly.swift](../Demo/Demo/Features/Chat/Environment/ChatDemoAssembly.swift) | Foundation |
| [ChatEnvironment.swift](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift) | Foundation、GRDB |
| [ChatLaunchBenchmark.swift](../Demo/Demo/Features/Chat/Environment/ChatLaunchBenchmark.swift) | UIKit |
| [ChatPresentation.swift](../Demo/Demo/Features/Chat/Environment/ChatPresentation.swift) | AppLocalization、UIKit |
| [ChatSampleHistory.swift](../Demo/Demo/Features/Chat/Environment/ChatSampleHistory.swift) | Foundation |
| [ChatWindowHost.swift](../Demo/Demo/Features/Chat/Environment/ChatWindowHost.swift) | UIKit |
| [DatabaseDraftStore.swift](../Demo/Demo/Features/Chat/Environment/DatabaseDraftStore.swift) | Foundation |

## ViewModels

| 源文件 | 显式导入模块 |
|---|---|
| [ChatTimelineBinding.swift](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift) | Foundation |
| [ChatViewModel+History.swift](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel+History.swift) | Foundation |
| [ChatViewModel+Rendering.swift](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel+Rendering.swift) | Foundation |
| [ChatViewModel+Sending.swift](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel+Sending.swift) | Foundation |
| [ChatViewModel.swift](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel.swift) | Foundation |
| [ConversationDirectory.swift](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift) | UIKit |

## Controllers

| 源文件 | 显式导入模块 |
|---|---|
| [AttachmentPreviewController.swift](../Demo/Demo/Features/Chat/Controllers/AttachmentPreviewController.swift) | AVFoundation、ListKit、QuickLayout、QuickLayoutKit、UIKit |
| [ChatBackgroundController.swift](../Demo/Demo/Features/Chat/Controllers/ChatBackgroundController.swift) | ImageIO、PhotosUI、SwiftUI、UIKit、UniformTypeIdentifiers |
| [ChatSettingsController.swift](../Demo/Demo/Features/Chat/Controllers/ChatSettingsController.swift) | AppLocalization、UIKit |
| [ChatSplitViewController.swift](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) | QuickLayoutKit、UIKit |
| [ChatViewController+AttachmentPreview.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+AttachmentPreview.swift) | Combine、QuickLayout、QuickLayoutKit、QuickLook、UIKit |
| [ChatViewController+Binding.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Binding.swift) | Combine、QuickLayout、QuickLayoutKit、QuickLook、UIKit |
| [ChatViewController+Draft.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Draft.swift) | Combine、UIKit |
| [ChatViewController+Interaction.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Interaction.swift) | Combine、QuickLayout、QuickLayoutKit、QuickLook、UIKit |
| [ChatViewController+MessageMenu.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+MessageMenu.swift) | UIKit |
| [ChatViewController+Settings.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Settings.swift) | UIKit |
| [ChatViewController+TabActivity.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+TabActivity.swift) | QuickLayoutKit、UIKit |
| [ChatViewController.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController.swift) | Combine、OSLog、QuickLayout、QuickLayoutKit、QuickLook、UIKit |
| [ConversationListController.swift](../Demo/Demo/Features/Chat/Controllers/ConversationListController.swift) | ListKit、QuickLayout、QuickLayoutKit、UIKit |
| [DocumentController.swift](../Demo/Demo/Features/Chat/Controllers/DocumentController.swift) | Foundation、LinkPresentation、QuickLookThumbnailing、UIKit、UniformTypeIdentifiers |
| [PhotoPickerController+Import.swift](../Demo/Demo/Features/Chat/Controllers/PhotoPickerController+Import.swift) | Photos、PhotosUI、UIKit、UniformTypeIdentifiers |
| [PhotoPickerController+SheetHost.swift](../Demo/Demo/Features/Chat/Controllers/PhotoPickerController+SheetHost.swift) | AVFoundation、ImageIO、Photos、PhotosUI、UIKit、UniformTypeIdentifiers |
| [PhotoPickerController.swift](../Demo/Demo/Features/Chat/Controllers/PhotoPickerController.swift) | AVFoundation、ImageIO、Photos、PhotosUI、UIKit、UniformTypeIdentifiers |
| [QuickLookPreviewController.swift](../Demo/Demo/Features/Chat/Controllers/QuickLookPreviewController.swift) | QuickLook、SwiftUI、UIKit |

## Views

| 源文件 | 显式导入模块 |
|---|---|
| [Attachments/AttachmentCard.swift](../Demo/Demo/Features/Chat/Views/Attachments/AttachmentCard.swift) | QuickLayout、QuickLayoutKit、UIKit、UniformTypeIdentifiers |
| [Attachments/AttachmentThumbnailView.swift](../Demo/Demo/Features/Chat/Views/Attachments/AttachmentThumbnailView.swift) | QuickLayout、QuickLayoutKit、UIKit、UniformTypeIdentifiers |
| [Attachments/DraftRemoveButton.swift](../Demo/Demo/Features/Chat/Views/Attachments/DraftRemoveButton.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Attachments/LinkPreviewView.swift](../Demo/Demo/Features/Chat/Views/Attachments/LinkPreviewView.swift) | QuickLayout、QuickLayoutKit、UIKit、UniformTypeIdentifiers |
| [Attachments/MediaImageView.swift](../Demo/Demo/Features/Chat/Views/Attachments/MediaImageView.swift) | UIKit |
| [Attachments/TextAttachment.swift](../Demo/Demo/Features/Chat/Views/Attachments/TextAttachment.swift) | QuickLayout、QuickLayoutKit、UIKit、UniformTypeIdentifiers |
| [Chat/AudioBubbleCell.swift](../Demo/Demo/Features/Chat/Views/Chat/AudioBubbleCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/AudioBubbleView.swift](../Demo/Demo/Features/Chat/Views/Chat/AudioBubbleView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/ChatArtworkGallery.swift](../Demo/Demo/Features/Chat/Views/Chat/ChatArtworkGallery.swift) | SwiftUI、UIKit |
| [Chat/ChatWallpaperView.swift](../Demo/Demo/Features/Chat/Views/Chat/ChatWallpaperView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/ConversationInitialPresentation.swift](../Demo/Demo/Features/Chat/Views/Chat/ConversationInitialPresentation.swift) | UIKit |
| [Chat/ConversationView.swift](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift) | ListKit、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/DeliveryStatusView.swift](../Demo/Demo/Features/Chat/Views/Chat/DeliveryStatusView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/DocumentBubbleCell.swift](../Demo/Demo/Features/Chat/Views/Chat/DocumentBubbleCell.swift) | QuickLayout、QuickLayoutKit、UIKit、UniformTypeIdentifiers |
| [Chat/HistoryStatusCell.swift](../Demo/Demo/Features/Chat/Views/Chat/HistoryStatusCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaBubbleCell.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaBubbleCell.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaMessageView+CardView.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaMessageView+CardView.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaMessageView+Interaction.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaMessageView+Interaction.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaMessageView+Rendering.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaMessageView+Rendering.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaMessageView.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaMessageView.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MessageBodyTextView.swift](../Demo/Demo/Features/Chat/Views/Chat/MessageBodyTextView.swift) | UIKit |
| [Chat/MessageMenuAccessibility.swift](../Demo/Demo/Features/Chat/Views/Chat/MessageMenuAccessibility.swift) | UIKit |
| [Chat/TextBubbleCell.swift](../Demo/Demo/Features/Chat/Views/Chat/TextBubbleCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/TextBubbleView.swift](../Demo/Demo/Features/Chat/Views/Chat/TextBubbleView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/TimestampCell.swift](../Demo/Demo/Features/Chat/Views/Chat/TimestampCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/TypingBubbleView.swift](../Demo/Demo/Features/Chat/Views/Chat/TypingBubbleView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/TypingCell.swift](../Demo/Demo/Features/Chat/Views/Chat/TypingCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/WaveformView.swift](../Demo/Demo/Features/Chat/Views/Chat/WaveformView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerHitButton.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerHitButton.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerTextView.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerTextView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Configuration.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Configuration.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Editor.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Editor.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Formatting.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Formatting.swift) | UIKit |
| [Composer/ComposerView+Interaction.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Interaction.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Layout.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Layout.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+RecordingHint.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+RecordingHint.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Rendering.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Rendering.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/MediaDraftCollectionViewLayout.swift](../Demo/Demo/Features/Chat/Views/Composer/MediaDraftCollectionViewLayout.swift) | UIKit |
| [Composer/MediaDraftStripView.swift](../Demo/Demo/Features/Chat/Views/Composer/MediaDraftStripView.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Header/ContactTitleView.swift](../Demo/Demo/Features/Chat/Views/Header/ContactTitleView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Inbox/ConversationRowContent.swift](../Demo/Demo/Features/Chat/Views/Inbox/ConversationRowContent.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Preview/AttachmentPagingLayout.swift](../Demo/Demo/Features/Chat/Views/Preview/AttachmentPagingLayout.swift) | UIKit |
| [Preview/AttachmentPlaybackControlsView.swift](../Demo/Demo/Features/Chat/Views/Preview/AttachmentPlaybackControlsView.swift) | UIKit |
| [Preview/AttachmentPlaybackSlider.swift](../Demo/Demo/Features/Chat/Views/Preview/AttachmentPlaybackSlider.swift) | UIKit |
| [Preview/AttachmentPreviewControlsView.swift](../Demo/Demo/Features/Chat/Views/Preview/AttachmentPreviewControlsView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Preview/AttachmentPreviewPage.swift](../Demo/Demo/Features/Chat/Views/Preview/AttachmentPreviewPage.swift) | AVFoundation、ImageIO、PDFKit、QuickLayout、QuickLayoutKit、UIKit、os |
| [Preview/AttachmentPreviewTitleView.swift](../Demo/Demo/Features/Chat/Views/Preview/AttachmentPreviewTitleView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Preview/AttachmentThumbnailStripLayout.swift](../Demo/Demo/Features/Chat/Views/Preview/AttachmentThumbnailStripLayout.swift) | UIKit |
| [Preview/AttachmentThumbnailStripView.swift](../Demo/Demo/Features/Chat/Views/Preview/AttachmentThumbnailStripView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Preview/LivePhotoBadgeButton.swift](../Demo/Demo/Features/Chat/Views/Preview/LivePhotoBadgeButton.swift) | PhotosUI、UIKit |

## Animations

| 源文件 | 显式导入模块 |
|---|---|
| [AttachmentPreviewTransition.swift](../Demo/Demo/Features/Chat/Animations/AttachmentPreviewTransition.swift) | UIKit |

## Support

| 源文件 | 显式导入模块 |
|---|---|
| [AttachmentLivePhotoPlayer.swift](../Demo/Demo/Features/Chat/Support/AttachmentLivePhotoPlayer.swift) | AVFoundation、PhotosUI、UIKit |
| [AttachmentPreviewPlayer.swift](../Demo/Demo/Features/Chat/Support/AttachmentPreviewPlayer.swift) | AVFoundation、UIKit |
| [AttachmentSavePreviewFixtures.swift](../Demo/Demo/Features/Chat/Support/AttachmentSavePreviewFixtures.swift) | AVFoundation、UIKit |
| [AttachmentSaving.swift](../Demo/Demo/Features/Chat/Support/AttachmentSaving.swift) | Photos、UIKit |
| [AttachmentStore.swift](../Demo/Demo/Features/Chat/Support/AttachmentStore.swift) | Foundation |
| [AudioController+AudioSession.swift](../Demo/Demo/Features/Chat/Support/AudioController+AudioSession.swift) | AVFAudio、Foundation、Speech、UIKit |
| [AudioController+Dictation.swift](../Demo/Demo/Features/Chat/Support/AudioController+Dictation.swift) | AVFAudio、Foundation、Speech、UIKit |
| [AudioController+Playback.swift](../Demo/Demo/Features/Chat/Support/AudioController+Playback.swift) | AVFAudio、Foundation、Speech、UIKit |
| [AudioController+Recording.swift](../Demo/Demo/Features/Chat/Support/AudioController+Recording.swift) | AVFAudio、Foundation、Speech、UIKit |
| [AudioController+ReplySynthesis.swift](../Demo/Demo/Features/Chat/Support/AudioController+ReplySynthesis.swift) | AVFAudio、Foundation、Speech、UIKit |
| [AudioController.swift](../Demo/Demo/Features/Chat/Support/AudioController.swift) | AVFAudio、Foundation、Speech、UIKit |
| [AudioPreparation.swift](../Demo/Demo/Features/Chat/Support/AudioPreparation.swift) | AVFAudio、Foundation |
| [AudioSessionOperationQueue.swift](../Demo/Demo/Features/Chat/Support/AudioSessionOperationQueue.swift) | Foundation |
| [AudioTranscription.swift](../Demo/Demo/Features/Chat/Support/AudioTranscription.swift) | AVFAudio、Foundation、Speech |
| [BottomObstructionCoordinator.swift](../Demo/Demo/Features/Chat/Support/BottomObstructionCoordinator.swift) | QuickLayoutKit、UIKit |
| [ChatDiagnostics.swift](../Demo/Demo/Features/Chat/Support/ChatDiagnostics.swift) | Foundation、OSLog |
| [ChatDraftCoordinator.swift](../Demo/Demo/Features/Chat/Support/ChatDraftCoordinator.swift) | Foundation |
| [ChatWallpaperPresentation.swift](../Demo/Demo/Features/Chat/Support/ChatWallpaperPresentation.swift) | UIKit |
| [ConversationPreviewData.swift](../Demo/Demo/Features/Chat/Support/ConversationPreviewData.swift) | Foundation、UIKit |
| [KeyboardHeightStore.swift](../Demo/Demo/Features/Chat/Support/KeyboardHeightStore.swift) | UIKit |
| [LivePhotoImportRequest.swift](../Demo/Demo/Features/Chat/Support/LivePhotoImportRequest.swift) | Photos、PhotosUI、UniformTypeIdentifiers |
| [LivePhotoMotionEffect.swift](../Demo/Demo/Features/Chat/Support/LivePhotoMotionEffect.swift) | AVFoundation、CoreImage、UIKit |
| [MediaConcurrencyBenchmark.swift](../Demo/Demo/Features/Chat/Support/MediaConcurrencyBenchmark.swift) | CryptoKit、Foundation、QuickLayoutKit、UIKit、UniformTypeIdentifiers、os |
| [MediaFileRequest.swift](../Demo/Demo/Features/Chat/Support/MediaFileRequest.swift) | Foundation、os |
| [MediaImageLoader.swift](../Demo/Demo/Features/Chat/Support/MediaImageLoader.swift) | ImageIO、UIKit、UniformTypeIdentifiers、os |
| [MediaImportProcessor.swift](../Demo/Demo/Features/Chat/Support/MediaImportProcessor.swift) | AVFoundation、Foundation、ImageIO、UniformTypeIdentifiers、os |
| [MediaPerformance.swift](../Demo/Demo/Features/Chat/Support/MediaPerformance.swift) | os |
| [MediaStackStateStore.swift](../Demo/Demo/Features/Chat/Support/MediaStackStateStore.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [MediaWorkScheduler.swift](../Demo/Demo/Features/Chat/Support/MediaWorkScheduler.swift) | Foundation、os |
| [MessageContentActions.swift](../Demo/Demo/Features/Chat/Support/MessageContentActions.swift) | ImageIO、UIKit、UniformTypeIdentifiers |
| [MessageHistoryLoading.swift](../Demo/Demo/Features/Chat/Support/MessageHistoryLoading.swift) | Foundation |
| [MessageMenuCoordinator.swift](../Demo/Demo/Features/Chat/Support/MessageMenuCoordinator.swift) | UIKit |
| [MessageText+Attributes.swift](../Demo/Demo/Features/Chat/Support/MessageText+Attributes.swift) | UIKit |
| [PasteCoordinator.swift](../Demo/Demo/Features/Chat/Support/PasteCoordinator.swift) | UIKit、UniformTypeIdentifiers |
| [PlaybackCoordinator.swift](../Demo/Demo/Features/Chat/Support/PlaybackCoordinator.swift) | Foundation |
| [SampleChatHistory.swift](../Demo/Demo/Features/Chat/Support/SampleChatHistory.swift) | CoreGraphics、Foundation、OSLog |
| [SampleHistoryLoader.swift](../Demo/Demo/Features/Chat/Support/SampleHistoryLoader.swift) | Foundation |
| [SpeechConfiguration.swift](../Demo/Demo/Features/Chat/Support/SpeechConfiguration.swift) | Foundation |
| [SpeechRecognitionService.swift](../Demo/Demo/Features/Chat/Support/SpeechRecognitionService.swift) | AVFAudio、Foundation、Speech、UIKit |
| [SystemAudioSessionController.swift](../Demo/Demo/Features/Chat/Support/SystemAudioSessionController.swift) | AVFAudio、Foundation |
| [SystemPermissionProvider.swift](../Demo/Demo/Features/Chat/Support/SystemPermissionProvider.swift) | AVFAudio、Foundation、Photos、Speech、UIKit |

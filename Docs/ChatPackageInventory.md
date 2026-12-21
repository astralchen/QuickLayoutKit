# 聊天模块文件与直接依赖清单

基线为 2026-12-21 的 `4d4af0d`。用于 [P3-G 复用评估](ChatPackageReview.md)，不改变目标归属。

在 Demo 的 Debug 模拟器编译输入中，400 份 Swift 源文件有 163 份来自 [Features/Chat](../Demo/Demo/Features/Chat)。逐路径核对 Git 清单、磁盘文件与 Demo.SwiftFileList，三者在该目录内一致。目录另有 [README.md](../Demo/Demo/Features/Chat/README.md)。资源、外部入口及测试不在该目录的源码数内。

按 Swift 文件统计显式导入，同一文件可命中多个模块。限定导入按模块归并，例如两个只导入 GRDB.AsyncValueObservation 的文件也计入 GRDB。条件编译的导入保留。此表无法反映同模块隐式引用、扩展方法和运行时资源查找。

## 目录总览

| 目录 | Swift | UIKit | QuickLayoutKit | QuickLayout | GRDB | ListKit | AppLocalization |
|---|---:|---:|---:|---:|---:|---:|---:|
| [Database](#database) | 2 | 0 | 0 | 0 | 1 | 0 | 0 |
| [Repositories](#repositories) | 10 | 0 | 0 | 0 | 10 | 0 | 0 |
| [Storage](#storage) | 3 | 0 | 0 | 0 | 2 | 0 | 0 |
| [Models](#models) | 16 | 1 | 0 | 0 | 0 | 0 | 0 |
| [Transport](#transport) | 8 | 0 | 0 | 0 | 2 | 0 | 1 |
| [Services](#services) | 4 | 0 | 0 | 0 | 0 | 0 | 0 |
| [Environment](#environment) | 3 | 1 | 0 | 0 | 1 | 0 | 0 |
| [ViewModels](#viewmodels) | 6 | 1 | 0 | 0 | 2 | 0 | 2 |
| [Controllers](#controllers) | 18 | 18 | 8 | 6 | 0 | 2 | 9 |
| [Views](#views) | 51 | 51 | 39 | 39 | 0 | 1 | 15 |
| [Animations](#animations) | 1 | 1 | 0 | 0 | 0 | 0 | 0 |
| [Support](#support) | 41 | 23 | 3 | 1 | 0 | 0 | 4 |
| 合计 | 163 | 96 | 50 | 46 | 18 | 3 | 31 |

## Database

| 源文件 | 显式导入模块 |
|---|---|
| [ChatDatabase.swift](../Demo/Demo/Features/Chat/Database/ChatDatabase.swift) | CryptoKit、Foundation、GRDB |
| [ChatSchema.swift](../Demo/Demo/Features/Chat/Database/ChatSchema.swift) | 无 |

## Repositories

| 源文件 | 显式导入模块 |
|---|---|
| [ChatConversationActions.swift](../Demo/Demo/Features/Chat/Repositories/ChatConversationActions.swift) | Foundation、GRDB |
| [ChatDraftRepository.swift](../Demo/Demo/Features/Chat/Repositories/ChatDraftRepository.swift) | Foundation、GRDB |
| [ChatMessageRepository.swift](../Demo/Demo/Features/Chat/Repositories/ChatMessageRepository.swift) | CryptoKit、Foundation、GRDB |
| [ChatOutbox.swift](../Demo/Demo/Features/Chat/Repositories/ChatOutbox.swift) | Foundation、GRDB |
| [ChatReadState.swift](../Demo/Demo/Features/Chat/Repositories/ChatReadState.swift) | Foundation、GRDB |
| [ChatSampleImport.swift](../Demo/Demo/Features/Chat/Repositories/ChatSampleImport.swift) | Foundation、GRDB |
| [ChatSearchIndex.swift](../Demo/Demo/Features/Chat/Repositories/ChatSearchIndex.swift) | Foundation、GRDB |
| [ChatSequenceRecovery.swift](../Demo/Demo/Features/Chat/Repositories/ChatSequenceRecovery.swift) | Foundation、GRDB |
| [ChatSettingsRepository.swift](../Demo/Demo/Features/Chat/Repositories/ChatSettingsRepository.swift) | Foundation、GRDB |
| [ChatTimeline.swift](../Demo/Demo/Features/Chat/Repositories/ChatTimeline.swift) | Foundation、GRDB |

## Storage

| 源文件 | 显式导入模块 |
|---|---|
| [ChatLegacyMedia.swift](../Demo/Demo/Features/Chat/Storage/ChatLegacyMedia.swift) | CryptoKit、Foundation、GRDB、UniformTypeIdentifiers |
| [ChatMediaRecords.swift](../Demo/Demo/Features/Chat/Storage/ChatMediaRecords.swift) | Foundation、GRDB |
| [ChatMediaStorage.swift](../Demo/Demo/Features/Chat/Storage/ChatMediaStorage.swift) | Foundation |

## Models

| 源文件 | 显式导入模块 |
|---|---|
| [Attachment.swift](../Demo/Demo/Features/Chat/Models/Attachment.swift) | Foundation |
| [AttachmentPreviewModel.swift](../Demo/Demo/Features/Chat/Models/AttachmentPreviewModel.swift) | Foundation、UniformTypeIdentifiers |
| [AudioAttachment.swift](../Demo/Demo/Features/Chat/Models/AudioAttachment.swift) | Foundation |
| [ChatDraftSnapshot.swift](../Demo/Demo/Features/Chat/Models/ChatDraftSnapshot.swift) | Foundation |
| [ChatPreferences.swift](../Demo/Demo/Features/Chat/Models/ChatPreferences.swift) | UIKit |
| [ComposerModel.swift](../Demo/Demo/Features/Chat/Models/ComposerModel.swift) | Foundation |
| [MediaAttachment.swift](../Demo/Demo/Features/Chat/Models/MediaAttachment.swift) | CoreGraphics、Foundation |
| [MediaFailure.swift](../Demo/Demo/Features/Chat/Models/MediaFailure.swift) | Foundation |
| [MediaStackPolicy.swift](../Demo/Demo/Features/Chat/Models/MediaStackPolicy.swift) | CoreGraphics、Foundation |
| [MediaStrings.swift](../Demo/Demo/Features/Chat/Models/MediaStrings.swift) | Foundation |
| [Message.swift](../Demo/Demo/Features/Chat/Models/Message.swift) | Foundation |
| [MessageMenu.swift](../Demo/Demo/Features/Chat/Models/MessageMenu.swift) | Foundation |
| [MessagePresentation.swift](../Demo/Demo/Features/Chat/Models/MessagePresentation.swift) | Foundation |
| [MessageText.swift](../Demo/Demo/Features/Chat/Models/MessageText.swift) | Foundation |
| [PlaybackState.swift](../Demo/Demo/Features/Chat/Models/PlaybackState.swift) | Foundation |
| [RecordingPolicy.swift](../Demo/Demo/Features/Chat/Models/RecordingPolicy.swift) | Foundation |

## Transport

| 源文件 | 显式导入模块 |
|---|---|
| [IMMediaFingerprint.swift](../Demo/Demo/Features/Chat/Transport/IMMediaFingerprint.swift) | CryptoKit、Foundation |
| [IMProvider.swift](../Demo/Demo/Features/Chat/Transport/IMProvider.swift) | Foundation |
| [MockAdapter.swift](../Demo/Demo/Features/Chat/Transport/MockAdapter.swift) | Foundation |
| [MockIMProvider.swift](../Demo/Demo/Features/Chat/Transport/MockIMProvider.swift) | Foundation、GRDB |
| [MockRemoteMedia.swift](../Demo/Demo/Features/Chat/Transport/MockRemoteMedia.swift) | Foundation、GRDB |
| [MockServerIM.swift](../Demo/Demo/Features/Chat/Transport/MockServerIM.swift) | Foundation |
| [MockVendorIM.swift](../Demo/Demo/Features/Chat/Transport/MockVendorIM.swift) | Foundation |
| [MockVoiceReply.swift](../Demo/Demo/Features/Chat/Transport/MockVoiceReply.swift) | AppLocalization、Foundation |

## Services

| 源文件 | 显式导入模块 |
|---|---|
| [ChatMediaDownload.swift](../Demo/Demo/Features/Chat/Services/ChatMediaDownload.swift) | CryptoKit、Foundation |
| [ChatMediaTransfers.swift](../Demo/Demo/Features/Chat/Services/ChatMediaTransfers.swift) | Foundation |
| [ChatService.swift](../Demo/Demo/Features/Chat/Services/ChatService.swift) | Foundation |
| [ChatUploadProgress.swift](../Demo/Demo/Features/Chat/Services/ChatUploadProgress.swift) | Foundation |

## Environment

| 源文件 | 显式导入模块 |
|---|---|
| [ChatAccountSession.swift](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) | Foundation |
| [ChatEnvironment.swift](../Demo/Demo/Features/Chat/Environment/ChatEnvironment.swift) | Foundation、GRDB |
| [ChatLaunchBenchmark.swift](../Demo/Demo/Features/Chat/Environment/ChatLaunchBenchmark.swift) | UIKit |

## ViewModels

| 源文件 | 显式导入模块 |
|---|---|
| [ChatTimelineBinding.swift](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift) | Foundation、GRDB |
| [ChatViewModel+History.swift](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel+History.swift) | Foundation |
| [ChatViewModel+Rendering.swift](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel+Rendering.swift) | AppLocalization、Foundation |
| [ChatViewModel+Sending.swift](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel+Sending.swift) | Foundation |
| [ChatViewModel.swift](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel.swift) | AppLocalization、Foundation |
| [ConversationDirectory.swift](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift) | GRDB、UIKit |

## Controllers

| 源文件 | 显式导入模块 |
|---|---|
| [AttachmentPreviewController.swift](../Demo/Demo/Features/Chat/Controllers/AttachmentPreviewController.swift) | AVFoundation、ListKit、QuickLayout、QuickLayoutKit、UIKit |
| [ChatBackgroundController.swift](../Demo/Demo/Features/Chat/Controllers/ChatBackgroundController.swift) | ImageIO、PhotosUI、SwiftUI、UIKit、UniformTypeIdentifiers |
| [ChatSettingsController.swift](../Demo/Demo/Features/Chat/Controllers/ChatSettingsController.swift) | AppLocalization、UIKit |
| [ChatSplitViewController.swift](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) | AppLocalization、QuickLayoutKit、UIKit |
| [ChatViewController+AttachmentPreview.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+AttachmentPreview.swift) | AppLocalization、Combine、QuickLayout、QuickLayoutKit、QuickLook、UIKit |
| [ChatViewController+Binding.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Binding.swift) | AppLocalization、Combine、QuickLayout、QuickLayoutKit、QuickLook、UIKit |
| [ChatViewController+Draft.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Draft.swift) | AppLocalization、Combine、UIKit |
| [ChatViewController+Interaction.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Interaction.swift) | AppLocalization、Combine、QuickLayout、QuickLayoutKit、QuickLook、UIKit |
| [ChatViewController+MessageMenu.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+MessageMenu.swift) | AppLocalization、UIKit |
| [ChatViewController+Settings.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Settings.swift) | UIKit |
| [ChatViewController+TabActivity.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController+TabActivity.swift) | QuickLayoutKit、UIKit |
| [ChatViewController.swift](../Demo/Demo/Features/Chat/Controllers/ChatViewController.swift) | AppLocalization、Combine、OSLog、QuickLayout、QuickLayoutKit、QuickLook、UIKit |
| [ConversationListController.swift](../Demo/Demo/Features/Chat/Controllers/ConversationListController.swift) | AppLocalization、ListKit、QuickLayout、QuickLayoutKit、UIKit |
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
| [Attachments/DraftRemoveButton.swift](../Demo/Demo/Features/Chat/Views/Attachments/DraftRemoveButton.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Attachments/LinkPreviewView.swift](../Demo/Demo/Features/Chat/Views/Attachments/LinkPreviewView.swift) | QuickLayout、QuickLayoutKit、UIKit、UniformTypeIdentifiers |
| [Attachments/MediaImageView.swift](../Demo/Demo/Features/Chat/Views/Attachments/MediaImageView.swift) | UIKit |
| [Attachments/TextAttachment.swift](../Demo/Demo/Features/Chat/Views/Attachments/TextAttachment.swift) | QuickLayout、QuickLayoutKit、UIKit、UniformTypeIdentifiers |
| [Chat/AudioBubbleCell.swift](../Demo/Demo/Features/Chat/Views/Chat/AudioBubbleCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/AudioBubbleView.swift](../Demo/Demo/Features/Chat/Views/Chat/AudioBubbleView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/ChatArtworkGallery.swift](../Demo/Demo/Features/Chat/Views/Chat/ChatArtworkGallery.swift) | SwiftUI、UIKit |
| [Chat/ChatWallpaperView.swift](../Demo/Demo/Features/Chat/Views/Chat/ChatWallpaperView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/ConversationInitialPresentation.swift](../Demo/Demo/Features/Chat/Views/Chat/ConversationInitialPresentation.swift) | UIKit |
| [Chat/ConversationView.swift](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift) | AppLocalization、ListKit、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/DeliveryStatusView.swift](../Demo/Demo/Features/Chat/Views/Chat/DeliveryStatusView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/DocumentBubbleCell.swift](../Demo/Demo/Features/Chat/Views/Chat/DocumentBubbleCell.swift) | QuickLayout、QuickLayoutKit、UIKit、UniformTypeIdentifiers |
| [Chat/HistoryStatusCell.swift](../Demo/Demo/Features/Chat/Views/Chat/HistoryStatusCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaBubbleCell.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaBubbleCell.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaMessageView+CardView.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaMessageView+CardView.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaMessageView+Interaction.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaMessageView+Interaction.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaMessageView+Rendering.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaMessageView+Rendering.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MediaMessageView.swift](../Demo/Demo/Features/Chat/Views/Chat/MediaMessageView.swift) | AVKit、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
| [Chat/MessageBodyTextView.swift](../Demo/Demo/Features/Chat/Views/Chat/MessageBodyTextView.swift) | AppLocalization、UIKit |
| [Chat/MessageMenuAccessibility.swift](../Demo/Demo/Features/Chat/Views/Chat/MessageMenuAccessibility.swift) | AppLocalization、UIKit |
| [Chat/TextBubbleCell.swift](../Demo/Demo/Features/Chat/Views/Chat/TextBubbleCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/TextBubbleView.swift](../Demo/Demo/Features/Chat/Views/Chat/TextBubbleView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/TimestampCell.swift](../Demo/Demo/Features/Chat/Views/Chat/TimestampCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/TypingBubbleView.swift](../Demo/Demo/Features/Chat/Views/Chat/TypingBubbleView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/TypingCell.swift](../Demo/Demo/Features/Chat/Views/Chat/TypingCell.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Chat/WaveformView.swift](../Demo/Demo/Features/Chat/Views/Chat/WaveformView.swift) | QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerHitButton.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerHitButton.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerTextView.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerTextView.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Configuration.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Configuration.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Editor.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Editor.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Formatting.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Formatting.swift) | AppLocalization、UIKit |
| [Composer/ComposerView+Interaction.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Interaction.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Layout.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Layout.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+RecordingHint.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+RecordingHint.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView+Rendering.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Rendering.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/ComposerView.swift](../Demo/Demo/Features/Chat/Views/Composer/ComposerView.swift) | AppLocalization、QuickLayout、QuickLayoutKit、UIKit |
| [Composer/MediaDraftCollectionViewLayout.swift](../Demo/Demo/Features/Chat/Views/Composer/MediaDraftCollectionViewLayout.swift) | UIKit |
| [Composer/MediaDraftStripView.swift](../Demo/Demo/Features/Chat/Views/Composer/MediaDraftStripView.swift) | AVKit、AppLocalization、ImageIO、QuickLayout、QuickLayoutKit、UIKit |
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
| [ChatDraftFiles.swift](../Demo/Demo/Features/Chat/Support/ChatDraftFiles.swift) | AVFoundation、Foundation、ImageIO、UniformTypeIdentifiers |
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
| [MessageContentActions.swift](../Demo/Demo/Features/Chat/Support/MessageContentActions.swift) | AppLocalization、ImageIO、UIKit、UniformTypeIdentifiers |
| [MessageHistoryLoading.swift](../Demo/Demo/Features/Chat/Support/MessageHistoryLoading.swift) | Foundation |
| [MessageMenuCoordinator.swift](../Demo/Demo/Features/Chat/Support/MessageMenuCoordinator.swift) | AppLocalization、UIKit |
| [MessageText+Attributes.swift](../Demo/Demo/Features/Chat/Support/MessageText+Attributes.swift) | UIKit |
| [PasteCoordinator.swift](../Demo/Demo/Features/Chat/Support/PasteCoordinator.swift) | UIKit、UniformTypeIdentifiers |
| [PlaybackCoordinator.swift](../Demo/Demo/Features/Chat/Support/PlaybackCoordinator.swift) | Foundation |
| [SampleChatHistory.swift](../Demo/Demo/Features/Chat/Support/SampleChatHistory.swift) | AppLocalization、CoreGraphics、Foundation、OSLog |
| [SampleHistoryLoader.swift](../Demo/Demo/Features/Chat/Support/SampleHistoryLoader.swift) | AppLocalization、Foundation |
| [SpeechConfiguration.swift](../Demo/Demo/Features/Chat/Support/SpeechConfiguration.swift) | Foundation |
| [SpeechRecognitionService.swift](../Demo/Demo/Features/Chat/Support/SpeechRecognitionService.swift) | AVFAudio、Foundation、Speech、UIKit |
| [SystemAudioSessionController.swift](../Demo/Demo/Features/Chat/Support/SystemAudioSessionController.swift) | AVFAudio、Foundation |
| [SystemPermissionProvider.swift](../Demo/Demo/Features/Chat/Support/SystemPermissionProvider.swift) | AVFAudio、Foundation、Speech、UIKit |

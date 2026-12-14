# ChatRegression 双入口逐项对照 · P0

2026-12-14，分支 `codex/chat-database-im`。回到[实施方案](ChatDatabaseAndIMImplementation.md#p0-追加实施与追踪)。

## 测试口径

| 阶段 | 模拟器 | 通过 | 失败 | 跳过 |
|---|---|---:|---:|---:|
| 原入口首轮，`4153e3a` | iPhone 14，iOS 26.5 | 76 | 21 | 4 |
| 数据库首轮，`7deea45` | iPhone 17 Pro，iOS 26.5 | 81 | 17 | 3 |
| 原入口，P0-D | 下文所列设备 | 94 | 7 | 0 |
| 数据库入口，P0-D | 下文所列设备 | 94 | 7 | 0 |
| 两组分别统计，P0-E | iPhone 14 等 | 95 | 6 | 0 |
| 两组分别统计，P0-F | iPhone 14、iPhone 17 Pro 及前述设备 | 101 | 0 | 0 |

首轮数字用 `xcresulttool get test-results summary` 核对。每一行是 101 个不同的 XCTest 方法，失败项保留。定向复测在 Demo scheme 使用 `-only-testing:DemoUITests/类名/方法名`，依据每个方法最后一次结果汇总，没有把不同轮次相加。箭头记录首轮和各阶段的回归结果，不计排查期间的临时版本。该汇总不能代表一次完整运行全部通过。真机隔离验证另见实施方案的 P0-G。数据库用例检查独立账号启动标记。首轮不同设备的结果不能用于性能比较。

- iPhone 14 上复测两种入口的照片选择、键盘、音频、预览、录音提示与相册保存。原入口另测方向恢复后受影响的消息菜单。iPhone 17 Pro 补测数据库入口的相册选择、音频与链接。两台测试相册均导入包内的横向视频、两张照片和实况配对样例。开启写入开关的测试还会向模拟器相册保存实况和 GIF。
- iPad Pro 13 英寸 M5，iPadOS 27.2。首轮手机不适用的系统缩放和横屏窄面板在这里复测。缩到窄窗时检查草稿可编辑，展开后检查文本保持、列表可见及选中。面板检查实际间距以及关闭后输入栏恢复。
- 两轮复测中有三个用例在读取原剪贴板前遇到跨应用授权弹窗，终止阻塞的测试后由 XCTest 继续剩余用例。表中「中断」表示该方法没有完成断言。两种入口最后在单独创建的空白 iPhone 14 模拟器上完成两项原生粘贴测试。验证完成后已删除该临时模拟器。

## P0-D 共同失败与后续复测

| 范围 | 观察 | 后续验收 |
|---|---|---|
| 6 项文本识别 | 日期、航班、金额、电话、快递、单位的正文都在两组可访问性快照中标为 Link，但没有出现用例要求的原生操作。当时正文启用消息菜单时会接管长按，普通网址的单击与长按测试仍通过。 | P0-F 按链接类型恢复 UIKit 菜单，两个入口的 6 项系统操作和 3 项网址、文字菜单复测均通过。 |
| 1 项相册导入 | 选择器的实况照片可作为图片进入预览，缺少 `imessage.preview.live` 按钮，后续按压、循环和来回播放未验证。两组在同一台手机模拟器复现。 | P0-E 已处理选择器实际返回的配对资源包。原入口和数据库入口的系统相册导入及动态播放均在 iPhone 14 模拟器复测通过。真机只验证包内资源。 |

在上述范围内，没有发现只在数据库入口失败的用例。保留原入口和独立开发开关，暂不进行默认路径切换。

## 用例明细

箭头按首轮和后续复测的顺序排列。未复测的用例只列首轮结果。

| 测试类 | 方法 | 原入口 | 数据库入口 |
|---|---|---|---|
| AdaptiveNavigationUITests | testChatDraftAcrossSystemWindowResize | 跳过 → 失败 → 通过 | 跳过 → 失败 → 通过 |
| ChatAttachmentPreviewUITests | testBundledResourcesPreview | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testComposerLivePhotoBadgesExcludeGIFAndStillImages | 通过 → 通过 | 通过 → 通过 |
| ChatAttachmentPreviewUITests | testComposerTextHeightChangesWithKeyboard | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testContinuousLeftDragFromZoomedImageDoesNotPage | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testContinuousRightDragFromZoomedImageDoesNotPage | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testDeselectingLastPhotoInPickerCollapsesDraft | 失败 → 通过 | 失败 → 通过 |
| ChatAttachmentPreviewUITests | testGIFPreviewAutoplaysWithoutPressing | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testGroupNavigationCancelAndCompleteDismissal | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testImagePagingRecoversAfterZoomReset | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testKeyboardToAudioPanelTransition | 失败 → 通过 | 失败 → 通过 |
| ChatAttachmentPreviewUITests | testLandscapeComposerFollowsBottomPhotoPicker | 跳过 → 跳过 → 通过 | 跳过 → 跳过 → 通过 |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftInitialSize | 失败 → 通过 | 失败 → 通过 |
| ChatAttachmentPreviewUITests | testLargeTextDocumentClearsGlassHeader | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoBadgeMenuAndDraftToMessage | 通过 → 通过 | 通过 → 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLandscapeRTLAndLargeText | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLoopAndBouncePreview | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoMessageBadges | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftQuickLayoutAndCollapse | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftSelectionAnimationFromPhotoSheet | 通过 | 失败 → 通过 |
| ChatAttachmentPreviewUITests | testMediaRowContainsStackBeforeAndAfterPreview | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testPDFAndAudioFileUseCustomPreview | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testPagingToVideoAutoplaysWithoutShowingHiddenControls | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testPhotoAndDocumentDraftReturnPreservesTextAndFocus | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testPhotoPickerSpacingFromAttachmentMenu | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetPullDownPreservesDraftAndReopens | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetRemainsAtItsDetent | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testQuickLookFallbackAndUnavailableFile | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testRTLAndAccessibilitySize | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testSendingKeepsPhotoSheetOpen | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testSentVideoActuallyRendersMovingFrames | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testSentVideoUninterruptedPlaybackForRecording | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testSingleImageZoomAndControls | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testSystemLivePhotoSelectionKeepsPhotoDraft | 跳过 → 失败 → 失败 → 通过 | 失败 → 失败 → 失败 → 通过 |
| ChatAttachmentPreviewUITests | testSystemReducedMotionAndTransparency | 失败 → 通过 | 通过 |
| ChatAttachmentPreviewUITests | testThumbnailFilmstripGeometryScrubbingAndImmersion | 失败 → 通过 | 通过 |
| ChatAttachmentPreviewUITests | testVideoPlaysInlineAndSeeks | 失败 → 通过 | 通过 |
| ChatAttachmentPreviewUITests | testVideoScrubberMorphAndRestore | 通过 | 通过 |
| ChatAttachmentPreviewUITests | testZoomedImageScrollsToEdgeThenPages | 通过 | 通过 |
| ChatAudioCardUITests | testAudioCardInRTLAtAccessibilityTextSize | 失败 → 失败 → 通过 | 失败 → 失败 → 失败 → 通过 |
| ChatAudioCardUITests | testInterleavedTextAndAttachmentsSendInEditorOrder | 通过 | 通过 |
| ChatAudioCardUITests | testLinkCardAndTextSendAsSeparateMessages | 通过 | 通过 |
| ChatAudioCardUITests | testNativeURLPasteAndDeleteInLargeRTL | 失败 → 中断 → 通过 | 失败 → 通过 |
| ChatAudioCardUITests | testNativeURLPasteAtCaretAndVisibleDeletePreservesBody | 通过 → 中断 → 通过 | 失败 → 中断 → 通过 |
| ChatAudioCardUITests | testPhotoSelectionConvertsPreviewToDeletableTextAttachment | 通过 → 通过 | 失败 → 通过 → 通过 → 通过 |
| ChatAudioCardUITests | testPhotoSelectionWhileRecordingDiscardsRecording | 通过 | 通过 |
| ChatAudioCardUITests | testPhotosAudioAndTextReceiveThreeSeparatedReplies | 通过 → 通过 | 失败 → 失败 → 通过 → 通过 |
| ChatAudioCardUITests | testTypingAfterTwoLoadedLinkPreviews | 通过 | 通过 |
| ChatDraftUITests | testCancelledBackSwipeKeepsEditingAndManualClearPersists | 通过 | 通过 |
| ChatDraftUITests | testDraftSurvivesBackAndRelaunchThenSendingClearsIt | 通过 | 通过 |
| ChatDraftUITests | testMixedMediaDraftRestoresAfterRelaunchAndCanPreviewAndSend | 通过 | 通过 |
| ChatFullscreenUITests | testCancelledBackSwipePreservesDraftAndHistory | 通过 | 通过 |
| ChatFullscreenUITests | testDarkLargeRTLFullScreen | 通过 | 通过 |
| ChatFullscreenUITests | testFullScreenAfterRotation | 通过 | 通过 |
| ChatFullscreenUITests | testFullScreenThroughKeyboardAndBack | 通过 | 通过 |
| ChatFullscreenUITests | testHorizontalDraggingPreservesMessagePosition | 通过 | 通过 |
| ChatFullscreenUITests | testPullingDownAfterReturningToBottomMovesMessages | 通过 | 通过 |
| ChatKeyboardUITests | testDetectedDateMenu | 失败 → 通过 | 失败 → 通过 |
| ChatKeyboardUITests | testDetectedFlightPreview | 失败 → 通过 | 失败 → 通过 |
| ChatKeyboardUITests | testDetectedMoneyConversion | 失败 → 通过 | 失败 → 通过 |
| ChatKeyboardUITests | testDetectedPhoneMenu | 失败 → 通过 | 失败 → 通过 |
| ChatKeyboardUITests | testDetectedShipmentMenu | 失败 → 通过 | 失败 → 通过 |
| ChatKeyboardUITests | testDetectedUnitConversion | 失败 → 通过 | 失败 → 通过 |
| ChatKeyboardUITests | testDraftShowsRecordingHintAndRestoresKeyboard | 通过 | 通过 |
| ChatKeyboardUITests | testFormattedTextMenuAndSending | 通过 | 通过 |
| ChatKeyboardUITests | testHistoryPaginationArabic | 通过 | 通过 |
| ChatKeyboardUITests | testHistoryPaginationChineseWithRetry | 通过 | 通过 |
| ChatKeyboardUITests | testHistoryPaginationEnglish | 通过 | 通过 |
| ChatKeyboardUITests | testInitialHistoryArabic | 通过 | 通过 |
| ChatKeyboardUITests | testInitialHistoryChinese | 通过 | 通过 |
| ChatKeyboardUITests | testInitialHistoryEnglish | 通过 | 通过 |
| ChatKeyboardUITests | testInitialHistoryStartsAtBottomAndStaysThere | 通过 | 通过 |
| ChatKeyboardUITests | testKeyboardToPhotoMenu | 通过 | 通过 |
| ChatKeyboardUITests | testLinkAttachmentRecordingHintRestoresCardAndKeyboard | 失败 → 失败 → 通过 | 失败 → 通过 → 通过 |
| ChatKeyboardUITests | testMultilineRecordingHintTransitionRestoresKeyboard | 通过 | 通过 |
| ChatKeyboardUITests | testRecordingHintInRTLAtAccessibilityTextSize | 通过 | 通过 |
| ChatMessageMenuUITests | testAudioBubbleLongPressDoesNotStartPlayback | 通过 | 通过 |
| ChatMessageMenuUITests | testBlankRowAreaDoesNotOpenMenuWithKeyboardVisible | 通过 | 通过 |
| ChatMessageMenuUITests | testChineseMenu | 通过 | 通过 |
| ChatMessageMenuUITests | testCurrentMediaCardSurvivesMenuAndNormalOpen | 通过 | 通过 |
| ChatMessageMenuUITests | testDetectedLinkLongPressUsesMessageMenu | 通过 → 失败 → 通过 | 通过 → 通过 |
| ChatMessageMenuUITests | testDetectedLinkSingleTapOpensSystemBrowser | 通过 → 通过 | 通过 → 通过 |
| ChatMessageMenuUITests | testFailureMenuRetriesSameMessage | 通过 | 通过 |
| ChatMessageMenuUITests | testFileCardsStayOriginalAndOpenOnNormalTap | 通过 | 通过 |
| ChatMessageMenuUITests | testFileSharePresentsSystemSheet | 通过 | 通过 |
| ChatMessageMenuUITests | testLargeRTLMenuStaysWithinScreen | 通过 | 通过 |
| ChatMessageMenuUITests | testLinkCardDoesNotLoadWebContentOnLongPress | 通过 | 通过 |
| ChatMessageMenuUITests | testLongTextKeepsOriginalBubbleAtViewportEdge | 通过 | 通过 |
| ChatMessageMenuUITests | testMediaMenuFollowsCoverAndGroupDeletionIsExplicit | 通过 | 通过 |
| ChatMessageMenuUITests | testMediaMenuLandscapeRTLAndLargeText | 失败 → 通过 | 通过 |
| ChatMessageMenuUITests | testOutgoingAudioRepeatedMenuDismissalRestoresBubble | 失败 → 通过 | 通过 |
| ChatMessageMenuUITests | testOutgoingHistoryTextRepeatedMenuDismissal | 失败 → 通过 | 通过 |
| ChatMessageMenuUITests | testOutgoingLongTextRepeatedMenuDismissalRestoresBubble | 失败 → 通过 | 通过 |
| ChatMessageMenuUITests | testOutgoingTextRepeatedMenuDismissalRestoresBubble | 失败 → 通过 | 通过 |
| ChatMessageMenuUITests | testSaveCurrentLivePhotoAndGIFToPhotos | 跳过 → 失败 → 通过 | 跳过 → 失败 → 通过 |
| ChatMessageMenuUITests | testSentTextRepeatedMenuDismissalWithKeyboard | 失败 → 通过 | 通过 |
| ChatMessageMenuUITests | testTextCopyDeleteCancelAndSelection | 通过 → 通过 | 通过 → 通过 |
| ChatMessageMenuUITests | testVideoAndLivePhotoKeepOriginalCardsDuringMenu | 通过 | 通过 |
| ConversationNavigationUITests | testCreateSendSearchAndReopen | 通过 | 通过 |
| ConversationNavigationUITests | testFirstCompactAlexPresentation | 通过 | 通过 |
| ConversationNavigationUITests | testManageConversationAndConfirmDeletion | 通过 | 通过 |

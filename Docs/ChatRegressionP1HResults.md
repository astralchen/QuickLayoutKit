# ChatRegression 双入口逐项对照 · P1-H

2026-12-15，分支 `codex/chat-database-im`。返回[实施记录](ChatDatabaseAndIMImplementation.md#p1-h--双入口完整回归与切换评估)。

## 首轮

按 [P0 方法清单](ChatRegressionP0Results.md) 分组串行运行。保持每对测试使用相同的模拟器和 H1 构建，应用 `37ce61374436`，UI 测试 `9f22c9a31353`。原入口第一次宿主启动失败，未执行任何方法，以下取首次有实际方法结果的记录。每格依次为通过 / 失败 / 跳过。

| 组别 | 模拟器及系统 | 原入口 | 数据库入口 |
|---|---|---:|---:|
| 首屏和粘贴 | iPhone 14 26.5 | 2 / 1 / 0 | 3 / 0 / 0 |
| 输入和历史等 | iPhone 14 26.5 | 32 / 5 / 0 | 31 / 6 / 0 |
| 附件预览 | iPhone 14 26.5 | 36 / 1 / 0 | 36 / 1 / 0 |
| 消息菜单 | iPhone 14 26.5 | 21 / 0 / 0 | 21 / 0 / 0 |
| 保存实况和 GIF | iPhone 14 26.5 | 0 / 1 / 0 | 1 / 0 / 0 |
| 窗口和横屏面板 | iPad Pro 13-inch (M5) 27.3 | 1 / 1 / 0 | 2 / 0 / 0 |
| 合计 | 每侧 101 项 | 92 / 9 / 0 | 94 / 7 / 0 |

每个方法按 `xcresulttool` 的测试标识去重，逐项核对 XCTest 日志中的「聊天回归使用数据库入口」。原入口 0/101 出现标记，数据库入口 101/101 出现标记。同一方法内多次启动只计算一次。该标记验证测试启动参数，数据库内容另由重启和回退用例检查。

## 定向复测和设备补测

B、D 沿用 H1。其他组使用修复录音提示后的应用 `52b774a23f9a`。UI 测试 A、C、G、H 为 `17d7e84f90a7`，E 为 `30f7d9b0dba1`，F 为 `bfe09cea301c`，I 为 `6f0e5d6b7fcd`，J 为 `88b6d88ac478`，后续为 `81d55a8d0ec0`。E、F 加入定位断言，仅用于排查，失败原因见实施记录。下表每组也按方法核对标记。单列 P0 清单外的语言切换。不同设备和轮次不相加。

| 编号 | 模拟器及系统 | 范围 | 原入口 | 数据库入口 |
|---|---|---|---:|---:|
| A | iPhone 14 26.5 | 录音、选图、交错、语言、金额 | 10 / 3 / 0 | 11 / 2 / 0 |
| B | iPhone 14 26.5 | 授权稳定后保存实况和 GIF，沿用 H1 构建 | 1 / 0 / 0 | 1 / 0 / 0 |
| C | iPhone 17 Pro 26.5 | 首次选图、混发、交错、金额 | 5 / 1 / 0 | 4 / 2 / 0 |
| D | iPad Pro 13-inch (M5) 27.3 | H1 系统窗口缩放复测 | 1 / 0 / 0 | 1 / 0 / 0 |
| E | iPhone 14 26.5 | 诊断插入位置 | 0 / 2 / 0 | 0 / 2 / 0 |
| F | iPhone 14 26.5 | 诊断单键退格 | 0 / 2 / 0 | 0 / 2 / 0 |
| G | iPhone SE (3rd generation) 26.5 | 首屏和两种粘贴 | 3 / 0 / 0 | 3 / 0 / 0 |
| H | iPhone SE (3rd generation) 26.5 | 语言、金额和 RTL 大字提示 | 1 / 2 / 0 | 2 / 1 / 0 |
| I | iPhone 14 26.5 | 分步退格和混发三条回复 | 2 / 1 / 0 | 3 / 0 / 0 |
| J | iPhone SE (3rd generation) 26.5 | 滚动会话列表后复测大字提示及金额 | 1 / 1 / 0 | 1 / 1 / 0 |
| K | iPhone 14 26.5 | 录音、删除、混发与大字提示 | 4 / 0 / 0 | 4 / 0 / 0 |
| L | iPhone Duo 27.3 | 语言、金额、分页重试和取消侧滑 | 4 / 0 / 0 | 4 / 0 / 0 |
| M | iPhone 17 Pro 26.5 | 原有 iPhone 17 Pro 模拟器金额复测 | 0 / 1 / 0 | 1 / 0 / 0 |
| N | iPhone 14 26.5 | 原有 iPhone 14，先数据库后原入口，金额复测 | 0 / 1 / 0 | 0 / 1 / 0 |

按编号顺序用每个方法最后一次结果汇总，原入口 100 / 1 / 0，数据库入口 100 / 1 / 0。两边的 101 个方法均至少通过一次。最后一项失败均为 `testDetectedMoneyConversion`。该统计混合了多轮、不同设备和测试包，不能说明单一构建连续通过全部 101 项。

## 方法明细

补测列中的单个结果表示两边相同，两个结果按原入口 / 数据库入口排列。横线表示没有另外运行。首轮保留当时结果。

| 测试类 | 方法 | 原入口首轮 | 数据库首轮 | 补测 |
|---|---|---|---|---|
| AdaptiveNavigationUITests | testChatDraftAcrossSystemWindowResize | 失败 | 通过 | D 通过 |
| ChatAttachmentPreviewUITests | testBundledResourcesPreview | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testComposerLivePhotoBadgesExcludeGIFAndStillImages | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testComposerTextHeightChangesWithKeyboard | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testContinuousLeftDragFromZoomedImageDoesNotPage | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testContinuousRightDragFromZoomedImageDoesNotPage | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testDeselectingLastPhotoInPickerCollapsesDraft | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testGIFPreviewAutoplaysWithoutPressing | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testGroupNavigationCancelAndCompleteDismissal | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testImagePagingRecoversAfterZoomReset | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testKeyboardToAudioPanelTransition | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testLandscapeComposerFollowsBottomPhotoPicker | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftInitialSize | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testLargeTextDocumentClearsGlassHeader | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testLivePhotoBadgeMenuAndDraftToMessage | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testLivePhotoLandscapeRTLAndLargeText | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testLivePhotoLoopAndBouncePreview | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testLivePhotoMessageBadges | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testMediaDraftQuickLayoutAndCollapse | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testMediaDraftSelectionAnimationFromPhotoSheet | 失败 | 失败 | A 通过 |
| ChatAttachmentPreviewUITests | testMediaRowContainsStackBeforeAndAfterPreview | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testPDFAndAudioFileUseCustomPreview | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testPagingToVideoAutoplaysWithoutShowingHiddenControls | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testPhotoAndDocumentDraftReturnPreservesTextAndFocus | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testPhotoPickerSpacingFromAttachmentMenu | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testPhotoSheetPullDownPreservesDraftAndReopens | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testPhotoSheetRemainsAtItsDetent | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testQuickLookFallbackAndUnavailableFile | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testRTLAndAccessibilitySize | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testSendingKeepsPhotoSheetOpen | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testSentVideoActuallyRendersMovingFrames | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testSentVideoUninterruptedPlaybackForRecording | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testSingleImageZoomAndControls | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testSystemLivePhotoSelectionKeepsPhotoDraft | 通过 | 通过 | A 通过 |
| ChatAttachmentPreviewUITests | testSystemReducedMotionAndTransparency | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testThumbnailFilmstripGeometryScrubbingAndImmersion | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testVideoPlaysInlineAndSeeks | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testVideoScrubberMorphAndRestore | 通过 | 通过 | — |
| ChatAttachmentPreviewUITests | testZoomedImageScrollsToEdgeThenPages | 通过 | 通过 | — |
| ChatAudioCardUITests | testAudioCardInRTLAtAccessibilityTextSize | 失败 | 失败 | A 失败，C 通过 / 失败，E 失败，F 失败，I 通过，K 通过 |
| ChatAudioCardUITests | testInterleavedTextAndAttachmentsSendInEditorOrder | 通过 | 失败 | A 通过，C 通过 |
| ChatAudioCardUITests | testLinkCardAndTextSendAsSeparateMessages | 通过 | 通过 | — |
| ChatAudioCardUITests | testNativeURLPasteAndDeleteInLargeRTL | 失败 | 通过 | G 通过 |
| ChatAudioCardUITests | testNativeURLPasteAtCaretAndVisibleDeletePreservesBody | 通过 | 通过 | G 通过 |
| ChatAudioCardUITests | testPhotoSelectionConvertsPreviewToDeletableTextAttachment | 失败 | 失败 | A 通过，C 通过，E 失败，F 失败，I 通过，K 通过 |
| ChatAudioCardUITests | testPhotoSelectionWhileRecordingDiscardsRecording | 失败 | 失败 | A 通过，C 通过 |
| ChatAudioCardUITests | testPhotosAudioAndTextReceiveThreeSeparatedReplies | 失败 | 失败 | A 失败 / 通过，C 通过，I 失败 / 通过，K 通过 |
| ChatAudioCardUITests | testTypingAfterTwoLoadedLinkPreviews | 通过 | 通过 | — |
| ChatDraftUITests | testCancelledBackSwipeKeepsEditingAndManualClearPersists | 通过 | 通过 | — |
| ChatDraftUITests | testDraftSurvivesBackAndRelaunchThenSendingClearsIt | 通过 | 通过 | — |
| ChatDraftUITests | testMixedMediaDraftRestoresAfterRelaunchAndCanPreviewAndSend | 通过 | 通过 | — |
| ChatFullscreenUITests | testCancelledBackSwipePreservesDraftAndHistory | 通过 | 通过 | L 通过 |
| ChatFullscreenUITests | testDarkLargeRTLFullScreen | 通过 | 通过 | — |
| ChatFullscreenUITests | testFullScreenAfterRotation | 通过 | 通过 | — |
| ChatFullscreenUITests | testFullScreenThroughKeyboardAndBack | 通过 | 通过 | — |
| ChatFullscreenUITests | testHorizontalDraggingPreservesMessagePosition | 通过 | 通过 | — |
| ChatFullscreenUITests | testPullingDownAfterReturningToBottomMovesMessages | 通过 | 通过 | — |
| ChatKeyboardUITests | testDetectedDateMenu | 通过 | 通过 | — |
| ChatKeyboardUITests | testDetectedFlightPreview | 通过 | 通过 | — |
| ChatKeyboardUITests | testDetectedMoneyConversion | 失败 | 失败 | A 失败，C 失败，H 失败 / 通过，J 失败，L 通过，M 失败 / 通过，N 失败 |
| ChatKeyboardUITests | testDetectedPhoneMenu | 通过 | 通过 | — |
| ChatKeyboardUITests | testDetectedShipmentMenu | 通过 | 通过 | — |
| ChatKeyboardUITests | testDetectedUnitConversion | 通过 | 通过 | — |
| ChatKeyboardUITests | testDraftShowsRecordingHintAndRestoresKeyboard | 通过 | 通过 | A 通过 |
| ChatKeyboardUITests | testFormattedTextMenuAndSending | 通过 | 通过 | — |
| ChatKeyboardUITests | testHistoryPaginationArabic | 通过 | 通过 | — |
| ChatKeyboardUITests | testHistoryPaginationChineseWithRetry | 通过 | 通过 | L 通过 |
| ChatKeyboardUITests | testHistoryPaginationEnglish | 通过 | 通过 | — |
| ChatKeyboardUITests | testInitialHistoryArabic | 通过 | 通过 | — |
| ChatKeyboardUITests | testInitialHistoryChinese | 通过 | 通过 | — |
| ChatKeyboardUITests | testInitialHistoryEnglish | 通过 | 通过 | — |
| ChatKeyboardUITests | testInitialHistoryStartsAtBottomAndStaysThere | 通过 | 通过 | — |
| ChatKeyboardUITests | testKeyboardToPhotoMenu | 通过 | 通过 | — |
| ChatKeyboardUITests | testLinkAttachmentRecordingHintRestoresCardAndKeyboard | 通过 | 通过 | A 通过 |
| ChatKeyboardUITests | testMultilineRecordingHintTransitionRestoresKeyboard | 通过 | 通过 | A 通过 |
| ChatKeyboardUITests | testRecordingHintInRTLAtAccessibilityTextSize | 通过 | 通过 | A 通过，H 失败，J 通过，K 通过 |
| ChatMessageMenuUITests | testAudioBubbleLongPressDoesNotStartPlayback | 通过 | 通过 | — |
| ChatMessageMenuUITests | testBlankRowAreaDoesNotOpenMenuWithKeyboardVisible | 通过 | 通过 | — |
| ChatMessageMenuUITests | testChineseMenu | 通过 | 通过 | — |
| ChatMessageMenuUITests | testCurrentMediaCardSurvivesMenuAndNormalOpen | 通过 | 通过 | — |
| ChatMessageMenuUITests | testDetectedLinkLongPressUsesMessageMenu | 通过 | 通过 | — |
| ChatMessageMenuUITests | testDetectedLinkSingleTapOpensSystemBrowser | 通过 | 通过 | — |
| ChatMessageMenuUITests | testFailureMenuRetriesSameMessage | 通过 | 通过 | — |
| ChatMessageMenuUITests | testFileCardsStayOriginalAndOpenOnNormalTap | 通过 | 通过 | — |
| ChatMessageMenuUITests | testFileSharePresentsSystemSheet | 通过 | 通过 | — |
| ChatMessageMenuUITests | testLargeRTLMenuStaysWithinScreen | 通过 | 通过 | — |
| ChatMessageMenuUITests | testLinkCardDoesNotLoadWebContentOnLongPress | 通过 | 通过 | — |
| ChatMessageMenuUITests | testLongTextKeepsOriginalBubbleAtViewportEdge | 通过 | 通过 | — |
| ChatMessageMenuUITests | testMediaMenuFollowsCoverAndGroupDeletionIsExplicit | 通过 | 通过 | — |
| ChatMessageMenuUITests | testMediaMenuLandscapeRTLAndLargeText | 通过 | 通过 | — |
| ChatMessageMenuUITests | testOutgoingAudioRepeatedMenuDismissalRestoresBubble | 通过 | 通过 | — |
| ChatMessageMenuUITests | testOutgoingHistoryTextRepeatedMenuDismissal | 通过 | 通过 | — |
| ChatMessageMenuUITests | testOutgoingLongTextRepeatedMenuDismissalRestoresBubble | 通过 | 通过 | — |
| ChatMessageMenuUITests | testOutgoingTextRepeatedMenuDismissalRestoresBubble | 通过 | 通过 | — |
| ChatMessageMenuUITests | testSaveCurrentLivePhotoAndGIFToPhotos | 失败 | 通过 | B 通过 |
| ChatMessageMenuUITests | testSentTextRepeatedMenuDismissalWithKeyboard | 通过 | 通过 | — |
| ChatMessageMenuUITests | testTextCopyDeleteCancelAndSelection | 通过 | 通过 | — |
| ChatMessageMenuUITests | testVideoAndLivePhotoKeepOriginalCardsDuringMenu | 通过 | 通过 | — |
| ConversationNavigationUITests | testCreateSendSearchAndReopen | 通过 | 通过 | — |
| ConversationNavigationUITests | testFirstCompactAlexPresentation | 通过 | 通过 | G 通过 |
| ConversationNavigationUITests | testManageConversationAndConfirmDeletion | 通过 | 通过 | — |
| TabLocalizationUITests | testChatDraftAndFocusSurviveLanguageRoundTrip | 清单外 | 清单外 | A 通过，H 通过，L 通过 |

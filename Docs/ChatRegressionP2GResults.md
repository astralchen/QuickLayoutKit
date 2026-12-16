# P2-G 聊天 UI 逐项回归

共 101 项。首轮通过 99 项，按每项最后一次执行通过 101 项。仅计入具备数据库入口标记的通过结果，未执行项保留在原清单中。组号按汇总参数排列。

本表仅统计传入的主清单结果。跨设备补测、金额换算差异和各组构建版本见[实施记录](ChatDatabaseAndIMImplementation.md#p2-g--完整聊天功能与交互回归)。

| 组号 | 结果组 | 模拟器 | 系统 |
|---:|---|---|---|
| 1 | phone/smoke | iPhone 14 | 26.5 |
| 2 | phone/chat | iPhone 14 | 26.5 |
| 3 | phone/preview | iPhone 14 | 26.5 |
| 4 | phone/menu | iPhone 14 | 26.5 |
| 5 | library/save | iPhone 17 Pro | 26.5 |
| 6 | tablet/pad | iPad Pro 13-inch (M5) | 27.3 |
| 7 | resizeOne/extra | iPad Pro 13-inch (M5) | 27.3 |
| 8 | tabletFinal/pad | iPad Pro 13-inch (M5) | 27.3 |
| 9 | postPad/pad | iPad Pro 13-inch (M5) | 27.3 |
| 10 | retry14/extra | iPhone 14 | 26.5 |
| 11 | datedBefore/extra | iPhone 14 | 26.5 |
| 12 | datedAfter/extra | iPhone 14 | 26.5 |
| 13 | solo14/extra | iPhone 14 | 26.5 |
| 14 | related14/extra | iPhone 14 | 26.5 |
| 15 | finish14/extra | iPhone 14 | 26.5 |
| 16 | session14/extra | iPhone 14 | 26.5 |

| 测试类 | 方法 | 执行组及结果 |
|---|---|---|
| AdaptiveNavigationUITests | testChatDraftAcrossSystemWindowResize | 6 失败 → 7 通过 → 8 通过 → 9 通过 |
| ChatAttachmentPreviewUITests | testBundledResourcesPreview | 3 通过 |
| ChatAttachmentPreviewUITests | testComposerLivePhotoBadgesExcludeGIFAndStillImages | 3 通过 |
| ChatAttachmentPreviewUITests | testComposerTextHeightChangesWithKeyboard | 3 通过 → 10 通过 |
| ChatAttachmentPreviewUITests | testContinuousLeftDragFromZoomedImageDoesNotPage | 3 通过 |
| ChatAttachmentPreviewUITests | testContinuousRightDragFromZoomedImageDoesNotPage | 3 通过 |
| ChatAttachmentPreviewUITests | testDeselectingLastPhotoInPickerCollapsesDraft | 3 通过 |
| ChatAttachmentPreviewUITests | testGIFPreviewAutoplaysWithoutPressing | 3 通过 |
| ChatAttachmentPreviewUITests | testGroupNavigationCancelAndCompleteDismissal | 3 通过 |
| ChatAttachmentPreviewUITests | testImagePagingRecoversAfterZoomReset | 3 通过 |
| ChatAttachmentPreviewUITests | testKeyboardToAudioPanelTransition | 3 通过 |
| ChatAttachmentPreviewUITests | testLandscapeComposerFollowsBottomPhotoPicker | 6 通过 → 8 通过 → 9 通过 |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftInitialSize | 3 失败 → 10 失败 → 11 通过 → 12 通过 |
| ChatAttachmentPreviewUITests | testLargeTextDocumentClearsGlassHeader | 3 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoBadgeMenuAndDraftToMessage | 3 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLandscapeRTLAndLargeText | 3 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLoopAndBouncePreview | 3 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoMessageBadges | 3 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftQuickLayoutAndCollapse | 3 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftSelectionAnimationFromPhotoSheet | 3 通过 |
| ChatAttachmentPreviewUITests | testMediaRowContainsStackBeforeAndAfterPreview | 3 通过 |
| ChatAttachmentPreviewUITests | testPDFAndAudioFileUseCustomPreview | 3 通过 |
| ChatAttachmentPreviewUITests | testPagingToVideoAutoplaysWithoutShowingHiddenControls | 3 通过 |
| ChatAttachmentPreviewUITests | testPhotoAndDocumentDraftReturnPreservesTextAndFocus | 3 通过 |
| ChatAttachmentPreviewUITests | testPhotoPickerSpacingFromAttachmentMenu | 3 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetPullDownPreservesDraftAndReopens | 3 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetRemainsAtItsDetent | 3 通过 |
| ChatAttachmentPreviewUITests | testQuickLookFallbackAndUnavailableFile | 3 通过 |
| ChatAttachmentPreviewUITests | testRTLAndAccessibilitySize | 3 通过 |
| ChatAttachmentPreviewUITests | testSendingKeepsPhotoSheetOpen | 3 通过 |
| ChatAttachmentPreviewUITests | testSentVideoActuallyRendersMovingFrames | 3 通过 |
| ChatAttachmentPreviewUITests | testSentVideoUninterruptedPlaybackForRecording | 3 通过 |
| ChatAttachmentPreviewUITests | testSingleImageZoomAndControls | 3 通过 |
| ChatAttachmentPreviewUITests | testSystemLivePhotoSelectionKeepsPhotoDraft | 3 通过 |
| ChatAttachmentPreviewUITests | testSystemReducedMotionAndTransparency | 3 通过 |
| ChatAttachmentPreviewUITests | testThumbnailFilmstripGeometryScrubbingAndImmersion | 3 通过 |
| ChatAttachmentPreviewUITests | testVideoPlaysInlineAndSeeks | 3 通过 |
| ChatAttachmentPreviewUITests | testVideoScrubberMorphAndRestore | 3 通过 |
| ChatAttachmentPreviewUITests | testZoomedImageScrollsToEdgeThenPages | 3 通过 |
| ChatAudioCardUITests | testAudioCardInRTLAtAccessibilityTextSize | 2 通过 |
| ChatAudioCardUITests | testInterleavedTextAndAttachmentsSendInEditorOrder | 2 通过 |
| ChatAudioCardUITests | testLinkCardAndTextSendAsSeparateMessages | 2 通过 |
| ChatAudioCardUITests | testNativeURLPasteAndDeleteInLargeRTL | 1 通过 |
| ChatAudioCardUITests | testNativeURLPasteAtCaretAndVisibleDeletePreservesBody | 1 通过 |
| ChatAudioCardUITests | testPhotoSelectionConvertsPreviewToDeletableTextAttachment | 2 通过 |
| ChatAudioCardUITests | testPhotoSelectionWhileRecordingDiscardsRecording | 2 通过 |
| ChatAudioCardUITests | testPhotosAudioAndTextReceiveThreeSeparatedReplies | 2 通过 |
| ChatAudioCardUITests | testTypingAfterTwoLoadedLinkPreviews | 2 通过 |
| ChatDraftUITests | testCancelledBackSwipeKeepsEditingAndManualClearPersists | 2 通过 |
| ChatDraftUITests | testDraftSurvivesBackAndRelaunchThenSendingClearsIt | 2 通过 |
| ChatDraftUITests | testMixedMediaDraftRestoresAfterRelaunchAndCanPreviewAndSend | 2 通过 |
| ChatFullscreenUITests | testCancelledBackSwipePreservesDraftAndHistory | 2 通过 |
| ChatFullscreenUITests | testDarkLargeRTLFullScreen | 2 通过 |
| ChatFullscreenUITests | testFullScreenAfterRotation | 2 通过 |
| ChatFullscreenUITests | testFullScreenThroughKeyboardAndBack | 2 通过 |
| ChatFullscreenUITests | testHorizontalDraggingPreservesMessagePosition | 2 通过 |
| ChatFullscreenUITests | testPullingDownAfterReturningToBottomMovesMessages | 2 通过 |
| ChatKeyboardUITests | testDetectedDateMenu | 2 通过 → 14 通过 → 16 通过 |
| ChatKeyboardUITests | testDetectedFlightPreview | 2 通过 → 14 通过 → 16 通过 |
| ChatKeyboardUITests | testDetectedMoneyConversion | 2 通过 → 10 通过 → 13 失败 → 14 通过 → 15 通过 → 16 通过 |
| ChatKeyboardUITests | testDetectedPhoneMenu | 2 通过 → 14 失败 → 16 通过 |
| ChatKeyboardUITests | testDetectedShipmentMenu | 2 通过 → 14 通过 → 16 通过 |
| ChatKeyboardUITests | testDetectedUnitConversion | 2 通过 → 14 通过 → 16 通过 |
| ChatKeyboardUITests | testDraftShowsRecordingHintAndRestoresKeyboard | 2 通过 |
| ChatKeyboardUITests | testFormattedTextMenuAndSending | 2 通过 → 14 通过 → 16 通过 |
| ChatKeyboardUITests | testHistoryPaginationArabic | 2 通过 |
| ChatKeyboardUITests | testHistoryPaginationChineseWithRetry | 2 通过 |
| ChatKeyboardUITests | testHistoryPaginationEnglish | 2 通过 |
| ChatKeyboardUITests | testInitialHistoryArabic | 2 通过 |
| ChatKeyboardUITests | testInitialHistoryChinese | 2 通过 |
| ChatKeyboardUITests | testInitialHistoryEnglish | 2 通过 |
| ChatKeyboardUITests | testInitialHistoryStartsAtBottomAndStaysThere | 2 通过 |
| ChatKeyboardUITests | testKeyboardToPhotoMenu | 2 通过 |
| ChatKeyboardUITests | testLinkAttachmentRecordingHintRestoresCardAndKeyboard | 2 通过 |
| ChatKeyboardUITests | testMultilineRecordingHintTransitionRestoresKeyboard | 2 通过 |
| ChatKeyboardUITests | testRecordingHintInRTLAtAccessibilityTextSize | 2 通过 |
| ChatMessageMenuUITests | testAudioBubbleLongPressDoesNotStartPlayback | 4 通过 |
| ChatMessageMenuUITests | testBlankRowAreaDoesNotOpenMenuWithKeyboardVisible | 4 通过 |
| ChatMessageMenuUITests | testChineseMenu | 4 通过 |
| ChatMessageMenuUITests | testCurrentMediaCardSurvivesMenuAndNormalOpen | 4 通过 |
| ChatMessageMenuUITests | testDetectedLinkLongPressUsesMessageMenu | 4 通过 → 14 通过 → 16 通过 |
| ChatMessageMenuUITests | testDetectedLinkSingleTapOpensSystemBrowser | 4 通过 → 14 通过 → 16 通过 |
| ChatMessageMenuUITests | testFailureMenuRetriesSameMessage | 4 通过 |
| ChatMessageMenuUITests | testFileCardsStayOriginalAndOpenOnNormalTap | 4 通过 |
| ChatMessageMenuUITests | testFileSharePresentsSystemSheet | 4 通过 |
| ChatMessageMenuUITests | testLargeRTLMenuStaysWithinScreen | 4 通过 → 14 通过 → 16 通过 |
| ChatMessageMenuUITests | testLinkCardDoesNotLoadWebContentOnLongPress | 4 通过 |
| ChatMessageMenuUITests | testLongTextKeepsOriginalBubbleAtViewportEdge | 4 通过 |
| ChatMessageMenuUITests | testMediaMenuFollowsCoverAndGroupDeletionIsExplicit | 4 通过 |
| ChatMessageMenuUITests | testMediaMenuLandscapeRTLAndLargeText | 4 通过 |
| ChatMessageMenuUITests | testOutgoingAudioRepeatedMenuDismissalRestoresBubble | 4 通过 |
| ChatMessageMenuUITests | testOutgoingHistoryTextRepeatedMenuDismissal | 4 通过 |
| ChatMessageMenuUITests | testOutgoingLongTextRepeatedMenuDismissalRestoresBubble | 4 通过 |
| ChatMessageMenuUITests | testOutgoingTextRepeatedMenuDismissalRestoresBubble | 4 通过 |
| ChatMessageMenuUITests | testSaveCurrentLivePhotoAndGIFToPhotos | 5 通过 |
| ChatMessageMenuUITests | testSentTextRepeatedMenuDismissalWithKeyboard | 4 通过 |
| ChatMessageMenuUITests | testTextCopyDeleteCancelAndSelection | 4 通过 → 14 通过 → 16 通过 |
| ChatMessageMenuUITests | testVideoAndLivePhotoKeepOriginalCardsDuringMenu | 4 通过 |
| ConversationNavigationUITests | testCreateSendSearchAndReopen | 2 通过 |
| ConversationNavigationUITests | testFirstCompactAlexPresentation | 1 通过 |
| ConversationNavigationUITests | testManageConversationAndConfirmDeletion | 2 通过 |

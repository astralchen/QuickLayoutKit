# P2-H17 聊天 UI 逐项回归

共 102 项。首轮通过 101 项，按每项最后一次执行通过 102 项。仅计入具备数据库入口标记的通过结果，未执行项保留在原清单中。组号按汇总参数排列。

本表仅统计传入的主清单结果。跨设备补测、金额换算差异和各组构建版本见[实施记录](ChatDatabaseAndIMImplementation.md#h17--同步主分支)。

| 组号 | 结果组 | 模拟器 | 系统 |
|---:|---|---|---|
| 1 | ePhone/smoke | iPhone 14 | 26.5 |
| 2 | ePhone/chat | iPhone 14 | 26.5 |
| 3 | ePhone/menu | iPhone 14 | 26.5 |
| 4 | eMedia/preview | iPhone 14 | 26.5 |
| 5 | eMedia/save | iPhone 14 | 26.5 |
| 6 | ePad/pad | iPad Pro 13-inch (M5) | 27.3 |
| 7 | eRTL1/extra | iPhone 14 | 26.5 |
| 8 | eRTL2/extra | iPhone 14 | 26.5 |
| 9 | eRTL3/extra | iPhone 14 | 26.5 |

| 测试类 | 方法 | 执行组及结果 |
|---|---|---|
| AdaptiveNavigationUITests | testChatDraftAcrossSystemWindowResize | 6 通过 |
| ChatAttachmentPreviewUITests | testBundledResourcesPreview | 4 通过 |
| ChatAttachmentPreviewUITests | testComposerLivePhotoBadgesExcludeGIFAndStillImages | 4 通过 |
| ChatAttachmentPreviewUITests | testComposerTextHeightChangesWithKeyboard | 4 通过 |
| ChatAttachmentPreviewUITests | testContinuousLeftDragFromZoomedImageDoesNotPage | 4 通过 |
| ChatAttachmentPreviewUITests | testContinuousRightDragFromZoomedImageDoesNotPage | 4 通过 |
| ChatAttachmentPreviewUITests | testDeselectingLastPhotoInPickerCollapsesDraft | 4 通过 |
| ChatAttachmentPreviewUITests | testGIFPreviewAutoplaysWithoutPressing | 4 通过 |
| ChatAttachmentPreviewUITests | testGroupNavigationCancelAndCompleteDismissal | 4 通过 |
| ChatAttachmentPreviewUITests | testImagePagingRecoversAfterZoomReset | 4 通过 |
| ChatAttachmentPreviewUITests | testKeyboardToAudioPanelTransition | 4 通过 |
| ChatAttachmentPreviewUITests | testLandscapeComposerFollowsBottomPhotoPicker | 6 通过 |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftInitialSize | 4 通过 |
| ChatAttachmentPreviewUITests | testLargeTextDocumentClearsGlassHeader | 4 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoBadgeMenuAndDraftToMessage | 4 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLandscapeRTLAndLargeText | 4 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLoopAndBouncePreview | 4 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoMessageBadges | 4 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftQuickLayoutAndCollapse | 4 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftSelectionAnimationFromPhotoSheet | 4 通过 |
| ChatAttachmentPreviewUITests | testMediaRowContainsStackBeforeAndAfterPreview | 4 通过 |
| ChatAttachmentPreviewUITests | testPDFAndAudioFileUseCustomPreview | 4 通过 |
| ChatAttachmentPreviewUITests | testPagingToVideoAutoplaysWithoutShowingHiddenControls | 4 通过 |
| ChatAttachmentPreviewUITests | testPhotoAndDocumentDraftReturnPreservesTextAndFocus | 4 通过 |
| ChatAttachmentPreviewUITests | testPhotoPickerSpacingFromAttachmentMenu | 4 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetPullDownPreservesDraftAndReopens | 4 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetRemainsAtItsDetent | 4 通过 |
| ChatAttachmentPreviewUITests | testQuickLookFallbackAndUnavailableFile | 4 通过 |
| ChatAttachmentPreviewUITests | testRTLAndAccessibilitySize | 4 通过 |
| ChatAttachmentPreviewUITests | testSendingKeepsPhotoSheetOpen | 4 通过 |
| ChatAttachmentPreviewUITests | testSentVideoActuallyRendersMovingFrames | 4 通过 |
| ChatAttachmentPreviewUITests | testSentVideoUninterruptedPlaybackForRecording | 4 通过 |
| ChatAttachmentPreviewUITests | testSingleImageZoomAndControls | 4 通过 |
| ChatAttachmentPreviewUITests | testSystemLivePhotoSelectionKeepsPhotoDraft | 4 通过 |
| ChatAttachmentPreviewUITests | testSystemReducedMotionAndTransparency | 4 通过 |
| ChatAttachmentPreviewUITests | testThumbnailFilmstripGeometryScrubbingAndImmersion | 4 通过 |
| ChatAttachmentPreviewUITests | testVideoPlaysInlineAndSeeks | 4 通过 |
| ChatAttachmentPreviewUITests | testVideoScrubberMorphAndRestore | 4 通过 |
| ChatAttachmentPreviewUITests | testZoomedImageScrollsToEdgeThenPages | 4 通过 |
| ChatAudioCardUITests | testAudioCardInRTLAtAccessibilityTextSize | 2 失败 → 7 通过 → 8 通过 → 9 通过 |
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
| ChatKeyboardUITests | testDetectedDateMenu | 2 通过 |
| ChatKeyboardUITests | testDetectedFlightPreview | 2 通过 |
| ChatKeyboardUITests | testDetectedMoneyConversion | 2 通过 |
| ChatKeyboardUITests | testDetectedPhoneMenu | 2 通过 |
| ChatKeyboardUITests | testDetectedShipmentMenu | 2 通过 |
| ChatKeyboardUITests | testDetectedUnitConversion | 2 通过 |
| ChatKeyboardUITests | testDraftShowsRecordingHintAndRestoresKeyboard | 2 通过 |
| ChatKeyboardUITests | testFormattedTextMenuAndSending | 2 通过 |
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
| ChatMessageMenuUITests | testAudioBubbleLongPressDoesNotStartPlayback | 3 通过 |
| ChatMessageMenuUITests | testBlankRowAreaDoesNotOpenMenuWithKeyboardVisible | 3 通过 |
| ChatMessageMenuUITests | testChineseMenu | 3 通过 |
| ChatMessageMenuUITests | testCurrentMediaCardSurvivesMenuAndNormalOpen | 3 通过 |
| ChatMessageMenuUITests | testDetectedLinkLongPressUsesMessageMenu | 3 通过 |
| ChatMessageMenuUITests | testDetectedLinkSingleTapOpensSystemBrowser | 3 通过 |
| ChatMessageMenuUITests | testFailureMenuRetriesSameMessage | 3 通过 |
| ChatMessageMenuUITests | testFileCardsStayOriginalAndOpenOnNormalTap | 3 通过 |
| ChatMessageMenuUITests | testFileSharePresentsSystemSheet | 3 通过 |
| ChatMessageMenuUITests | testLargeRTLMenuStaysWithinScreen | 3 通过 |
| ChatMessageMenuUITests | testLinkCardDoesNotLoadWebContentOnLongPress | 3 通过 |
| ChatMessageMenuUITests | testLongTextKeepsOriginalBubbleAtViewportEdge | 3 通过 |
| ChatMessageMenuUITests | testMediaMenuFollowsCoverAndGroupDeletionIsExplicit | 3 通过 |
| ChatMessageMenuUITests | testMediaMenuLandscapeRTLAndLargeText | 3 通过 |
| ChatMessageMenuUITests | testOutgoingAudioRepeatedMenuDismissalRestoresBubble | 3 通过 |
| ChatMessageMenuUITests | testOutgoingHistoryTextRepeatedMenuDismissal | 3 通过 |
| ChatMessageMenuUITests | testOutgoingLongTextRepeatedMenuDismissalRestoresBubble | 3 通过 |
| ChatMessageMenuUITests | testOutgoingTextRepeatedMenuDismissalRestoresBubble | 3 通过 |
| ChatMessageMenuUITests | testSaveCurrentLivePhotoAndGIFToPhotos | 5 通过 |
| ChatMessageMenuUITests | testSentTextRepeatedMenuDismissalWithKeyboard | 3 通过 |
| ChatMessageMenuUITests | testTextCopyDeleteCancelAndSelection | 3 通过 |
| ChatMessageMenuUITests | testVideoAndLivePhotoKeepOriginalCardsDuringMenu | 3 通过 |
| ConversationNavigationUITests | testCreateSendSearchAndReopen | 2 通过 |
| ConversationNavigationUITests | testFirstCompactAlexPresentation | 1 通过 |
| ConversationNavigationUITests | testManageConversationAndConfirmDeletion | 2 通过 |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftFromSystemPicker | 4 通过 |

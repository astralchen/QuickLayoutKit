# P3-O 聊天 UI 逐项回归

共 102 项。首轮通过 98 项，按每项最后一次执行通过 102 项。仅计入具备数据库入口标记的通过结果，未执行项保留在原清单中。组号按汇总参数排列。

本表仅统计传入的主清单结果。跨设备补测、金额换算差异和各组构建版本见[实施记录](ChatDatabaseAndIMImplementation.md#p3-o5--完整回归与-release-构建)。

| 组号 | 结果组 | 模拟器 | 系统 |
|---:|---|---|---|
| 1 | Bsmoke/extra | iPhone 14 | 26.5 |
| 2 | Bchat1/extra | iPhone 14 | 26.5 |
| 3 | Bchat2/extra | iPhone 14 | 26.5 |
| 4 | Bchat3/extra | iPhone 14 | 26.5 |
| 5 | Bchat4/extra | iPhone 14 | 26.5 |
| 6 | Bchat5/extra | iPhone 14 | 26.5 |
| 7 | Bchat6/extra | iPhone 14 | 26.5 |
| 8 | Bmenu1/extra | iPhone 14 | 26.5 |
| 9 | Bmenu2/extra | iPhone 14 | 26.5 |
| 10 | Bmenu3/extra | iPhone 14 | 26.5 |
| 11 | Bpad/extra | iPad Pro 13-inch (M5) | 27.3 |
| 12 | Bsave/extra | iPhone 14 | 26.5 |
| 13 | Bpreview1/extra | iPhone 14 | 26.5 |
| 14 | Bpreview2/extra | iPhone 14 | 26.5 |
| 15 | Bpreview3/extra | iPhone 14 | 26.5 |
| 16 | Bpreview4/extra | iPhone 14 | 26.5 |
| 17 | Bpreview5/extra | iPhone 14 | 26.5 |
| 18 | Bpreview6/extra | iPhone 14 | 26.5 |
| 19 | retrySave/extra | iPhone 14 | 26.5 |
| 20 | retryPad/extra | iPad Pro 13-inch (M5) | 27.3 |
| 21 | retryPhone/extra | iPhone 14 | 26.5 |
| 22 | retryRTL/extra | iPhone 14 | 26.5 |

| 测试类 | 方法 | 执行组及结果 |
|---|---|---|
| AdaptiveNavigationUITests | testChatDraftAcrossSystemWindowResize | 11 通过 |
| ChatAttachmentPreviewUITests | testBundledResourcesPreview | 13 通过 |
| ChatAttachmentPreviewUITests | testComposerLivePhotoBadgesExcludeGIFAndStillImages | 13 通过 |
| ChatAttachmentPreviewUITests | testComposerTextHeightChangesWithKeyboard | 13 通过 |
| ChatAttachmentPreviewUITests | testContinuousLeftDragFromZoomedImageDoesNotPage | 13 通过 |
| ChatAttachmentPreviewUITests | testContinuousRightDragFromZoomedImageDoesNotPage | 13 通过 |
| ChatAttachmentPreviewUITests | testDeselectingLastPhotoInPickerCollapsesDraft | 13 通过 |
| ChatAttachmentPreviewUITests | testGIFPreviewAutoplaysWithoutPressing | 13 通过 |
| ChatAttachmentPreviewUITests | testGroupNavigationCancelAndCompleteDismissal | 14 通过 |
| ChatAttachmentPreviewUITests | testImagePagingRecoversAfterZoomReset | 14 通过 |
| ChatAttachmentPreviewUITests | testKeyboardToAudioPanelTransition | 14 通过 |
| ChatAttachmentPreviewUITests | testLandscapeComposerFollowsBottomPhotoPicker | 11 失败 → 20 通过 |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftInitialSize | 14 通过 |
| ChatAttachmentPreviewUITests | testLargeTextDocumentClearsGlassHeader | 14 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoBadgeMenuAndDraftToMessage | 14 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLandscapeRTLAndLargeText | 14 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLoopAndBouncePreview | 15 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoMessageBadges | 15 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftQuickLayoutAndCollapse | 15 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftSelectionAnimationFromPhotoSheet | 15 通过 |
| ChatAttachmentPreviewUITests | testMediaRowContainsStackBeforeAndAfterPreview | 15 通过 |
| ChatAttachmentPreviewUITests | testPDFAndAudioFileUseCustomPreview | 15 通过 |
| ChatAttachmentPreviewUITests | testPagingToVideoAutoplaysWithoutShowingHiddenControls | 15 通过 |
| ChatAttachmentPreviewUITests | testPhotoAndDocumentDraftReturnPreservesTextAndFocus | 16 通过 |
| ChatAttachmentPreviewUITests | testPhotoPickerSpacingFromAttachmentMenu | 16 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetPullDownPreservesDraftAndReopens | 16 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetRemainsAtItsDetent | 16 通过 |
| ChatAttachmentPreviewUITests | testQuickLookFallbackAndUnavailableFile | 16 通过 |
| ChatAttachmentPreviewUITests | testRTLAndAccessibilitySize | 16 通过 |
| ChatAttachmentPreviewUITests | testSendingKeepsPhotoSheetOpen | 16 通过 |
| ChatAttachmentPreviewUITests | testSentVideoActuallyRendersMovingFrames | 17 通过 |
| ChatAttachmentPreviewUITests | testSentVideoUninterruptedPlaybackForRecording | 17 通过 |
| ChatAttachmentPreviewUITests | testSingleImageZoomAndControls | 17 通过 |
| ChatAttachmentPreviewUITests | testSystemLivePhotoSelectionKeepsPhotoDraft | 17 通过 |
| ChatAttachmentPreviewUITests | testSystemReducedMotionAndTransparency | 17 通过 |
| ChatAttachmentPreviewUITests | testThumbnailFilmstripGeometryScrubbingAndImmersion | 17 通过 |
| ChatAttachmentPreviewUITests | testVideoPlaysInlineAndSeeks | 17 通过 |
| ChatAttachmentPreviewUITests | testVideoScrubberMorphAndRestore | 18 通过 |
| ChatAttachmentPreviewUITests | testZoomedImageScrollsToEdgeThenPages | 18 通过 |
| ChatAudioCardUITests | testAudioCardInRTLAtAccessibilityTextSize | 2 通过 |
| ChatAudioCardUITests | testInterleavedTextAndAttachmentsSendInEditorOrder | 2 通过 |
| ChatAudioCardUITests | testLinkCardAndTextSendAsSeparateMessages | 2 通过 |
| ChatAudioCardUITests | testNativeURLPasteAndDeleteInLargeRTL | 1 失败 → 21 失败 → 22 通过 |
| ChatAudioCardUITests | testNativeURLPasteAtCaretAndVisibleDeletePreservesBody | 1 通过 |
| ChatAudioCardUITests | testPhotoSelectionConvertsPreviewToDeletableTextAttachment | 2 通过 |
| ChatAudioCardUITests | testPhotoSelectionWhileRecordingDiscardsRecording | 2 通过 |
| ChatAudioCardUITests | testPhotosAudioAndTextReceiveThreeSeparatedReplies | 2 通过 |
| ChatAudioCardUITests | testTypingAfterTwoLoadedLinkPreviews | 2 失败 → 21 通过 |
| ChatDraftUITests | testCancelledBackSwipeKeepsEditingAndManualClearPersists | 3 通过 |
| ChatDraftUITests | testDraftSurvivesBackAndRelaunchThenSendingClearsIt | 3 通过 |
| ChatDraftUITests | testMixedMediaDraftRestoresAfterRelaunchAndCanPreviewAndSend | 3 通过 |
| ChatFullscreenUITests | testCancelledBackSwipePreservesDraftAndHistory | 3 通过 |
| ChatFullscreenUITests | testDarkLargeRTLFullScreen | 3 通过 |
| ChatFullscreenUITests | testFullScreenAfterRotation | 3 通过 |
| ChatFullscreenUITests | testFullScreenThroughKeyboardAndBack | 3 通过 |
| ChatFullscreenUITests | testHorizontalDraggingPreservesMessagePosition | 4 通过 |
| ChatFullscreenUITests | testPullingDownAfterReturningToBottomMovesMessages | 4 通过 |
| ChatKeyboardUITests | testDetectedDateMenu | 4 通过 |
| ChatKeyboardUITests | testDetectedFlightPreview | 4 通过 |
| ChatKeyboardUITests | testDetectedMoneyConversion | 4 通过 |
| ChatKeyboardUITests | testDetectedPhoneMenu | 4 通过 |
| ChatKeyboardUITests | testDetectedShipmentMenu | 4 通过 |
| ChatKeyboardUITests | testDetectedUnitConversion | 5 通过 |
| ChatKeyboardUITests | testDraftShowsRecordingHintAndRestoresKeyboard | 5 通过 |
| ChatKeyboardUITests | testFormattedTextMenuAndSending | 5 通过 |
| ChatKeyboardUITests | testHistoryPaginationArabic | 5 通过 |
| ChatKeyboardUITests | testHistoryPaginationChineseWithRetry | 5 通过 |
| ChatKeyboardUITests | testHistoryPaginationEnglish | 5 通过 |
| ChatKeyboardUITests | testInitialHistoryArabic | 5 通过 |
| ChatKeyboardUITests | testInitialHistoryChinese | 6 通过 |
| ChatKeyboardUITests | testInitialHistoryEnglish | 6 通过 |
| ChatKeyboardUITests | testInitialHistoryStartsAtBottomAndStaysThere | 6 通过 |
| ChatKeyboardUITests | testKeyboardToPhotoMenu | 6 通过 |
| ChatKeyboardUITests | testLinkAttachmentRecordingHintRestoresCardAndKeyboard | 6 通过 |
| ChatKeyboardUITests | testMultilineRecordingHintTransitionRestoresKeyboard | 6 通过 |
| ChatKeyboardUITests | testRecordingHintInRTLAtAccessibilityTextSize | 6 通过 |
| ChatMessageMenuUITests | testAudioBubbleLongPressDoesNotStartPlayback | 8 通过 |
| ChatMessageMenuUITests | testBlankRowAreaDoesNotOpenMenuWithKeyboardVisible | 8 通过 |
| ChatMessageMenuUITests | testChineseMenu | 8 通过 |
| ChatMessageMenuUITests | testCurrentMediaCardSurvivesMenuAndNormalOpen | 8 通过 |
| ChatMessageMenuUITests | testDetectedLinkLongPressUsesMessageMenu | 8 通过 |
| ChatMessageMenuUITests | testDetectedLinkSingleTapOpensSystemBrowser | 8 通过 |
| ChatMessageMenuUITests | testFailureMenuRetriesSameMessage | 8 通过 |
| ChatMessageMenuUITests | testFileCardsStayOriginalAndOpenOnNormalTap | 9 通过 |
| ChatMessageMenuUITests | testFileSharePresentsSystemSheet | 9 通过 |
| ChatMessageMenuUITests | testLargeRTLMenuStaysWithinScreen | 9 通过 |
| ChatMessageMenuUITests | testLinkCardDoesNotLoadWebContentOnLongPress | 9 通过 |
| ChatMessageMenuUITests | testLongTextKeepsOriginalBubbleAtViewportEdge | 9 通过 |
| ChatMessageMenuUITests | testMediaMenuFollowsCoverAndGroupDeletionIsExplicit | 9 通过 |
| ChatMessageMenuUITests | testMediaMenuLandscapeRTLAndLargeText | 9 通过 |
| ChatMessageMenuUITests | testOutgoingAudioRepeatedMenuDismissalRestoresBubble | 10 通过 |
| ChatMessageMenuUITests | testOutgoingHistoryTextRepeatedMenuDismissal | 10 通过 |
| ChatMessageMenuUITests | testOutgoingLongTextRepeatedMenuDismissalRestoresBubble | 10 通过 |
| ChatMessageMenuUITests | testOutgoingTextRepeatedMenuDismissalRestoresBubble | 10 通过 |
| ChatMessageMenuUITests | testSaveCurrentLivePhotoAndGIFToPhotos | 12 失败 → 19 通过 |
| ChatMessageMenuUITests | testSentTextRepeatedMenuDismissalWithKeyboard | 10 通过 |
| ChatMessageMenuUITests | testTextCopyDeleteCancelAndSelection | 10 通过 |
| ChatMessageMenuUITests | testVideoAndLivePhotoKeepOriginalCardsDuringMenu | 10 通过 |
| ConversationNavigationUITests | testCreateSendSearchAndReopen | 7 通过 |
| ConversationNavigationUITests | testFirstCompactAlexPresentation | 1 通过 |
| ConversationNavigationUITests | testManageConversationAndConfirmDeletion | 7 通过 |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftFromSystemPicker | 18 通过 |

# P3-H 聊天 UI 逐项回归

共 102 项。首轮通过 98 项，按每项最后一次执行通过 102 项。仅计入具备数据库入口标记的通过结果，未执行项保留在原清单中。组号按汇总参数排列。

本表仅统计传入的主清单结果。跨设备补测、金额换算差异和各组构建版本见[实施记录](ChatDatabaseAndIMImplementation.md#p3-h4--完整手机与平板交互回归)。

| 组号 | 结果组 | 模拟器 | 系统 |
|---:|---|---|---|
| 1 | h4phone/smoke | iPhone 14 | 26.5 |
| 2 | retryPhoto/extra | iPhone 14 | 26.5 |
| 3 | Bchat1/extra | iPhone 14 | 26.5 |
| 4 | Bchat2/extra | iPhone 14 | 26.5 |
| 5 | Bchat3/extra | iPhone 14 | 26.5 |
| 6 | Bchat4/extra | iPhone 14 | 26.5 |
| 7 | Bchat5/extra | iPhone 14 | 26.5 |
| 8 | Bchat6/extra | iPhone 14 | 26.5 |
| 9 | Bchat7/extra | iPhone 14 | 26.5 |
| 10 | BmenuA1/extra | iPhone 14 | 26.5 |
| 11 | Bpreview1/extra | iPhone 14 | 26.5 |
| 12 | Bpreview2/extra | iPhone 14 | 26.5 |
| 13 | Bpreview3/extra | iPhone 14 | 26.5 |
| 14 | Bpreview4/extra | iPhone 14 | 26.5 |
| 15 | Bpreview5/extra | iPhone 14 | 26.5 |
| 16 | Bpreview6/extra | iPhone 14 | 26.5 |
| 17 | Bpreview7/extra | iPhone 14 | 26.5 |
| 18 | Bsave/extra | iPhone 14 | 26.5 |
| 19 | BmenuB1/extra | iPhone 14 | 26.5 |
| 20 | BmenuB2/extra | iPhone 14 | 26.5 |
| 21 | BmenuB3/extra | iPhone 14 | 26.5 |
| 22 | Bpad/extra | iPad Pro 13-inch (M5) | 27.3 |
| 23 | retryPhone/extra | iPhone 14 | 26.5 |
| 24 | retryLate1/extra | iPhone 14 | 26.5 |

| 测试类 | 方法 | 执行组及结果 |
|---|---|---|
| AdaptiveNavigationUITests | testChatDraftAcrossSystemWindowResize | 22 通过 |
| ChatAttachmentPreviewUITests | testBundledResourcesPreview | 13 通过 |
| ChatAttachmentPreviewUITests | testComposerLivePhotoBadgesExcludeGIFAndStillImages | 13 通过 |
| ChatAttachmentPreviewUITests | testComposerTextHeightChangesWithKeyboard | 13 通过 |
| ChatAttachmentPreviewUITests | testContinuousLeftDragFromZoomedImageDoesNotPage | 13 通过 |
| ChatAttachmentPreviewUITests | testContinuousRightDragFromZoomedImageDoesNotPage | 13 通过 |
| ChatAttachmentPreviewUITests | testDeselectingLastPhotoInPickerCollapsesDraft | 2 通过 |
| ChatAttachmentPreviewUITests | testGIFPreviewAutoplaysWithoutPressing | 13 通过 |
| ChatAttachmentPreviewUITests | testGroupNavigationCancelAndCompleteDismissal | 14 通过 |
| ChatAttachmentPreviewUITests | testImagePagingRecoversAfterZoomReset | 14 通过 |
| ChatAttachmentPreviewUITests | testKeyboardToAudioPanelTransition | 14 通过 |
| ChatAttachmentPreviewUITests | testLandscapeComposerFollowsBottomPhotoPicker | 22 通过 |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftInitialSize | 14 通过 |
| ChatAttachmentPreviewUITests | testLargeTextDocumentClearsGlassHeader | 14 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoBadgeMenuAndDraftToMessage | 15 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLandscapeRTLAndLargeText | 15 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoLoopAndBouncePreview | 15 通过 |
| ChatAttachmentPreviewUITests | testLivePhotoMessageBadges | 15 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftQuickLayoutAndCollapse | 15 通过 |
| ChatAttachmentPreviewUITests | testMediaDraftSelectionAnimationFromPhotoSheet | 15 通过 |
| ChatAttachmentPreviewUITests | testMediaRowContainsStackBeforeAndAfterPreview | 16 通过 |
| ChatAttachmentPreviewUITests | testPDFAndAudioFileUseCustomPreview | 16 通过 |
| ChatAttachmentPreviewUITests | testPagingToVideoAutoplaysWithoutShowingHiddenControls | 16 通过 |
| ChatAttachmentPreviewUITests | testPhotoAndDocumentDraftReturnPreservesTextAndFocus | 16 通过 |
| ChatAttachmentPreviewUITests | testPhotoPickerSpacingFromAttachmentMenu | 16 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetPullDownPreservesDraftAndReopens | 16 通过 |
| ChatAttachmentPreviewUITests | testPhotoSheetRemainsAtItsDetent | 17 通过 |
| ChatAttachmentPreviewUITests | testQuickLookFallbackAndUnavailableFile | 11 通过 |
| ChatAttachmentPreviewUITests | testRTLAndAccessibilitySize | 11 通过 |
| ChatAttachmentPreviewUITests | testSendingKeepsPhotoSheetOpen | 11 通过 |
| ChatAttachmentPreviewUITests | testSentVideoActuallyRendersMovingFrames | 11 通过 |
| ChatAttachmentPreviewUITests | testSentVideoUninterruptedPlaybackForRecording | 11 失败 → 24 通过 |
| ChatAttachmentPreviewUITests | testSingleImageZoomAndControls | 11 通过 |
| ChatAttachmentPreviewUITests | testSystemLivePhotoSelectionKeepsPhotoDraft | 12 通过 |
| ChatAttachmentPreviewUITests | testSystemReducedMotionAndTransparency | 12 通过 |
| ChatAttachmentPreviewUITests | testThumbnailFilmstripGeometryScrubbingAndImmersion | 12 通过 |
| ChatAttachmentPreviewUITests | testVideoPlaysInlineAndSeeks | 12 通过 |
| ChatAttachmentPreviewUITests | testVideoScrubberMorphAndRestore | 12 通过 |
| ChatAttachmentPreviewUITests | testZoomedImageScrollsToEdgeThenPages | 12 通过 |
| ChatAudioCardUITests | testAudioCardInRTLAtAccessibilityTextSize | 5 通过 |
| ChatAudioCardUITests | testInterleavedTextAndAttachmentsSendInEditorOrder | 5 通过 |
| ChatAudioCardUITests | testLinkCardAndTextSendAsSeparateMessages | 5 通过 |
| ChatAudioCardUITests | testNativeURLPasteAndDeleteInLargeRTL | 1 通过 |
| ChatAudioCardUITests | testNativeURLPasteAtCaretAndVisibleDeletePreservesBody | 1 通过 |
| ChatAudioCardUITests | testPhotoSelectionConvertsPreviewToDeletableTextAttachment | 5 通过 |
| ChatAudioCardUITests | testPhotoSelectionWhileRecordingDiscardsRecording | 6 失败 → 23 通过 |
| ChatAudioCardUITests | testPhotosAudioAndTextReceiveThreeSeparatedReplies | 6 通过 |
| ChatAudioCardUITests | testTypingAfterTwoLoadedLinkPreviews | 6 失败 → 23 通过 |
| ChatDraftUITests | testCancelledBackSwipeKeepsEditingAndManualClearPersists | 6 通过 |
| ChatDraftUITests | testDraftSurvivesBackAndRelaunchThenSendingClearsIt | 6 通过 |
| ChatDraftUITests | testMixedMediaDraftRestoresAfterRelaunchAndCanPreviewAndSend | 6 通过 |
| ChatFullscreenUITests | testCancelledBackSwipePreservesDraftAndHistory | 7 通过 |
| ChatFullscreenUITests | testDarkLargeRTLFullScreen | 7 通过 |
| ChatFullscreenUITests | testFullScreenAfterRotation | 7 通过 |
| ChatFullscreenUITests | testFullScreenThroughKeyboardAndBack | 7 通过 |
| ChatFullscreenUITests | testHorizontalDraggingPreservesMessagePosition | 7 通过 |
| ChatFullscreenUITests | testPullingDownAfterReturningToBottomMovesMessages | 7 通过 |
| ChatKeyboardUITests | testDetectedDateMenu | 8 通过 |
| ChatKeyboardUITests | testDetectedFlightPreview | 8 通过 |
| ChatKeyboardUITests | testDetectedMoneyConversion | 8 通过 |
| ChatKeyboardUITests | testDetectedPhoneMenu | 8 通过 |
| ChatKeyboardUITests | testDetectedShipmentMenu | 8 通过 |
| ChatKeyboardUITests | testDetectedUnitConversion | 8 通过 |
| ChatKeyboardUITests | testDraftShowsRecordingHintAndRestoresKeyboard | 9 通过 |
| ChatKeyboardUITests | testFormattedTextMenuAndSending | 3 通过 |
| ChatKeyboardUITests | testHistoryPaginationArabic | 3 失败 → 23 通过 |
| ChatKeyboardUITests | testHistoryPaginationChineseWithRetry | 3 通过 |
| ChatKeyboardUITests | testHistoryPaginationEnglish | 3 通过 |
| ChatKeyboardUITests | testInitialHistoryArabic | 3 通过 |
| ChatKeyboardUITests | testInitialHistoryChinese | 3 通过 |
| ChatKeyboardUITests | testInitialHistoryEnglish | 4 通过 |
| ChatKeyboardUITests | testInitialHistoryStartsAtBottomAndStaysThere | 4 通过 |
| ChatKeyboardUITests | testKeyboardToPhotoMenu | 4 通过 |
| ChatKeyboardUITests | testLinkAttachmentRecordingHintRestoresCardAndKeyboard | 4 通过 |
| ChatKeyboardUITests | testMultilineRecordingHintTransitionRestoresKeyboard | 4 通过 |
| ChatKeyboardUITests | testRecordingHintInRTLAtAccessibilityTextSize | 4 通过 |
| ChatMessageMenuUITests | testAudioBubbleLongPressDoesNotStartPlayback | 10 通过 |
| ChatMessageMenuUITests | testBlankRowAreaDoesNotOpenMenuWithKeyboardVisible | 10 通过 |
| ChatMessageMenuUITests | testChineseMenu | 10 通过 |
| ChatMessageMenuUITests | testCurrentMediaCardSurvivesMenuAndNormalOpen | 10 通过 |
| ChatMessageMenuUITests | testDetectedLinkLongPressUsesMessageMenu | 10 通过 |
| ChatMessageMenuUITests | testDetectedLinkSingleTapOpensSystemBrowser | 19 通过 |
| ChatMessageMenuUITests | testFailureMenuRetriesSameMessage | 19 通过 |
| ChatMessageMenuUITests | testFileCardsStayOriginalAndOpenOnNormalTap | 19 通过 |
| ChatMessageMenuUITests | testFileSharePresentsSystemSheet | 19 通过 |
| ChatMessageMenuUITests | testLargeRTLMenuStaysWithinScreen | 19 通过 |
| ChatMessageMenuUITests | testLinkCardDoesNotLoadWebContentOnLongPress | 19 通过 |
| ChatMessageMenuUITests | testLongTextKeepsOriginalBubbleAtViewportEdge | 20 通过 |
| ChatMessageMenuUITests | testMediaMenuFollowsCoverAndGroupDeletionIsExplicit | 20 通过 |
| ChatMessageMenuUITests | testMediaMenuLandscapeRTLAndLargeText | 20 通过 |
| ChatMessageMenuUITests | testOutgoingAudioRepeatedMenuDismissalRestoresBubble | 20 通过 |
| ChatMessageMenuUITests | testOutgoingHistoryTextRepeatedMenuDismissal | 20 通过 |
| ChatMessageMenuUITests | testOutgoingLongTextRepeatedMenuDismissalRestoresBubble | 20 通过 |
| ChatMessageMenuUITests | testOutgoingTextRepeatedMenuDismissalRestoresBubble | 21 通过 |
| ChatMessageMenuUITests | testSaveCurrentLivePhotoAndGIFToPhotos | 18 通过 |
| ChatMessageMenuUITests | testSentTextRepeatedMenuDismissalWithKeyboard | 21 通过 |
| ChatMessageMenuUITests | testTextCopyDeleteCancelAndSelection | 21 通过 |
| ChatMessageMenuUITests | testVideoAndLivePhotoKeepOriginalCardsDuringMenu | 21 通过 |
| ConversationNavigationUITests | testCreateSendSearchAndReopen | 5 通过 |
| ConversationNavigationUITests | testFirstCompactAlexPresentation | 1 通过 |
| ConversationNavigationUITests | testManageConversationAndConfirmDeletion | 5 通过 |
| ChatAttachmentPreviewUITests | testLandscapeVideoDraftFromSystemPicker | 14 通过 |

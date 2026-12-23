//
//  MainRoute.swift
//  Demo
//
//  Created by Codex on 2026/8/15.
//

/// 演示应用中不依赖 UIKit 的导航目标。
enum MainRoute: CaseIterable, Hashable, Sendable {
    case horizontalScroll
    case safeAreaPadding
    case safeAreaInset
    case contentMargins
    case positionAndZIndex
    case viewThatFits
    /// 交互式 frame API 实验室，包含自由实验与引导实验。
    case frame
    case fixedSize
    case containerRelativeSize
    case geometry
    case invalidating
    case arrangement
    case floatingWindow
    case customTransition
    case adaptivePanel
    case sheetPresentation
    case overPresentation
    case sidebarReveal
    case popoverPresentation
    case alertExamples
    case directionalGrid
    case trailGuide
    case liquidGlassAlbum
    case profile
    case counter
    case dynamicScroll
    case dashboard
    case dailyRecord
    case navigationLab
    case voiceRoom
    case chat
    case collectionContentConfiguration
    case waterfallContentConfiguration
    case tableContentConfiguration
    case macroTableContentConfiguration
    case macroCollectionContentConfiguration
    case macroWaterfallContentConfiguration
    case keyboard
    case pageControl
    case quickLayoutTextField
    case form
    case semanticContent
    case representable
    case localizationOverview
    case uikitLocalization
    case directionalNavigation
    case semanticGesture
    case swiftUIBridge
    case localizationBoundary

    var isAvailable: Bool {
        guard self == .chat || self == .liquidGlassAlbum else { return true }
        if #available(iOS 26.0, *) { return true }
        return false
    }

    var titleKey: String {
        switch self {
        case .horizontalScroll:
            "demo.horizontalScroll.title"
        case .safeAreaInset:
            "demo.safeAreaInset.title"
        case .safeAreaPadding:
            "demo.safeAreaPadding.title"
        case .contentMargins:
            "demo.contentMargins.title"
        case .positionAndZIndex:
            "demo.positionAndZIndex.title"
        case .viewThatFits:
            "demo.viewThatFits.title"
        case .fixedSize:
            "demo.fixedSize.title"
        case .frame:
            "demo.frame.title"
        case .containerRelativeSize:
            "demo.containerRelativeSize.title"
        case .geometry:
            "demo.geometry.title"
        case .invalidating:
            "demo.invalidating.title"
        case .arrangement:
            "demo.arrangement.title"
        case .floatingWindow:
            "demo.floatingWindow.title"
        case .customTransition:
            "demo.customTransition.title"
        case .adaptivePanel:
            "demo.adaptivePanel.title"
        case .popoverPresentation:
            "demo.popoverPresentation.title"
        case .overPresentation:
            "demo.overPresentation.title"
        case .sidebarReveal:
            "demo.sidebarReveal.title"
        case .sheetPresentation:
            "demo.sheetPresentation.title"
        case .alertExamples:
            "demo.alertExamples.title"
        case .directionalGrid:
            "demo.directionalGrid.title"
        case .liquidGlassAlbum:
            "demo.liquidGlassAlbum.title"
        case .trailGuide:
            "trail.title"
        case .profile:
            "demo.profile.title"
        case .counter:
            "demo.counter.title"
        case .dynamicScroll:
            "demo.dynamicScroll.title"
        case .dailyRecord:
            "demo.dailyRecord.title"
        case .navigationLab:
            "demo.navigationLab.title"
        case .dashboard:
            "demo.dashboard.title"
        case .voiceRoom:
            "demo.liveRoom.title"
        case .chat:
            "demo.imessage.title"
        case .collectionContentConfiguration:
            "demo.contentConfiguration.collection.title"
        case .waterfallContentConfiguration:
            "demo.contentConfiguration.waterfall.title"
        case .tableContentConfiguration:
            "demo.contentConfiguration.table.title"
        case .macroTableContentConfiguration:
            "demo.contentConfiguration.macroTable.title"
        case .macroCollectionContentConfiguration:
            "demo.contentConfiguration.macroCollection.title"
        case .macroWaterfallContentConfiguration:
            "demo.contentConfiguration.macroWaterfall.title"
        case .pageControl:
            "demo.pageControl.title"
        case .quickLayoutTextField:
            "demo.quickLayoutTextField.title"
        case .keyboard:
            "demo.keyboard.title"
        case .form:
            "demo.form.title"
        case .semanticContent:
            "demo.semantic.title"
        case .representable:
            "demo.representable.title"
        case .localizationOverview:
            "demo.localizationOverview.title"
        case .uikitLocalization:
            "demo.uikitLocalization.title"
        case .directionalNavigation:
            "demo.directionalNavigation.title"
        case .semanticGesture:
            "demo.semanticGesture.title"
        case .swiftUIBridge:
            "demo.swiftUIBridge.title"
        case .localizationBoundary:
            "demo.localizationBoundary.title"
        }
    }

    /// 主菜单为每个演示入口使用稳定的 SF Symbol；这里只保存符号名称，避免导航模型
    /// 依赖 UIKit，同时让列表配置可以直接随路由更新对应图标。
    var iconSystemName: String {
        switch self {
        case .horizontalScroll:
            "arrow.left.and.right"
        case .safeAreaInset:
            "rectangle.bottomthird.inset.filled"
        case .safeAreaPadding:
            "inset.filled.rectangle"
        case .contentMargins:
            "arrow.left.and.right.text.vertical"
        case .positionAndZIndex:
            "square.3.layers.3d"
        case .viewThatFits:
            "chevron.up.chevron.down"
        case .fixedSize:
            "arrow.up.and.down.square"
        case .frame:
            "rectangle.dashed"
        case .containerRelativeSize:
            "arrow.up.left.and.arrow.down.right"
        case .geometry:
            "viewfinder"
        case .invalidating:
            "airplane.departure"
        case .arrangement:
            "rectangle.split.2x1"
        case .floatingWindow:
            "pip"
        case .customTransition:
            "rectangle.stack"
        case .adaptivePanel:
            "rectangle.bottomhalf.inset.filled"
        case .popoverPresentation:
            "bubble.middle.bottom"
        case .overPresentation:
            "sidebar.trailing"
        case .sidebarReveal:
            "sidebar.leading"
        case .sheetPresentation:
            "rectangle.portrait.on.rectangle.portrait"
        case .alertExamples:
            "exclamationmark.bubble"
        case .directionalGrid:
            "square.grid.3x3"
        case .liquidGlassAlbum:
            "camera.filters"
        case .trailGuide:
            "map"
        case .profile:
            "person.crop.circle"
        case .counter:
            "plus.forwardslash.minus"
        case .dynamicScroll:
            "scroll"
        case .dailyRecord:
            "calendar.badge.clock"
        case .navigationLab:
            "menubar.rectangle"
        case .dashboard:
            "rectangle.3.group"
        case .voiceRoom:
            "music.mic"
        case .chat:
            "message.fill"
        case .collectionContentConfiguration:
            "rectangle.grid.1x2"
        case .waterfallContentConfiguration:
            "rectangle.grid.2x2"
        case .tableContentConfiguration:
            "list.bullet.rectangle"
        case .macroTableContentConfiguration:
            "list.bullet.rectangle.portrait"
        case .macroCollectionContentConfiguration:
            "rectangle.grid.1x2.fill"
        case .macroWaterfallContentConfiguration:
            "rectangle.grid.2x2.fill"
        case .pageControl:
            "ellipsis"
        case .quickLayoutTextField:
            "text.bubble"
        case .keyboard:
            "keyboard"
        case .form:
            "list.clipboard"
        case .semanticContent:
            "arrow.left.and.right"
        case .representable:
            "arrow.triangle.2.circlepath"
        case .localizationOverview:
            "globe"
        case .uikitLocalization:
            "uiwindow.split.2x1"
        case .directionalNavigation:
            "arrow.triangle.turn.up.right.diamond"
        case .semanticGesture:
            "hand.draw"
        case .swiftUIBridge:
            "swift"
        case .localizationBoundary:
            "square.dashed.inset.filled"
        }
    }
}

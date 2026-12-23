//
//  MainRouter.swift
//  Demo
//
//  Created by Codex on 2026/8/15.
//

import UIKit

@MainActor
protocol MainRouting: AnyObject {
    func navigate(to route: MainRoute, from sourceViewController: UIViewController)
}

@MainActor
final class MainRouter: MainRouting {

    private let localizer: Localizer

    convenience init() {
        self.init(localizer: .live)
    }

    init(localizer: Localizer) {
        self.localizer = localizer
    }

    func navigate(
        to route: MainRoute,
        from sourceViewController: UIViewController
    ) {
        if let tabs = sourceViewController.appTabs,
           let tab = AppTab(route: route) {
            tabs.select(tab)
            return
        }
        if let catalog = (sourceViewController.splitViewController as? AdaptiveSplitViewController)?.section as? CatalogSection {
            catalog.select(route)
            return
        }
        guard let destination = makeViewController(for: route) else { return }
        destination.navigationItem.title = localizer.text(route.titleKey)
        destination.navigationItem.largeTitleDisplayMode = .never
        sourceViewController.navigationController?.pushViewController(
            destination,
            animated: true
        )
    }

    func makeViewController(for route: MainRoute) -> UIViewController? {
        switch route {
        case .horizontalScroll:
            HorizontalScrollViewViewController()
        case .safeAreaInset:
            SafeAreaInsetViewController()
        case .safeAreaPadding:
            SafeAreaPaddingViewController()
        case .contentMargins:
            ContentMarginsViewController()
        case .positionAndZIndex:
            PositionAndZIndexViewController()
        case .viewThatFits:
            ViewThatFitsViewController()
        case .fixedSize:
            FixedSizeViewController()
        // 每次进入创建新的实验室，实验状态只保留在该控制器生命周期内。
        case .frame:
            FrameLabViewController()
        case .containerRelativeSize:
            ContainerRelativeSizeViewController()
        case .geometry:
            GeometryViewController()
        case .invalidating:
            BoardingPassViewController()
        case .arrangement:
            ArrangementViewController()
        case .customTransition:
            FilmProgramViewController()
        case .floatingWindow:
            FloatingWindowExampleViewController()
        case .adaptivePanel:
            AdaptivePanelExampleViewController()
        case .popoverPresentation:
            PopoverPresentationExampleViewController()
        case .overPresentation:
            OverPresentationExampleViewController()
        case .sidebarReveal:
            WorkspaceThreadViewController()
        case .sheetPresentation:
            SheetPresentationExampleViewController()
        case .alertExamples:
            AlertExamplesViewController()
        case .directionalGrid:
            DirectionalGridViewController()
        case .liquidGlassAlbum:
            if #available(iOS 26.0, *) { LiquidGlassAlbumController() } else { nil }
        case .trailGuide:
            TrailGuideController()
        case .profile:
            ProfileViewController()
        case .counter:
            CounterViewController()
        case .dynamicScroll:
            DynamicScrollViewController()
        case .dailyRecord:
            DailyRecordViewController()
        case .navigationLab:
            NavigationLabViewController()
        case .dashboard:
            DashboardViewController()
        case .voiceRoom:
            RoomLobbyViewController()
        case .chat:
            if #available(iOS 26.0, *) {
                ChatSplitViewController()
            } else {
                nil
            }
        case .collectionContentConfiguration:
            ContentConfigurationCollectionViewController()
        case .waterfallContentConfiguration:
            ContentConfigurationWaterfallViewController()
        case .tableContentConfiguration:
            ContentConfigurationTableViewController()
        case .macroTableContentConfiguration:
            MacroContentConfigurationTableViewController()
        case .macroCollectionContentConfiguration:
            MacroContentConfigurationCollectionViewController()
        case .macroWaterfallContentConfiguration:
            MacroListKitWaterfallViewController()
        case .pageControl:
            PageControlViewController()
        case .quickLayoutTextField:
            QuickLayoutTextFieldExampleController()
        case .keyboard:
            KeyboardHandlingViewController()
        case .form:
            ScrollViewWithKeyboardViewController()
        case .semanticContent:
            SemanticContentViewController()
        case .representable:
            ViewControllerRepresentableViewController()
        case .localizationOverview:
            LocalizationOverviewViewController()
        case .uikitLocalization:
            UIKitLocalizationShowcaseViewController()
        case .directionalNavigation:
            DirectionalNavigationViewController()
        case .semanticGesture:
            SemanticGestureViewController()
        case .swiftUIBridge:
            SwiftUILocalizationBridgeViewController()
        case .localizationBoundary:
            LocalizationBoundaryViewController()
        }
    }
}

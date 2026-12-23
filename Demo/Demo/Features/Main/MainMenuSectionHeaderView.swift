//
//  MainMenuSectionHeaderView.swift
//  Demo
//

import UIKit
import QuickLayout
import QuickLayoutKit

/// ListKit 注册补充视图，由 QuickLayoutKit 布局并保留 UIKit 列表文字样式和动态字体。
final class MainMenuSectionHeaderView: QuickLayoutCollectionReusableView {
    override func quickLayoutFlexibility(for axis: Axis) -> Flexibility {
        axis == .horizontal ? .fixedSize : .fullyFlexible
    }

    let listContentView = UIListContentView(configuration: MainMenuSectionHeaderView.makeContentConfiguration())

    private static func makeContentConfiguration() -> UIListContentConfiguration {
        if #available(iOS 18.0, *) {
            return .header()
        }
        return .groupedHeader()
    }


    override var body: Layout {
        listContentView
            .resizable(axis: .horizontal)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .header
        listContentView.accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, identifier: String) {
        var content = Self.makeContentConfiguration()
        content.text = title
        content.textProperties.numberOfLines = 0
        listContentView.configuration = content

        accessibilityLabel = title
        accessibilityIdentifier = identifier
        setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        listContentView.configuration = Self.makeContentConfiguration()
        accessibilityLabel = nil
        accessibilityIdentifier = nil
        setNeedsLayout()
    }
}

#if DEBUG
@available(iOS 17.0, *)
@MainActor
private func makeMainMenuSectionHeaderPreview(
    title: String = "QuickLayout 示例",
    contentSizeCategory: UIContentSizeCategory = .large,
    semanticContentAttribute: UISemanticContentAttribute = .forceLeftToRight
) -> UIViewController {
    let header = MainMenuSectionHeaderView(frame: .zero)

    header.configure(title: title, identifier: "main.section.preview")
    let controller = QuickLayoutHostingController {
        header
            .resizable(axis: .horizontal)
            .fixedSize(axis: .vertical)
            .padding(.horizontal, 20)
    }
    controller.loadViewIfNeeded()
    controller.view.backgroundColor = .systemGroupedBackground

    controller.traitOverrides.layoutDirection = semanticContentAttribute == .forceRightToLeft ? .rightToLeft : .leftToRight
    controller.traitOverrides.preferredContentSizeCategory = contentSizeCategory
    return controller
}

@available(iOS 17.0, *)
#Preview("分组标题") {
    makeMainMenuSectionHeaderPreview()
}

@available(iOS 17.0, *)
#Preview("多行 · 辅助功能大字体") {
    makeMainMenuSectionHeaderPreview(
        title: "QuickLayout 布局与交互示例",
        contentSizeCategory: .accessibilityExtraExtraExtraLarge
    )
}

@available(iOS 17.0, *)
#Preview("阿拉伯语 · RTL") {
    makeMainMenuSectionHeaderPreview(
        title: "أمثلة QuickLayout",
        semanticContentAttribute: .forceRightToLeft
    )
}
#endif

extension MainRoute {
    var menuIconColor: UIColor {
        switch self {
        // frame 实验室归入基础布局示例，沿用该组的蓝色图标。
        case .horizontalScroll, .safeAreaPadding, .safeAreaInset, .contentMargins, .invalidating,
             .positionAndZIndex, .viewThatFits, .dynamicScroll, .containerRelativeSize, .frame, .geometry, .arrangement, .floatingWindow, .customTransition, .adaptivePanel, .sheetPresentation, .popoverPresentation, .overPresentation, .sidebarReveal, .alertExamples, .directionalGrid:
            .systemBlue
        case .liquidGlassAlbum, .trailGuide, .profile, .dashboard, .fixedSize, .dailyRecord, .navigationLab:
            .systemIndigo
        case .counter, .pageControl, .keyboard, .quickLayoutTextField, .form:
            .systemOrange
        case .voiceRoom:
            .systemPink
        case .chat, .collectionContentConfiguration, .waterfallContentConfiguration, .tableContentConfiguration,
             .macroTableContentConfiguration, .macroCollectionContentConfiguration, .macroWaterfallContentConfiguration:
            .systemGreen
        case .representable, .swiftUIBridge:
            .systemOrange
        case .semanticContent, .localizationOverview, .uikitLocalization,
             .directionalNavigation, .semanticGesture, .localizationBoundary:
            .systemPurple
        }
    }
}

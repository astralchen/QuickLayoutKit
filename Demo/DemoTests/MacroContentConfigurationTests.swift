import CoreGraphics
import ListKit
import Testing
import UIKit
@testable import Demo

@Suite(.serialized)
@MainActor
struct MacroContentConfigurationTests {

    private func expectedHeight(_ configuration: CardContentConfiguration, width: CGFloat) -> CGFloat {
        let view = CardContentView(configuration: configuration)
        return view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    private func settle(_ view: UIView) {
        view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        view.layoutIfNeeded()
    }

    @Test func routesInstantiateMacroContentConfigurationControllers() {
        let router = MainRouter()
        #expect(router.makeViewController(for: .macroTableContentConfiguration) is MacroContentConfigurationTableViewController)
        #expect(router.makeViewController(for: .macroCollectionContentConfiguration) is MacroContentConfigurationCollectionViewController)
        #expect(router.makeViewController(for: .macroWaterfallContentConfiguration) is MacroListKitWaterfallViewController)
    }

    @Test func catalogShowsMacroListNavigationTitles() throws {
        let catalog = CatalogSection()
        for route in [MainRoute.macroTableContentConfiguration, .macroCollectionContentConfiguration] {
            catalog.select(route)
            let page = try #require(catalog.detail.topViewController)
            page.loadViewIfNeeded()
            #expect(page.navigationItem.title == Localization.text(route.titleKey))
        }
    }

    @Test func tableViewSelfSizesAndReconfiguresOnTap() throws {
        let controller = MacroContentConfigurationTableViewController()
        let window = try makeVisibleTestWindow(
            rootViewController: controller,
            size: CGSize(width: 390, height: 1200)
        )
        defer { window.isHidden = true }

        let tableView = try #require(controller.tableView)
        settle(tableView)

        let indexPath = IndexPath(row: 0, section: 0)
        let cell = try #require(tableView.cellForRow(at: indexPath))
        let initialContentView = cell.contentView
        #expect(initialContentView is CardContentView)
        let initialConfig = try #require(cell.contentConfiguration as? CardContentConfiguration)
        let initialExpected = expectedHeight(initialConfig, width: cell.contentView.bounds.width)
        #expect(abs(cell.contentView.bounds.height - initialExpected) <= 1.5)

        let collapsedHeight = cell.contentView.bounds.height
        controller.tableView(tableView, didSelectRowAt: indexPath)
        settle(tableView)

        let updatedCell = try #require(tableView.cellForRow(at: indexPath))
        let updatedConfig = try #require(updatedCell.contentConfiguration as? CardContentConfiguration)
        #expect(updatedConfig.isExpanded)
        #expect(updatedCell.contentView === initialContentView)
        #expect(updatedCell.contentView.bounds.height > collapsedHeight)
        let expandedExpected = expectedHeight(updatedConfig, width: updatedCell.contentView.bounds.width)
        #expect(abs(updatedCell.contentView.bounds.height - expandedExpected) <= 1.5)
    }

    @Test func collectionViewSelfSizesAndReconfiguresOnTap() throws {
        let controller = MacroContentConfigurationCollectionViewController()
        let window = try makeVisibleTestWindow(
            rootViewController: controller,
            size: CGSize(width: 390, height: 1200)
        )
        defer { window.isHidden = true }

        let collectionView = try #require(controller.view as? UICollectionView)
        settle(collectionView)

        let indexPath = IndexPath(item: 0, section: 0)
        let cell = try #require(collectionView.cellForItem(at: indexPath))
        let initialContentView = cell.contentView
        #expect(initialContentView is CardContentView)
        let initialConfig = try #require(cell.contentConfiguration as? CardContentConfiguration)
        let initialExpected = expectedHeight(initialConfig, width: cell.contentView.bounds.width)
        #expect(abs(cell.bounds.height - initialExpected) <= 1.0)

        let collapsedHeight = cell.bounds.height
        controller.collectionView(collectionView, didSelectItemAt: indexPath)
        settle(collectionView)

        let updatedCell = try #require(collectionView.cellForItem(at: indexPath))
        let updatedConfig = try #require(updatedCell.contentConfiguration as? CardContentConfiguration)
        #expect(updatedConfig.isExpanded)
        #expect(updatedCell.contentView === initialContentView)
        #expect(updatedCell.bounds.height > collapsedHeight)
        let expandedExpected = expectedHeight(updatedConfig, width: updatedCell.contentView.bounds.width)
        #expect(abs(updatedCell.bounds.height - expandedExpected) <= 1.0)
    }

    @Test func inPlaceConfigurationUpdateResizesCollectionCell() throws {
        let controller = MacroContentConfigurationCollectionViewController()
        let window = try makeVisibleTestWindow(
            rootViewController: controller,
            size: CGSize(width: 390, height: 1200)
        )
        defer { window.isHidden = true }

        let collectionView = try #require(controller.view as? UICollectionView)
        settle(collectionView)

        let cell = try #require(collectionView.cellForItem(at: IndexPath(item: 1, section: 0)))
        let beforeHeight = cell.bounds.height
        var config = try #require(cell.contentConfiguration as? CardContentConfiguration)
        config.isExpanded = true
        cell.contentConfiguration = config
        settle(collectionView)

        let expected = expectedHeight(config, width: cell.contentView.bounds.width)
        #expect(cell.bounds.height > beforeHeight)
        #expect(abs(cell.bounds.height - expected) <= 1.0)
    }

    private func settleAsync(_ controller: MacroListKitWaterfallViewController) async {
        for _ in 0..<20 {
            controller.view.layoutIfNeeded()
            controller.collectionView.layoutIfNeeded()
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    @Test func listKitWaterfallVerticalAndHorizontalCellSizing() async throws {
        let controller = MacroListKitWaterfallViewController()
        // Use a standalone 390×844 window so iPhone Duo's scene side safe-area insets
        // do not narrow the 390pt container below two 160pt adaptive columns.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        let collectionView = try #require(controller.collectionView)
        await settleAsync(controller)

        // 1. Vertical Waterfall: multiple columns, fixed track width, self-sized height.
        #expect(controller.currentAxis == .vertical)
        #expect(!collectionView.visibleCells.isEmpty)
        let verticalColumns = Set(collectionView.visibleCells.map { Int(round($0.frame.minX)) })
        #expect(verticalColumns.count >= 2)

        for indexPath in collectionView.indexPathsForVisibleItems {
            let cell = try #require(collectionView.cellForItem(at: indexPath))
            #expect(cell.contentView is MacroWaterfallCardContentView)
            let config = try #require(cell.contentConfiguration as? MacroWaterfallCardConfiguration)
            let measureView = MacroWaterfallCardContentView(configuration: config)
            let expected = measureView.sizeThatFits(
                CGSize(width: cell.bounds.width, height: .greatestFiniteMagnitude)
            )
            #expect(abs(cell.bounds.height - expected.height) <= 1.0)
        }

        // Expand item 0 in vertical mode and verify its measured height grows.
        let firstPath = IndexPath(item: 0, section: 0)
        let beforeVerticalHeight = try #require(collectionView.cellForItem(at: firstPath)).bounds.height
        controller.toggleItem(id: 0)
        await settleAsync(controller)
        let expandedVerticalCell = try #require(collectionView.cellForItem(at: firstPath))
        let expandedVerticalConfig = try #require(expandedVerticalCell.contentConfiguration as? MacroWaterfallCardConfiguration)
        #expect(expandedVerticalConfig.isExpanded)
        #expect(expandedVerticalCell.bounds.height > beforeVerticalHeight)

        // 2. Switch to Horizontal Waterfall via the segmented control.
        let segmented = try #require(controller.view.subviews.compactMap { $0 as? UISegmentedControl }.first)
        segmented.selectedSegmentIndex = 1
        segmented.sendActions(for: .valueChanged)
        await settleAsync(controller)

        #expect(controller.currentAxis == .horizontal)
        #expect(collectionView.showsHorizontalScrollIndicator)
        #expect(!collectionView.showsVerticalScrollIndicator)
        #expect(!collectionView.visibleCells.isEmpty)
        let horizontalRows = Set(collectionView.visibleCells.map { Int(round($0.frame.minY)) })
        #expect(horizontalRows.count >= 2)

        for indexPath in collectionView.indexPathsForVisibleItems {
            let cell = try #require(collectionView.cellForItem(at: indexPath))
            let card = try #require(cell.contentView as? MacroWaterfallCardContentView)
            cell.layoutIfNeeded()
            card.layoutIfNeeded()
            let config = try #require(cell.contentConfiguration as? MacroWaterfallCardConfiguration)
            let measureView = MacroWaterfallCardContentView(configuration: config)
            let expected = measureView.sizeThatFits(
                CGSize(width: .greatestFiniteMagnitude, height: cell.bounds.height)
            )
            #expect(abs(cell.bounds.width - expected.width) <= 1.0)
            let subtitleFrame = card.subtitleLabel.convert(card.subtitleLabel.bounds, to: card)
            #expect(subtitleFrame.maxY <= card.bounds.height + 1.0)
        }

        // Expand item 1 in horizontal mode: row height stays fixed while measured width grows.
        let secondPath = IndexPath(item: 1, section: 0)
        let beforeHorizontalFrame = try #require(collectionView.cellForItem(at: secondPath)).frame
        controller.toggleItem(id: 1)
        await settleAsync(controller)
        let expandedHorizontalCell = try #require(collectionView.cellForItem(at: secondPath))
        #expect(abs(expandedHorizontalCell.bounds.height - beforeHorizontalFrame.height) <= 1.0)
        #expect(expandedHorizontalCell.bounds.width > beforeHorizontalFrame.width)

        // 3. RTL layout direction + switch back to Vertical.
        applyTestLayoutDirection(.rightToLeft, to: controller)
        controller.reloadLayoutDirection(.rightToLeft)
        await settleAsync(controller)
        #expect(collectionView.visibleCells.allSatisfy {
            $0.contentView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        })

        controller.setAxis(.vertical)
        await settleAsync(controller)
        #expect(controller.currentAxis == .vertical)
        #expect(!collectionView.visibleCells.isEmpty)
    }

    @Test func listKitWaterfallRespectsSafeAreaWithoutCrossAxisScrolling() async throws {
        let parent = UIViewController()
        parent.additionalSafeAreaInsets = UIEdgeInsets(top: 54, left: 24, bottom: 20, right: 80)
        let controller = MacroListKitWaterfallViewController()
        parent.addChild(controller)
        parent.view.addSubview(controller.view)
        controller.view.frame = parent.view.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.didMove(toParent: parent)

        let window = try makeVisibleTestWindow(
            rootViewController: parent,
            size: CGSize(width: 844, height: 620)
        )
        defer { window.isHidden = true }

        let collectionView = try #require(controller.collectionView)
        await settleAsync(controller)

        let toolbar = try #require(
            controller.view.subviews.first { $0.accessibilityIdentifier == "macroWaterfall.controlsBackground" }
        )
        #expect(collectionView.contentInsetAdjustmentBehavior == .scrollableAxes)

        // 1. Vertical mode: horizontal adjustedContentInset is zero, cannot scroll horizontally,
        //    and all columns fit strictly inside the safe area.
        #expect(collectionView.adjustedContentInset.left == 0)
        #expect(collectionView.adjustedContentInset.right == 0)
        #expect(collectionView.contentSize.width <= collectionView.bounds.width + 0.5)
        let verticalSafeFrame = controller.view.safeAreaLayoutGuide.layoutFrame
        let topVerticalMinY = try #require(
            collectionView.visibleCells.map { $0.convert($0.bounds, to: controller.view).minY }.min()
        )
        #expect(abs(topVerticalMinY - (toolbar.frame.maxY + 12)) <= 1.5)
        for cell in collectionView.visibleCells {
            let frameInView = cell.convert(cell.bounds, to: controller.view)
            #expect(frameInView.minX >= verticalSafeFrame.minX + 15)
            #expect(frameInView.maxX <= verticalSafeFrame.maxX - 15)
        }

        // Scroll down in vertical mode before switching to horizontal to verify offset resets cleanly.
        collectionView.contentOffset.y = 240
        collectionView.layoutIfNeeded()

        // 2. Horizontal mode: vertical adjustedContentInset is zero, no double safe-area gap below
        //    toolbar, rows fit inside bottom safe area, and cannot scroll vertically.
        controller.setAxis(.horizontal)
        await settleAsync(controller)

        #expect(collectionView.adjustedContentInset.top == 0)
        #expect(collectionView.adjustedContentInset.bottom == 0)
        #expect(abs(collectionView.contentOffset.y) <= 0.5)
        #expect(collectionView.contentSize.height <= collectionView.bounds.height + 0.5)

        let horizontalSafeFrame = controller.view.safeAreaLayoutGuide.layoutFrame
        let visibleFrames = collectionView.visibleCells.map { $0.convert($0.bounds, to: controller.view) }
        let minRowY = try #require(visibleFrames.map(\.minY).min())
        let maxRowY = try #require(visibleFrames.map(\.maxY).max())
        #expect(abs(minRowY - (toolbar.frame.maxY + 12)) <= 1.5)
        #expect(maxRowY <= horizontalSafeFrame.maxY - 11)
    }

    @Test func listKitWaterfallExpandCollapseUpdatesAtomicallyWithoutFlicker() async throws {
        let controller = MacroListKitWaterfallViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        let collectionView = try #require(controller.collectionView)
        await settleAsync(controller)

        let firstPath = IndexPath(item: 0, section: 0)
        let initialCell = try #require(collectionView.cellForItem(at: firstPath))
        let collapsedHeight = initialCell.bounds.height

        for expectedExpanded in [true, false, true, false] {
            collectionView.selectItem(at: firstPath, animated: false, scrollPosition: [])
            collectionView.delegate?.collectionView?(collectionView, didSelectItemAt: firstPath)

            // Frame 0 (immediately before any async MainActor turn renders an intermediate frame)
            // and every subsequent 60fps tick must already have matching cell frame + content layout.
            for tick in 0..<20 {
                let cell = try #require(collectionView.cellForItem(at: firstPath))
                let card = try #require(cell.contentView as? MacroWaterfallCardContentView)
                let config = try #require(cell.contentConfiguration as? MacroWaterfallCardConfiguration)
                #expect(config.isExpanded == expectedExpanded, "tick \(tick)")
                let expected = MacroWaterfallCardContentView(configuration: config).sizeThatFits(
                    CGSize(width: cell.bounds.width, height: .greatestFiniteMagnitude)
                )
                #expect(abs(cell.bounds.height - expected.height) <= 1.0, "tick \(tick)")
                #expect(abs(card.coverView.frame.minY - 12.0) <= 0.5, "tick \(tick): coverView jumped to \(card.coverView.frame.minY)")
                if expectedExpanded {
                    #expect(cell.bounds.height > collapsedHeight, "tick \(tick)")
                } else {
                    #expect(abs(cell.bounds.height - collapsedHeight) <= 1.0, "tick \(tick)")
                }
                try await Task.sleep(nanoseconds: 16_000_000)
            }
        }
    }
}

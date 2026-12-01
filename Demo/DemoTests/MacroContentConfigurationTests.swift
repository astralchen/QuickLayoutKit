import CoreGraphics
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
}

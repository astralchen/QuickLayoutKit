/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

import AppLocalization
import QuickLayout
import UIKit

/// Sample data shared by the Issue #59 `@QuickLayout` content configuration examples.
struct CardItem: Hashable, Identifiable {
    let id = UUID()
    var title: String
    var subtitle: String
    var isExpanded = false

    var contentConfiguration: CardContentConfiguration {
        CardContentConfiguration(title: title, subtitle: subtitle, isExpanded: isExpanded)
    }

    static let samples: [CardItem] = (1...30).map { index in
        CardItem(
            title: index.isMultiple(of: 3)
                ? "Item \(index) with a title that is long enough to wrap onto multiple lines"
                : "Item \(index)",
            subtitle: "Tap to expand. QuickLayout measures this content view with sizeThatFits(_:), so the cell grows and shrinks with its content without any Auto Layout constraints or cell-level sizing overrides."
        )
    }
}

/// Self-sizing `UITableView` rows using `CardContentConfiguration` on a generic `UITableViewCell`.
final class MacroContentConfigurationTableViewController: UITableViewController, UIKitLocalizationApplying {

    private static let reuseIdentifier = "CardCell"

    private var items = CardItem.samples

    override func viewDidLoad() {
        super.viewDidLoad()
        applyLocalization(Localization.currentUIKitUpdate)
        // A plain UITableViewCell is enough. The cell does not adopt @QuickLayout.
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.reuseIdentifier)
        // Default values, shown for clarity: rows are sized by the content view.
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 60
    }

    func applyLocalization(_ update: LocalizationUpdate) {
        title = Localization.text(MainRoute.macroTableContentConfiguration.titleKey)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.reuseIdentifier, for: indexPath)
        cell.contentConfiguration = items[indexPath.row].contentConfiguration
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        items[indexPath.row].isExpanded.toggle()
        // Re-runs `cellForRowAt` on the existing cell and re-measures it (iOS 15+).
        tableView.reconfigureRows(at: [indexPath])
    }
}

/// Self-sizing `UICollectionView` items using the same `CardContentConfiguration`
/// on a generic `UICollectionViewCell` with an estimated-height compositional layout.
final class MacroContentConfigurationCollectionViewController: UIViewController, UICollectionViewDelegate, UIKitLocalizationApplying {

    private var items = Dictionary(uniqueKeysWithValues: CardItem.samples.map { ($0.id, $0) })
    private var dataSource: UICollectionViewDiffableDataSource<Int, CardItem.ID>?

    private lazy var collectionView: UICollectionView = {
        // Full width, content-driven height. No `preferredLayoutAttributesFitting(_:)` override is needed.
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(60))
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 8
        section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
        let collectionView = UICollectionView(
            frame: .zero,
            collectionViewLayout: UICollectionViewCompositionalLayout(section: section)
        )
        collectionView.backgroundColor = .systemGroupedBackground
        collectionView.delegate = self
        return collectionView
    }()

    override func loadView() {
        view = collectionView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        applyLocalization(Localization.currentUIKitUpdate)
        // A plain UICollectionViewCell is enough. The cell does not adopt @QuickLayout.
        let registration = UICollectionView.CellRegistration<UICollectionViewCell, CardItem> { cell, _, item in
            cell.contentConfiguration = item.contentConfiguration
            var background = UIBackgroundConfiguration.clear()
            background.backgroundColor = .secondarySystemGroupedBackground
            background.cornerRadius = 12
            cell.backgroundConfiguration = background
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] collectionView, indexPath, id in
            guard let item = self?.items[id] else { return nil }
            return collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, CardItem.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(CardItem.samples.map(\.id))
        dataSource?.apply(snapshot, animatingDifferences: false)
    }

    func applyLocalization(_ update: LocalizationUpdate) {
        title = Localization.text(MainRoute.macroCollectionContentConfiguration.titleKey)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let dataSource, let id = dataSource.itemIdentifier(for: indexPath) else { return }
        items[id]?.isExpanded.toggle()
        // Re-runs the cell registration handler on the existing cell and re-measures it (iOS 15+).
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems([id])
        dataSource.apply(snapshot, animatingDifferences: true)
    }
}

// MARK: Preview code

@available(iOS 17, *)
#Preview("Table View") {
    UINavigationController(rootViewController: MacroContentConfigurationTableViewController())
}

@available(iOS 17, *)
#Preview("Collection View") {
    UINavigationController(rootViewController: MacroContentConfigurationCollectionViewController())
}

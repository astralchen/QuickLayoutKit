import ListKit
import UIKit

final class PresentationExampleList: UITableView {
    private let example: String
    private lazy var adapter = TableListAdapter<Int>(tableView: self)

    init(example: String) {
        self.example = example
        super.init(frame: .zero, style: .plain)
        accessibilityIdentifier = "\(example).list"
        // 只有一个无标题分区，小档面板也应直接露出第一行。
        sectionHeaderTopPadding = 0
        sectionHeaderHeight = .leastNormalMagnitude
        estimatedSectionHeaderHeight = 0
        sectionFooterHeight = .leastNormalMagnitude
        estimatedSectionFooterHeight = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func reloadRows() {
        let title = Localization.text("panel.row")
        let prefix = example
        adapter.apply(transaction: .disabled) {
            TableSection(0) {
                for index in 0..<60 {
                    TableRow(index, model: index, cell: UITableViewCell.self) { cell, index, _ in
                        var content = cell.defaultContentConfiguration()
                        content.text = "\(title) \(index + 1)"
                        cell.contentConfiguration = content
                        cell.backgroundColor = .clear
                        cell.accessibilityIdentifier = "\(prefix).row.\(index)"
                    }
                    .refreshID(title)
                }
            }
            .selectionMode(.single)
        }
    }
}

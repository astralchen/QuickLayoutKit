import QuickLayoutKit
import UIKit

final class FilmQueueViewController: FilmProgramHostingController {
    private let selected: VideoItem
    var onSelect: ((VideoItem) -> Void)?
    private let heading = FilmProgram.label(.largeTitle)
    private let close = UIButton(configuration: .gray())
    private var rows: [FilmProgramCard] = []

    init(selected: VideoItem) {
        self.selected = selected
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private let rules = FilmProgram.films.dropFirst().map { _ in FilmProgram.separator() }

    override var programContent: Layout {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                heading.frame(maxWidth: .infinity, alignment: .leading)
                close.resizable().frame(width: 44, height: 44)
            }
            .padding(.bottom, 8)
            for (index, row) in rows.enumerated() {
                if index > 0 { rules[index - 1].resizable().frame(height: 1 / traitCollection.displayScale) }
                row.resizable(axis: .horizontal)
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        heading.accessibilityTraits.insert(.header)
        close.accessibilityIdentifier = "transition.closeQueue"
        close.configuration?.image = UIImage(systemName: "xmark")
        close.configuration?.baseForegroundColor = .label
        close.configuration?.cornerStyle = .capsule
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        for film in FilmProgram.films {
            let row = FilmProgramCard(style: .row, id: "transition.queue." + film.id) { [weak self] in
                self?.onSelect?(film)
                self?.dismiss(animated: true)
            }
            rows.append(row)
        }
        reloadLocalizedContent()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        heading.text = Localization.text("transition.queue")
        close.accessibilityLabel = Localization.text("common.close")
        for (row, film) in zip(rows, FilmProgram.films) { row.display(film, selected: selected == film) }
    }
}

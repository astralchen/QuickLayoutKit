import QuickLayoutKit
import UIKit

final class FilmProgramViewController: FilmProgramHostingController {
    override var localizedTitleKey: String? { "video.brand" }
    private let heading = FilmProgram.label(.largeTitle)
    private let more = FilmProgram.label(.title2)
    private var covers: [String: FilmProgramCard] = [:]

    private lazy var rules = FilmProgram.films.map { _ in FilmProgram.separator() }

    override var programContent: Layout {
        VStack(alignment: .leading, spacing: 12) {
            heading
            for (index, film) in FilmProgram.films.enumerated() {
                if index == 1 { more.padding(.top, 12) }
                if index > 1 { rules[index].resizable().frame(height: 1 / traitCollection.displayScale) }
                if let card = covers[film.id] { card.resizable(axis: .horizontal) }
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        heading.accessibilityTraits.insert(.header)
        more.accessibilityTraits.insert(.header)
        for (index, film) in FilmProgram.films.enumerated() {
            covers[film.id] = FilmProgramCard(style: index == 0 ? .feature : .row, id: "transition.film." + film.id) { [weak self] in
                self?.open(film)
            }
        }
        reloadLocalizedContent()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        heading.text = Localization.text("transition.program")
        more.text = Localization.text("transition.moreFilms")
        for film in FilmProgram.films { covers[film.id]?.display(film) }
    }

    private func open(_ film: VideoItem) {
        guard let navigationController else { return }
        navigationController.enableCustomPreferredTransitions()
        let detail = FilmDetailViewController(film: film)
        var options = CustomTransition.ZoomOptions()
        options.alignmentRectProvider = { context in
            guard let detail = context.zoomedViewController as? FilmDetailViewController else { return nil }
            return detail.cover.convert(detail.cover.bounds, to: detail.view)
        }
        detail.customPreferredTransition = .zoom(options: options) { [weak self] context in
            guard let self, let detail = context.zoomedViewController as? FilmDetailViewController,
                  let source = covers[detail.film.id] else { return nil }
            scrollView.scrollRectToVisible(source.convert(source.bounds, to: scrollView), animated: false)
            return source.artwork
        }
        navigationController.pushViewController(detail, animated: true)
    }
}

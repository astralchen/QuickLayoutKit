import QuickLayoutKit
import UIKit

final class FilmDetailViewController: FilmProgramHostingController {
    override var localizedTitleKey: String? { "transition.program" }
    private(set) var film: VideoItem
    let cover = FilmProgram.artwork()
    private let name = FilmProgram.label(.largeTitle, filmTitle: true)
    private let facts = FilmProgram.label(.subheadline, color: FilmProgram.accent)
    private let synopsis = FilmProgram.label(.body)
    private let credit = FilmProgram.label(.footnote, color: .secondaryLabel)
    private let more = FilmProgram.label(.title2)
    private let play = UIButton(configuration: .filled())
    private lazy var nextFilmButton = FilmProgramCard(style: .row, id: "transition.relatedFilm") { [weak self] in
        guard let self, let nextFilm else { return }
        film = nextFilm
        reloadLocalizedContent()
        scrollView.setContentOffset(.zero, animated: false)
        UIAccessibility.post(notification: .screenChanged, argument: name)
    }
    private var nextFilm: VideoItem? {
        let films = FilmProgram.films
        guard let index = films.firstIndex(of: film), films.count > 1 else { return nil }
        return films[(index + 1) % films.count]
    }

    init(film: VideoItem) {
        self.film = film
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private let rule = FilmProgram.separator()

    override var programContent: Layout {
        VStack(alignment: .leading, spacing: 16) {
            cover.resizable().aspectRatio(16.0 / 9, contentMode: .fit)
            VStack(alignment: .leading, spacing: 6) {
                name
                facts
            }
            play.resizable(axis: .horizontal).frame(minHeight: 48)
            synopsis
            credit
            if nextFilm != nil {
                rule.resizable().frame(height: 1 / traitCollection.displayScale)
                VStack(alignment: .leading, spacing: 10) {
                    more
                    nextFilmButton.resizable(axis: .horizontal)
                }
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        cover.layer.cornerRadius = 14
        cover.layer.cornerCurve = .continuous
        name.accessibilityTraits.insert(.header)
        more.accessibilityTraits.insert(.header)
        play.accessibilityIdentifier = "transition.openPlayer"
        play.configuration?.image = UIImage(systemName: "play.fill")
        play.configuration?.imagePadding = 8
        play.configuration?.cornerStyle = .capsule
        play.configuration?.baseBackgroundColor = .label
        play.configuration?.baseForegroundColor = .systemBackground
        play.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let player = FilmPlaybackViewController(film: film)
            navigationController?.pushViewController(player, animated: true)
        }, for: .touchUpInside)
        reloadLocalizedContent()
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        cover.image = film.cover
        name.text = film.title
        facts.text = FilmProgram.metadata(film)
        synopsis.text = film.summary
        credit.text = film.credit
        play.configuration?.title = Localization.text("transition.watchTrailer")
        more.text = Localization.text("transition.moreFilms")
        if let nextFilm { nextFilmButton.display(nextFilm) }
    }
}

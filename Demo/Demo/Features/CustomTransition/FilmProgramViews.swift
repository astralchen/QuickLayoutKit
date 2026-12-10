import QuickLayoutKit
import UIKit

/// 展映手册沿用影片素材，封面始终是独立的 UIImageView，可直接作为缩放转场的来源。
@MainActor
enum FilmProgram {
    static let films = VideoItem.titles.filter { $0.year != nil }
    static let paper = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.08, alpha: 1) : UIColor(red: 0.978, green: 0.971, blue: 0.949, alpha: 1)
    }
    static let accent = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.69, blue: 0.48, alpha: 1) : UIColor(red: 0.60, green: 0.22, blue: 0.10, alpha: 1)
    }

    static func label(_ style: UIFont.TextStyle, color: UIColor = .label, filmTitle: Bool = false) -> UILabel {
        let label = UILabel()
        let preferred = UIFont.preferredFont(forTextStyle: style)
        if filmTitle, let serif = preferred.fontDescriptor.withDesign(.serif) {
            label.font = UIFont(descriptor: serif, size: 0)
        } else {
            label.font = preferred
        }
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textColor = color
        return label
    }

    static func metadata(_ film: VideoItem) -> String {
        [film.year, film.category, film.duration].compactMap { $0 }.joined(separator: "  ·  ")
    }

    static func artwork() -> UIImageView {
        let image = UIImageView()
        image.contentMode = .scaleAspectFill
        image.clipsToBounds = true
        image.backgroundColor = .secondarySystemFill
        return image
    }

    static func separator() -> UIView {
        let line = UIView()
        line.backgroundColor = .separator
        return line
    }
}

final class FilmProgramCard: QuickLayoutView {
    enum Style { case feature, row }
    let artwork = FilmProgram.artwork()
    private let name: UILabel
    private let metadata: UILabel
    private let indicator = UIImageView()
    private let button = UIButton(type: .custom)
    private let style: Style

    init(style: Style, id: String, action: @escaping () -> Void) {
        self.style = style
        let featured = style == .feature
        name = FilmProgram.label(featured ? .largeTitle : .headline, color: featured ? .white : .label, filmTitle: featured)
        metadata = FilmProgram.label(.subheadline, color: featured ? UIColor(white: 0.87, alpha: 1) : .secondaryLabel)
        super.init(frame: .zero)
        name.isAccessibilityElement = false
        metadata.isAccessibilityElement = false
        button.accessibilityIdentifier = id
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        button.configurationUpdateHandler = { button in
            button.backgroundColor = button.isHighlighted ? .systemFill : .clear
        }
        indicator.contentMode = .scaleAspectFit
        if featured {
            layer.cornerRadius = 18
            layer.cornerCurve = .continuous
            clipsToBounds = true
            backgroundColor = UIColor(red: 0.12, green: 0.13, blue: 0.12, alpha: 1)
        } else {
            artwork.layer.cornerRadius = 8
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var body: Layout {
        VStack(spacing: 0) {
            if style == .feature {
                artwork.resizable().aspectRatio(1.92, contentMode: .fit)
                caption.padding(18)
            } else {
                HStack(spacing: 14) {
                    artwork.resizable().frame(width: 84, height: 58)
                    caption
                }
            }
        }
        .overlay { button.resizable() }
    }

    private var caption: Layout {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                name
                metadata
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let size: CGFloat = style == .feature ? 28 : 18
            indicator.resizable().frame(width: size, height: size)
        }
    }

    func display(_ film: VideoItem, selected: Bool = false) {
        name.text = film.title
        metadata.text = FilmProgram.metadata(film)
        artwork.image = film.cover
        indicator.image = UIImage(systemName: selected ? "checkmark.circle.fill" : (style == .feature ? "arrow.forward.circle" : "chevron.forward"))
        indicator.tintColor = style == .feature ? .white : (selected ? FilmProgram.accent : .secondaryLabel)
        button.accessibilityLabel = [film.title, metadata.text].compactMap { $0 }.joined(separator: ", ")
        button.accessibilityTraits = selected ? [.button, .selected] : .button
        setNeedsQuickLayout()
    }
}

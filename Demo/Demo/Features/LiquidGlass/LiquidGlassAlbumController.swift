import CoreImage
import QuickLayoutKit
import UIKit

@available(iOS 26.0, *)
final class LiquidGlassAlbumController: LocalizedQuickLayoutHostingController {
    override var localizedTitleKey: String? { "glassAlbum.title" }

    private let photos = JournalPhoto.collection
    private let galleryScroll = QuickLayoutScrollView()
    private let filmstrip = QuickLayoutScrollView(.horizontal, showsIndicators: false)
    private let preview = UIImageView()
    private let name = JournalLabel(.title1)
    private let metadata = JournalLabel(.subheadline, color: .secondaryLabel)
    private let note = JournalLabel(.body, color: .secondaryLabel)
    private let count = JournalLabel(.headline)
    private let favorite = UIButton(type: .system)
    private let palette = AlbumFilterPalette()
    private var selectedIndex = 0
    private var favorites = Set<String>()
    private var filters = [String: AlbumPhotoFilter]()
    private var sourceImage: UIImage?
    private var photo: JournalPhoto { photos[selectedIndex] }

    private lazy var thumbnails: [UIButton] = photos.enumerated().map { index, photo in
        let button = UIButton(type: .custom)
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = .zero
        configuration.background.image = photo.thumbnail
        configuration.background.imageContentMode = .scaleAspectFill
        button.configuration = configuration
        button.clipsToBounds = true
        button.layer.cornerRadius = 10
        button.layer.cornerCurve = .continuous
        button.accessibilityIdentifier = "glassAlbum.photo." + photo.id
        button.addAction(UIAction { [weak self] _ in self?.selectPhoto(at: index) }, for: .touchUpInside)
        return button
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        preview.accessibilityIdentifier = "glassAlbum.preview"
        preview.isAccessibilityElement = true
        preview.accessibilityTraits = .image
        galleryScroll.accessibilityIdentifier = "glassAlbum.gallery"
        filmstrip.accessibilityIdentifier = "glassAlbum.filmstrip"
        name.accessibilityTraits.insert(.header)
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .title1)
        name.font = UIFont(descriptor: descriptor.withDesign(.serif) ?? descriptor, size: 0)
        preview.contentMode = .scaleAspectFill
        preview.clipsToBounds = true
        preview.layer.cornerRadius = 22
        preview.layer.cornerCurve = .continuous
        favorite.accessibilityIdentifier = "glassAlbum.favorite"
        var config = UIButton.Configuration.glass()
        config.cornerStyle = .capsule
        config.contentInsets = .zero
        favorite.configuration = config
        favorite.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if !favorites.insert(photo.id).inserted { favorites.remove(photo.id) }
            updateFavorite()
        }, for: .touchUpInside)
        palette.onSelect = { [weak self] filter in
            guard let self else { return }
            filters[photo.id] = filters[photo.id] == filter ? .original : filter
            renderFilter()
        }
        selectPhoto(at: 0)
    }

    override var body: Layout {
        GeometryReader { [weak self] proxy in
            guard let self else { return [] }
            return pageLayout(in: proxy)
        }
        .safeAreaPadding(0)
    }

    @FastArrayBuilder<Element>
    private func pageLayout(in viewport: GeometryProxy) -> [Element] {
        switch layout(in: viewport) {
        case let .stacked(area):
            stackedPage(in: area.size)
                .frame(width: area.width, height: area.height)
                .position(x: area.midX, y: area.midY)
        case let .columns(galleryWidth):
            let photoWidth = viewport.size.width - galleryWidth
            HStack(spacing: 0) {
                photograph(width: max(0, photoWidth - 24), height: max(0, viewport.size.height - 24))
                    .padding(12)
                contactSheet(in: CGSize(width: galleryWidth, height: viewport.size.height))
                    .frame(width: galleryWidth)
            }
        case .divided:
            dividedPage
        }
    }

    var dividedPage: some Layout {
        // 分栏宿主会保存两个 Reader。直接捕获实例方法会让宿主反向持有控制器。
        ArrangementView {
            GeometryReader { [weak self] pane in
                if let self {
                    photograph(width: max(0, pane.size.width - 24), height: max(0, pane.size.height - 24))
                        .padding(12)
                }
            }
            .overlayArrangementEdge(HorizontalEdge.leading)
            .overlayArrangementEdge(VerticalEdge.top)
        } secondary: {
            GeometryReader { [weak self] pane in
                if let self { contactSheet(in: pane.size) }
            }
        }
        .arrangementViewStyle(.overlay)
    }

    private func layout(in viewport: GeometryProxy) -> AlbumPageLayout {
        var divisions: [CGRect] = []
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            divisions = viewport.reservedRegions(kind: .division).map(\.frame)
        }
        #endif
        return AlbumPageLayout.resolve(size: viewport.size, divisions: divisions,
                                       largeText: traitCollection.preferredContentSizeCategory.isAccessibilityCategory)
    }

    private func photograph(width: CGFloat, height: CGFloat) -> Layout {
        preview.resizable()
            .frame(width: width, height: height)
            .overlay(alignment: .topTrailing) {
                favorite.resizable().frame(width: 48, height: 48).padding(12)
            }
            .overlay(alignment: .bottom) {
                palette.resizable().frame(width: min(208, width), height: 56).padding(.bottom, 12)
            }
    }

    private var caption: Layout {
        VStack(alignment: .leading, spacing: 4) {
            name
            metadata
        }
    }

    private func stackedPage(in size: CGSize) -> Layout {
        let width = max(0, min(size.width, 800) - 32)
        let height = min(max(148, min(width * 1.18, size.height * 0.60)), max(0, size.height - 84))
        return VStack(spacing: 0) {
            photograph(width: width, height: height).padding(.top, 12)
            gallery(width: width, showsGrid: false, showsNote: width >= 500 && size.height >= 600)
                .frame(height: max(0, size.height - height - 12))
        }
        .frame(maxWidth: .infinity)
    }

    private func contactSheet(in size: CGSize) -> Layout {
        gallery(width: max(0, min(size.width, 720) - 32), showsGrid: true, showsNote: size.height >= 400)
    }

    private func gallery(width: CGFloat, showsGrid: Bool, showsNote: Bool) -> Layout {
        let columns = max(1, min(6, Int((width + 8) / (showsNote ? 96 : 80))))
        let tileWidth = max(0, (width - CGFloat(columns - 1) * 8) / CGFloat(columns))
        let tileHeight = max(48, tileWidth * 0.72)
        let rows = (photos.count + columns - 1) / columns
        let stripTileWidth = max(64, (width - CGFloat(photos.count - 1) * 8) / CGFloat(photos.count))
        let stripHeight = stripTileWidth * 0.8
        return ScrollView(galleryScroll) {
            VStack(alignment: .leading, spacing: 14) {
                caption
                if showsNote { note }
                if showsGrid { count }
                // 窄窗口的胶片和宽窗口的网格共用同一个缩略图宿主。
                ScrollView(filmstrip, .horizontal, showsIndicators: false) {
                    if showsGrid {
                        VGrid(columns: Array(repeating: .init(.fixed(tileWidth), spacing: 8), count: columns),
                              alignment: .leading, spacing: 8) {
                            for button in thumbnails {
                                button.resizable().frame(width: tileWidth, height: tileHeight)
                            }
                        }
                        .frame(width: width)
                    } else {
                        HStack(spacing: 8) {
                            for button in thumbnails {
                                button.resizable().frame(width: stripTileWidth, height: stripHeight)
                            }
                        }
                    }
                }
                .frame(width: width, height: showsGrid ? CGFloat(rows) * tileHeight + CGFloat(rows - 1) * 8 : stripHeight)
            }
            .frame(width: width, alignment: .leading)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        for (button, photo) in zip(thumbnails, photos) {
            button.accessibilityLabel = photo.title
        }
        updateCaption()
        updateFavorite()
    }

    private func selectPhoto(at index: Int) {
        selectedIndex = index
        sourceImage = photo.previewItemURL.flatMap { UIImage(contentsOfFile: $0.path) }
        for (index, button) in thumbnails.enumerated() {
            button.isSelected = index == selectedIndex
            button.layer.borderWidth = button.isSelected ? 3 : 0
            button.layer.borderColor = view.tintColor.cgColor
        }
        updateFavorite()
        renderFilter()
    }

    private func updateFavorite() {
        let saved = favorites.contains(photo.id)
        favorite.configuration?.image = UIImage(systemName: saved ? "heart.fill" : "heart")
        favorite.configuration?.baseForegroundColor = saved ? .systemPink : .label
        favorite.accessibilityLabel = Localization.text(saved ? "glassAlbum.removeFavorite" : "glassAlbum.addFavorite")
    }

    private func renderFilter() {
        let filter = filters[photo.id] ?? .original
        if filter != .original, let sourceImage, let input = CIImage(image: sourceImage) {
            let output = filter == .warm
                ? input.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.65])
                : input.applyingFilter("CIPhotoEffectMono")
            preview.image = UIImage(ciImage: output, scale: sourceImage.scale, orientation: sourceImage.imageOrientation)
        } else {
            preview.image = sourceImage
        }
        updateCaption()
    }

    private func updateCaption() {
        let filter = filters[photo.id] ?? .original
        preview.accessibilityLabel = photo.title
        note.text = Localization.text("trail.note." + photo.id)
        count.text = Localization.text("over.count", Int64(photos.count))
        name.text = photo.title
        metadata.text = [photo.album.title, filter.title].joined(separator: " · ")
        palette.reload(filter: filter)
        viewIfLoaded?.setNeedsLayout()
    }
}

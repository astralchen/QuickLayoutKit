import AppLocalization
import ListKit
import QuickLayout
import QuickLayoutKit
import UIKit

/// A `UIContentConfiguration` backed by a `@QuickLayout` `UIContentView`, designed for
/// `ListKit`'s `WaterfallLayout` in both `.vertical` and `.horizontal` scroll directions
/// using standard `HStack` / `VStack` layout primitives.
///
/// - In `.vertical` mode, `ListKit` measures with `(trackWidth, .infinity)`, so `VStack` wraps text
///   naturally at the column width and reports its content-driven height.
/// - In `.horizontal` mode, `ListKit` measures with `(.infinity, trackHeight)`, so `HStack` sizes
///   the aspect-ratio cover from the row height and measures labels at their natural line width.
struct MacroWaterfallCardConfiguration: UIContentConfiguration, Hashable {
    var title: String
    var subtitle: String
    var symbolName: String
    var accentColor: UIColor
    var imageAspectRatio: CGFloat
    var axis: ListAxis = .vertical
    var isExpanded = false

    fileprivate(set) var isHighlighted = false

    @MainActor
    func makeContentView() -> any UIView & UIContentView {
        MacroWaterfallCardContentView(configuration: self)
    }

    func updated(for state: any UIConfigurationState) -> Self {
        var copy = self
        if let cellState = state as? UICellConfigurationState {
            copy.isHighlighted = cellState.isHighlighted || cellState.isSelected
        }
        return copy
    }
}

@QuickLayout
final class MacroWaterfallCardContentView: UIView, UIContentView {

    private var appliedConfiguration: MacroWaterfallCardConfiguration

    let coverView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .center
        imageView.layer.cornerRadius = 8
        imageView.clipsToBounds = true
        return imageView
    }()

    let titleLabel: UILabel = {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }()

    let subtitleLabel: UILabel = {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        return label
    }()

    private let chevron: UIImageView = {
        let imageView = UIImageView(image: UIImage(systemName: "chevron.down"))
        imageView.tintColor = .tertiaryLabel
        imageView.contentMode = .scaleAspectFit
        return imageView
    }()

    init(configuration: MacroWaterfallCardConfiguration) {
        appliedConfiguration = configuration
        super.init(frame: .zero)
        layer.cornerRadius = 12
        clipsToBounds = true
        apply(configuration)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - UIContentView

    var configuration: any UIContentConfiguration {
        get { appliedConfiguration }
        set {
            guard let configuration = newValue as? MacroWaterfallCardConfiguration,
                  configuration != appliedConfiguration
            else { return }
            appliedConfiguration = configuration
            apply(configuration)
        }
    }

    func supports(_ configuration: any UIContentConfiguration) -> Bool {
        configuration is MacroWaterfallCardConfiguration
    }

    // MARK: - Layout

    var body: Layout {
        if appliedConfiguration.axis == .horizontal {
            HStack(alignment: .center, spacing: 12) {
                coverView
                    .resizable()
                    .aspectRatio(appliedConfiguration.imageAspectRatio, contentMode: .fit)
                textStack
                chevron
                    .frame(width: 16, height: 16)
            }
            .padding(12)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                coverView
                    .resizable()
                    .aspectRatio(appliedConfiguration.imageAspectRatio, contentMode: .fit)
                HStack(alignment: .top, spacing: 8) {
                    textStack
                    Spacer()
                    chevron
                        .frame(width: 16, height: 16)
                }
            }
            .padding(12)
        }
    }

    private var textStack: Layout {
        VStack(alignment: .leading, spacing: 4) {
            titleLabel
            subtitleLabel
        }
    }

    // MARK: - Private

    private func apply(_ configuration: MacroWaterfallCardConfiguration) {
        titleLabel.text = configuration.title
        subtitleLabel.text = configuration.subtitle
        coverView.image = UIImage(
            systemName: configuration.symbolName,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 32, weight: .medium)
        )
        coverView.tintColor = configuration.accentColor
        coverView.backgroundColor = configuration.accentColor.withAlphaComponent(0.15)
        chevron.transform = configuration.isExpanded ? CGAffineTransform(rotationAngle: .pi) : .identity
        alpha = configuration.isHighlighted ? 0.75 : 1
        setNeedsLayout()
    }
}

/// Sample item model for `MacroListKitWaterfallViewController`.
struct MacroWaterfallItem: Hashable, Identifiable {
    let id: Int
    var title: String
    var detailUnit: String
    var baseRepeatCount: Int
    var symbolName: String
    var accentColor: UIColor
    var imageAspectRatio: CGFloat
    var isExpanded = false

    func subtitle(for axis: ListAxis) -> String {
        if axis == .horizontal {
            return isExpanded ? "\(detailUnit) \(detailUnit)" : detailUnit
        }
        let count = baseRepeatCount + (isExpanded ? 3 : 0)
        return Array(repeating: detailUnit, count: count).joined(separator: "\n\n")
    }

    func configuration(for axis: ListAxis) -> MacroWaterfallCardConfiguration {
        MacroWaterfallCardConfiguration(
            title: title,
            subtitle: subtitle(for: axis),
            symbolName: symbolName,
            accentColor: accentColor,
            imageAspectRatio: imageAspectRatio,
            axis: axis,
            isExpanded: isExpanded
        )
    }

    struct RefreshToken: Hashable, Sendable {
        let title: String
        let detailUnit: String
        let baseRepeatCount: Int
        let imageAspectRatio: CGFloat
        let axis: ListAxis
        let isExpanded: Bool
    }

    func refreshToken(for axis: ListAxis) -> RefreshToken {
        RefreshToken(
            title: title,
            detailUnit: detailUnit,
            baseRepeatCount: baseRepeatCount,
            imageAspectRatio: imageAspectRatio,
            axis: axis,
            isExpanded: isExpanded
        )
    }

    @MainActor
    static func samples(localizer: Localizer) -> [Self] {
        let models = ContentConfigurationModel.localizedMockData(localizer: localizer)
        let ratios: [CGFloat] = [4.0 / 3.0, 1.0, 3.0 / 4.0]
        return (0..<24).map { id in
            let base = models[id % models.count]
            return Self(
                id: id,
                title: base.title,
                detailUnit: base.detail,
                baseRepeatCount: 1 + (id % 3),
                symbolName: base.imageName,
                accentColor: base.themeColor,
                imageAspectRatio: ratios[id % ratios.count]
            )
        }
    }
}

/// Demonstrates `ListKit`'s `WaterfallLayout` cell sizing in both `.vertical` and `.horizontal`
/// scroll directions using a generic `UICollectionViewCell` and a `@QuickLayout` `UIContentView`.
final class MacroListKitWaterfallViewController: LocalizedQuickLayoutHostingController {

    override var localizedTitleKey: String? {
        "demo.contentConfiguration.macroWaterfall.title"
    }

    private(set) var collectionView: UICollectionView!
    private(set) var items: [MacroWaterfallItem] = []
    private(set) var currentAxis: ListAxis = .vertical

    private let localizer: Localizer
    private let directionControl = MacroWaterfallSegmentedControl(items: ["", ""])
    private let controlsBackground: UIVisualEffectView = {
        if #available(iOS 26.0, *) {
            let background = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            background.cornerConfiguration = .uniformCorners(radius: .fixed(0))
            return background
        }
        return UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    }()

    private lazy var adapter = CollectionListAdapter<Int>(collectionView: collectionView)

    convenience init() {
        self.init(localizer: .live)
    }

    init(localizer: Localizer) {
        self.localizer = localizer
        super.init(nibName: nil, bundle: nil)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
    }

    required init?(coder: NSCoder) {
        localizer = .live
        super.init(coder: coder)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
    }

    override var body: Layout {
        collectionView
            .resizable()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                VStack(spacing: 6) {
                    directionControl
                        .resizable(axis: .horizontal)
                        .frame(maxWidth: 320)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .safeAreaPadding(.horizontal, 0)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { [weak self] height in
                    self?.additionalSafeAreaInsets.top = height
                }
                .padding(.top, max(0, view.safeAreaInsets.top - additionalSafeAreaInsets.top))
                .background { controlsBackground.resizable() }
            }
    }

    override func viewDidLoad() {
        directionControl.selectedSegmentIndex = 0
        directionControl.accessibilityIdentifier = "macroWaterfall.direction"
        directionControl.addTarget(self, action: #selector(directionControlChanged), for: .valueChanged)
        controlsBackground.isUserInteractionEnabled = false
        controlsBackground.accessibilityIdentifier = "macroWaterfall.controlsBackground"

        collectionView.backgroundColor = .systemGroupedBackground
        collectionView.accessibilityIdentifier = "macroWaterfall.collection"
        // CompositionalLayout 默认已在交叉轴按 .safeArea 避让安全区；
        // 这里仅在可滚动主轴附加安全区边距，避免交叉轴重复叠加导致双倍留白或越界可滚。
        collectionView.contentInsetAdjustmentBehavior = .scrollableAxes
        collectionView.collectionViewLayout = adapter.makeCompositionalLayout(
            configuration: .init(
                scrollDirection: currentAxis,
                interSectionSpacing: 12,
                contentInsetsReference: .safeArea
            )
        )

        super.viewDidLoad()
        setContentScrollView(collectionView, for: .top)
        view.backgroundColor = .systemGroupedBackground
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        guard collectionView != nil else { return }
        updateControls()
        let expandedByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.isExpanded) })
        items = MacroWaterfallItem.samples(localizer: localizer).map { sample in
            var item = sample
            item.isExpanded = expandedByID[item.id] ?? false
            return item
        }
        render()
    }

    override func reloadLayoutDirection(_ direction: UIUserInterfaceLayoutDirection) {
        super.reloadLayoutDirection(direction)
        guard collectionView != nil else { return }
        adapter.layoutDirection = direction == .rightToLeft ? .rightToLeft : .leftToRight
    }

    func setAxis(_ axis: ListAxis) {
        guard axis != currentAxis else { return }
        currentAxis = axis
        updateControls()
        if let layout = collectionView.collectionViewLayout as? UICollectionViewCompositionalLayout {
            let configuration = layout.configuration
            configuration.scrollDirection = axis == .horizontal ? .horizontal : .vertical
            layout.configuration = configuration
        }
        collectionView.layoutIfNeeded()
        resetScrollOffsetToStart()
        render(resetOffset: true)
    }

    func toggleItem(id: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isExpanded.toggle()
        UIView.performWithoutAnimation {
            render()
            collectionView.collectionViewLayout.invalidateLayout()
            collectionView.layoutIfNeeded()
            for cell in collectionView.visibleCells {
                cell.layoutIfNeeded()
            }
        }
    }

    // MARK: - Private

    private func resetScrollOffsetToStart() {
        let adjusted = collectionView.adjustedContentInset
        collectionView.setContentOffset(CGPoint(x: -adjusted.left, y: -adjusted.top), animated: false)
    }

    @objc private func directionControlChanged() {
        setAxis(directionControl.selectedSegmentIndex == 0 ? .vertical : .horizontal)
    }

    private func updateControls() {
        let isHorizontal = currentAxis == .horizontal
        directionControl.selectedSegmentIndex = isHorizontal ? 1 : 0
        directionControl.setTitle(localizer.text("demo.contentConfiguration.waterfall.vertical"), forSegmentAt: 0)
        directionControl.setTitle(localizer.text("demo.contentConfiguration.waterfall.horizontal"), forSegmentAt: 1)
        directionControl.accessibilityLabel = localizer.text("demo.contentConfiguration.waterfall.scrollDirection")
        directionControl.setTitleTextAttributes(
            [.font: UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traitCollection)],
            for: .normal
        )
        collectionView.showsHorizontalScrollIndicator = isHorizontal
        collectionView.showsVerticalScrollIndicator = !isHorizontal
        collectionView.alwaysBounceHorizontal = isHorizontal
        collectionView.alwaysBounceVertical = !isHorizontal
    }

    private func render(resetOffset: Bool = false) {
        let axis = currentAxis
        let currentItems = items
        adapter.apply(transaction: .disabled, completion: { [weak self] _ in
            guard let self else { return }
            UIView.performWithoutAnimation {
                self.collectionView.layoutIfNeeded()
                for cell in self.collectionView.visibleCells {
                    cell.layoutIfNeeded()
                }
                if resetOffset {
                    self.resetScrollOffsetToStart()
                }
            }
        }) {
            ListSection(0) {
                ForEach(currentItems, id: \.id) { item in
                    Row(item.id, model: item, cell: UICollectionViewCell.self) { cell, item, _ in
                        cell.contentConfiguration = item.configuration(for: axis)
                        var background = UIBackgroundConfiguration.clear()
                        background.backgroundColor = .secondarySystemGroupedBackground
                        background.cornerRadius = 12
                        cell.backgroundConfiguration = background
                    }
                    .onSelect { [weak self] context in
                        context.collectionView.deselectItem(at: context.indexPath, animated: false)
                        self?.toggleItem(id: item.id)
                    }
                    .refreshID(item.refreshToken(for: axis))
                    .refresh(when: .refreshIDChanges, scope: .allMatching, action: .reconfigure(layout: .invalidate))
                }
            } layout: {
                WaterfallLayout(tracks: [ListGridTrack(.adaptive(minimum: 160))])
                    .trackSpacing(12)
                    .lineSpacing(12)
                    .sectionInsets(.init(top: 12, leading: 16, bottom: 12, trailing: 16))
            }
        }
    }
}

private final class MacroWaterfallSegmentedControl: UISegmentedControl {
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        var measured = super.sizeThatFits(size)
        measured.height = max(44, measured.height)
        return measured
    }
}

@available(iOS 17.0, *)
#Preview {
    UINavigationController(rootViewController: MacroListKitWaterfallViewController())
}

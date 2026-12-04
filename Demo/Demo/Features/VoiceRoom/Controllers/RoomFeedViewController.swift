import AppLocalization
import ListKit
import QuickLayoutKit
import UIKit

/// 两个频道分别拥有集合视图和 ListKit 快照，共享大厅的房间会话。
final class RoomFeedViewController: QuickLayoutHostingController {
    typealias EnterRoom = (RoomListing, @escaping () -> UIView?) -> Void

    private let model: RoomLobbyViewModel
    private let feed: RoomLobbyViewModel.Feed
    var discoverRooms: (() -> Void)?
    private let enter: EnterRoom
    private let list = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
    private lazy var adapter = CollectionListAdapter<String>(collectionView: list)
    private var readingAnchor: (roomID: String, y: CGFloat)?
    private var rendered: (state: RoomLobbyViewModel.State, locale: String)?

    init(model: RoomLobbyViewModel, feed: RoomLobbyViewModel.Feed, enter: @escaping EnterRoom) {
        self.model = model
        self.feed = feed
        self.enter = enter
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override var body: Layout { list.resizable() }

    override func viewDidLoad() {
        super.viewDidLoad()
        list.collectionViewLayout = adapter.makeCompositionalLayout(configuration: .init(contentInsetsReference: .safeArea))
        list.backgroundColor = .systemBackground
        list.alwaysBounceVertical = true
        list.contentInsetAdjustmentBehavior = .scrollableAxes
        list.accessibilityIdentifier = "liveRoom.lobby.list." + feed.rawValue
        setContentScrollView(list, for: .top)
        setContentScrollView(list, for: .bottom)
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        refresh()
        restoreReadingPosition()
    }

    private func restoreReadingPosition() {
        guard let anchor = readingAnchor, let state = rendered?.state else { return }
        readingAnchor = nil
        guard let row = state.rooms.firstIndex(where: { $0.id == anchor.roomID }) else { return }
        list.layoutIfNeeded()
        let path = IndexPath(item: row, section: state.featuredRooms.isEmpty ? 0 : 1)
        guard let frame = list.layoutAttributesForItem(at: path)?.frame else { return }
        let top = -list.adjustedContentInset.top
        let bottom = max(top, list.contentSize.height - list.bounds.height + list.adjustedContentInset.bottom)
        let y = min(max(frame.minY - anchor.y, top), bottom)
        list.setContentOffset(CGPoint(x: list.contentOffset.x, y: y), animated: false)
    }

    private func open(_ room: RoomListing, from identity: AnyListIdentity) {
        enter(room) { [weak self] in
            guard let self, let path = adapter.indexPath(for: identity) else { return nil }
            return list.cellForItem(at: path)?.contentView
        }
    }

    func refresh() {
        guard isViewLoaded else { return }
        let state = model.state(for: feed)
        let locale = Localization.localizationController.locale.identifier
        guard rendered?.state != state || rendered?.locale != locale else { return }
        rendered = (state, locale)
        list.backgroundView = feed == .following && state.rooms.isEmpty ? emptyFollowingView() : nil
        let showsRoomHeading = feed == .discover && !state.rooms.isEmpty
        adapter.apply(transaction: .disabled) {
            if !state.featuredRooms.isEmpty {
                ListSection("featured") {
                    ForEach(state.featuredRooms, id: \.id) { room in
                        Row("featured." + room.id, model: room, cell: UICollectionViewCell.self) { [weak self] cell, room, context in
                            cell.isAccessibilityElement = false
                            cell.contentConfiguration = FeaturedRoomView.Configuration(room: room) { [weak self, identity = context.identity] room in
                                self?.open(room, from: identity)
                            }
                        }
                        .refreshID(locale)
                        .onSelect { [weak self] room, context in
                            context.collectionView.deselectItem(at: context.indexPath, animated: false)
                            self?.open(room, from: context.identity)
                        }
                    }
                }
                .selectionMode(.single)
                .layout {
                    EnvironmentLayout(layoutKey: "featured") { environment in
                        let traits = environment.traitCollection
                        let available = max(1, environment.container.effectiveContentSize.width - 18)
                        let width = traits.preferredContentSizeCategory.isAccessibilityCategory
                            ? min(available * 0.85, 360) : min(210, available * 0.41)
                        let height = max(width * 1.28, UIFontMetrics.default.scaledValue(for: 180, compatibleWith: traits))
                        GridLayout(tracks: 1)
                            .itemMainAxisSize(.fixed(width))
                            .crossAxisSize(.fixed(height))
                            .lineSpacing(10)
                            .orthogonalScrolling(.continuous)
                            .sectionInsets(.init(top: 12, leading: 18, bottom: 16, trailing: 18))
                    }
                }
            }
            ListSection("rooms") {
                ForEach(state.rooms, id: \.id) { room in
                    Row(model: room, cell: UICollectionViewListCell.self) { cell, room, _ in
                        Self.configure(cell, room: room)
                    }
                    .refreshID(locale)
                    .onSelect { [weak self] room, context in
                        context.collectionView.deselectItem(at: context.indexPath, animated: false)
                        guard let self else { return }
                        if let frame = list.layoutAttributesForItem(at: context.indexPath)?.frame {
                            readingAnchor = (room.id, frame.minY - list.contentOffset.y)
                        }
                        open(room, from: context.identity)
                    }
                }
            } supplementaries: {
                if showsRoomHeading {
                    SectionSupplementary(MainMenuSectionHeaderView.self, kind: UICollectionView.elementKindSectionHeader,
                                         elementID: "roomHeading") { header, _ in
                        header.configure(title: Localization.text("liveRoom.lobby.more"),
                                         identifier: "liveRoom.lobby.heading")
                    }
                    .refreshID(locale)
                }
            }
            .selectionMode(.single)
            .layout {
                EnvironmentLayout(layoutKey: showsRoomHeading) { environment in
                    let width = environment.container.effectiveContentSize.width
                    let columns = RoomLobbyLayout.columns(width: width, category: environment.traitCollection.preferredContentSizeCategory)
                    GridLayout(tracks: columns).itemMainAxisSize(.estimated(88))
                        .trackSpacing(16)
                        .sectionInsets(.init(top: 6, leading: 18, bottom: 18, trailing: 18))
                        .boundarySupplementaries {
                            if showsRoomHeading {
                                BoundarySupplementaryLayout(kind: UICollectionView.elementKindSectionHeader,
                                    size: .init(width: .fractionalWidth(1), height: .estimated(40)), alignment: .top)
                            }
                        }
                }
            }
        }
    }

    private func emptyFollowingView() -> UIView {
        let title = Localization.text("liveRoom.lobby.empty.title")
        let message = Localization.text("liveRoom.lobby.empty")
        let icon = UIImage(systemName: "heart.circle.fill")
        let action = UIAction { [weak self] _ in self?.discoverRooms?() }
        var button: UIButton.Configuration
        if #available(iOS 26.0, *) { button = .glass() } else { button = .tinted() }
        button.title = Localization.text("liveRoom.lobby.empty.browse")
        button.cornerStyle = .capsule
        button.baseForegroundColor = .systemPurple

        if #available(iOS 17.0, *) {
            var empty = UIContentUnavailableConfiguration.empty()
            empty.image = icon
            empty.imageProperties.tintColor = .systemPurple
            empty.text = title
            empty.secondaryText = message
            empty.button = button
            empty.buttonProperties.primaryAction = action
            return UIContentUnavailableView(configuration: empty)
        }

        let image = UIImageView(image: icon)
        image.tintColor = .systemPurple
        let heading = JournalLabel(.title2)
        let detail = JournalLabel(.body, color: .secondaryLabel)
        heading.text = title
        detail.text = message
        heading.textAlignment = .center
        detail.textAlignment = .center
        let browse = UIButton(configuration: button, primaryAction: action)
        return QuickLayoutView {
            VStack(spacing: 12) {
                image.resizable().frame(width: 50, height: 50)
                heading.resizable(axis: .horizontal)
                detail.resizable(axis: .horizontal)
                browse.padding(.top, 8)
            }
            .frame(maxWidth: 420)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private static func configure(_ cell: UICollectionViewListCell, room: RoomListing) {
        var content = UIListContentConfiguration.subtitleCell()
        content.image = UIImage(named: room.coverAssetName)
        content.imageProperties.maximumSize = CGSize(width: 68, height: 68)
        content.imageProperties.reservedLayoutSize = content.imageProperties.maximumSize
        content.imageProperties.cornerRadius = 14
        content.text = Localization.text(room.information.titleKey)
        let subtitle = Localization.text(room.information.subtitleKey)
        let audience = Localization.text("liveRoom.room.audience", room.audienceCount)
        content.secondaryText = "\(subtitle)\n\(audience)"
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.secondaryTextProperties.color = .secondaryLabel
        content.directionalLayoutMargins = .init(top: 9, leading: 0, bottom: 9, trailing: 0)
        cell.contentConfiguration = content
        cell.accessories = [.disclosureIndicator()]
        cell.accessibilityIdentifier = "liveRoom.lobby.join.\(room.id)"
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("发现房间") {
    RoomFeedViewController(model: VoiceRoomPreviewData.makeLobby(), feed: .discover, enter: { _, _ in })
}
#endif

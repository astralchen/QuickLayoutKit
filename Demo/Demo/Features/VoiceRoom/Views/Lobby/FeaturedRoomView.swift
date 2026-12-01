import QuickLayout
import QuickLayoutKit
import UIKit

/// 通用 UICollectionViewCell 承载配置；内容视图负责测量和进房按钮。
@QuickLayout
final class FeaturedRoomView: UIView, UIContentView {
    struct Configuration: UIContentConfiguration {
        let room: RoomListing
        let enter: (RoomListing) -> Void

        func makeContentView() -> UIView & UIContentView { FeaturedRoomView(configuration: self) }
        func updated(for state: UIConfigurationState) -> Self { self }
    }

    private var current: Configuration
    private let feature = JournalLabel(.headline, color: .white)
    private let title = JournalLabel(.largeTitle, color: .white)
    private let subtitle = JournalLabel(.subheadline, color: .white)
    private let audience = JournalLabel(.footnote, color: .white)
    private let button = UIButton(type: .system)
    private let shade = QuickLayoutLinearGradientView(colors: [.clear, .black.withAlphaComponent(0.68)])

    init(configuration: Configuration) {
        current = configuration
        super.init(frame: .zero)
        title.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 33, weight: .bold))
        title.accessibilityTraits.insert(.header)
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        clipsToBounds = true
        backgroundColor = .black
        layer.contentsGravity = .resizeAspectFill
        button.overrideUserInterfaceStyle = .dark
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            current.enter(current.room)
        }, for: .touchUpInside)
        apply()
    }

    required init?(coder: NSCoder) { nil }

    var configuration: UIContentConfiguration {
        get { current }
        set {
            guard let value = newValue as? Configuration else { return }
            current = value
            apply()
        }
    }

    func supports(_ configuration: UIContentConfiguration) -> Bool { configuration is Configuration }

    private func apply() {
        let room = current.room
        layer.contents = UIImage(named: room.coverAssetName)?.cgImage
        feature.text = Localization.text("liveRoom.lobby.featured")
        title.text = Localization.text(room.information.titleKey)
        subtitle.text = Localization.text(room.information.subtitleKey)
        audience.text = Localization.text("liveRoom.room.audience", room.audienceCount)
        var style: UIButton.Configuration
        if #available(iOS 26.0, *) {
            style = .glass()
        } else {
            style = .filled()
            style.baseBackgroundColor = UIColor.white.withAlphaComponent(0.22)
        }
        style.buttonSize = .large
        style.cornerStyle = .capsule
        style.baseForegroundColor = .white
        style.image = UIImage(systemName: "headphones")
        style.imagePadding = 8
        style.title = Localization.text("liveRoom.lobby.join")
        button.configuration = style
        button.accessibilityIdentifier = "liveRoom.lobby.join.\(room.id)"
        setNeedsLayout()
        invalidateIntrinsicContentSize()
    }

    var body: Layout {
        VStack(alignment: .leading, spacing: 6) {
            feature.resizable(axis: .horizontal).padding(.bottom, 76)
            title.resizable(axis: .horizontal)
            subtitle.resizable(axis: .horizontal)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    button.fixedSize(axis: .horizontal)
                    Spacer()
                    audience.fixedSize(axis: .horizontal)
                }
                VStack(alignment: .leading, spacing: 6) {
                    button
                    audience.resizable(axis: .horizontal)
                }
            }
            .padding(.top, 8)
        }
        .padding(22)
        .background { shade.resizable() }
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("精选房间") {
    let lobby = VoiceRoomPreviewData.makeLobby()
    return QuickLayoutHostingController {
        if let room = lobby.state(for: .discover).featured {
            FeaturedRoomView(configuration: .init(room: room, enter: { _ in })).resizable(axis: .horizontal)
        }
    }
}
#endif

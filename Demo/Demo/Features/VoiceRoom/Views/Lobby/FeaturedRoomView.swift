import QuickLayout
import QuickLayoutKit
import UIKit

/// 推荐卡整体作为一个可访问的进房入口。
@QuickLayout
final class FeaturedRoomView: UIView, UIContentView {
    struct Configuration: UIContentConfiguration {
        let room: RoomListing
        let enter: (RoomListing) -> Void

        func makeContentView() -> UIView & UIContentView { FeaturedRoomView(configuration: self) }
        func updated(for state: UIConfigurationState) -> Self { self }
    }

    private var current: Configuration
    private let title = JournalLabel(.headline, color: .white)
    private let subtitle = JournalLabel(.subheadline, color: .white.withAlphaComponent(0.86))
    private let audience = JournalLabel(.footnote, color: .white)
    private let headphones = UIImageView(image: UIImage(systemName: "headphones"))
    private let shade = QuickLayoutLinearGradientView(colors: [.clear, .black.withAlphaComponent(0.18), .black.withAlphaComponent(0.9)])

    init(configuration: Configuration) {
        current = configuration
        super.init(frame: .zero)
        title.numberOfLines = 2
        subtitle.numberOfLines = 1
        headphones.tintColor = .white
        headphones.contentMode = .scaleAspectFit
        isAccessibilityElement = true
        accessibilityTraits = .button
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        clipsToBounds = true
        backgroundColor = .black
        layer.contentsGravity = .resizeAspectFill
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

    override func accessibilityActivate() -> Bool {
        current.enter(current.room)
        return true
    }

    private func apply() {
        let room = current.room
        layer.contents = UIImage(named: room.coverAssetName)?.cgImage
        title.text = Localization.text(room.information.titleKey)
        subtitle.text = Localization.text(room.information.subtitleKey)
        audience.text = Localization.text("liveRoom.room.audience", room.audienceCount)
        accessibilityLabel = [title.text, subtitle.text, audience.text].compactMap { $0 }.joined(separator: ", ")
        accessibilityHint = Localization.text("liveRoom.lobby.join")
        accessibilityIdentifier = "liveRoom.lobby.join.\(room.id)"
        setNeedsLayout()
        invalidateIntrinsicContentSize()
    }

    var body: Layout {
        VStack(alignment: .leading, spacing: 3) {
            Spacer()
            title.resizable(axis: .horizontal)
            subtitle.resizable(axis: .horizontal)
            HStack(spacing: 4) {
                headphones.resizable().frame(width: 13, height: 13)
                audience.resizable(axis: .horizontal)
            }
            .padding(.top, 3)
        }
        .padding(12)
        .background { shade.resizable() }
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("精选房间") {
    let lobby = VoiceRoomPreviewData.makeLobby()
    return QuickLayoutHostingController {
        if let room = lobby.state(for: .discover).featuredRooms.first {
            FeaturedRoomView(configuration: .init(room: room, enter: { _ in })).frame(width: 162, height: 208)
        }
    }
}
#endif

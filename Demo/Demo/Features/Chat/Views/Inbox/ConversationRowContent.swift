import QuickLayout
import QuickLayoutKit
import UIKit

/// 会话行、置顶联系人及详情标题共用字母头像，昵称本地化后仍使用同一联系人的颜色。
@MainActor
enum ConversationAvatar {
    static func image(name: String, tint: UIColor, diameter: CGFloat) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        return UIGraphicsImageRenderer(size: size).image { renderer in
            let bounds = CGRect(origin: .zero, size: size)
            let context = renderer.cgContext
            context.addEllipse(in: bounds)
            context.clip()
            let colors = [tint.withAlphaComponent(0.62).cgColor, tint.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: diameter), options: [])
            }
            let initial = String(name.prefix(1))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: diameter * 0.47, weight: .medium),
                .foregroundColor: UIColor.white,
            ]
            let textSize = initial.size(withAttributes: attributes)
            initial.draw(at: CGPoint(x: (diameter - textSize.width) / 2, y: (diameter - textSize.height) / 2),
                         withAttributes: attributes)
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// 普通行按「信息」的层级排列姓名、时间与预览；置顶时以头像和姓名组成独立入口。
@QuickLayout
final class ConversationRowContent: UIView, UIContentView {
    struct Configuration: UIContentConfiguration {
        let contact: ChatContact
        let name: NSAttributedString
        let preview: String?
        let time: String
        let unread: Bool
        var muted = false
        let pinnedTile: Bool
        let showsChevron: Bool

        func makeContentView() -> UIView & UIContentView { ConversationRowContent(configuration: self) }
        func updated(for state: UIConfigurationState) -> Self { self }
    }

    private let avatar = UIImageView()
    private let name = UILabel()
    private let preview = UILabel()
    private let time = UILabel()
    private let dot = UIView()
    private let bell = UIImageView(image: UIImage(systemName: "bell.slash.fill"))
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.forward",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
    private var tile: Bool { appliedConfiguration.pinnedTile }
    private var avatarSize: CGFloat { tile ? 64 : 48 }

    /// 未读圆点预留固定宽度，已读后不移动头像。置顶状态把圆点叠放在头像前缘。
    var body: Layout {
        if tile {
            VStack(spacing: 5) {
                ZStack(alignment: .topLeading) {
                    avatar.resizable().frame(width: avatarSize, height: avatarSize)
                    dot.frame(width: 9, height: 9)
                }
                HStack(spacing: 3) {
                    name.fixedSize(axis: .vertical)
                    if !bell.isHidden { bell.frame(width: 13, height: 13) }
                }
            }.padding(6).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 0) {
                dot.frame(width: 9, height: 9).padding(.leading, 6).padding(.trailing, 5)
                avatar.resizable().frame(width: avatarSize, height: avatarSize).padding(.trailing, 10)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        name.frame(maxWidth: .infinity, alignment: .leading)
                        if !bell.isHidden { bell.frame(width: 14, height: 14) }
                        if !time.isHidden { time.fixedSize(axis: .horizontal) }
                        if !chevron.isHidden { chevron.frame(width: 8, height: 12) }
                    }
                    if !preview.isHidden { preview.fixedSize(axis: .vertical) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.trailing, 14).padding(.vertical, 10)
              .frame(minHeight: 76, alignment: .leading)
        }
    }

    init(configuration: Configuration) {
        appliedConfiguration = configuration
        super.init(frame: .zero)
        dot.backgroundColor = .systemBlue
        dot.layer.cornerRadius = 4.5
        preview.font = .preferredFont(forTextStyle: .subheadline)
        preview.textColor = .secondaryLabel
        time.font = .preferredFont(forTextStyle: .caption1)
        time.textColor = .secondaryLabel
        bell.tintColor = .secondaryLabel
        bell.contentMode = .scaleAspectFit
        chevron.tintColor = .tertiaryLabel
        chevron.contentMode = .scaleAspectFit
        for label in [name, preview, time] { label.adjustsFontForContentSizeCategory = true }
        apply(configuration)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var appliedConfiguration: Configuration

    var configuration: any UIContentConfiguration {
        get { appliedConfiguration }
        set {
            guard let next = newValue as? Configuration else { return }
            appliedConfiguration = next
            apply(next)
            invalidateIntrinsicContentSize()
        }
    }

    func supports(_ configuration: any UIContentConfiguration) -> Bool {
        configuration is Configuration
    }

    private func apply(_ item: Configuration) {
        name.font = .preferredFont(forTextStyle: tile ? .subheadline : .headline)
        name.textAlignment = tile ? .center : .natural
        name.attributedText = item.name
        preview.text = item.preview
        preview.isHidden = item.preview == nil
        preview.numberOfLines = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 0 : 2
        time.text = item.time
        time.isHidden = item.time.isEmpty
        bell.isHidden = !item.muted
        dot.backgroundColor = item.muted ? .tertiaryLabel : .systemBlue
        dot.alpha = item.unread ? 1 : 0
        chevron.isHidden = !item.showsChevron
        avatar.image = ConversationAvatar.image(name: item.name.string, tint: item.contact.tint, diameter: avatarSize)
        setNeedsLayout()
    }
}

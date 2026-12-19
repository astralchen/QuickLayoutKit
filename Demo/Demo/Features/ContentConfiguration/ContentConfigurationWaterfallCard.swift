import UIKit
import QuickLayout
import QuickLayoutKit

struct ContentConfigurationWaterfallItem: Equatable {
    let id: Int
    var revision = 0
    var isExpanded = false
    let model: ContentConfigurationModel
    let imageAspectRatio: CGFloat

    /// 在主 Actor 读取本地化文案并生成瀑布流示例数据。
    @MainActor
    static func samples(localizer: Localizer) -> [Self] {
        let models = ContentConfigurationModel.localizedMockData(localizer: localizer)
        let ratios: [CGFloat] = [1, 4.0 / 3, 3.0 / 4]
        return (0..<40).map { id in
            Self(id: id, model: models[id % models.count], imageAspectRatio: ratios[id % ratios.count])
        }
    }
}

/// 由瀑布流提供交叉轴约束，内容沿滚动方向自适应。
@QuickLayout
final class ContentConfigurationWaterfallCard: UIView, UIContentView {
    struct Configuration: UIContentConfiguration {
        var item: ContentConfigurationWaterfallItem
        let sizing: UICollectionViewWaterfallLayout.ItemSizing
        var isHighlighted = false

        func makeContentView() -> UIView & UIContentView {
            ContentConfigurationWaterfallCard(configuration: self)
        }

        func updated(for state: UIConfigurationState) -> Self {
            var result = self
            result.isHighlighted = (state as? UICellConfigurationState)?.isHighlighted ?? false
            return result
        }
    }

    let coverView = UIImageView()
    let titleLabel = LocalizedLabel()
    let detailLabel = LocalizedLabel()
    private var imageAspectRatio: CGFloat { appliedConfiguration.item.imageAspectRatio }
    private var sizing: UICollectionViewWaterfallLayout.ItemSizing { appliedConfiguration.sizing }

    var body: Layout {
        // 约束来自布局；估算主轴长度不进入内容测量。
        if sizing.horizontalFlexibility == .fullyFlexible {
            HStack(alignment: .center, spacing: 12) {
                coverView.resizable()
                    .frame(width: horizontalCoverHeight * imageAspectRatio, height: horizontalCoverHeight)
                // 先选择窄文本栏；行高不足时增加宽度，正文始终完整。只在 QuickLayout 内部评估候选布局。
                ViewThatFits(in: .vertical) {
                    textLayout.frame(width: 180)
                    textLayout.frame(width: 260)
                    textLayout.frame(width: 360)
                    textLayout.frame(width: 520)
                    textLayout
                }
            }
            .padding(12)
            .frame(height: sizing.constraint.height, alignment: .leading)
            .fixedSize(axis: .horizontal)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                coverView.resizable()
                    .aspectRatio(imageAspectRatio, contentMode: .fit)
                    .frame(width: sizing.constraint.width)
                textLayout
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(width: sizing.constraint.width, alignment: .leading)
            .frame(height: sizing.constraint.height.isFinite ? sizing.constraint.height : nil, alignment: .topLeading)
            .fixedSize(axis: sizing.verticalFlexibility == .fullyFlexible ? .vertical : [])
        }
    }

    private var horizontalCoverHeight: CGFloat { max(1, min(96, sizing.constraint.height - 24)) }

    private var textLayout: Layout {
        VStack(alignment: .leading, spacing: 6) {
            titleLabel
            detailLabel
        }
    }

    init(configuration: Configuration) {
        appliedConfiguration = configuration
        super.init(frame: .zero)
        coverView.contentMode = .center
        coverView.clipsToBounds = true
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.textColor = .secondaryLabel
        for label in [titleLabel, detailLabel] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }
        layer.cornerRadius = 12
        clipsToBounds = true
        apply(configuration)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var appliedConfiguration: Configuration

    var configuration: any UIContentConfiguration {
        get { appliedConfiguration }
        set {
            guard let next = newValue as? Configuration else { return }
            let previous = appliedConfiguration
            appliedConfiguration = next
            alpha = next.isHighlighted ? 0.75 : 1
            guard previous.item != next.item || previous.sizing != next.sizing else { return }
            apply(next)
        }
    }

    func supports(_ configuration: any UIContentConfiguration) -> Bool {
        configuration is Configuration
    }

    private func apply(_ configuration: Configuration) {
        let item = configuration.item
        coverView.layer.cornerRadius = sizing.horizontalFlexibility == .fullyFlexible ? 8 : 0
        titleLabel.text = item.model.title
        // 每组增加正文段落，展开后继续增加真实内容，不指定卡片高度。
        let repetitions = 1 + (item.id / 4) % 3 + (item.isExpanded ? 3 : 0)
        detailLabel.text = Array(repeating: item.model.detail, count: repetitions).joined(separator: sizing.horizontalFlexibility == .fullyFlexible ? " " : "\n\n")
        coverView.image = UIImage(
            systemName: item.model.imageName,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 40, weight: .medium)
        )
        coverView.tintColor = item.model.themeColor
        coverView.backgroundColor = item.model.themeColor.withAlphaComponent(0.15)
        backgroundColor = .secondarySystemGroupedBackground
        alpha = configuration.isHighlighted ? 0.75 : 1
        accessibilityIdentifier = "waterfall.card.\(item.id)"
        setNeedsLayout()
        invalidateIntrinsicContentSize()
    }
}

/// 装饰视图由布局注册并复用；不经过 data source 的 supplementary provider。
final class ContentConfigurationWaterfallBackground: UICollectionReusableView {
    static let elementKind = "waterfall.section.background"
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.systemIndigo.withAlphaComponent(0.08)
        layer.cornerRadius = 16
        isUserInteractionEnabled = false
        accessibilityIdentifier = "waterfall.section.background"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// 固定主轴长度的分组标题，内容布局继续使用 QuickLayoutKit。
final class ContentConfigurationWaterfallHeader: QuickLayoutCollectionReusableView {
    override func quickLayoutFlexibility(for axis: Axis) -> Flexibility {
        .fixedSize
    }

    private let titleLabel = LocalizedLabel()
    override var body: Layout {
        titleLabel.resizable().padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.textColor = .secondaryLabel
        isAccessibilityElement = true
        accessibilityTraits = .header
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func configure(title: String, direction: UIUserInterfaceLayoutDirection) {
        titleLabel.text = title
        titleLabel.textAlignment = .natural
        accessibilityLabel = title
        setNeedsQuickLayout()
    }
}

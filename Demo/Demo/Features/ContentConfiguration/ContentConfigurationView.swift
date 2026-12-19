//
//  ContentConfigurationView.swift
//  Demo
//
//  Created by Sondra on 2025/12/17.
//

import UIKit
import QuickLayout
import QuickLayoutKit

@QuickLayout
final class ContentConfigurationView: UIView, UIContentView {

    struct Configuration: UIContentConfiguration {
        var model: ContentConfigurationModel
        var cornerRadius: CGFloat = 0
        var isHighlighted = false
        var isSelected = false

        func makeContentView() -> UIView & UIContentView {
            ContentConfigurationView(configuration: self)
        }

        func updated(for state: UIConfigurationState) -> Self {
            guard let state = state as? UICellConfigurationState else {
                return self
            }
            var configuration = self
            configuration.isHighlighted = state.isHighlighted
            configuration.isSelected = state.isSelected
            return configuration
        }
    }

    let iconView = UIImageView()
    let titleLabel = LocalizedLabel()
    let detailLabel = LocalizedLabel()

    var body: Layout {
        HStack(alignment: .top, spacing: 8) {
            iconView
                .resizable()
                .aspectRatio(1, contentMode: .fit)
                .frame(width: 40)

            VStack(alignment: .leading, spacing: 4) {
                titleLabel
                detailLabel
            }
            Spacer()
        }
        .padding(12)
    }

    init(configuration: Configuration) {
        appliedConfiguration = configuration
        super.init(frame: .zero)

        iconView.backgroundColor = .systemPink.withAlphaComponent(0.2)
        iconView.contentMode = .scaleAspectFill
        iconView.layer.cornerRadius = 20
        iconView.clipsToBounds = true

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true

        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.numberOfLines = 0

        apply(configuration)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var appliedConfiguration: Configuration

    var configuration: any UIContentConfiguration {
        get { appliedConfiguration }
        set {
            guard let next = newValue as? Configuration else { return }
            let needsMeasurement = appliedConfiguration.model != next.model
            appliedConfiguration = next
            apply(next)
            if needsMeasurement { invalidateIntrinsicContentSize() }
        }
    }

    func supports(_ configuration: any UIContentConfiguration) -> Bool {
        configuration is Configuration
    }

    private func apply(_ configuration: Configuration) {
        let model = configuration.model
        titleLabel.text = model.title
        detailLabel.text = model.detail
        iconView.image = UIImage(systemName: model.imageName)
        iconView.tintColor = model.themeColor
        backgroundColor = configuration.isSelected
            ? .tertiarySystemGroupedBackground
            : .secondarySystemGroupedBackground
        layer.cornerRadius = configuration.cornerRadius
        clipsToBounds = true
        let contentAlpha: CGFloat = configuration.isHighlighted
            || configuration.isSelected ? 0.72 : 1
        iconView.alpha = contentAlpha
        titleLabel.alpha = contentAlpha
        detailLabel.alpha = contentAlpha
        setNeedsLayout()
    }
}

@available(iOS 17.0, *)
#Preview("简短") {
    previewContent(ContentConfigurationModel.mockData[0])
}

@available(iOS 17.0, *)
#Preview("节选") {
    previewContent(ContentConfigurationModel.mockData[1])
}

/// 在主 Actor 创建预览界面及其 UIKit 视图。
@MainActor
private func previewContent(
    _ model: ContentConfigurationModel
) -> QuickLayoutHostingController {
    let contentView = ContentConfigurationView(
        configuration: .init(model: model, cornerRadius: 8)
    )
    contentView.backgroundColor = .secondarySystemFill
    contentView.layer.cornerRadius = 8

    return QuickLayoutHostingController {
        contentView
            .padding(16)
    }
}

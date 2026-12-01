/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

import QuickLayout
import UIKit

/// A content configuration rendered by a `@QuickLayout` content view.
///
/// The same configuration works in `UITableViewCell` and `UICollectionViewCell`. Only the host cell's
/// sizing hook differs (see `QuickLayoutContentCells.swift`).
struct CardConfiguration: UIContentConfiguration, Hashable {
  var title: String
  var detail: String
  /// 两个列表都按条目 ID 保存展开状态。每次配置或复用 cell 时，从列表取回该条目的值。
  var isExpanded = false
  var imageName: String?
  var imageTint: UIColor?

  @MainActor
  func makeContentView() -> any UIView & UIContentView {
    CardContentView(configuration: self)
  }

  func updated(for state: any UIConfigurationState) -> CardConfiguration {
    self
  }
}

/// `@QuickLayout` lives here, on the content view. The cell stays generic.
///
/// Don't also put `@QuickLayout` on the cell. A cell's `bodyContainerView` is its `contentView`, and once
/// a configuration is set, `contentView` is this view. The cell's body would be inserted into this view,
/// and two bodies would be managing the same subviews.
@QuickLayout
final class CardContentView: UIView, UIContentView {
  let iconView = UIImageView()
  let titleLabel: UILabel = {
    let label = UILabel()
    label.font = .preferredFont(forTextStyle: .headline)
    label.adjustsFontForContentSizeCategory = true
    label.numberOfLines = 0
    return label
  }()

  let detailLabel: UILabel = {
    let label = UILabel()
    label.font = .preferredFont(forTextStyle: .subheadline)
    label.adjustsFontForContentSizeCategory = true
    label.textColor = .secondaryLabel
    return label
  }()

  private let chevronView: UIImageView = {
    let view = UIImageView()
    view.tintColor = .tertiaryLabel
    view.contentMode = .scaleAspectFit
    return view
  }()

  private var appliedConfiguration: CardConfiguration

  init(configuration: CardConfiguration) {
    appliedConfiguration = configuration
    super.init(frame: .zero)
    iconView.contentMode = .scaleAspectFit
    backgroundColor = .secondarySystemGroupedBackground
    layer.cornerRadius = 8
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
      guard let next = newValue as? CardConfiguration,
            next != appliedConfiguration else { return }
      appliedConfiguration = next
      apply(next)
      // 1. Re-evaluate `body` and re-apply frames, as with any @QuickLayout view.
      setNeedsLayout()

      // 2. iOS 16+: ask the table/collection view to re-measure the cell. This view is the cell's
      //    `contentView`, and UIKit resizes the cell when either the cell or its `contentView` calls this.
      //    It's coalesced, cheap for cells that aren't on screen, and does nothing on iOS 15.
      //    If `updated(for:)` ever returns visual-only changes (colors for highlighted or selected
      //    states), skip this call for those changes.
      // 上面的版本区别指 UIKit 自动调整 cell 高度。Demo 的 ListKit 刷新规则也会显式触发测高，
      // 因而 iOS 15 上点击卡片后，列表也会按新行数更新高度。
      invalidateIntrinsicContentSize()
    }
  }

  private func apply(_ configuration: CardConfiguration) {
    iconView.image = configuration.imageName.flatMap { UIImage(systemName: $0) }
    iconView.tintColor = configuration.imageTint
    titleLabel.text = configuration.title
    detailLabel.text = configuration.detail
    // 每次都设置行数和箭头，让复用后的视图反映当前条目的状态。
    detailLabel.numberOfLines = configuration.isExpanded ? 0 : 1
    detailLabel.lineBreakMode = configuration.isExpanded ? .byWordWrapping : .byTruncatingTail
    let symbol = configuration.isExpanded ? "chevron.up" : "chevron.down"
    chevronView.image = UIImage(systemName: symbol)
  }

  var body: Layout {
    HStack(alignment: .center, spacing: 12) {
      if appliedConfiguration.imageName != nil {
        iconView.resizable().frame(width: 40, height: 40)
      }
      VStack(alignment: .leading, spacing: 4) {
        titleLabel
        if !appliedConfiguration.detail.isEmpty {
          detailLabel
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      chevronView.resizable().frame(width: 16, height: 16)
    }
    .padding(16)
  }
}

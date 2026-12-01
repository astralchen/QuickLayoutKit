/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

import QuickLayout
import UIKit

// MARK: - Generic host cells for QuickLayout content configurations
//
// When a cell gets a `contentConfiguration`, UIKit replaces the cell's `contentView` with the view
// returned by `makeContentView()`. So, for a `@QuickLayout` content view, `cell.contentView` *is*
// the QuickLayout view.
//
// What the cell is still missing is a way to tell the table or collection view how tall it is. UIKit
// asks the *cell*, and the default answer comes from Auto Layout constraints (or the cell's own
// `sizeThatFits(_:)`). A QuickLayout content view has no constraints, and a plain cell's
// `sizeThatFits(_:)` doesn't know about it.
//
// These two cells close that gap and do nothing else: they have no body, no layout and no model. One
// of each can host every QuickLayout content configuration in the app. Content views that aren't
// QuickLayout views (for example `UIListContentConfiguration`) fall back to UIKit's default sizing.

/// Generic `UITableViewCell` for self-sizing rows whose content configuration is a `@QuickLayout` view.
final class QuickLayoutContentTableViewCell: UITableViewCell {
  /// `UITableView` calls this on the cell to measure rows that use `UITableView.automaticDimension`.
  override func systemLayoutSizeFitting(
    _ targetSize: CGSize,
    withHorizontalFittingPriority horizontalFittingPriority: UILayoutPriority,
    verticalFittingPriority: UILayoutPriority
  ) -> CGSize {
    guard contentView is any HasBody else {
      return super.systemLayoutSizeFitting(
        targetSize,
        withHorizontalFittingPriority: horizontalFittingPriority,
        verticalFittingPriority: verticalFittingPriority
      )
    }
    return quickLayoutCellSize(contentView: contentView, width: targetSize.width)
  }
}

/// Generic `UICollectionViewCell` for self-sizing items whose content configuration is a `@QuickLayout` view.
///
/// Measures height for the width the layout gives it. That's the usual vertical-list setup:
/// `.fractionalWidth(1)` or `.absolute(_)` width with an `.estimated(_)` height. The same override
/// works in a `UICollectionViewListCell` subclass if you need list accessories.
final class QuickLayoutContentCollectionViewCell: UICollectionViewCell {
  override func preferredLayoutAttributesFitting(
    _ layoutAttributes: UICollectionViewLayoutAttributes
  ) -> UICollectionViewLayoutAttributes {
    guard contentView is any HasBody,
          let attributes = layoutAttributes.copy() as? UICollectionViewLayoutAttributes
    else {
      return super.preferredLayoutAttributesFitting(layoutAttributes)
    }
    attributes.size = quickLayoutCellSize(contentView: contentView, width: layoutAttributes.size.width)
    return attributes
  }
}

private extension UIView {
  /// Measures a cell whose `contentView` is a QuickLayout view, for a fixed cell `width`.
  func quickLayoutCellSize(contentView: UIView, width: CGFloat) -> CGSize {
    // Lay the cell out first so `contentView.frame` is up to date. The content view can be smaller than
    // the cell when UIKit reserves space for accessories or editing controls.
    layoutIfNeeded()

    // 编辑控件或配件可能占用 cell 的部分空间。
    let horizontalInset = max(0, bounds.width - contentView.frame.width)
    let verticalInset = max(0, bounds.height - contentView.frame.height)
    let contentWidth = max(0, width - horizontalInset)
    // 列表决定宽度。允许内容沿纵向完整展开，再把内容区外的高度加回 cell。
    let measured = contentView.sizeThatFits(CGSize(width: contentWidth, height: .infinity))
    return CGSize(width: width, height: ceil(measured.height + verticalInset))
  }
}

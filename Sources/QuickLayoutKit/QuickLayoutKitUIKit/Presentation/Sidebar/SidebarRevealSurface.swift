import UIKit
import SwiftUI

/// 裁切位置固定的侧栏，让真实的呈现方视图移开并逐步露出侧栏。
@MainActor
final class SidebarRevealSurface {
    private let panelMask = UIView()
    private let aperture = UIView()
    private let cornerBackground = UIView()
    private let foregroundTint = UIView()
    private let shadow = UIView()
    private let shadowCaster = CALayer()
    private let shadowMask = CAShapeLayer()
    private let closeButton = UIButton(type: .system)
    private var restore: (() -> Void)?
    private var originalCornerRadius: CGFloat = 0
    private var originalCornerCurve: CALayerCornerCurve = .circular
    private var originalClipping = false

    init(onClose: @escaping @MainActor () -> Void) {
        panelMask.isOpaque = false
        aperture.backgroundColor = .black
        panelMask.addSubview(aperture)
        cornerBackground.isUserInteractionEnabled = false
        cornerBackground.accessibilityElementsHidden = true
        cornerBackground.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        foregroundTint.isUserInteractionEnabled = false
        foregroundTint.accessibilityElementsHidden = true
        foregroundTint.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shadow.isUserInteractionEnabled = false
        shadow.accessibilityElementsHidden = true
        shadowCaster.shadowColor = UIColor.black.cgColor
        shadowCaster.shadowOpacity = 1
        shadowCaster.shadowRadius = 12
        shadowCaster.shadowOffset = .zero
        shadowMask.fillRule = .evenOdd
        shadow.layer.addSublayer(shadowCaster)
        shadow.layer.mask = shadowMask

        closeButton.accessibilityIdentifier = "QuickLayoutKit.Sidebar.close"
        closeButton.accessibilityLabel = String(localized: "Close Sidebar", table: "Sidebar", bundle: .module)
        closeButton.addAction(UIAction { _ in onClose() }, for: .touchUpInside)
    }

    func apply(progress: CGFloat, travel: CGFloat, onRight: Bool, radius: CGFloat?, shadowOpacity: CGFloat,
               container: UIView, presenter: UIView, dimmingTarget: UIView, panel: SidebarPanelSurface) {
        guard let content = panel.content else { return }
        prepare(container: container, presenter: presenter, panel: panel, content: content)
        let bounds = container.bounds
        let width = panel.bounds.width
        let offset = (onRight ? -travel : travel) * progress
        let visibleWidth = width * progress
        panelMask.frame = panel.bounds
        aperture.frame = CGRect(x: onRight ? width - visibleWidth : 0, y: 0,
                                width: visibleWidth, height: panel.bounds.height)
        panel.applyContentEffect(progress: progress, usesCard: radius != nil)
        presenter.clipsToBounds = radius != nil || originalClipping
        presenter.layer.cornerCurve = radius == nil ? originalCornerCurve : .continuous
        // 圆角在整个拖动中跟随同一张卡片，收起完成或取消展开后再恢复主页的原始轮廓。
        presenter.layer.cornerRadius = radius ?? originalCornerRadius
        cornerBackground.isHidden = radius == nil && travel == width
        updateSidebarColors(from: content, panel: panel)
        if foregroundTint.superview !== dimmingTarget {
            dimmingTarget.addSubview(foregroundTint)
        }
        foregroundTint.backgroundColor = dimmingTarget.backgroundColor ?? presenter.backgroundColor ?? .systemBackground
        foregroundTint.frame = dimmingTarget.bounds
        foregroundTint.alpha = radius == nil ? 0 : 0.55 * progress

        if let radius, shadowOpacity > 0 {
            let center = CGPoint(x: bounds.midX + offset, y: bounds.midY)
            updateShadow(size: bounds.size, center: center, radius: radius)
        }
        shadow.alpha = shadowOpacity * progress

        let peek = bounds.width - travel
        let hiddenX = onRight ? bounds.minX - peek : bounds.maxX
        let buttonX = hiddenX + (onRight ? peek : -peek) * progress
        closeButton.frame = CGRect(x: buttonX, y: bounds.minY, width: peek, height: bounds.height)
        closeButton.alpha = progress
        // 投影跨过侧栏与圆角补底的交界，在整片背景上连续渐变。
        container.bringSubviewToFront(shadow)
        container.bringSubviewToFront(closeButton)
    }

    func updateTap(enabled: Bool, visible: Bool) {
        closeButton.isUserInteractionEnabled = enabled
        closeButton.isAccessibilityElement = enabled
        closeButton.isHidden = !visible
    }

    func remove() {
        restore?()
        restore = nil
        closeButton.removeFromSuperview()
        shadow.removeFromSuperview()
        cornerBackground.removeFromSuperview()
        foregroundTint.removeFromSuperview()
    }

    private func updateSidebarColors(from content: UIView, panel: SidebarPanelSurface) {
        // 补底位于呈现方层级，动态色需要用侧栏的外观 traits 解析。
        let color = content.backgroundColor?.resolvedColor(with: content.traitCollection)
        cornerBackground.backgroundColor = color ?? UIColor.systemBackground.resolvedColor(with: content.traitCollection)
        panel.backgroundColor = color?.cgColor.alpha == 1 && content.alpha == 1 ? color : nil
    }

    private func updateShadow(size: CGSize, center: CGPoint, radius: CGFloat) {
        let padding = shadowCaster.shadowRadius * 3
        let rectangle = CGRect(x: padding, y: padding, width: size.width, height: size.height)
        let bounds = rectangle.insetBy(dx: -padding, dy: -padding)
        let outline = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rectangle).cgPath
        let outside = CGMutablePath()
        outside.addRect(bounds)
        outside.addPath(outline)

        shadow.bounds = bounds
        shadow.center = center
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadowCaster.frame = bounds
        shadowCaster.shadowPath = outline
        shadowMask.frame = bounds
        // 只保留卡片轮廓外的投影，避免透过主页的透明区域看到实心投影。
        shadowMask.path = outside
        CATransaction.commit()
    }

    private func prepare(container: UIView, presenter: UIView, panel: SidebarPanelSurface, content: UIView) {
        guard restore == nil else { return }
        let originalPanelMask = panel.mask
        let originalCurve = presenter.layer.cornerCurve
        let cornerRadius = presenter.layer.cornerRadius
        let originalClipping = presenter.clipsToBounds
        let accessibilityHidden = presenter.accessibilityElementsHidden
        let accessibilityModal = container.accessibilityViewIsModal
        originalCornerRadius = cornerRadius
        originalCornerCurve = originalCurve
        self.originalClipping = originalClipping

        let stopObservingColor: (() -> Void)?
        if #available(iOS 17, *) {
            let registration = content.registerForTraitChanges(UITraitCollection.systemTraitsAffectingColorAppearance) {
                [weak self, weak panel] (content: UIView, _: UITraitCollection) in
                guard let panel else { return }
                self?.updateSidebarColors(from: content, panel: panel)
            }
            stopObservingColor = { [weak content] in content?.unregisterForTraitChanges(registration) }
        } else {
            stopObservingColor = nil
        }

        restore = { [weak container, weak presenter, weak panel, weak panelMask] in
            stopObservingColor?()
            presenter?.layer.cornerRadius = cornerRadius
            presenter?.layer.cornerCurve = originalCurve
            presenter?.clipsToBounds = originalClipping
            presenter?.accessibilityElementsHidden = accessibilityHidden
            container?.accessibilityViewIsModal = accessibilityModal
            panelMask?.mask = nil
            panel?.mask = originalPanelMask
        }
        presenter.accessibilityElementsHidden = true
        container.accessibilityViewIsModal = true
        panel.mask = panelMask
        panelMask.mask = originalPanelMask
        if let parent = presenter.superview {
            cornerBackground.frame = parent.bounds
            // 补底位于主页背后，玻璃按钮可在主页层按系统方式合成。
            parent.insertSubview(cornerBackground, belowSubview: presenter)
        }
        container.addSubview(shadow)
        container.addSubview(closeButton)
    }
}

/// 侧栏的裁切区域保持固定，内部内容在最终档位宽度上布局和缩放。
@MainActor
final class SidebarPanelSurface: UIView {
    private let contentContainer = UIView()
    weak var content: UIView? {
        didSet {
            guard let content else { return }
            addSubview(contentContainer)
            contentContainer.addSubview(content)
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        contentContainer.bounds.size = bounds.size
        contentContainer.center = CGPoint(x: bounds.midX, y: bounds.midY)
        content?.bounds.size = bounds.size
        content?.center = CGPoint(x: contentContainer.bounds.midX, y: contentContainer.bounds.midY)
    }

    func applyContentEffect(progress: CGFloat, usesCard: Bool) {
        let recessed = usesCard ? 1 - progress : 0
        let scale: CGFloat = UIAccessibility.isReduceMotionEnabled ? 1 : 1 - 0.05 * recessed
        contentContainer.transform = CGAffineTransform(scaleX: scale, y: scale)
        contentContainer.alpha = 1 - 0.55 * recessed
    }
}

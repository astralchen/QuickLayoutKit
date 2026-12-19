import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct UnboundedProposalTests {
    @Test func measurementEntriesMatchQuickLayoutBeforeArithmetic() {
        let layouts: [any Layout] = [
            UIView().aspectRatio(2, contentMode: .fill),
            UIView().frame(idealWidth: 60, idealHeight: 32),
            UIView().frame(width: 22, height: 16).position(x: 4, y: 8),
            UIView().containerRelativeFrame(.horizontal) { length, _ in length / 2 },
            UIView().containerRelativeSize(.vertical) { length, _ in length / 2 },
            ContainerRelativeSize(.horizontal, length: { value, _ in value / 2 }) {
                UIView().containerRelativeSize(.horizontal)
            },
            UIView().safeAreaPadding(6),
            UIView().safeAreaInset(edge: .top) { UIView().frame(height: 12) },
            UIView().ignoresSafeArea(),
            GeometryReader { _ in UIView() },
            ViewThatFits { UIView().padding(6) },
            VGrid(columns: [.init(.flexible()), .init(.fixed(30))]) { UIView(); UIView() },
            HGrid(rows: [.init(.adaptive(minimum: 32))]) { UIView(); UIView() }
        ]
        for layout in layouts {
            for (width, height): (CGFloat, CGFloat) in [
                (.greatestFiniteMagnitude, 90), (120, .greatestFiniteMagnitude),
                (.greatestFiniteMagnitude, .greatestFiniteMagnitude)
            ] {
                let raw = CGSize(width: width, height: height)
                let ideal = CGSize(width: width == .greatestFiniteMagnitude ? .infinity : width,
                                   height: height == .greatestFiniteMagnitude ? .infinity : height)
                let expected = layout.sizeThatFits(ideal)
                #expect(layout.sizeThatFits(raw) == expected, "\(type(of: layout))")
                #expect(layout.layoutThatFits(raw).size == expected, "\(type(of: layout))")
                #expect(layout.sizeThatFits(ProposedSize(raw)) == expected)
                #expect(expected.width.isFinite && expected.height.isFinite)
            }
        }
    }

    @Test func invalidLengthsMatchQuickLayoutAtMeasurementEntries() {
        let layout = GeometryReader { _ in UIView() }
        for length: CGFloat in [.nan, -.infinity, -50] {
            let raw = CGSize(width: length, height: CGFloat.greatestFiniteMagnitude)
            let expected = CGSize(width: 0, height: 10)
            #expect(layout.sizeThatFits(raw) == expected)
            #expect(layout.sizeThatFits(ProposedSize(raw)) == expected)
            #expect(Divider().sizeThatFits(raw).width == 0)
        }
    }

    @Test func subviewsReceiveUnboundedLengthsBeforeApplyingInsets() {
        let layout = MeasurePaddedContent() { UIView().padding(4) }
        #expect(layout.sizeThatFits(.unspecified) == CGSize(width: 18, height: 18))
    }

    @Test func hostPublishesTheSameProposalToContainerAndContent() {
        let host = QuickLayoutView {
            UIView().frame(width: 80, height: 30)
                .containerRelativeFrame(.horizontal) { length, _ in length / 2 }
        }
        for width: CGFloat in [.infinity, .greatestFiniteMagnitude] {
            #expect(host.sizeThatFits(CGSize(width: width, height: 40)).width == 80)
        }
        #expect(host.sizeThatFits(CGSize(width: 120, height: 40)).width == 60)
    }

    @Test func scrollViewsUseContentForUnboundedViewport() {
        for axis: Axis in [.horizontal, .vertical] {
            let scroll = QuickLayoutScrollView(axis) { UIView().frame(width: 80, height: 30) }
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.contentInset = UIEdgeInsets(top: 3, left: 5, bottom: 7, right: 11)
            for length: CGFloat in [.infinity, .greatestFiniteMagnitude] {
                let size = CGSize(width: length, height: length)
                #expect(scroll.sizeThatFits(size) == CGSize(width: 96, height: 40))
                #expect(scroll.quick_layoutThatFits(size).size == CGSize(width: 96, height: 40))
            }
        }
    }

    @Test func listFittingRestoresOnlyBoundedRequiredAxes() {
        let views: [UIView] = [
            QuickLayoutCollectionViewCell { UIView().frame(width: 80, height: 30) },
            QuickLayoutTableViewCell { UIView().frame(width: 80, height: 30) },
            QuickLayoutTableViewHeaderFooterView { UIView().frame(width: 80, height: 30) }
        ]
        for view in views {
            func fit(_ size: CGSize) -> CGSize {
                view.systemLayoutSizeFitting(size, withHorizontalFittingPriority: .required,
                                             verticalFittingPriority: .required)
            }
            for length: CGFloat in [.infinity, .greatestFiniteMagnitude] {
                #expect(fit(CGSize(width: 160, height: length)) == CGSize(width: 160, height: 30))
                #expect(fit(CGSize(width: length, height: 60)) == CGSize(width: 80, height: 60))
                #expect(fit(CGSize(width: length, height: length)) == CGSize(width: 80, height: 30))
            }
        }
        let cell = QuickLayoutCollectionViewCell(frame: .zero)
        for flexibility: Flexibility in [.fixedSize, .partial, .fullyFlexible] {
            #expect(cell.quickLayoutSizeLimit(proposed: .greatestFiniteMagnitude, flexibility: flexibility) == .infinity)
        }
    }

    @Test func representableConvertsUnboundedAxesToFittingPriorities() {
        let controller = UIViewController()
        let probe = FittingProbe()
        controller.view = probe
        let view = QuickLayoutViewControllerRepresentable(controller)
        for length: CGFloat in [.infinity, .greatestFiniteMagnitude] {
            let result = view.sizeThatFits(CGSize(width: length, height: 40))
            #expect(result == CGSize(width: 80, height: 40))
            #expect(probe.target == CGSize(width: 0, height: 40))
            #expect(probe.horizontal == .fittingSizeLevel)
            #expect(probe.vertical == .required)
        }
    }
}

private struct MeasurePaddedContent: LayoutAlgorithm {
    func sizeThatFits(proposal: ProposedSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let request = ProposedSize(width: .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        return subviews[0].sizeThatFits(request)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: .zero, proposal: ProposedSize(bounds.size))
    }
}

private final class FittingProbe: UIView {
    var target = CGSize.zero
    var horizontal: UILayoutPriority = .defaultLow
    var vertical: UILayoutPriority = .defaultLow

    override func systemLayoutSizeFitting(_ targetSize: CGSize,
                                          withHorizontalFittingPriority horizontalFittingPriority: UILayoutPriority,
                                          verticalFittingPriority: UILayoutPriority) -> CGSize {
        target = targetSize
        horizontal = horizontalFittingPriority
        vertical = verticalFittingPriority
        return CGSize(width: 80, height: 70)
    }
}

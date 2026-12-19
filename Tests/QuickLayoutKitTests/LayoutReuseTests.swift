import QuickLayoutKit
@testable import QuickLayoutKitUIKit
import Testing
import UIKit

@MainActor
struct LayoutReuseTests {
    @Test func flexibleFrameKeepsLayoutValuesAndMeasuresOnce() {
        let view = ProposalView()
        let layout = view.layoutPriority(3)
            .layoutValue(key: SampleKey.self, value: 42)
            .frame(minWidth: 20, idealWidth: 70, maxWidth: 100, idealHeight: 60, alignment: .bottomTrailing)
        #expect(layout._layoutValue(for: SampleKey.self) == 42)
        #expect(layout.quick_layoutPriority() == 3)
        #expect(layout.quick_flexibility(for: .horizontal) == .partial)
        #expect(layout.quick_flexibility(for: .vertical) == view.quick_flexibility(for: .vertical))
        #expect(layout.views() == [view])
        let node = layout.layoutThatFits(CGSize(width: CGFloat.infinity, height: 35), layoutDirection: .rightToLeft)
        #expect(view.proposals == [CGSize(width: 70, height: 35)])
        #expect(node.size == CGSize(width: 70, height: 10))
        #expect(node.children.first?.position == .zero)
    }

    @Test func infiniteMinimumUsesQuickLayoutFrameSemantics() {
        let view = ProposalView()
        let layout = view.frame(minWidth: .infinity, idealWidth: .infinity, idealHeight: 60, maxHeight: 80,
                                alignment: .bottomTrailing)
        let node = layout.layoutThatFits(CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        #expect(view.proposals == [CGSize(width: CGFloat.infinity, height: 60)])
        let reference = FlexibleFrameElement(
            child: ProposalView(), minWidth: .infinity, maxWidth: nil,
            minHeight: nil, maxHeight: 80, alignment: .bottomTrailing
        ).layoutThatFits(CGSize(width: CGFloat.infinity, height: 60))
        #expect(node.size == reference.size)
        #expect(node.children.first?.position == reference.children.first?.position)
    }

    @Test func idealSizeUsesQuickLayoutProposalRules() {
        let view = ProposalView()
        let layout = view.frame(idealWidth: .greatestFiniteMagnitude, idealHeight: 25)
        #expect(layout.sizeThatFits(.unspecified) == CGSize(width: 20, height: 10))
        #expect(view.proposals == [CGSize(width: CGFloat.infinity, height: 25)])
    }

    @Test func idealMeasurementsOnlyReleaseSelectedAxes() {
        let view = ProposalView()
        let size = CGSize(width: 90, height: 40)
        let layout = ViewThatFits(in: .vertical) { view; UIView() }
        _ = layout.sizeThatFits(size)
        #expect(view.proposals == [CGSize(width: 90, height: CGFloat.infinity), size])
        let pane = view.splitArrangementFixedLayoutSize(horizontal: true, vertical: false)
        #expect(pane.arrangementRange(axis: .horizontal, available: 90, proposal: size).ideal == 20)
        #expect(pane.arrangementRange(axis: .vertical, available: 40, proposal: size).ideal == nil)
        #expect(view.proposals.count == 3)
        #expect(view.proposals.last == CGSize(width: CGFloat.infinity, height: 40))
    }

    @Test func selectionSkipsRedundantIdealMeasurements() {
        let view = ProposalView()
        let proposal = CGSize(width: CGFloat.infinity, height: 40)
        for axes: AxisSet in [[], .horizontal] {
            view.proposals.removeAll()
            let layout = ViewThatFits(in: axes) { view; UIView() }
            _ = layout.sizeThatFits(proposal)
            #expect(view.proposals == [proposal])
        }
    }

    @Test func fallbackBackgroundStaysBehindSharedControl() {
        let button = UIButton()
        let background = UIView()
        let overlay = UIView()
        overlay.isUserInteractionEnabled = false
        let host = QuickLayoutView {
            ViewThatFits(in: .horizontal) {
                button.resizable().frame(width: 240, height: 44)
                button.resizable().frame(width: 120, height: 44)
                    .background { background.resizable() }
                    .overlay { overlay.resizable() }
            }
        }
        for width: CGFloat in [120, 240, 120] {
            host.frame.size = CGSize(width: width, height: 44)
            host.setNeedsLayout()
            host.layoutIfNeeded()
            #expect(host.subviews == [background, button, overlay])
            #expect(button.frame.width == width)
            #expect(background.frame.width == (width == 120 ? 120 : 0))
            #expect(host.hitTest(CGPoint(x: 8, y: 22), with: nil) === button)
        }
    }

    @Test func horizontalResizePreservesRTLLeadingEdgeAndManualScroll() {
        let scroll = QuickLayoutScrollView(.horizontal) {
            UIView().frame(width: 1200, height: 40)
        }
        scroll.semanticContentAttribute = .forceRightToLeft
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentInset = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 16)
        scroll.frame.size = CGSize(width: 400, height: 40)
        scroll.scrollTo(.leading, animated: false)
        scroll.layoutIfNeeded()
        for width: CGFloat in [700, 320] {
            scroll.frame.size.width = width
            scroll.layoutIfNeeded()
            #expect(scroll.contentOffset.x == 1200 - width + 16)
        }
        scroll.contentOffset.x = 150
        scroll.layoutIfNeeded()
        scroll.frame.size.width = 500
        scroll.layoutIfNeeded()
        #expect(scroll.contentOffset.x == 150)
    }

    @Test func typedForEachMapsSubclassViewsOnceInOrder() {
        let buttons = [UIButton(), UIButton()]
        var mapped: [UIButton] = []
        let layout = HStack {
            ForEach(buttons) { (button: UIButton) in
                mapped.append(button)
                return button.frame(width: 20, height: 10)
            }
        }
        #expect(layout.views() == buttons)
        #expect(layout.sizeThatFits(.unspecified) == CGSize(width: 40, height: 10))
        #expect(mapped == buttons)
    }
}

private enum SampleKey: LayoutValueKey {
    static let defaultValue = 0
}

private final class ProposalView: UIView {
    var proposals: [CGSize] = []

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        proposals.append(size)
        return CGSize(width: 20, height: 10)
    }
}

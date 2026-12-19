import QuickLayout
import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct ViewThatFitsGuideTests {
    @Test func selectedGuidesMatchQuickLayoutInParentStack() {
        let guide = HorizontalAlignment(FitGuide.self)
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            for width: CGFloat in [100, 300] {
                for fallbackGuide: CGFloat? in [nil, 7] {
                    let views = [UIView(), UIView(), UIView()]
                    func candidate(_ view: UIView, wide: Bool) -> any QuickLayout.Layout {
                        let cell = view.resizable().frame(width: wide ? 200 : 40, height: 20)
                        guard let value = wide ? 12 : fallbackGuide else { return cell }
                        return cell.alignmentGuide(guide) { _ in value }
                    }
                    let sibling = views[2].resizable().frame(width: 20, height: 20)
                    let chosen = candidate(UIView(), wide: width == 300)
                    let selector = ViewThatFits(in: .horizontal) {
                        candidate(views[0], wide: true)
                        candidate(views[1], wide: false)
                    }
                        .alignmentGuide(VerticalAlignment.top) { $0[guide] }
                    let actual = HStack(alignment: .top) { selector; sibling }
                    let aligned = AlignmentGuideElement(child: chosen, verticalAlignment: .top) { $0[guide] }
                    let reference = StackElement.horizontalStack(children: [aligned, sibling], alignment: .top)
                    let proposal = CGSize(width: width, height: 200)
                    let node = actual.layoutThatFits(proposal, layoutDirection: direction)
                    let expected = reference.layoutThatFits(proposal, layoutDirection: direction)
                    #expect(node.size == expected.size)
                    #expect(node.children.map(\.position) == expected.children.map(\.position))
                    actual._applyFrame(CGRect(origin: .zero, size: node.size), alignment: .topLeading,
                                       layoutDirection: direction, cachedLayout: node)
                    #expect(views[width == 100 ? 0 : 1].bounds.size == .zero)
                    #expect(views[width == 100 ? 1 : 0].frame.origin == expected.children[0].position)
                }
            }
        }
    }
}

private enum FitGuide: AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { 42 }
}

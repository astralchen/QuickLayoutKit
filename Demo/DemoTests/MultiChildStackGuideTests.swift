import QuickLayout
import QuickLayoutKitCore
import Testing
import UIKit

private typealias MultiHorizontal = QuickLayout.HorizontalAlignment
private typealias MultiVertical = QuickLayout.VerticalAlignment

@MainActor
@Suite(.serialized)
struct MultiChildStackGuideTests {
    @Test func customDefaultsAndExplicitValuesMatchQuickLayout() {
        for rtl in [false, true] {
            for guideIndex in 0..<4 {
                for explicitMode in 0..<3 {
                    for spacing: CGFloat in [0, 11] {
                        compare(rtl: rtl, guideIndex: guideIndex, explicitMode: explicitMode,
                                      spacing: spacing, nested: false)
                    }
                }
            }
        }
    }

    @Test func cachedNestedStacksPreserveExplicitGuideAggregation() {
        for rtl in [false, true] {
            for guideIndex in 0..<4 {
                for explicitMode in 0..<3 {
                    compare(rtl: rtl, guideIndex: guideIndex, explicitMode: explicitMode,
                                  spacing: 7, nested: true)
                }
            }
        }
    }

    private func actualCell(view: UIView, index: Int, guide: MultiHorizontal,
                            explicitMode: Int) -> any QuickLayout.Layout {
        let child = view.resizable().frame(width: index == 0 ? 40 : 70, height: index == 0 ? 20 : 30)
        if explicitMode == 2 || (explicitMode == 1 && index == 0) {
            let offset: CGFloat = index == 0 ? -17 : 23
            return child.alignmentGuide(guide) { $0[guide] + offset }
        }
        return child
    }

    private func compare(rtl: Bool, guideIndex: Int, explicitMode: Int, spacing: CGFloat, nested: Bool) {
        let actualGuide: MultiHorizontal = [
            .init(MultiConstantGuide.self), .init(MultiNegativeGuide.self),
            .init(MultiOutsideGuide.self), .init(MultiDerivedGuide.self)
        ][guideIndex]
        let references = [UIView(), UIView(), UIView()]
        let views = [UIView(), UIView(), UIView()]
        let cells = (0..<2).map { index in
            actualCell(view: references[index], index: index, guide: actualGuide, explicitMode: explicitMode)
        }
        var reference: any QuickLayout.Layout = StackElement.verticalStack(
            children: cells, spacing: spacing, alignment: actualGuide)
        var actual: any QuickLayout.Layout = QuickLayoutKitCore.VStack(alignment: actualGuide, spacing: spacing) {
            for index in 0..<2 {
                actualCell(view: views[index], index: index, guide: actualGuide, explicitMode: explicitMode)
            }
        }
        let direction: QuickLayout.LayoutDirection = rtl ? .rightToLeft : .leftToRight
        let proposal = CGSize(width: 400, height: 400)
        if nested {
            // 先缓存内层栈，再从外层读取自定义参考线；默认值不能混入显式值的平均数。
            actual = MultiStackCachedNode(child: actual,
                                          node: actual.layoutThatFits(proposal, layoutDirection: direction))
                .alignmentGuide(MultiVertical.top) { $0[actualGuide] }
            let first = actual
            actual = QuickLayoutKitCore.HStack(alignment: .top) {
                first
                views[2].resizable().frame(width: 13, height: 10)
            }
            let aligned = AlignmentGuideElement(child: reference, verticalAlignment: .top) { $0[actualGuide] }
            reference = StackElement.horizontalStack(
                children: [aligned, references[2].resizable().frame(width: 13, height: 10)], alignment: .top)
        }
        let node = actual.layoutThatFits(proposal, layoutDirection: direction)
        let expected = reference.layoutThatFits(proposal, layoutDirection: direction)
        #expect(node.size == expected.size)
        let bounds = CGRect(origin: .zero, size: expected.size)
        actual._applyFrame(bounds, alignment: .topLeading, layoutDirection: direction, cachedLayout: node)
        reference._applyFrame(bounds, alignment: .topLeading, layoutDirection: direction, cachedLayout: expected)
        #expect(views.map(\.frame) == references.map(\.frame))
    }
}

private enum MultiConstantGuide: QuickLayout.AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { 42 }
}
private enum MultiNegativeGuide: QuickLayout.AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { -17 }
}
private enum MultiOutsideGuide: QuickLayout.AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { 120 }
}
private enum MultiDerivedGuide: QuickLayout.AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { context[MultiHorizontal.leading] + 5 }
}
private struct MultiStackCachedNode: QuickLayout.Layout {
    let child: Element
    let node: LayoutNode
    func quick_layoutThatFits(_ proposedSize: CGSize) -> LayoutNode { node }
    func quick_flexibility(for axis: QuickLayout.Axis) -> Flexibility { child.quick_flexibility(for: axis) }
    func quick_layoutPriority() -> CGFloat { child.quick_layoutPriority() }
    func quick_extractViewsIntoArray(_ views: inout [UIView]) { child.quick_extractViewsIntoArray(&views) }
}

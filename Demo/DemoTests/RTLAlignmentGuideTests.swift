import QuickLayout
import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct RTLAlignmentGuideTests {
    private let proposal = CGSize(width: 240, height: 160)

    @Test func parentStackFramesMatchQuickLayout() {
        let guides: [HorizontalAlignment] = [
            .leading, .center, .trailing, .init(RTLCustomGuide.self), .init(ConstantCustomGuide.self)
        ]
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            for guide in guides {
                for offset: CGFloat in [-80, -17, 0, 17, 80] {
                    for mode in 0...5 {
                        let views = [UIView(), UIView()]
                        let references = [UIView(), UIView()]
                        func makeStack(_ content: [UIView], upstream: Bool) -> StackElement {
                            func stack(_ children: [any Element]) -> StackElement {
                                if upstream {
                                    return StackElement.verticalStack(children: children, spacing: 7, alignment: guide)
                                }
                                return VStack(alignment: guide, spacing: 7) { for child in children { child } }
                            }
                            var item: any QuickLayout.Layout = content[0].resizable().frame(width: 40, height: 20)
                            if mode == 3 { item = stack([item]) }
                            let value: @Sendable (ElementDimensions) -> CGFloat = { dimensions in
                                mode == 4 ? offset : dimensions[guide] + offset
                            }
                            if upstream {
                                item = AlignmentGuideElement(child: item, horizontalAlignment: guide, computeValue: value)
                            } else {
                                item = item.alignmentGuide(guide, computeValue: value)
                            }
                            if mode == 5 { item = stack([item]) }
                            if mode == 2 { item = item.frame(width: 80, height: 40, alignment: .bottomTrailing).padding(.leading, 7) }
                            if mode > 0 && mode != 4 {
                                item = item.alignmentGuide(VerticalAlignment.center) { $0[guide] / 2 }
                                    .alignmentGuide(guide) { $0[guide] + 3 }
                            }
                            return stack([item, content[1].resizable().frame(width: 70, height: 30)])
                        }
                        let stack = makeStack(views, upstream: false)
                        let reference = makeStack(references, upstream: true)
                        let node = stack.layoutThatFits(proposal, layoutDirection: direction)
                        let expected = reference.layoutThatFits(proposal, layoutDirection: direction)
                        #expect(node.size == expected.size)
                        #expect(node.children.map(\.position) == expected.children.map(\.position))
                        let bounds = CGRect(origin: .zero, size: expected.size)
                        stack._applyFrame(bounds, alignment: .topLeading, layoutDirection: direction, cachedLayout: node)
                        reference._applyFrame(bounds, alignment: .topLeading, layoutDirection: direction, cachedLayout: expected)
                        #expect(views.map(\.frame) == references.map(\.frame))
                    }
                }
            }
        }
    }

    @Test func verticalGuidesSurviveHorizontalStackReversal() {
        let guides: [VerticalAlignment] = [.top, .center, .bottom, .init(ConstantCustomGuide.self)]
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            for guide in guides {
                for offset: CGFloat in [-80, -17, 0, 17, 80] {
                    let item = UIView().frame(width: 40, height: 20).alignmentGuide(guide) { $0[guide] + offset }
                    let single = HStack(alignment: guide) { item }
                    let sibling = UIView().frame(width: 70, height: 30)
                    let stack = HStack(alignment: guide, spacing: 23) { single; sibling }
                    let inner = StackElement.horizontalStack(children: [item], alignment: guide)
                    let expected = StackElement.horizontalStack(children: [inner, sibling], spacing: 23, alignment: guide)
                    let node = stack.layoutThatFits(proposal, layoutDirection: direction)
                    let reference = expected.layoutThatFits(proposal, layoutDirection: direction)
                    #expect(node.size == reference.size)
                    #expect(node.children.map(\.position) == reference.children.map(\.position))
                }
            }
        }
    }

    @Test func guideClosureReadsPhysicalLeadingInCurrentDirection() {
        let child = UIView().frame(width: 40, height: 20).alignmentGuide(HorizontalAlignment.leading) {
            $0[HorizontalAlignment.leading] + (LayoutContext.layoutDirection == .rightToLeft ? 10 : 20)
        }
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            LayoutContext.$layoutDirection.withValue(direction) {
                let node = child.layoutThatFits(proposal)
                #expect(node.dimensions[HorizontalAlignment.leading] == (direction == .rightToLeft ? 50 : 20))
            }
        }
    }
}

private enum RTLCustomGuide: AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { context.width / 2 }
}

private enum ConstantCustomGuide: AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { 42 }
}

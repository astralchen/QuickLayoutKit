import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct LayoutRuleTests {
    @Test func stackGuidesFollowQuickLayoutWithoutExtraChildren() {
        let guide = HorizontalAlignment(PhysicalGuide.self)
        let box = EmptyLayout().frame(width: 40, height: 16)
        let sibling = EmptyLayout().frame(width: 75, height: 20)
        let proposal = CGSize(width: 140, height: 90)
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            for value: CGFloat in [-12, 8, 63] {
                let reference = AlignmentGuideElement(child: box, horizontalAlignment: guide) { _ in value }
                for single in [true, false] {
                    let actual = VStack(alignment: guide, spacing: 6) {
                        EmptyLayout().frame(width: 40, height: 16).alignmentGuide(guide) { _ in value }
                        if !single { EmptyLayout().frame(width: 75, height: 20) }
                    }
                    let children: [any Element] = single ? [reference] : [reference, sibling]
                    let expected = StackElement.verticalStack(children: children, spacing: 6, alignment: guide)
                    let result = actual.layoutThatFits(proposal, layoutDirection: direction)
                    let upstream = expected.layoutThatFits(proposal, layoutDirection: direction)
                    #expect(actual.children.count == children.count)
                    #expect(result.size == upstream.size)
                    #expect(result.children.map(\.position) == upstream.children.map(\.position))
                    #expect(result.dimensions[guide] == upstream.dimensions[guide])
                }
            }
        }
    }

    @Test func emptyDirectionalGridsUseQuickLayoutEmptyGridRules() {
        let reference = GridElement(rows: [], alignment: .center, horizontalSpacing: 0, verticalSpacing: 0)
        let grids: [any Layout] = [
            VGrid(columns: [.init(.fixed(100))]) {},
            HGrid(rows: [.init(.adaptive(minimum: 20))]) {},
            HGrid(rows: []) { UIView() },
            VGrid(columns: []) { UIView() }
        ]
        for grid in grids {
            for axis in [Axis.horizontal, .vertical] {
                #expect(grid.quick_flexibility(for: axis) == reference.quick_flexibility(for: axis))
            }
            #expect(grid.views().isEmpty)
            for proposal in [CGSize.zero, CGSize(width: 100, height: 150), CGSize(width: CGFloat.infinity, height: CGFloat.infinity)] {
                #expect(grid.sizeThatFits(proposal) == reference.sizeThatFits(proposal))
            }
        }
    }

    @Test func gridMeasurementUsesQuickLayoutRowDirectionInsideVerticalStacks() {
        let divider = Divider()
        let vertical = VGrid(columns: [.init(.fixed(80))]) { divider }
        let horizontal = HGrid(rows: [.init(.fixed(80))]) { divider }
        let grids: [(any Layout, Bool)] = [(vertical, true), (horizontal, false)]
        for (grid, isVertical) in grids {
            let proposal = CGSize(width: isVertical ? 80 : CGFloat.infinity, height: isVertical ? CGFloat.infinity : 80)
            let reference = GridElement(rows: [GridRowElement(children: [divider], alignment: nil)],
                                        alignment: .center, horizontalSpacing: 0, verticalSpacing: 0)
            let expected = reference.quick_layoutThatFits(proposal)
            let parent = StackElement.verticalStack(children: [grid], alignment: .center)
            let node = parent.quick_layoutThatFits(proposal)
            let size = CGSize(width: isVertical ? 80 : expected.size.width, height: expected.size.height)
            #expect(node.size == size)
        }
        let withSpacer = VGrid(columns: [.init(.fixed(80))]) { Spacer(12) }
        #expect(withSpacer.sizeThatFits(CGSize(width: 80, height: 100)).height == 0)
    }

    @Test func gridPlacesCustomGuidesLikeQuickLayoutFrames() {
        let guide = HorizontalAlignment(PhysicalGuide.self)
        let alignment = Alignment(horizontal: guide, vertical: .center)
        let view = UIView()
        let box = view.frame(width: 20, height: 10)
        let item = box.alignmentGuide(guide) { _ in 4 }
        let grid = VGrid(columns: [.init(.fixed(100), alignment: alignment)]) { item }
        let reference = FixedFrameElement(
            child: AlignmentGuideElement(child: box, horizontalAlignment: guide) { _ in 4 },
            width: 100, height: 10, alignment: alignment
        )
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 10)
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            let expected = reference.layoutThatFits(bounds.size, layoutDirection: direction)
            grid.applyFrame(bounds, alignment: .topLeading, layoutDirection: direction)
            #expect(view.frame.origin == expected.children.first?.position)
        }
    }

    @Test func hiddenAlternativesCannotChangeTheSelectedFrame() {
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            for width: CGFloat in [40, 100] {
                let first = UIView()
                let second = UIView()
                let fits = ViewThatFits(in: .horizontal) {
                    first.frame(width: 80, height: 30)
                        .alignmentGuide(HorizontalAlignment.leading) { _ in -15 }
                        .alignmentGuide(VerticalAlignment.top) { _ in -6 }
                    second.frame(width: 30, height: 20)
                        .alignmentGuide(HorizontalAlignment.leading) { _ in 60 }
                        .alignmentGuide(VerticalAlignment.top) { _ in 45 }
                }
                let proposal = CGSize(width: width, height: 90)
                let node = fits.layoutThatFits(proposal, layoutDirection: direction)
                let firstFits = width >= 80
                let expected = firstFits ? CGSize(width: 80, height: 30) : CGSize(width: 30, height: 20)
                #expect(node.size == expected)
                #expect(node.children.first?.position == .zero)
                #expect(node.dimensions[HorizontalAlignment.leading] == (firstFits ? -15 : 60))
                #expect(node.dimensions[VerticalAlignment.top] == (firstFits ? -6 : 45))
                fits._applyFrame(CGRect(origin: .zero, size: expected), alignment: .center,
                                 layoutDirection: direction, cachedLayout: node)
                #expect((firstFits ? first : second).frame == CGRect(origin: .zero, size: expected))
                #expect((firstFits ? second : first).bounds.size == .zero)
            }
        }
    }

    @Test func scrollCrossAxisUsesBodyFlexibilityAndQuickLayoutSpacing() {
        for horizontal in [false, true] {
            let axis: Axis = horizontal ? .horizontal : .vertical
            let cross: Axis = horizontal ? .vertical : .horizontal
            let empty = QuickLayoutScrollView(axis) {}
            let fixed = QuickLayoutScrollView(axis) { UIView().frame(width: 50, height: 35) }
            let partial = QuickLayoutScrollView(axis) { UIView().frame(maxWidth: 50, maxHeight: 35) }
            let flexible = QuickLayoutScrollView(axis) { UIView() }
            for scroll in [empty, fixed, partial, flexible] {
                #expect(scroll.quick_flexibility(for: axis) == .fullyFlexible)
                #expect(scroll.quick_flexibility(for: cross) == scroll.body.quick_flexibility(for: cross))
            }
            let box = EmptyLayout().frame(width: 40, height: 25)
            func stack(_ child: any Element) -> StackElement {
                let children: [any Element] = [box, child, box]
                return horizontal
                    ? StackElement.verticalStack(children: children, spacing: 8, alignment: .center)
                    : StackElement.horizontalStack(children: children, spacing: 8, alignment: .center)
            }
            let proposal = CGSize(width: horizontal ? 0 : 120, height: horizontal ? 120 : 0)
            let result = stack(empty).quick_layoutThatFits(proposal)
            let expected = stack(EmptyLayout()).quick_layoutThatFits(proposal)
            #expect(result.size == expected.size)
            #expect(result.children.map(\.position) == expected.children.map(\.position))
        }
    }

    @Test func metadataPreservesSpacerSpacing() {
        let spacer = Spacer(12)
        let decorated: [any Element] = [
            spacer.layoutValue(key: Marker.self, value: 1),
            spacer.zIndex(2),
            spacer.coordinateSpace(.named("scope")),
            spacer.onGeometryChange(for: CGSize.self, of: { $0.size }, action: { _ in }),
            spacer.contentMargins(.horizontal, nil),
            spacer.arrangementViewStyle(.automatic),
            spacer.containerRelativeSize([]),
            spacer.containerRelativeFrame([]),
            ContainerRelativeSize(.horizontal) { spacer.tag("gap") }
        ]
        for axis in [Axis.horizontal, .vertical] {
            func measure(_ middle: any Element) -> CGSize {
                let box = EmptyLayout().frame(width: 20, height: 20)
                let children = [box, middle, box]
                let stack = axis == .horizontal
                    ? StackElement.horizontalStack(children: children, spacing: 7, alignment: .center)
                    : StackElement.verticalStack(children: children, spacing: 7, alignment: .center)
                return stack.sizeThatFits(CGSize(width: 120, height: 120))
            }
            let expected = measure(spacer.tag("reference"))
            for element in decorated {
                #expect(measure(element) == expected, "\(type(of: element))")
            }
        }
    }

    @Test func customLayoutKeepsPriorityLocalToEachContainer() {
        let child = UIView().layoutPriority(8)
        let container = PriorityProbe() { child }
        let reference = ZStack { child }
        #expect(container.quick_layoutPriority() == reference.quick_layoutPriority())
        #expect(container.layoutPriority(4).quick_layoutPriority() == 4)
        #expect(container.sizeThatFits(.unspecified).width == 8)
        let empty = PriorityProbe() { EmptyLayout() }
        #expect(empty.quick_layoutPriority() == ZStack { EmptyLayout() }.quick_layoutPriority())
    }

    @Test func directionalGridsPreserveTaggedNodesAndPositions() {
        let view = UIView()
        let content = view.tag("view").frame(width: 20, height: 10).padding(4).tag("outer")
        let proxy = EmptyLayout().frame(width: 10, height: 6).tag("viewless")
        let grids: [any Layout] = [
            VGrid(columns: [.init(.fixed(40))]) { content; proxy },
            HGrid(rows: [.init(.fixed(40))]) { content; proxy }
        ]
        for grid in grids {
            for direction in [LayoutDirection.leftToRight, .rightToLeft] {
                let node = grid.layoutThatFits(CGSize(width: 80, height: 80), layoutDirection: direction)
                var tags: [String: CGRect] = [:]
                func collect(_ node: LayoutNode, origin: CGPoint) {
                    if let tag = node.tag {
                        #expect(tags[tag] == nil)
                        tags[tag] = CGRect(origin: origin, size: node.size)
                    }
                    for child in node.children {
                        collect(child.layout, origin: CGPoint(x: origin.x + child.position.x,
                                                             y: origin.y + child.position.y))
                    }
                }
                collect(node, origin: .zero)
                grid.applyFrame(CGRect(origin: .zero, size: node.size), alignment: .topLeading,
                                layoutDirection: direction)
                #expect(tags["view"] == view.frame)
                #expect(tags["outer"] == view.frame.insetBy(dx: -4, dy: -4))
                #expect(tags["viewless"]?.size == CGSize(width: 10, height: 6))
                #expect(grid.views() == [view])
            }
        }
    }
}

private enum PhysicalGuide: AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { 13 }
}

private enum Marker: LayoutValueKey {
    static let defaultValue = 0
}

private struct PriorityProbe: LayoutAlgorithm {
    func sizeThatFits(proposal: ProposedSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: subviews[0].priority, height: 10)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedSize, subviews: Subviews, cache: inout ()) {}
}

import QuickLayout
import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct SingleChildStackGuideTests {
    @Test func customGuidePreservesSingleChildBoundsAndOrigin() {
        let h = HorizontalAlignment(NativeStackGuide.self)
        let v = VerticalAlignment(NativeStackGuide.self)
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            for value: CGFloat? in [nil, 12, -17, 80] {
                let view = UIView()
                var child: any QuickLayout.Layout = view.resizable().frame(width: 40, height: 20)
                if let value {
                    child = child.alignmentGuide(h) { _ in value }.alignmentGuide(v) { _ in value }
                }
                for stack in [HStack(alignment: v) { child }, VStack(alignment: h) { child }] {
                    let node = stack.layoutThatFits(CGSize(width: 100, height: 100), layoutDirection: direction)
                    #expect(node.size == CGSize(width: 40, height: 20))
                    #expect(node.children.count == 1)
                    #expect(node.children.first?.position == .zero)
                    #expect(node.dimensions[h] == (value ?? 42))
                    #expect(node.dimensions[v] == (value ?? 42))
                    stack._applyFrame(CGRect(origin: .zero, size: node.size), alignment: .topLeading,
                                      layoutDirection: direction, cachedLayout: node)
                    #expect(view.frame == CGRect(origin: .zero, size: node.size))
                }
            }
        }
    }
}

private enum NativeStackGuide: AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { 42 }
}

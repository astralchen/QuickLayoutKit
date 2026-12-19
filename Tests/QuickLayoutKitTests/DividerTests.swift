import QuickLayoutKit
import SwiftUI
import Testing
import UIKit

@MainActor
struct DividerTests {
    private let proposal = CGSize(width: 180, height: 72)

    @Test func horizontalLineUsesSystemColorAndLeavesRoomForSpacing() {
        let divider = QuickLayoutKit.Divider()
        let pixel = 1 / max(1, divider.traitCollection.displayScale)
        #expect(divider.backgroundColor == .separator)
        #expect(!divider.isUserInteractionEnabled)
        #expect(!divider.isAccessibilityElement)
        #expect(divider.quick_flexibility(for: .horizontal) == .fullyFlexible)
        #expect(divider.quick_flexibility(for: .vertical) == .fixedSize)

        let stack = QuickLayoutKit.VStack(spacing: 8) {
            UIView().frame(width: 40, height: 20)
            divider.padding(.horizontal, 12)
            UIView().frame(width: 40, height: 20)
        }
        let layout = stack.quick_layoutThatFits(proposal)
        #expect(layout.size == CGSize(width: 180, height: 56 + pixel))
        stack.applyFrame(CGRect(origin: .zero, size: layout.size), alignment: .topLeading, layoutDirection: .leftToRight)
        #expect(divider.frame.origin == CGPoint(x: 12, y: 28))
        #expect(divider.bounds.size == CGSize(width: 156, height: pixel))
    }

    @Test func nearestStackControlsOrientationOnEachMeasurement() {
        let divider = QuickLayoutDivider()
        let pixel = 1 / max(1, divider.traitCollection.displayScale)
        let row = QuickLayoutKit.HStack { divider.padding(.vertical, 4) }
        #expect(row.quick_flexibility(for: .horizontal) == .fixedSize)
        #expect(row.quick_flexibility(for: .vertical) == .fullyFlexible)
        let stack = QuickLayoutKit.VStack { row }
        stack.applyFrame(CGRect(origin: .zero, size: proposal), alignment: .center, layoutDirection: .rightToLeft)
        #expect(divider.bounds.size == CGSize(width: pixel, height: 64))
        #expect(divider.sizeThatFits(proposal) == CGSize(width: 180, height: pixel))
    }

    @Test func unboundedLengthsUseQuickLayoutIdealSize() {
        let divider = QuickLayoutKit.Divider()
        let pixel = 1 / max(1, divider.traitCollection.displayScale)
        let column = QuickLayoutKit.VStack { divider }
        let row = QuickLayoutKit.HStack { divider }
        for length: CGFloat? in [nil, .infinity, .greatestFiniteMagnitude] {
            let unbounded = ProposedSize(width: length, height: length)
            #expect(divider.sizeThatFits(unbounded) == CGSize(width: 10, height: pixel))
            #expect(column.sizeThatFits(unbounded) == CGSize(width: 10, height: pixel))
            #expect(row.sizeThatFits(unbounded) == CGSize(width: pixel, height: 10))
            #expect(column.sizeThatFits(ProposedSize(width: 180, height: length)) == CGSize(width: 180, height: pixel))
            #expect(row.sizeThatFits(ProposedSize(width: length, height: 72)) == CGSize(width: pixel, height: 72))
        }
        for length: CGFloat in [.infinity, .greatestFiniteMagnitude] {
            let unbounded = CGSize(width: length, height: length)
            #expect(divider.sizeThatFits(unbounded) == column.sizeThatFits(unbounded))
            #expect(row.sizeThatFits(unbounded) == CGSize(width: pixel, height: 10))
        }
        #expect(divider.sizeThatFits(.zero) == CGSize(width: 0, height: pixel))
        #expect(divider.padding(.horizontal, 8).sizeThatFits(.infinity).width == 26)
        #expect(divider.fixedSize().sizeThatFits(.infinity).width == 10)
    }

    @Test func customLayoutUsesIdealSizeAndPlacesWithFiniteBounds() {
        let divider = QuickLayoutKit.Divider()
        let layout = DividerLayout() { DividerLayout() { divider } }
        #expect(layout.sizeThatFits(.infinity).width == 10)
        #expect(layout.sizeThatFits(.unspecified).width == 10)
        #expect(divider.bounds == .zero)
        layout.applyFrame(CGRect(origin: .zero, size: proposal))
        #expect(divider.bounds.width == 180)
        #expect(divider.frame.origin.x.isFinite)
    }

    @available(iOS 16.0, *)
    @Test func fixedSizeMatchesSwiftUIForIdealAndFiniteProposals() {
        let divider = QuickLayoutKit.Divider()
        let row = QuickLayoutKit.HStack {
            divider
            UIView().frame(width: 0, height: 36)
        }
        let column = QuickLayoutKit.VStack {
            divider
            UIView().frame(width: 48, height: 0)
        }
        let elements: [any QuickLayoutKit.Element] = [
            divider, divider.fixedSize(), divider.fixedSize(axis: .horizontal), divider.fixedSize(axis: .vertical),
            row, row.fixedSize(), row.fixedSize(axis: .horizontal), row.fixedSize(axis: .vertical),
            column, column.fixedSize(), column.fixedSize(axis: .horizontal), column.fixedSize(axis: .vertical)
        ]
        let nativeRow = SwiftUI.HStack(spacing: 0) {
            SwiftUI.Divider()
            Color.clear.frame(width: 0, height: 36)
        }
        let nativeColumn = SwiftUI.VStack(spacing: 0) {
            SwiftUI.Divider()
            Color.clear.frame(width: 48, height: 0)
        }
        for size in [ProposedSize.unspecified, ProposedSize(proposal),
                     ProposedSize(width: nil, height: 72), ProposedSize(width: 180, height: nil)] {
            let comparison = DividerComparison(
                requested: ProposedViewSize(width: size.width, height: size.height),
                expected: elements.map { $0.sizeThatFits(size) }
            ) {
                SwiftUI.Divider()
                SwiftUI.Divider().fixedSize()
                SwiftUI.Divider().fixedSize(horizontal: true, vertical: false)
                SwiftUI.Divider().fixedSize(horizontal: false, vertical: true)
                nativeRow
                nativeRow.fixedSize()
                nativeRow.fixedSize(horizontal: true, vertical: false)
                nativeRow.fixedSize(horizontal: false, vertical: true)
                nativeColumn
                nativeColumn.fixedSize()
                nativeColumn.fixedSize(horizontal: true, vertical: false)
                nativeColumn.fixedSize(horizontal: false, vertical: true)
            }
            let host = UIHostingController(rootView: comparison)
            #expect(host.sizeThatFits(in: proposal) == proposal)
        }
    }

    @available(iOS 16.0, *)
    @Test func finiteAndIdealSizesMatchSwiftUI() {
        let divider = QuickLayoutKit.Divider()
        let reference = UIHostingController(rootView: SwiftUI.Divider())
        let ideal = UIHostingController(rootView: SwiftUI.Divider().fixedSize())
        #expect(divider.sizeThatFits(proposal) == reference.sizeThatFits(in: proposal))
        #expect(divider.sizeThatFits(CGSize(width: CGFloat.infinity, height: 72)) == ideal.sizeThatFits(in: proposal))

        // 只让分割线贡献宽度，避免 UIHostingController 对整行宽度向上取整。
        let row = QuickLayoutKit.HStack(spacing: 0) {
            UIView().frame(width: 0, height: 24)
            divider
            UIView().frame(width: 0, height: 36)
        }
        let nativeRow = SwiftUI.HStack(spacing: 0) {
            Color.clear.frame(width: 0, height: 24)
            SwiftUI.Divider()
            Color.clear.frame(width: 0, height: 36)
        }
        let native = UIHostingController(rootView: nativeRow)
        let fixed = UIHostingController(rootView: nativeRow.fixedSize(horizontal: false, vertical: true))
        #expect(row.sizeThatFits(proposal) == native.sizeThatFits(in: proposal))
        let natural = row.fixedSize(axis: .vertical).quick_layoutThatFits(proposal)
        #expect(natural.children[1].layout.size.height == 10)
        let layout = row.idealLayout().fixedSize(axis: .vertical).quick_layoutThatFits(proposal)
        #expect(layout.size == fixed.sizeThatFits(in: proposal))
        #expect(layout.children[1].layout.size.height == 36)
    }
}

// 直接查询 SwiftUI 子视图，避免 UIHostingController 对返回尺寸做像素取整。
@available(iOS 16.0, *)
private struct DividerComparison: SwiftUI.Layout {
    let requested: ProposedViewSize
    let expected: [CGSize]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let native = subviews.map { $0.sizeThatFits(requested) }
        #expect(native == expected, "proposal: \(requested)")
        return proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
}

private struct DividerLayout: LayoutAlgorithm {
    func sizeThatFits(proposal: ProposedSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let dimensions = subviews[0].dimensions(in: proposal)
        return CGSize(width: dimensions.width, height: dimensions.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedSize, subviews: Subviews, cache: inout ()) {
        #expect(bounds.width.isFinite && bounds.height.isFinite)
        subviews[0].place(at: .zero, proposal: ProposedSize(bounds.size))
    }
}

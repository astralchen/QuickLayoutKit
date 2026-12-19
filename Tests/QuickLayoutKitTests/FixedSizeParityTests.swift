import QuickLayoutKit
import SwiftUI
import Testing
import UIKit

@MainActor
struct FixedSizeParityTests {
    @available(iOS 16.0, *)
    private func check<V: View>(_ name: String, _ element: any QuickLayoutKit.Element, _ reference: V) {
        let proposals: [ProposedSize] = [
            .init(width: 180, height: 120), .zero, .unspecified,
            .init(width: 30, height: 20), .init(width: nil, height: 120), .init(width: 180, height: nil)
        ]
        let axes: [AxisSet] = [.horizontal, .vertical, [.horizontal, .vertical]]
        let sizes = axes.map { axis in
            let fixed = element.fixedSize(axis: axis)
            // QuickLayout 的无穷大对应 SwiftUI 未指定的轴。两种无界输入在入口都应归一化。
            let unbounded = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
            let maximum = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            let ideal = fixed.sizeThatFits(.unspecified)
            #expect(fixed.sizeThatFits(unbounded) == ideal)
            #expect(fixed.sizeThatFits(maximum) == ideal)
            #expect(fixed.sizeThatFits(.infinity) == ideal)
            return proposals.map { fixed.sizeThatFits($0) }
        }
        let comparison = FixedSizeComparison(name: name, proposals: proposals, sizes: sizes) {
            reference.fixedSize(horizontal: true, vertical: false)
            reference.fixedSize(horizontal: false, vertical: true)
            reference.fixedSize()
        }
        let host = UIHostingController(rootView: comparison)
        #expect(host.sizeThatFits(in: CGSize(width: 180, height: 120)) == CGSize(width: 180, height: 120))
    }

    @available(iOS 16.0, *)
    @Test func framesAndModifiers() {
        let color = Color.clear
        check("color", UIView(), color)
        check("frame", UIView().frame(width: 52), color.frame(width: 52))
        check("flexible frame", UIView().frame(minWidth: 12, idealWidth: 55, maxWidth: 100, idealHeight: 32),
              color.frame(minWidth: 12, idealWidth: 55, maxWidth: 100, idealHeight: 32))
        check("padding", UIView().padding(6), color.padding(6))
        check("position", UIView().frame(width: 54, height: 42).position(x: 8, y: 12),
              color.frame(width: 54, height: 42).position(x: 8, y: 12))
        check("offset", UIView().offset(x: 3, y: 8), color.offset(x: 3, y: 8))
        check("overlay", UIView().overlay { UIView().frame(width: 90, height: 30) },
              color.overlay { color.frame(width: 90, height: 30) })
        check("background", UIView().background { UIView().frame(width: 80, height: 40) },
              color.background { color.frame(width: 80, height: 40) })
        check("aspect fit", UIView().aspectRatio(2, contentMode: .fit), color.aspectRatio(2, contentMode: .fit))
        check("aspect fill", UIView().aspectRatio(2, contentMode: .fill), color.aspectRatio(2, contentMode: .fill))
        check("scaledToFit", UIView().scaledToFit(), color.scaledToFit())
        check("scaledToFill", UIView().scaledToFill(), color.scaledToFill())
    }

    @available(iOS 16.0, *)
    @Test func containers() {
        let color = Color.clear
        let block = color.frame(width: 48, height: 24)
        let box = UIView().frame(width: 48, height: 24)
        check("ZStack", QuickLayoutKit.ZStack { box; UIView() }, SwiftUI.ZStack { block; color })
        check("HStack", QuickLayoutKit.HStack(spacing: 4) { box; UIView() },
              SwiftUI.HStack(spacing: 4) { block; color })
        check("VStack", QuickLayoutKit.VStack(spacing: 4) { box; UIView() },
              SwiftUI.VStack(spacing: 4) { block; color })
        check("spacer", QuickLayoutKit.HStack { box; QuickLayoutKit.Spacer(); UIView().frame(width: 48, height: 24) },
              SwiftUI.HStack(spacing: 0) { block; SwiftUI.Spacer(minLength: 0); block })
        check("GeometryReader", QuickLayoutKit.GeometryReader { _ in box }, SwiftUI.GeometryReader { _ in block })
        check("ViewThatFits", QuickLayoutKit.ViewThatFits { box; UIView() },
              SwiftUI.ViewThatFits { block; color })
        check("vertical scroll", QuickLayoutKit.ScrollView(QuickLayoutScrollView()) { box },
              SwiftUI.ScrollView { block })
        check("horizontal scroll", QuickLayoutKit.ScrollView(QuickLayoutScrollView(), .horizontal) { box },
              SwiftUI.ScrollView(.horizontal) { block })
    }

    @Test func fixedAxesUseIdealProposalsInsideQuickLayoutContainers() {
        let layouts: [any QuickLayoutKit.Layout] = [
            UIView().containerRelativeFrame(.horizontal),
            UIView().containerRelativeSize(.vertical) { value, _ in min(60, value) },
            UIView().safeAreaPadding(8),
            UIView().safeAreaInset(edge: .top, spacing: 3) { UIView().frame(height: 20) },
            HFlow(itemSpacing: 4) { UIView().frame(width: 60, height: 16); UIView().frame(width: 36, height: 22) },
            VFlow(itemSpacing: 4) { UIView().frame(width: 60, height: 16); UIView().frame(width: 36, height: 22) }
        ]
        let proposal = CGSize(width: 75, height: 92)
        for layout in layouts {
            for axes: AxisSet in [.horizontal, .vertical, [.horizontal, .vertical]] {
                let expected = layout.sizeThatFits(CGSize(
                    width: axes.contains(.horizontal) ? .infinity : proposal.width,
                    height: axes.contains(.vertical) ? .infinity : proposal.height
                ))
                let actual = layout.fixedSize(axis: axes).sizeThatFits(proposal)
                #expect(actual == expected)
                #expect(actual.width.isFinite && actual.height.isFinite)
            }
        }
    }

    @Test func spacerKeepsQuickLayoutSpacingAndMinimum() {
        let first = UIView().frame(width: 48, height: 24)
        let last = UIView().frame(width: 48, height: 24)
        let stack = QuickLayoutKit.HStack(spacing: 4) { first; QuickLayoutKit.Spacer(); last }
        let upstream = StackElement.horizontalStack(children: [first, QuickLayoutKit.Spacer(), last], spacing: 4, alignment: .center)
        for axes: AxisSet in [.horizontal, .vertical, [.horizontal, .vertical]] {
            for width: CGFloat in [0, 30, 180, .infinity, .greatestFiniteMagnitude] {
                let size = CGSize(width: width, height: 120)
                let expected = FixedSizeElement(child: upstream, horizontal: axes.contains(.horizontal),
                                                vertical: axes.contains(.vertical))
                #expect(stack.fixedSize(axis: axes).sizeThatFits(size) == expected.sizeThatFits(size))
            }
        }
        #expect(stack.fixedSize().sizeThatFits(.unspecified).width == 96)
    }

    @available(iOS 16.0, *)
    @Test func grids() {
        let color = Color.clear
        let block = color.frame(width: 48, height: 24)
        let box = UIView().frame(width: 48, height: 24)
        check("Grid", QuickLayoutKit.Grid(horizontalSpacing: 4, verticalSpacing: 6) {
            QuickLayoutKit.GridRow { box; UIView() }
            QuickLayoutKit.GridRow { UIView(); UIView().frame(width: 48, height: 24) }
        }, SwiftUI.Grid(horizontalSpacing: 4, verticalSpacing: 6) {
            SwiftUI.GridRow { block; color }
            SwiftUI.GridRow { color; block }
        })
        check("VGrid", VGrid(columns: [.init(.flexible(), spacing: 4), .init(.fixed(48))], spacing: 6) {
            UIView(); box; UIView()
        }, LazyVGrid(columns: [.init(.flexible(), spacing: 4), .init(.fixed(48))], spacing: 6) {
            color; block; color
        })
        check("HGrid", HGrid(rows: [.init(.flexible(), spacing: 4), .init(.fixed(24))], spacing: 6) {
            UIView(); box; UIView()
        }, LazyHGrid(rows: [.init(.flexible(), spacing: 4), .init(.fixed(24))], spacing: 6) {
            color; block; color
        })
    }
}

@available(iOS 16.0, *)
private struct FixedSizeComparison: SwiftUI.Layout {
    let name: String
    let proposals: [ProposedSize]
    let sizes: [[CGSize]]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        #expect(subviews.count == sizes.count)
        for (axis, view) in subviews.enumerated() {
            for (index, request) in proposals.enumerated() {
                let native = view.sizeThatFits(ProposedViewSize(width: request.width, height: request.height))
                let actual = sizes[axis][index]
                #expect(actual == native, "\(name) axis=\(axis) \(request)")
            }
        }
        return proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
}

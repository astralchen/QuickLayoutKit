import QuickLayout
import QuickLayoutKitCore
import SwiftUI
import Testing
import UIKit

private typealias QLAlignment = QuickLayout.Alignment
private typealias QLHorizontalAlignment = QuickLayout.HorizontalAlignment
private typealias QLVerticalAlignment = QuickLayout.VerticalAlignment

@MainActor
@Suite(.serialized)
struct DirectionalGridTests {
    @Test func defaultsAndEmptyContent() {
        let item = QuickLayoutKitCore.GridItem()
        #expect(item.size == .flexible())
        #expect(item.spacing == 0)
        #expect(item.alignment == nil)
        let empty = GridElement(rows: [], alignment: .center, horizontalSpacing: 0, verticalSpacing: 0)
        let proposal = CGSize(width: 300, height: 300)
        #expect(VGrid(columns: [item]) {}.sizeThatFits(proposal) == empty.sizeThatFits(proposal))
        #expect(HGrid(rows: [item]) {}.sizeThatFits(proposal) == empty.sizeThatFits(proposal))
        #expect(HGrid(rows: []) { UIView() }.views().isEmpty)
    }

    @Test func adaptiveBreakpointsAndIncompleteRows() {
        let views = (0..<7).map { _ in UIView() }
        let grid = VGrid(columns: [.init(.adaptive(minimum: 80), spacing: 10)], spacing: 12) {
            for view in views { view.resizable().frame(height: 30) }
        }
        for (width, columns) in [(169.0, 1), (170, 2), (259, 2), (260, 3), (350, 4)] {
            let size = grid.sizeThatFits(CGSize(width: width, height: 1000))
            grid.applyFrame(CGRect(origin: .zero, size: size), alignment: .topLeading, layoutDirection: .leftToRight)
            let cell = (width - CGFloat(columns - 1) * 10) / CGFloat(columns)
            #expect(abs(size.width - width) < 0.5)
            #expect(size.height == CGFloat((7 + columns - 1) / columns) * 42 - 12)
            for (index, view) in views.enumerated() {
                #expect(abs(view.frame.width - cell) < 0.5)
                #expect(abs(view.frame.minX - CGFloat(index % columns) * (cell + 10)) < 0.5)
                #expect(abs(view.frame.minY - CGFloat(index / columns) * 42) < 0.5)
            }
        }
        #expect(grid.views().map(ObjectIdentifier.init) == views.map(ObjectIdentifier.init))
    }

    @Test func defaultSpacingMatchesQuickLayoutGrid() {
        for horizontal in [false, true] {
            let views = (0..<4).map { _ in UIView() }
            let items: [QuickLayoutKitCore.GridItem] = [.init(.fixed(20)), .init(.fixed(20))]
            let grid: any QuickLayout.Layout = horizontal
                ? HGrid(rows: items) { for view in views { view.resizable().frame(width: 20, height: 20) } }
                : VGrid(columns: items) { for view in views { view.resizable().frame(width: 20, height: 20) } }
            #expect(grid.sizeThatFits(.zero) == CGSize(width: 40, height: 40))
            grid.applyFrame(CGRect(x: 0, y: 0, width: 40, height: 40), alignment: .topLeading,
                            layoutDirection: .leftToRight)
            for (index, view) in views.enumerated() {
                let column = horizontal ? index / 2 : index % 2
                let row = horizontal ? index % 2 : index / 2
                #expect(view.frame == CGRect(x: column * 20, y: row * 20, width: 20, height: 20))
            }
        }
    }

    @Test func spacingSanitizationMatchesQuickLayoutGrid() {
        for gap: CGFloat in [0, 12, -8, .infinity, -.infinity, .nan] {
            for horizontal in [false, true] {
                let items: [QuickLayoutKitCore.GridItem] = [
                    .init(.fixed(20), spacing: gap), .init(.fixed(20), spacing: gap)
                ]
                let views = (0..<4).map { _ in UIView() }
                let grid: any QuickLayout.Layout = horizontal
                    ? HGrid(rows: items, spacing: gap) { for view in views { view.resizable().frame(width: 20, height: 20) } }
                    : VGrid(columns: items, spacing: gap) { for view in views { view.resizable().frame(width: 20, height: 20) } }
                let referenceViews = (0..<4).map { _ in UIView() }
                let reference = GridElement(rows: [
                    GridRowElement(children: referenceViews.prefix(2).map { $0.resizable().frame(width: 20, height: 20) }, alignment: nil),
                    GridRowElement(children: referenceViews.suffix(2).map { $0.resizable().frame(width: 20, height: 20) }, alignment: nil)
                ], alignment: .topLeading, horizontalSpacing: gap, verticalSpacing: gap)
                let size = reference.sizeThatFits(.zero)
                #expect(grid.sizeThatFits(.zero) == size)
                let frame = CGRect(origin: .zero, size: size)
                grid.applyFrame(frame, alignment: .topLeading, layoutDirection: .leftToRight)
                reference.applyFrame(frame, alignment: .topLeading, layoutDirection: .leftToRight)
                for index in views.indices {
                    let referenceIndex = horizontal ? (index % 2) * 2 + index / 2 : index
                    #expect(views[index].frame == referenceViews[referenceIndex].frame)
                }
            }
        }
    }

    @Test func allContentIsBuiltOnceAndMeasuredOncePerProposal() {
        let counter = GridCounter()
        let grid = VGrid(columns: [.init(.flexible()), .init(.flexible())]) {
            for _ in 0..<9 {
                GridProbe(counter: counter)
                    .alignmentGuide(QLHorizontalAlignment.center) { $0[QLHorizontalAlignment.center] + 12 }
                    .alignmentGuide(QLVerticalAlignment.center) { $0[QLVerticalAlignment.center] - 9 }
            }
        }
        #expect(counter.builds == 9)
        _ = grid.sizeThatFits(CGSize(width: 300, height: 20))
        #expect(counter.measures == 9)
        _ = grid.sizeThatFits(CGSize(width: 200, height: 20))
        #expect(counter.builds == 9)
        #expect(counter.measures == 18)
    }

    @Test func internalTrackAlignmentDoesNotShiftSiblingViews() {
        let gridCell = UIView()
        let sibling = UIView()
        let layout = StackElement.verticalStack(children: [
            VGrid(columns: [.init(.fixed(60))]) { gridCell.resizable().frame(height: 20) },
            sibling.resizable().frame(width: 300, height: 20)
        ], spacing: 10, alignment: .leading)
        let size = layout.sizeThatFits(CGSize(width: 300, height: 500))
        #expect(size == CGSize(width: 300, height: 50))
        layout.applyFrame(CGRect(origin: .zero, size: size), alignment: .topLeading, layoutDirection: .leftToRight)
        #expect(sibling.frame.minX == 0)
        #expect(gridCell.frame.minX == 120)
    }

    /// 显式传入相同间距，使用原生 LazyVGrid / LazyHGrid 的实际 UIView 背景矩形作为基准。
    @Test func framesMatchSwiftUI() async {
        let configurations: [[QuickLayoutKitCore.GridItem]] = [
            [.init(.fixed(60)), .init(.fixed(90))],
            [.init(), .init()],
            [.init(.fixed(60), spacing: 17), .init(.flexible()), .init(.flexible())],
            [.init(.flexible(minimum: 40, maximum: 60)), .init(.flexible(minimum: 100))],
            [.init(.flexible(minimum: 200)), .init(.flexible(minimum: 20))],
            [.init(.adaptive(minimum: 70), spacing: 10)],
            [.init(.adaptive(minimum: 70, maximum: 80), spacing: 10)],
            [.init(.fixed(40), spacing: 5), .init(.adaptive(minimum: 60), spacing: 12)],
            [.init(.adaptive(minimum: 60), spacing: 10), .init(.flexible())],
            [.init(.adaptive(minimum: 400))],
            [.init(.fixed(70), alignment: .bottomTrailing), .init(.fixed(90), alignment: .topLeading)]
        ]
        for horizontal in [false, true] {
            for rtl in [false, true] {
                for (configuration, items) in configurations.enumerated() {
                    await compare(items: items, horizontal: horizontal, rtl: rtl,
                                  context: "configuration=\(configuration), horizontal=\(horizontal), rtl=\(rtl)")
                }
            }
        }
    }

    @Test func alignmentSpacingAndUnspecifiedSizeMatchSwiftUI() async {
        for horizontal in [false, true] {
            for alignment in 0..<3 {
                for rtl in [false, true] {
                    await compare(items: [.init(.fixed(70), spacing: 13), .init(.fixed(90))],
                                  horizontal: horizontal, rtl: rtl, alignmentIndex: alignment,
                                  fixedCross: true, lineSpacing: 0,
                                  context: "alignment=\(alignment), horizontal=\(horizontal), rtl=\(rtl)")
                }
            }
            for items: [QuickLayoutKitCore.GridItem] in [
                [.init(), .init()], [.init(.adaptive(minimum: 80))],
                [.init(.flexible(minimum: 40)), .init(.fixed(50))]
            ] {
                await compare(items: items, horizontal: horizontal, rtl: false, unspecifiedCross: true,
                              context: "unspecified, horizontal=\(horizontal), items=\(items)")
            }
            for width: CGFloat in [50, 170, 260, 500] {
                await compare(items: [.init(.adaptive(minimum: 80), spacing: 10)],
                              horizontal: horizontal, rtl: false, crossProposal: width,
                              context: "adaptive cross=\(width), horizontal=\(horizontal)")
            }
        }
    }

    @Test func emptySparseAndOverflowingGridsMatchSwiftUI() async {
        for horizontal in [false, true] {
            await compare(items: [.init(.adaptive(minimum: 60), spacing: 10)],
                          horizontal: horizontal, rtl: false, itemCount: 1, context: "single adaptive cell")
            await compare(items: [], horizontal: horizontal, rtl: false, context: "empty tracks")
            await compare(items: [.init(.fixed(200)), .init(.fixed(200))],
                          horizontal: horizontal, rtl: false, context: "fixed track overflow")
        }
    }

    @Test func mixedTrackLimitsAndFractionalProposalsMatchSwiftUI() async {
        let configurations: [[QuickLayoutKitCore.GridItem]] = [
            [.init(.flexible(minimum: 10, maximum: 60)), .init(.flexible(minimum: 10, maximum: 60))],
            [.init(.adaptive(minimum: 70, maximum: 80), spacing: 7), .init(.adaptive(minimum: 40, maximum: 50), spacing: 13)],
            [.init(.adaptive(minimum: 40), spacing: 7), .init(.fixed(60), spacing: 3), .init(.adaptive(minimum: 80), spacing: 13)],
            [.init(.flexible(minimum: 200)), .init(.flexible(minimum: 20))],
            [.init(.fixed(0)), .init(.flexible(minimum: 0, maximum: 0))],
            [.init(.adaptive(minimum: 50, maximum: 50), spacing: 0)],
            [.init(.fixed(70), spacing: 100)]
        ]
        for horizontal in [false, true] {
            for rtl in [false, true] {
                // 同一组轨道在 120 pt 时溢出，由包内测试直接对照 QuickLayout。
                await compare(items: [.init(.flexible(minimum: 10, maximum: 100), spacing: 9),
                                      .init(.flexible(minimum: 80, maximum: 120)), .init(.fixed(30))],
                              horizontal: horizontal, rtl: rtl, crossProposal: 301.5, itemCount: 11,
                              context: "mixed flexible tracks, horizontal=\(horizontal), RTL=\(rtl)")
                for (index, items) in configurations.enumerated() {
                    for width: CGFloat in [120, 301.5] {
                        await compare(items: items, horizontal: horizontal, rtl: rtl,
                                      crossProposal: width, itemCount: 11,
                                      context: "limits \(index), cross=\(width), horizontal=\(horizontal), RTL=\(rtl)")
                    }
                }
            }
        }
    }

    @Test func individualAlignmentsAndOversizedChildrenMatchSwiftUI() async {
        let alignments: [(QuickLayout.Alignment, SwiftUI.Alignment)] = [
            (.topLeading, .topLeading), (.top, .top), (.topTrailing, .topTrailing),
            (.leading, .leading), (.center, .center), (.trailing, .trailing),
            (.bottomLeading, .bottomLeading), (.bottom, .bottom), (.bottomTrailing, .bottomTrailing)
        ]
        for horizontal in [false, true] {
            for rtl in [false, true] {
                for (index, pair) in alignments.enumerated() {
                    await compare(items: [.init(.fixed(70), spacing: 13, alignment: pair.0),
                                          .init(.fixed(90), alignment: pair.0)],
                                  horizontal: horizontal, rtl: rtl, alignmentIndex: 0,
                                  cellCross: index.isMultiple(of: 2) ? 120 : 30,
                                  nativeAlignments: [pair.1, pair.1],
                                  context: "cell alignment=\(index), horizontal=\(horizontal), RTL=\(rtl)")
                }
            }
        }
    }

    @Test func cellGuidesMatchQuickLayoutFrames() throws {
        let guides: [(QLHorizontalAlignment, QLVerticalAlignment)] = [
            (.leading, .top), (.center, .top), (.trailing, .top),
            (.leading, .center), (.center, .center), (.trailing, .center),
            (.leading, .bottom), (.center, .bottom), (.trailing, .bottom),
            (.init(GridHorizontalGuide.self), .init(GridVerticalGuide.self))
        ]
        for horizontal in [false, true] {
            let size = horizontal ? CGSize(width: 30, height: 70) : CGSize(width: 70, height: 20)
            for (h, v) in guides {
                let alignment = QLAlignment(horizontal: h, vertical: v)
                for offset: CGFloat in [-12, 0, 12] {
                    let view = UIView()
                    let cell = view.resizable().frame(width: 30, height: 20)
                        .alignmentGuide(h) { $0[h] + offset }
                        .alignmentGuide(v) { $0[v] - offset }
                    let track = QuickLayoutKitCore.GridItem(.fixed(70), alignment: alignment)
                    let grid: any QuickLayout.Layout = horizontal
                        ? HGrid(rows: [track]) { cell }
                        : VGrid(columns: [track]) { cell }
                    let frame = FixedFrameElement(child: cell, width: size.width, height: size.height, alignment: alignment)
                    for direction: QuickLayout.LayoutDirection in [.leftToRight, .rightToLeft] {
                        let expected = frame.layoutThatFits(size, layoutDirection: direction)
                        let node = grid.layoutThatFits(size, layoutDirection: direction)
                        grid._applyFrame(CGRect(origin: .zero, size: size), alignment: .topLeading,
                                         layoutDirection: direction, cachedLayout: node)
                        #expect(node.size == expected.size)
                        let origin = try #require(expected.children.first?.position)
                        #expect(abs(view.frame.minX - origin.x) < 1e-9)
                        #expect(abs(view.frame.minY - origin.y) < 1e-9)
                    }
                }
            }
        }
    }

    @Test func parentStackUsesOnlyTheGridsOwnGuides() {
        let h = QLHorizontalAlignment(GridHorizontalGuide.self)
        let v = QLVerticalAlignment(GridVerticalGuide.self)
        let track = QuickLayoutKitCore.GridItem(.fixed(70), alignment: .init(horizontal: h, vertical: v))
        let cell = UIView().resizable().frame(width: 30, height: 20)
            .alignmentGuide(h) { _ in 12 }
            .alignmentGuide(v) { _ in -9 }
        let sibling = UIView().resizable().frame(width: 80, height: 80)
        for horizontal in [false, true] {
            let grid: any QuickLayout.Layout = horizontal
                ? HGrid(rows: [track]) { cell }
                : VGrid(columns: [track]) { cell }
            // 固定轨道占 70 pt，网格本身仍接受父栈给出的整个交叉轴尺寸。
            let proposal = CGSize(width: 200, height: 200)
            let box = UIView().resizable().frame(width: horizontal ? 30 : proposal.width,
                                                 height: horizontal ? proposal.height : 20)
            for offset: CGFloat? in [nil, -17, 0, 17] {
                func stack(_ child: any QuickLayout.Layout) -> StackElement {
                    var item = child
                    if let offset {
                        item = horizontal
                            ? item.alignmentGuide(v) { $0[v] + offset }
                            : item.alignmentGuide(h) { $0[h] + offset }
                    }
                    return horizontal
                        ? StackElement.horizontalStack(children: [item, sibling], spacing: 7, alignment: v)
                        : StackElement.verticalStack(children: [item, sibling], spacing: 7, alignment: h)
                }
                for direction: QuickLayout.LayoutDirection in [.leftToRight, .rightToLeft] {
                    let actual = stack(grid).layoutThatFits(proposal, layoutDirection: direction)
                    let expected = stack(box).layoutThatFits(proposal, layoutDirection: direction)
                    #expect(actual.size == expected.size)
                    #expect(actual.children.map(\.position) == expected.children.map(\.position))
                }
            }
        }
    }

    // 溢出、嵌套与分数尺寸由包内 DirectionalGridOverflowTests 对照 QuickLayout.GridElement。
    @Test func overflowingTracksUseOriginalProposalOnce() {
        for horizontal in [false, true] {
            let counter = GridCounter()
            let items: [QuickLayoutKitCore.GridItem] = [
                .init(.flexible(minimum: 10, maximum: 100), spacing: 9),
                .init(.flexible(minimum: 80, maximum: 120)), .init(.fixed(30))
            ]
            let children = (0..<11).map { _ in GridCrossProposalProbe(counter: counter, horizontal: horizontal) }
            let grid: any QuickLayout.Layout = horizontal
                ? HGrid(rows: items) { for child in children { child } }
                : VGrid(columns: items) { for child in children { child } }
            for rtl in [false, true] {
                let size = grid.layoutThatFits(CGSize(width: horizontal ? 300 : 120,
                                                     height: horizontal ? 120 : 300), layoutDirection: rtl ? .rightToLeft : .leftToRight).size
                #expect(size == CGSize(width: horizontal ? 80 : 159.5, height: horizontal ? 159.5 : 80))
                #expect(Array(counter.crossProposals.suffix(11)) == [40.5, 80, 30, 40.5, 80, 30, 40.5, 80, 30, 40.5, 80])
            }
            #expect(counter.measures == 22)
        }
    }

    private func compare(items: [QuickLayoutKitCore.GridItem], horizontal: Bool, rtl: Bool,
                         alignmentIndex: Int = 1, fixedCross: Bool = false, lineSpacing: CGFloat = 11,
                         unspecifiedCross: Bool = false, crossProposal: CGFloat = 300,
                         itemCount: Int = 7,
                         cellCross: CGFloat = 30,
                         nativeAlignments: [SwiftUI.Alignment?]? = nil,
                         context: String) async {
        let actualViews = (0..<itemCount).map { _ in UIView() }
        let referenceViews = (0..<itemCount).map { _ in UIView() }
        let boundsProbe = UIView()
        let nativeItems = items.enumerated().map { index, item -> SwiftUI.GridItem in
            let size: SwiftUI.GridItem.Size
            switch item.size {
            case let .fixed(value): size = .fixed(value)
            case let .flexible(minimum, maximum): size = .flexible(minimum: minimum, maximum: maximum)
            case let .adaptive(minimum, maximum): size = .adaptive(minimum: minimum, maximum: maximum)
            }
            // 最后一组专门覆盖每条轨道的独立二维对齐。
            let alignment: SwiftUI.Alignment? = nativeAlignments.map { $0[index] }
                ?? (item.alignment == nil ? nil : (item.size == .fixed(70) ? .bottomTrailing : .topLeading))
            return .init(size, spacing: item.spacing, alignment: alignment)
        }
        let usesFixedCross = fixedCross || items.contains { $0.alignment != nil }
        let content = SwiftUI.ForEach(0..<itemCount, id: \.self) { index in
            let main = 20 + CGFloat(index) * 3
            let cross = usesFixedCross ? cellCross : nil
            let cell = SwiftUI.Color.blue.frame(width: horizontal ? main : cross, height: horizontal ? cross : main)
            cell.background(GridBoundsProbe(view: referenceViews[index]))
        }
        let native: AnyView = horizontal
            ? AnyView(SwiftUI.LazyHGrid(rows: nativeItems, alignment: [.top, .center, .bottom][alignmentIndex], spacing: lineSpacing) { content })
            : AnyView(SwiftUI.LazyVGrid(columns: nativeItems, alignment: [.leading, .center, .trailing][alignmentIndex], spacing: lineSpacing) { content })
        // 扩大增长轴视口，确保原生对照元素都已创建。
        let mainProposal = max(CGFloat(300), CGFloat(itemCount) * 70)
        let host = UIHostingController(rootView: native
            .background(GridBoundsProbe(view: boundsProbe))
            .fixedSize(horizontal: unspecifiedCross && !horizontal, vertical: unspecifiedCross && horizontal)
            .frame(width: horizontal ? mainProposal : crossProposal, height: horizontal ? crossProposal : mainProposal, alignment: .topLeading)
            .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: max(400, mainProposal + 100), height: max(600, mainProposal + 100)))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<5 {
            window.layoutIfNeeded()
            host.view.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(10))
        }
        let children: [QuickLayout.Element] = actualViews.enumerated().map { index, view in
            let main = 20 + CGFloat(index) * 3
            let cross = usesFixedCross ? cellCross : nil
            return view.resizable().frame(width: horizontal ? main : cross, height: horizontal ? cross : main)
        }
        let grid: any QuickLayout.Layout = horizontal
            ? HGrid(rows: items, alignment: [.top, .center, .bottom][alignmentIndex], spacing: lineSpacing) { for child in children { child } }
            : VGrid(columns: items, alignment: [.leading, .center, .trailing][alignmentIndex], spacing: lineSpacing) { for child in children { child } }
        let cross: CGFloat = unspecifiedCross ? .infinity : crossProposal
        let proposal = CGSize(width: horizontal ? mainProposal : cross, height: horizontal ? cross : mainProposal)
        let measured = grid.layoutThatFits(proposal, layoutDirection: rtl ? .rightToLeft : .leftToRight)
        let size = measured.size
        // 直接提交同一次测量的节点，避免重新测量掩盖网格溢出时的放置差异。
        grid._applyFrame(CGRect(origin: .zero, size: size), alignment: .topLeading,
                           layoutDirection: rtl ? .rightToLeft : .leftToRight, cachedLayout: measured)
        let actualCross = horizontal ? size.height : size.width
        let referenceCross = horizontal ? boundsProbe.bounds.height : boundsProbe.bounds.width
        #expect(abs(actualCross - referenceCross) < 0.6, "\(context): cross size \(size) vs \(boundsProbe.bounds.size)")
        let actualMain = horizontal ? size.width : size.height
        let referenceMain = horizontal ? boundsProbe.bounds.width : boundsProbe.bounds.height
        #expect(abs(actualMain - referenceMain) < 0.6, "\(context): main size \(size) vs \(boundsProbe.bounds.size)")
        for index in actualViews.indices where !items.isEmpty {
            #expect(referenceViews[index].superview != nil, "\(context), item=\(index): 原生对照元素必须实际创建")
            let expected = referenceViews[index].convert(referenceViews[index].bounds, to: boundsProbe)
            let actual = actualViews[index].frame
            #expect(abs(actual.minX - expected.minX) < 0.6, "\(context), item=\(index): x \(actual) vs \(expected)")
            #expect(abs(actual.minY - expected.minY) < 0.6
                    && abs(actual.width - expected.width) < 0.6 && abs(actual.height - expected.height) < 0.6,
                    "\(context), item=\(index): \(actual) vs \(expected)")
        }
    }
}

private struct GridBoundsProbe: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

private final class GridCounter {
    var builds = 0
    var measures = 0
    var crossProposals: [CGFloat] = []
}

private struct GridProbe: QuickLayout.Layout {
    let counter: GridCounter
    init(counter: GridCounter) { self.counter = counter; counter.builds += 1 }
    func quick_layoutThatFits(_ proposedSize: CGSize) -> LayoutNode {
        counter.measures += 1
        return LayoutNode(view: nil, dimensions: ElementDimensions(CGSize(width: proposedSize.width, height: 20)))
    }
    func quick_flexibility(for axis: QuickLayout.Axis) -> Flexibility { .fullyFlexible }
    func quick_layoutPriority() -> CGFloat { 0 }
    func quick_extractViewsIntoArray(_ views: inout [UIView]) {}
}

private enum GridHorizontalGuide: QuickLayout.AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { context.width / 3 }
}

private enum GridVerticalGuide: QuickLayout.AlignmentID {
    static func defaultValue(in context: ElementDimensions) -> CGFloat { context.height / 3 }
}

/// 记录每个元素实际收到的轨道尺寸。
private struct GridCrossProposalProbe: QuickLayout.Layout {
    let counter: GridCounter
    let horizontal: Bool
    func quick_layoutThatFits(_ proposedSize: CGSize) -> LayoutNode {
        counter.measures += 1
        let cross = horizontal ? proposedSize.height : proposedSize.width
        counter.crossProposals.append(cross)
        return LayoutNode(view: nil, dimensions: ElementDimensions(
            CGSize(width: horizontal ? 20 : cross, height: horizontal ? cross : 20)))
    }
    func quick_flexibility(for axis: QuickLayout.Axis) -> Flexibility { .fullyFlexible }
    func quick_layoutPriority() -> CGFloat { 0 }
    func quick_extractViewsIntoArray(_ views: inout [UIView]) {}
}

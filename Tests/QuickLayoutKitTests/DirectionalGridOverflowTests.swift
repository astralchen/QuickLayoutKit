import QuickLayoutKit
import Testing
import UIKit

@MainActor
struct DirectionalGridOverflowTests {
    private let mixed: [GridItem] = [
        .init(.flexible(minimum: 10, maximum: 100), spacing: 9),
        .init(.flexible(minimum: 80, maximum: 120)), .init(.fixed(30))
    ]

    @Test func mixedTracksUseCompleteLineLengthsInBothDirections() {
        // 120 减去固定轨道和间距后剩 81。首轨道分到 40.5，第二轨道至少占 80。
        for (count, extent): (Int, CGFloat) in [(3, 26), (6, 72), (9, 127), (10, 185), (11, 188), (12, 191)] {
            compare(mixed, proposal: 120, tracks: [40.5, 80, 30], gap: 9, count: count, expectedMain: extent)
        }
    }

    @Test func cachedOverflowKeepsTheOriginalTracksAndParentPlacement() {
        let cases: [([GridItem], CGFloat, [CGFloat], CGFloat)] = [
            (mixed, 120, [40.5, 80, 30], 9),
            ([.init(.flexible(minimum: 50), spacing: 8), .init(.flexible(minimum: 120))],
             200, [96, 120], 8),
            ([.init(.adaptive(minimum: 20), spacing: 4), .init(.flexible(minimum: 160)), .init(.fixed(30))],
             120, [43, 160, 30], 4)
        ]
        for (items, proposal, tracks, gap) in cases {
            for alignment in 0..<3 {
                for nested in [false, true] {
                    compare(items, proposal: proposal, tracks: tracks, gap: gap, count: 11,
                            step: 0, alignment: alignment, nested: nested)
                }
            }
        }
    }

    @Test func variableAndResponsiveCellsUseTheMeasuredTrackWidth() {
        for count in [3, 6] {
            for nested in [false, true] {
                for responsive in [false, true] {
                    compare(mixed, proposal: 120, tracks: [40.5, 80, 30], gap: 9, count: count,
                            responsive: responsive, nested: nested)
                }
            }
        }
    }

    @Test func incompleteLastLineKeepsLaterGapsInTheirOwnTracks() {
        let items: [GridItem] = [
            .init(.fixed(10)), .init(.fixed(15)), .init(.fixed(12), spacing: 31), .init(.fixed(11))
        ]
        let views = (0..<5).map { _ in UIView() }
        let grid = VGrid(columns: items) {
            for view in views { view.resizable().frame(height: 20) }
        }
        for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
            let node = grid.layoutThatFits(.zero, layoutDirection: direction)
            #expect(node.size == CGSize(width: 79, height: 40))
            grid._applyFrame(CGRect(origin: .zero, size: node.size), alignment: .topLeading,
                             layoutDirection: direction, cachedLayout: node)
            let origins: [CGFloat] = direction == .leftToRight ? [0, 10, 25, 68, 0] : [69, 54, 42, 0, 69]
            #expect(views.map { $0.frame.minX } == origins)
        }
    }

    @Test func fractionalLineLengthsAndOriginsFollowQuickLayout() {
        for count in [3, 6] {
            compare([.init(.fixed(60)), .init(.fixed(80)), .init(.fixed(30))],
                    proposal: 170, tracks: [60, 80, 30], gap: 0, count: count, step: 0.6,
                    expectedMain: count == 3 ? 21.2 : 55.2)
        }
    }

    // 参考网格直接使用预期尺寸，把首轨道的间距放在内容尾部。行列尺寸、方向和
    // 像素对齐全部由 QuickLayout.GridElement 决定，不调用被测的轨道分配逻辑。
    private func compare(_ items: [GridItem], proposal: CGFloat, tracks: [CGFloat], gap: CGFloat,
                         count: Int, step: CGFloat = 3, alignment: Int = 1, responsive: Bool = false,
                         nested: Bool = false, expectedMain: CGFloat? = nil) {
        for horizontal in [false, true] {
            let h: HorizontalAlignment = [.leading, .center, .trailing][alignment]
            let v: VerticalAlignment = [.top, .center, .bottom][alignment]
            let views = (0..<count).map { _ in UIView() }
            let references = (0..<count).map { _ in UIView() }
            let sibling = UIView()
            let referenceSibling = UIView()
            func cell(_ index: Int) -> any Layout {
                let view = views[index].resizable()
                if responsive && index % tracks.count == 0 {
                    return AspectRatioElement(child: view, aspectRatio: horizontal ? 2 : 0.5, contentMode: .fit)
                }
                let main = 20 + CGFloat(index) * step
                return view.frame(width: horizontal ? main : nil, height: horizontal ? nil : main)
            }
            let grid: any Layout = horizontal
                ? HGrid(rows: items, alignment: v, spacing: 11) { for index in views.indices { cell(index) } }
                : VGrid(columns: items, alignment: h, spacing: 11) { for index in views.indices { cell(index) } }
            let lineCount = (count - 1) / tracks.count + 1
            let rows = (0..<(horizontal ? tracks.count : lineCount)).map { row in
                var cells: [any Element] = []
                for column in 0..<(horizontal ? lineCount : tracks.count) {
                    let track = horizontal ? row : column
                    let index = (horizontal ? column : row) * tracks.count + track
                    guard index < count else { break }
                    let cross = tracks[track]
                    let main = responsive && track == 0 ? cross * 2 : 20 + CGFloat(index) * step
                    let box = references[index].resizable().frame(width: horizontal ? main : cross,
                                                                  height: horizontal ? cross : main)
                    cells.append(box.padding(horizontal ? .bottom : .trailing, track == 0 ? gap : 0))
                }
                return GridRowElement(children: cells, alignment: nil)
            }
            let reference = GridElement(rows: rows, alignment: .center,
                                        horizontalSpacing: horizontal ? 11 : 0, verticalSpacing: horizontal ? 0 : 11)
            func parent(_ content: any Layout, _ view: UIView) -> any Layout {
                guard nested else { return content }
                let box = view.resizable().frame(width: horizontal ? 20 : proposal, height: horizontal ? proposal : 20)
                return horizontal
                    ? StackElement.horizontalStack(children: [content, box], spacing: 7, alignment: v)
                    : StackElement.verticalStack(children: [content, box], spacing: 7, alignment: h)
            }
            for direction: LayoutDirection in [.leftToRight, .rightToLeft] {
                func place(_ layout: any Layout) -> CGSize {
                    let size = CGSize(width: horizontal ? 500 : proposal, height: horizontal ? proposal : 500)
                    let node = layout.layoutThatFits(size, layoutDirection: direction)
                    layout._applyFrame(CGRect(origin: .zero, size: node.size), alignment: .topLeading,
                                       layoutDirection: direction, cachedLayout: node)
                    return node.size
                }
                let actual = place(parent(grid, sibling))
                let expected = place(parent(reference, referenceSibling))
                #expect(actual == expected)
                if let expectedMain {
                    #expect(abs((horizontal ? actual.width : actual.height) - expectedMain) < 1e-9)
                }
                #expect(views.map(\.frame) == references.map(\.frame))
                if nested { #expect(sibling.frame == referenceSibling.frame) }
            }
        }
    }
}

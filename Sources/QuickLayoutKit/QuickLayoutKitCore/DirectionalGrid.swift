import QuickLayout
import UIKit

/// 按列规则逐行排列全部内容的非懒加载网格。
///
/// `columns` 描述水平方向的尺寸和间距，`spacing` 描述相邻行的间距。
/// 内容在构建时全部创建，布局时全部测量；滚动由外层 `ScrollView` 提供。
///
/// - Parameters:
///   - columns: 列规则。空数组生成空布局。
///   - alignment: 轨道组在可用空间内的水平对齐方式，同时作为单元格的默认水平对齐。
///   - spacing: 行间距，默认为 0；负数和非有限值按 0 处理，与 QuickLayout Grid 一致。
///   - content: 按行优先顺序生成所有子元素。
public func VGrid(
    columns: [GridItem],
    alignment: HorizontalAlignment = .center,
    spacing: CGFloat = 0,
    @FastArrayBuilder<Element> content: () -> [Element]
) -> some Element & Layout {
    DirectionalGrid(items: columns, axis: .vertical,
                    alignment: Alignment(horizontal: alignment, vertical: .center),
                    spacing: gridSpacing(spacing), children: content()).grid
}

/// 按行规则逐列排列全部内容的非懒加载网格。
///
/// `rows` 描述垂直方向的尺寸和间距，`spacing` 描述相邻列的间距。
/// 内容在构建时全部创建，布局时全部测量；滚动由外层 `ScrollView` 提供。
///
/// - Parameters:
///   - rows: 行规则。空数组生成空布局。
///   - alignment: 轨道组在可用空间内的垂直对齐方式，同时作为单元格的默认垂直对齐。
///   - spacing: 列间距，默认为 0；负数和非有限值按 0 处理，与 QuickLayout Grid 一致。
///   - content: 按列优先顺序生成所有子元素。
public func HGrid(
    rows: [GridItem],
    alignment: VerticalAlignment = .center,
    spacing: CGFloat = 0,
    @FastArrayBuilder<Element> content: () -> [Element]
) -> some Element & Layout {
    DirectionalGrid(items: rows, axis: .horizontal,
                    alignment: Alignment(horizontal: .center, vertical: alignment),
                    spacing: gridSpacing(spacing), children: content()).grid
}

/// 两个方向共享同一套轨道分配和测量逻辑，坐标输出时再转换轴。
private struct DirectionalGrid: Layout {
    let items: [GridItem]
    let axis: Axis
    let alignment: Alignment
    let spacing: CGFloat
    let children: [Element]

    // 通过 QuickLayout 的单格入口建立网格测量上下文，保证 Spacer 和 Divider
    // 在预先测量时也使用网格的行方向。空内容和空轨道直接使用上游空网格。
    var grid: GridElement {
        let rows = items.isEmpty || children.isEmpty ? [] : [GridRowElement(children: [self], alignment: nil)]
        return GridElement(rows: rows, alignment: alignment, horizontalSpacing: 0, verticalSpacing: 0)
    }

    func quick_layoutPriority() -> CGFloat { 0 }

    func quick_flexibility(for axis: Axis) -> Flexibility {
        if axis == self.axis { return .fixedSize }
        // 即使所有轨道都是固定尺寸，网格仍接受交叉轴的可用空间。
        return .fullyFlexible
    }

    func quick_extractViewsIntoArray(_ views: inout [UIView]) {
        children.forEach { $0.quick_extractViewsIntoArray(&views) }
    }

    func quick_layoutThatFits(_ proposedSize: CGSize) -> LayoutNode {
        let proposedCross = crossLength(proposedSize)
        let tracks = resolveTracks(proposedCross)
        let cross = proposedCross.isFinite ? max(tracks.extent, proposedCross) : tracks.extent

        // 同一份轨道分配同时决定测量、分组和放置。溢出的尺寸不能再作为新的父建议。
        let count = min(tracks.values.count, children.count)
        let lineCount = (children.count - 1) / count + 1
        var measured: [LayoutNode] = []
        measured.reserveCapacity(children.count)
        var lengths = [CGFloat](repeating: 0, count: lineCount)
        for (index, child) in children.enumerated() {
            let proposal = size(main: .infinity, cross: tracks.values[index % count].length)
            let node = child.quick_layoutThatFits(proposal)
            measured.append(node)
            lengths[index / count] = max(lengths[index / count], finiteLength(mainLength(node.size)))
        }

        // GridElement 负责行列求和、RTL 顺序和像素对齐。独立的轨道间距以空行或空列表示。
        var rows = [[Element]](repeating: [], count: axis == .vertical ? lineCount : 0)
        func appendTrack(_ cells: [Element]) {
            if axis == .horizontal {
                rows.append(cells)
            } else {
                for (line, cell) in cells.enumerated() { rows[line].append(cell) }
            }
        }
        var end: CGFloat = 0
        func appendGap(to offset: CGFloat) {
            guard offset > end else { return }
            let gap = emptyCell(size(main: 0, cross: offset - end))
            appendTrack(Array(repeating: gap, count: lineCount))
        }
        for trackIndex in 0..<count {
            let track = tracks.values[trackIndex]
            appendGap(to: track.offset)
            let cells: [Element] = (0..<lineCount).map { line in
                let index = line * count + trackIndex
                // 保留末行的空位，避免后续间距落入前一列。
                guard index < measured.count else { return emptyCell(.zero) }
                let node = measured[index]
                let content = PrecomputedLayoutElement(node)
                if children.count > 1, track.alignment == nil, crossLength(node.size) == track.length {
                    return content
                }
                // 固定轨道允许内容越界。由 QuickLayout 在单元格内对齐，并隔离内部参考线。
                let cellSize = size(main: lengths[line], cross: track.length)
                return LayeringElement(target: emptyCell(cellSize), layer: content, type: .overlay,
                                       alignment: track.alignment ?? alignment)
            }
            appendTrack(cells)
            end = track.offset + track.length
        }
        // 稀疏自适应网格只需保留未占用轨道的总长度。
        appendGap(to: tracks.extent)
        let grid = GridElement(rows: rows.map { GridRowElement(children: $0, alignment: nil) },
                               alignment: alignment,
                               horizontalSpacing: axis == .horizontal ? spacing : 0,
                               verticalSpacing: axis == .vertical ? spacing : 0)
        guard cross > tracks.extent else { return grid.quick_layoutThatFits(proposedSize) }
        return FixedFrameElement(child: grid, width: axis == .vertical ? cross : nil,
                                 height: axis == .horizontal ? cross : nil, alignment: alignment)
            .quick_layoutThatFits(proposedSize)
    }

    private func emptyCell(_ size: CGSize) -> PrecomputedLayoutElement {
        PrecomputedLayoutElement(LayoutNode(view: nil, dimensions: ElementDimensions(size)))
    }

    /// 先扣除固定轨道及间距，再依声明顺序分配弹性与自适应轨道。
    private func resolveTracks(_ proposal: CGFloat) -> (values: [GridTrack], extent: CGFloat) {
        let gaps = items.map { gridSpacing($0.spacing) }
        var lengths = [CGFloat](repeating: 0, count: items.count)
        var remaining = proposal.isFinite ? proposal - gaps.dropLast().reduce(0, +) : .infinity
        var flexibleCount = 0
        for (index, item) in items.enumerated() {
            if case let .fixed(value) = item.size {
                lengths[index] = finiteLength(value)
                remaining -= lengths[index]
            } else { flexibleCount += 1 }
        }
        for (index, item) in items.enumerated() {
            let share = remaining / CGFloat(max(1, flexibleCount))
            switch item.size {
            case .fixed: continue
            case let .flexible(minimum, maximum):
                let lower = finiteLength(minimum)
                lengths[index] = min(max(lower, share.isFinite ? share : 10), upperBound(maximum, minimum: lower))
            case .adaptive:
                // 无界建议下使用 10 点理想轨道；
                // adaptive 的 minimum 用于决定重复数量，不强制撑大可用空间。
                lengths[index] = share.isFinite ? max(0, share) : 10
            }
            remaining -= lengths[index]
            flexibleCount -= 1
        }
        var tracks: [GridTrack] = []
        var offset: CGFloat = 0
        for (index, item) in items.enumerated() {
            var length = lengths[index]
            var repetitions: CGFloat = 1
            if case let .adaptive(minimum, maximum) = item.size {
                let lower = finiteLength(minimum)
                let stride = lower + gaps[index]
                if stride > 0 {
                    repetitions = max(1, floor((length + gaps[index]) / stride))
                }
                if !repetitions.isFinite { repetitions = 1 }
                length = min(max(0, (length - (repetitions - 1) * gaps[index]) / repetitions),
                             upperBound(maximum, minimum: lower))
            }
            // 没有内容的虚拟轨道只计入总尺寸，避免极大建议尺寸引起无界内存分配。
            let visibleCount = Int(min(CGFloat(children.count), repetitions))
            for repetition in 0..<visibleCount {
                tracks.append(GridTrack(length: length, offset: offset + CGFloat(repetition) * (length + gaps[index]),
                                        alignment: item.alignment))
            }
            offset += repetitions * length + (repetitions - 1) * gaps[index]
            if index < items.count - 1 { offset += gaps[index] }
        }
        return (tracks, max(0, offset))
    }

    private func size(main: CGFloat, cross: CGFloat) -> CGSize {
        axis == .vertical ? CGSize(width: cross, height: main) : CGSize(width: main, height: cross)
    }
    private func mainLength(_ size: CGSize) -> CGFloat { axis == .vertical ? size.height : size.width }
    private func crossLength(_ size: CGSize) -> CGFloat { axis == .vertical ? size.width : size.height }
}

private struct GridTrack {
    let length: CGFloat
    let offset: CGFloat
    let alignment: Alignment?
}

private func gridSpacing(_ value: CGFloat) -> CGFloat {
    (value.isFinite && value > 0) ? value : 0
}

private func finiteLength(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, value) : 0 }

private func upperBound(_ value: CGFloat, minimum: CGFloat) -> CGFloat {
    value.isNaN ? minimum : max(minimum, value)
}

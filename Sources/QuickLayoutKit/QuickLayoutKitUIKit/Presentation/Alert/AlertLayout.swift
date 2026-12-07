import UIKit

enum AlertLayout {
    static func availableRegion(_ bounds: CGRect, divisions: [CGRect], occlusions: [CGRect],
                                insets: UIEdgeInsets, anchor: CGPoint?, rtl: Bool) -> CGRect {
        let regions = SheetRegionGeometry.regions(in: bounds, divisions: divisions)
            .map { $0.inset(by: insets) }
            .filter { !$0.isEmpty }
        let usable = SheetRegionGeometry.excluding(occlusions, from: regions)
        return usable.max { first, second in
            if let anchor, first.contains(anchor) != second.contains(anchor) { return second.contains(anchor) }
            let firstArea = first.width * first.height
            let secondArea = second.width * second.height
            if firstArea != secondArea { return firstArea < secondArea }
            if first.midY != second.midY { return first.midY < second.midY }
            return rtl ? first.midX < second.midX : first.midX > second.midX
        } ?? .zero
    }
}

import QuickLayout

extension Layout {
    /// 物理定位容器的边缘参考线随父布局方向解析，不捕获子树局部的 LTR / RTL。
    func defaultPlacementGuides() -> some Layout {
        AlignmentGuideElement(
            child: AlignmentGuideElement(child: self, horizontalAlignment: .leading) {
                ElementDimensions(CGSize(width: $0.width, height: $0.height))[HorizontalAlignment.leading]
            },
            verticalAlignment: .top
        ) { _ in 0 }
    }
}

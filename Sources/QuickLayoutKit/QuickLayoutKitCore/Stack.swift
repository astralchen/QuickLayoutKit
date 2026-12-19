import QuickLayout

/// 水平排列内容，按 QuickLayout 的栈规则测量和对齐。
public func HStack(
    alignment: VerticalAlignment = .center,
    spacing: CGFloat = 0,
    @FastArrayBuilder<Element> children: () -> [Element]
) -> StackElement {
    StackElement.horizontalStack(children: children(), spacing: spacing, alignment: alignment)
}

/// 垂直排列内容，按 QuickLayout 的栈规则测量和对齐。
public func VStack(
    alignment: HorizontalAlignment = .center,
    spacing: CGFloat = 0,
    @FastArrayBuilder<Element> children: () -> [Element]
) -> StackElement {
    StackElement.verticalStack(children: children(), spacing: spacing, alignment: alignment)
}

import QuickLayoutKit
import SwiftUI

/// 在相同正文、宽度和行数设置下对照两个纵向输入框。拖动滑杆可改变换行位置，
/// 每个输入框上方的读数为布局完成后的外框尺寸，单位为点。
@available(iOS 16.0, *)
struct TextFieldSizingComparison: View {
    @State private var text = ""
    @State private var widthFraction = 1.0
    @State private var lineLimit = LineLimitExample.maximum

    var body: some View {
        SwiftUI.GeometryReader { geometry in
            let width = geometry.size.width * widthFraction
            SwiftUI.ScrollView {
                SwiftUI.VStack(alignment: .leading, spacing: 12) {
                    Picker(selection: $lineLimit) {
                        ForEach(LineLimitExample.allCases, id: \.self) { example in
                            Text(verbatim: example.rawValue).tag(example)
                        }
                    } label: {
                        Text(verbatim: "lineLimit")
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("textFieldSizing.lineLimit")

                    Slider(value: $widthFraction, in: 0.35...1)
                        .accessibilityLabel(Text(verbatim: Localization.text("quickLayoutTextField.width")))
                    MeasuredField(name: "QuickLayoutTextField", width: width) {
                        LayoutEditor(text: $text, lineLimit: lineLimit)
                    }
                    MeasuredField(name: "SwiftUI.TextField", width: width) {
                        SwiftUI.TextField(Localization.text("imessage.composer.placeholder"), text: $text, axis: .vertical)
                            .textFieldStyle(.plain)
                            .modifier(lineLimit)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .navigationTitle("QuickLayout / SwiftUI")
    }
}

/// 菜单显示调用形式，两侧分别使用各自框架对应的重载。
@available(iOS 16.0, *)
private enum LineLimitExample: String, CaseIterable, ViewModifier {
    case unlimited = "lineLimit(nil)"
    case maximum = "lineLimit(3)"
    case minimum = "lineLimit(2...)"
    case through = "lineLimit(...3)"
    case range = "lineLimit(2...5)"
    case reserved = "lineLimit(3, reservesSpace: true)"

    func body(content: Content) -> some View {
        switch self {
        case .unlimited: content.lineLimit(nil)
        case .maximum: content.lineLimit(3)
        case .minimum: content.lineLimit(2...)
        case .through: content.lineLimit(...3)
        case .range: content.lineLimit(2...5)
        case .reserved: content.lineLimit(3, reservesSpace: true)
        }
    }

    func apply(to field: QuickLayoutTextField) {
        switch self {
        case .unlimited: field.lineLimit(nil)
        case .maximum: field.lineLimit(3)
        case .minimum: field.lineLimit(2...)
        case .through: field.lineLimit(...3)
        case .range: field.lineLimit(2...5)
        case .reserved: field.lineLimit(3, reservesSpace: true)
        }
    }
}

@available(iOS 16.0, *)
private struct MeasuredField<Content: View>: View {
    let name: String
    let width: CGFloat
    @ViewBuilder var content: () -> Content
    @State private var size = CGSize.zero

    var body: some View {
        SwiftUI.VStack(alignment: .leading, spacing: 4) {
            SwiftUI.HStack {
                Text(verbatim: name)
                Text(verbatim: String(format: "%.1f × %.1f pt", locale: Locale.current, size.width, size.height))
                    .monospacedDigit()
                    .accessibilityIdentifier("\(name).size")
            }
            .font(.caption)
            content()
                .frame(width: width)
                .border(.secondary)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        }
    }
}

@available(iOS 16.0, *)
private struct LayoutEditor: UIViewRepresentable {
    @Binding var text: String
    let lineLimit: LineLimitExample

    final class Host: QuickLayoutView, UITextViewDelegate {
        let field = QuickLayoutTextField()
        var appliedLimit: LineLimitExample?
        var onChange: ((String) -> Void)?
        override var body: QuickLayoutKit.Layout {
            QuickLayoutKit.VStack { field }
        }

        func textViewDidChange(_ textView: UITextView) {
            onChange?(textView.text)
        }
    }

    func makeUIView(context: Context) -> Host {
        let host = Host()
        host.field.accessibilityIdentifier = "textFieldSizing.editor"
        host.field.delegate = host
        host.field.animateHeightChange = false
        // 清除 UITextView 默认留白，使两侧的正文从相同位置开始换行。
        host.field.textContainerInset = .zero
        host.field.textContainer.lineFragmentPadding = 0
        host.field.placeholder = Localization.text("imessage.composer.placeholder")
        return host
    }

    func updateUIView(_ host: Host, context: Context) {
        if host.appliedLimit != lineLimit {
            lineLimit.apply(to: host.field)
            host.appliedLimit = lineLimit
        }
        host.onChange = { text = $0 }
        if host.field.text != text { host.field.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Host, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return uiView.sizeThatFits(CGSize(width: width, height: proposal.height ?? CGFloat.infinity))
    }
}

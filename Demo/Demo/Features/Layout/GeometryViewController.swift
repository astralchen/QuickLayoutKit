import AppLocalization
import QuickLayoutKit
import UIKit

/// 二维几何与 Duo 系统区域实验室。系统区域只显示真实查询结果。
final class GeometryViewController: LocalizedQuickLayoutHostingController {
    override var localizedTitleKey: String? { "demo.geometry.title" }
    private let page = QuickLayoutScrollView(.vertical)
    private let canvas = GeometryCanvas()
    private let scenario = LocalizedButton(type: .system)
    private let options = LocalizedButton(type: .system)
    private let directionButton = LocalizedButton(type: .system)
    private let width = LocalizedSlider()
    private let margin = LocalizedSlider()
    private let radius = LocalizedSlider()
    private let metrics = LocalizedLabel()
    private let code = LocalizedLabel()
    private let instructions = LocalizedLabel()
    private let widthLabel = LocalizedLabel()
    private let marginLabel = LocalizedLabel()
    private let radiusLabel = LocalizedLabel()
    private var selection = 0
    private var includeInactive = false
    private var mirrors = true
    private var isRTL = false
    private var callbacks = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        for label in [metrics, code, instructions, widthLabel, marginLabel, radiusLabel] {
            label.numberOfLines = 0
            label.font = .preferredFont(forTextStyle: .footnote)
            label.adjustsFontForContentSizeCategory = true
        }
        code.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .monospacedSystemFont(ofSize: 12, weight: .regular))
        code.textColor = .systemIndigo
        code.semanticContentAttribute = .forceLeftToRight
        code.textAlignment = .left
        // 窄窗口下允许长字段换行。
        metrics.lineBreakMode = .byCharWrapping
        metrics.accessibilityIdentifier = "geometry.metrics"
        page.accessibilityIdentifier = "geometry.page"
        code.accessibilityIdentifier = "geometry.code"
        canvas.accessibilityIdentifier = "geometry.canvas"
        width.minimumValue = 0.35; width.maximumValue = 1; width.value = 0.8
        margin.minimumValue = 0; margin.maximumValue = 48; margin.value = 16
        radius.minimumValue = 0; radius.maximumValue = 80; radius.value = 48
        width.accessibilityIdentifier = "geometry.width"
        margin.accessibilityIdentifier = "geometry.margin"
        radius.accessibilityIdentifier = "geometry.radius"
        width.addTarget(self, action: #selector(controlsChanged), for: .valueChanged)
        margin.addTarget(self, action: #selector(controlsChanged), for: .valueChanged)
        radius.addTarget(self, action: #selector(controlsChanged), for: .valueChanged)
        for button in [scenario, options, directionButton] { button.configuration = .tinted() }
        scenario.showsMenuAsPrimaryAction = true
        options.showsMenuAsPrimaryAction = true
        scenario.accessibilityIdentifier = "geometry.scenario"
        options.accessibilityIdentifier = "geometry.options"
        directionButton.accessibilityIdentifier = "geometry.direction"
        directionButton.addTarget(self, action: #selector(toggleDirection), for: .touchUpInside)
        canvas.didChange = { [weak self] proxy in self?.display(proxy) }
        reloadLocalizedContent()
    }

    override var body: Layout {
        let widthFraction = CGFloat(width.value)
        return ScrollView(page) {
            VStack(alignment: .leading, spacing: 12) {
                scenario.resizable(axis: .horizontal).frame(minHeight: 44)
                instructions
                HStack(spacing: 8) {
                    if selection != 5 {
                        options.resizable(axis: .horizontal).frame(minHeight: 44)
                    }
                    directionButton.frame(minWidth: 70, minHeight: 44)
                }
                widthLabel
                width.resizable(axis: .horizontal).frame(height: 32)
                marginLabel
                margin.resizable(axis: .horizontal).frame(height: 32)
                if selection == 2 {
                    radiusLabel
                    radius.resizable(axis: .horizontal).frame(height: 32)
                }
                // 滚动容器的参照宽度已扣除分栏安全区及内容边距，不能使用根视图宽度。
                canvas.resizable()
                    .containerRelativeFrame(.horizontal, alignment: .leading) { length, _ in
                        max(0, length) * widthFraction
                    }
                    .frame(height: selection == 5 ? 360 : 260)
                metrics.resizable(axis: .horizontal)
                code
            }.padding(.vertical, 16)
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        widthLabel.text = Localization.text("geometry.width")
        marginLabel.text = Localization.text("geometry.margin")
        radiusLabel.text = Localization.text("geometry.radius")
        width.accessibilityLabel = widthLabel.text
        margin.accessibilityLabel = marginLabel.text
        radius.accessibilityLabel = radiusLabel.text
        updateControls()
    }

    override func reloadLayoutDirection(_ direction: UIUserInterfaceLayoutDirection) {
        super.reloadLayoutDirection(direction)
        isRTL = direction == .rightToLeft
        updateControls()
        code.semanticContentAttribute = .forceLeftToRight
    }

    private func updateControls() {
        let keys = ["spaces", "anchors", "container", "regions", "reader", "grid"]
        scenario.configuration?.title = Localization.text("geometry." + keys[selection])
        scenario.menu = UIMenu(children: keys.enumerated().map { index, key in
            UIAction(title: Localization.text("geometry." + key), state: index == selection ? .on : .off) { [weak self] _ in
                self?.selection = index; self?.callbacks = 0; self?.updateControls()
            }
        })
        widthLabel.text = Localization.text(selection == 5 ? "geometry.grid.width" : "geometry.width")
        marginLabel.text = Localization.text(selection == 5 ? "geometry.grid.inset" : "geometry.margin")
        width.accessibilityLabel = widthLabel.text
        margin.accessibilityLabel = marginLabel.text
        options.configuration?.title = Localization.text("geometry.options")
        options.menu = UIMenu(children: [
            UIAction(title: Localization.text("geometry.inactive"), state: includeInactive ? .on : .off) { [weak self] _ in
                self?.includeInactive.toggle(); self?.updateControls()
            },
            UIAction(title: Localization.text("geometry.mirrors"), state: mirrors ? .on : .off) { [weak self] _ in
                self?.mirrors.toggle(); self?.updateControls()
            },
        ])
        directionButton.configuration?.title = isRTL ? "RTL" : "LTR"
        instructions.text = Localization.text("geometry." + keys[selection] + ".detail")
        code.text = [
            ".coordinateSpace(.named(\"stage\"))\n.onGeometryChange(for: CGRect.self) {\n  $0.frame(in: .named(\"stage\"))\n} action: { frame in … }\n// bounds(of:) converts in the reverse direction",
            "let anchor = Anchor<CGRect>(.bounds)\ncontent.geometryAnchor(anchor)\n// in transform:\nlet rect = proxy.resolve(anchor)",
            ".geometryContainer(values)\n// iOS 26+: proxy.containerCornerInsets\n// iOS 27+: proxy.concentricCornerRadii\n// iOS 27.1+:\nproxy.contentMargins(for: .container)",
            "// iOS 27.1+ · system regions\nproxy.reservedRegions(kind: .division,\n  options: [.includeInactive],\n  layoutDirectionBehavior: .fixed)\n// frame already includes margins",
            "GeometryReader { proxy in\n  card.resizable().frame(\n    width: proxy.size.width * 0.5,\n    height: proxy.size.height * 0.6)\n}\n.frame(height: 260)",
            "GeometryReader { proxy in\n  let columns = min(4, max(1, Int(\n    (proxy.size.width + 12) / 116)))\n  Grid(horizontalSpacing: 12,\n       verticalSpacing: 12) {\n    // Group cards into rows of columns\n  }\n}\n.padding(inset)",
        ][selection]
        canvas.selection = selection
        canvas.includeInactive = includeInactive
        canvas.mirrors = mirrors
        canvas.rtl = isRTL
        controlsChanged()
        if let proxy = canvas.lastProxy { display(proxy, counting: false) }
        viewIfLoaded?.setNeedsLayout()
    }

    @objc private func controlsChanged() {
        canvas.fraction = CGFloat(width.value)
        canvas.margin = CGFloat(margin.value)
        canvas.radius = CGFloat(radius.value)
        canvas.setNeedsLayout()
        viewIfLoaded?.setNeedsLayout()
    }

    @objc private func toggleDirection() { isRTL.toggle(); updateControls() }

    private func display(_ proxy: GeometryProxy, counting: Bool = true) {
        if counting { callbacks += 1 }
        var rows = ["\(Localization.text("geometry.callbacks")): \(callbacks)",
                    "size: \(GeometryMetricsFormat.string(proxy.size))", "safeArea: \(GeometryMetricsFormat.string(proxy.safeAreaInsets))"]
        switch selection {
        case 0:
            rows += ["local: \(GeometryMetricsFormat.string(proxy.frame(in: .local)))", "global: \(GeometryMetricsFormat.string(proxy.frame(in: .global)))",
                     "named: \(GeometryMetricsFormat.string(proxy.frame(in: .named("stage"))))",
                     "bounds: \(proxy.bounds(of: .named("stage")).map(GeometryMetricsFormat.string) ?? "nil")",
                     "scroll: \(GeometryMetricsFormat.string(proxy.frame(in: .scrollView)))"]
        case 1:
            rows += ["Anchor: \(proxy.resolve(canvas.anchor).map(GeometryMetricsFormat.string) ?? "nil")",
                     "UIView: \(proxy.resolve(canvas.viewAnchor).map(GeometryMetricsFormat.string) ?? "nil")"]
        case 2:
            if #available(iOS 26.0, *) { rows.append("corners: \(GeometryMetricsFormat.string(proxy.containerCornerInsets))") }
            if #available(iOS 27.0, *) { rows.append("radii: \(proxy.concentricCornerRadii(in: CGRect(x: 8, y: 8, width: 80, height: 60)).map(GeometryMetricsFormat.string) ?? "nil")") }
            if #available(iOS 27.1, *) { rows.append("margins: \(GeometryMetricsFormat.string(proxy.contentMargins(for: .container)))") }
            else { rows.append(Localization.text("geometry.requires271")) }
        case 5:
            if let grid = canvas.gridMetrics {
                rows += ["Grid: \(grid.columns) × \(grid.rows)", "Cell: \(GeometryMetricsFormat.string(grid.cellSize))"]
            }
        case 4:
            rows += ["Reader: \(GeometryMetricsFormat.string(canvas.readerSize))", "Child: \(GeometryMetricsFormat.string(canvas.readerChildSize))"]
        default:
            if #available(iOS 27.1, *) {
                let regions = proxy.reservedRegions(kind: .occlusion, options: includeInactive ? .includeInactive : [], layoutDirectionBehavior: mirrors ? .mirrors : .fixed)
                    + proxy.reservedRegions(kind: .division, options: includeInactive ? .includeInactive : [], layoutDirectionBehavior: mirrors ? .mirrors : .fixed)
                rows += regions.map { "\($0.kind): \(GeometryMetricsFormat.string($0.frame)) · active=\($0.isActive)" }
                if regions.isEmpty { rows.append(Localization.text("geometry.noRegions")) }
            } else { rows.append(Localization.text("geometry.requires271")) }
        }
        let text = rows.joined(separator: "\n")
        if metrics.text != text { metrics.text = text; viewIfLoaded?.setNeedsLayout() }
    }
}

/// 仅格式化展示文本，几何计算仍使用原始精度。
private enum GeometryMetricsFormat {
    private static let numberStyle = FloatingPointFormatStyle<Double>.number
        .precision(.fractionLength(0...2))
        .grouping(.never)
        .locale(Locale(identifier: "en_US_POSIX"))

    static func string(_ value: CGFloat) -> String {
        // 避免接近零的负数显示成 “-0”。
        Double(abs(value) < 0.005 ? 0 : value).formatted(numberStyle)
    }

    static func string(_ size: CGSize) -> String {
        "(\(string(size.width)), \(string(size.height)))"
    }

    static func string(_ point: CGPoint) -> String {
        "(\(string(point.x)), \(string(point.y)))"
    }

    static func string(_ rect: CGRect) -> String {
        "(\(string(rect.origin.x)), \(string(rect.origin.y)), \(string(rect.width)), \(string(rect.height)))"
    }

    static func string(_ insets: EdgeInsets) -> String {
        "(top: \(string(insets.top)), bottom: \(string(insets.bottom)), leading: \(string(insets.leading)), trailing: \(string(insets.trailing)))"
    }

    static func string(_ corners: RectangleCornerInsets) -> String {
        "(topLeading: \(string(corners.topLeading)), topTrailing: \(string(corners.topTrailing)), bottomLeading: \(string(corners.bottomLeading)), bottomTrailing: \(string(corners.bottomTrailing)))"
    }

    static func string(_ radii: RectangleCornerRadii) -> String {
        "(topLeading: \(string(radii.topLeading)), topTrailing: \(string(radii.topTrailing)), bottomLeading: \(string(radii.bottomLeading)), bottomTrailing: \(string(radii.bottomTrailing)))"
    }
}

private final class GeometryCanvas: QuickLayoutView {
    let anchor = Anchor<CGRect>(.bounds)
    private let sample = UIView()
    private let readerSample = UIView()
    private let adaptiveGrid = GeometryAdaptiveGridView()
    var gridMetrics: GeometryAdaptiveGridMetrics? { adaptiveGrid.metrics }
    lazy var viewAnchor = sample.geometryAnchor(Anchor<CGPoint>.Source.center)
    private let overlay = GeometryOverlay()
    private let horizontal = QuickLayoutScrollView(.horizontal)
    var didChange: ((GeometryProxy) -> Void)?
    private(set) var lastProxy: GeometryProxy?
    var selection = 0
    var fraction: CGFloat = 0.8
    var margin: CGFloat = 16 {
        didSet {
            adaptiveGrid.contentInset = margin
            adaptiveGrid.setNeedsLayout()
        }
    }
    var radius: CGFloat = 48
    var rtl = false {
        didSet {
            adaptiveGrid.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
            adaptiveGrid.setNeedsLayout()
        }
    }
    var includeInactive = false
    var mirrors = true
    private var availableRegion: CGRect?
    private(set) var readerSize = CGSize.zero
    private(set) var readerChildSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemGroupedBackground
        sample.backgroundColor = .systemTeal.withAlphaComponent(0.25)
        // Reader 使用独立视图，避免与保留自身内容层级的滚动场景交叉复用。
        readerSample.backgroundColor = .systemTeal.withAlphaComponent(0.25)
        readerSample.accessibilityIdentifier = "geometry.reader.sample"
        adaptiveGrid.accessibilityIdentifier = "geometry.grid"
        adaptiveGrid.didChange = { [weak self] _ in
            guard let self, let proxy = self.lastProxy else { return }
            self.didChange?(proxy)
        }
        overlay.isUserInteractionEnabled = false
        overlay.accessibilityElementsHidden = true
        _ = viewAnchor
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var body: Layout {
        let values = GeometryContainerValues(
            contentMargins: EdgeInsets(top: margin, leading: margin, bottom: margin / 2, trailing: margin * 1.5),
            cornerInsets: .init(topLeading: CGSize(width: radius, height: radius * 0.75), bottomTrailing: CGSize(width: radius / 2, height: radius / 2)),
            cornerRadii: .init(topLeading: radius, bottomLeading: radius * 2 / 3, bottomTrailing: radius / 3, topTrailing: radius / 2))
        return ZStack {
            sampleLayout
            overlay.resizable()
        }
        .onGeometryChange(for: GeometryProxy.self, of: { $0 }) { [weak self] proxy in
            guard let self else { return }
            self.lastProxy = proxy
            self.render(proxy)
            self.didChange?(proxy)
        }
        .coordinateSpace(.named("stage"))
        .geometryContainer(values)
        .layoutDirection(rtl ? .rightToLeft : .leftToRight)
    }

    @LayoutBuilder
    private var sampleLayout: Layout {
        if selection == 5 {
            adaptiveGrid.resizable()
                .layoutDirection(rtl ? .rightToLeft : .leftToRight)
        } else if selection == 4 {
            GeometryReader { [weak self] proxy in
                if let self {
                    self.readerSample.resizable()
                        .frame(width: proxy.size.width * 0.5, height: proxy.size.height * 0.6)
                        .onGeometryChange(for: CGSize.self, of: { $0.size }) { [weak self] size in
                            guard let self else { return }
                            self.readerSize = proxy.size
                            self.readerChildSize = size
                            if let latest = self.lastProxy { self.didChange?(latest) }
                        }
                }
            }
        } else if selection == 3 {
            let region = availableRegion?.intersection(bounds) ?? bounds
            sample.resizable().frame(width: max(0, region.width), height: max(0, region.height))
                .geometryAnchor(anchor)
                // UIKit 区域是物理坐标；转换为 position 的前缘坐标，保留内容的有效布局方向。
                .position(x: rtl ? bounds.width - region.midX : region.midX, y: region.midY)
        } else {
            ScrollView(horizontal, .horizontal) {
                sample.resizable().frame(width: max(100, bounds.width * fraction * 1.6), height: 200)
                    .geometryAnchor(anchor).padding(.horizontal, margin)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let proxy = lastProxy { render(proxy) }
    }

    private func render(_ proxy: GeometryProxy) {
        var rects: [CGRect] = []
        var points: [CGPoint] = []
        if selection == 1 {
            if let rect = proxy.resolve(anchor) { rects.append(rect) }
            if let point = proxy.resolve(viewAnchor) { points.append(point) }
        } else if selection == 2 {
            rects = [bounds.insetBy(dx: margin, dy: margin)]
        } else if selection == 3, #available(iOS 27.1, *) {
            let options: QuickLayoutKitCore.ReservedRegion.QueryOptions = includeInactive ? .includeInactive : []
            let behavior: LayoutDirectionBehavior = mirrors ? .mirrors : .fixed
            rects = (proxy.reservedRegions(kind: .occlusion, options: options, layoutDirectionBehavior: behavior)
                + proxy.reservedRegions(kind: .division, options: options, layoutDirectionBehavior: behavior)).map(\.frame)
            // 对真实活动区域逐个避让，选择剩余面积最大的矩形承载示例内容。
            let active = proxy.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed)
                + proxy.reservedRegions(kind: .occlusion, layoutDirectionBehavior: .fixed)
            var available = bounds
            for region in active {
                let blocked = available.intersection(region.frame)
                guard !blocked.isNull, !blocked.isEmpty else { continue }
                let candidates = [
                    CGRect(x: available.minX, y: available.minY, width: max(0, blocked.minX - available.minX), height: available.height),
                    CGRect(x: blocked.maxX, y: available.minY, width: max(0, available.maxX - blocked.maxX), height: available.height),
                    CGRect(x: available.minX, y: available.minY, width: available.width, height: max(0, blocked.minY - available.minY)),
                    CGRect(x: available.minX, y: blocked.maxY, width: available.width, height: max(0, available.maxY - blocked.maxY)),
                ]
                available = candidates.max { $0.width * $0.height < $1.width * $1.height } ?? .zero
            }
            if available != availableRegion {
                availableRegion = available
                DispatchQueue.main.async { [weak self] in self?.setNeedsLayout() }
            }
        }
        overlay.rects = rects
        overlay.points = points
        overlay.setNeedsDisplay()
    }
}

private final class GeometryOverlay: UIView {
    var rects: [CGRect] = []
    var points: [CGPoint] = []
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear; isOpaque = false }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ rect: CGRect) {
        UIColor.systemOrange.setStroke()
        UIColor.systemOrange.withAlphaComponent(0.15).setFill()
        for rect in rects {
            let path = UIBezierPath(rect: rect)
            path.lineWidth = 2; path.fill(); path.stroke()
        }
        UIColor.systemPink.setFill()
        for point in points { UIBezierPath(ovalIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)).fill() }
    }
}

@available(iOS 17.0, *)
#Preview { UINavigationController(rootViewController: GeometryViewController()) }

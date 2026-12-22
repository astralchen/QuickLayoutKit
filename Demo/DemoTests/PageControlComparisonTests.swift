import QuickLayoutKit
import UIKit
import XCTest
@testable import Demo

@MainActor
final class PageControlComparisonTests: XCTestCase {
    private let irregularWidths: [CGFloat] = [12, 28, 8, 12, 32, 6, 14, 24, 10, 26, 12, 8, 18, 30, 14]

    func testCompareConfigurationsAndSynchronization() throws {
        let controller = try XCTUnwrap(MainRouter().makeViewController(for: .pageControl) as? PageControlViewController)
        controller.loadViewIfNeeded()
        let view = try XCTUnwrap(controller.view)
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        defer { view.removeFromSuperview() }
        view.layoutIfNeeded()
        let custom = try XCTUnwrap(view.allSubviews(of: QuickLayoutPageControl.self).first)
        let system = try XCTUnwrap(view.allSubviews(of: UIPageControl.self).first)
        func change(_ key: String, _ index: Int) throws {
            let controls = view.allSubviews(of: UISegmentedControl.self)
            let control = try XCTUnwrap(controls.first { $0.accessibilityIdentifier == "pageControl." + key })
            control.selectedSegmentIndex = index
            control.sendActions(for: .valueChanged)
            view.layoutIfNeeded()
        }
        func toggle(_ key: String) throws {
            let switches = view.allSubviews(of: UISwitch.self)
            let control = try XCTUnwrap(switches.first { $0.accessibilityIdentifier == "pageControl." + key })
            control.isOn.toggle()
            control.sendActions(for: .valueChanged)
        }

        for (index, pages) in [0, 1, 5, 10, 30].enumerated() {
            try change("count", index)
            XCTAssertEqual(custom.numberOfPages, pages)
            XCTAssertEqual(system.numberOfPages, pages)
            XCTAssertEqual(custom.currentPage, system.currentPage)
        }
        for index in 0...2 {
            try change("style", index)
            XCTAssertEqual(custom.backgroundStyle.rawValue, system.backgroundStyle.rawValue)
        }
        if #available(iOS 16.0, *) {
            for index in 0...4 {
                try change("direction", index)
                XCTAssertEqual(custom.direction.rawValue, system.direction.rawValue)
                XCTAssertEqual(custom.bounds.size, system.bounds.size)
            }
        }
        try change("direction", 1)
        try change("symbols", 4)
        for (index, width) in [131, 132, 133, 152, 180, 220].enumerated() {
            try change("limit", index)
            XCTAssertEqual(custom.bounds.width, CGFloat(width))
            XCTAssertEqual(custom.bounds.size, system.bounds.size)
        }
        for page in 0..<30 {
            XCTAssertNotNil(custom.indicatorImage(forPage: page))
            XCTAssertEqual(custom.indicatorImage(forPage: page)?.size, system.indicatorImage(forPage: page)?.size)
        }
        try change("symbols", 3)
        XCTAssertNil(custom.indicatorImage(forPage: 14))
        XCTAssertNil(system.indicatorImage(forPage: 14))
        XCTAssertEqual(custom.indicatorImage(forPage: 1)?.size, CGSize(width: 28, height: 12))
        XCTAssertEqual(custom.indicatorImage(forPage: 2)?.size, system.indicatorImage(forPage: 2)?.size)
        if #available(iOS 16.0, *) {
            XCTAssertEqual(custom.currentPageIndicatorImage(forPage: 1)?.size,
                           system.currentPageIndicatorImage(forPage: 1)?.size)
            try change("symbols", 2)
            XCTAssertNotNil(custom.preferredCurrentPageIndicatorImage)
            XCTAssertNotNil(system.preferredCurrentPageIndicatorImage)
        }
        try change("symbols", 0)
        XCTAssertNil(custom.indicatorImage(forPage: 1))
        XCTAssertNil(system.indicatorImage(forPage: 2))
        XCTAssertNil(custom.currentPageIndicatorImage(forPage: 1))
        try change("symbols", 1)
        for key in ["tinted", "continuous", "hide", "enabled"] { try toggle(key) }
        XCTAssertTrue(custom.preferredIndicatorImage != nil && system.preferredIndicatorImage != nil)
        XCTAssertEqual(custom.currentPageIndicatorTintColor, system.currentPageIndicatorTintColor)
        XCTAssertEqual(custom.pageIndicatorTintColor, system.pageIndicatorTintColor)
        XCTAssertTrue(!custom.allowsContinuousInteraction && !system.allowsContinuousInteraction)
        XCTAssertTrue(custom.hidesForSinglePage && system.hidesForSinglePage)
        XCTAssertTrue(!custom.isEnabled && !system.isEnabled)
        try toggle("enabled")
        try toggle("autoplay")
        XCTAssertEqual((custom.progress as? QuickLayoutPageControlTimerProgress)?.isRunning, true)
        if #available(iOS 17.0, *) {
            custom.progress?.currentProgress = 0.375
            XCTAssertEqual(system.progress?.currentProgress, 0.375)
        }
        try change("mode", 1)
        XCTAssertNil(custom.progress)
        if #available(iOS 17.0, *) { XCTAssertNil(system.progress) }
        try change("manual", 3)
        XCTAssertEqual(custom.progress?.currentProgress, 0.75)
        if #available(iOS 17.0, *) { XCTAssertEqual(system.progress?.currentProgress, 0.75) }
        try toggle("autoplay")
        let timer = try XCTUnwrap(custom.progress as? QuickLayoutPageControlTimerProgress)
        let playback = try XCTUnwrap(view.allSubviews(of: UIButton.self).first {
            $0.accessibilityIdentifier == "pageControl.playback"
        })
        XCTAssertTrue(timer.isRunning)
        if #available(iOS 17.0, *) {
            let reference = try XCTUnwrap(system.progress as? UIPageControlTimerProgress)
            XCTAssertTrue(reference.isRunning)
            XCTAssertEqual(reference.preferredDuration, timer.preferredDuration)
            playback.sendActions(for: .touchUpInside)
            XCTAssertTrue(!timer.isRunning && !reference.isRunning)
            playback.sendActions(for: .touchUpInside)
            XCTAssertTrue(timer.isRunning && reference.isRunning)
        }
        try change("manual", 1)
        XCTAssertTrue(!timer.isRunning)
        XCTAssertEqual(custom.progress?.currentProgress, 0.25)
        if #available(iOS 17.0, *) { XCTAssertEqual(system.progress?.currentProgress, 0.25) }
        custom.currentPage = 3
        custom.sendActions(for: .valueChanged)
        XCTAssertEqual(system.currentPage, 0)
        try change("mode", 0)
        system.currentPage = 4
        system.sendActions(for: .valueChanged)
        XCTAssertEqual(custom.currentPage, 4)
    }
}

extension PageControlComparisonTests {
    private func indicatorImage(_ width: CGFloat, _ height: CGFloat) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        return UIGraphicsImageRenderer(bounds: bounds).image { context in
            context.fill(bounds)
        }.withRenderingMode(.alwaysTemplate)
    }

    func testDynamicImagesRefreshAutoLayoutWithUIKit() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("需要 iOS 26") }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 160))
        let custom = QuickLayoutPageControl()
        let system = UIPageControl()
        let small = indicatorImage(12, 8), wide = indicatorImage(28, 16)
        custom.numberOfPages = 5
        system.numberOfPages = 5
        custom.preferredIndicatorImage = small
        system.preferredIndicatorImage = small
        for control in [custom as UIControl, system] {
            window.addSubview(control)
            control.translatesAutoresizingMaskIntoConstraints = false
            control.centerXAnchor.constraint(equalTo: window.centerXAnchor).isActive = true
            control.centerYAnchor.constraint(equalTo: window.centerYAnchor).isActive = true
        }
        func compare(_ expected: CGSize) {
            window.layoutIfNeeded()
            XCTAssertEqual(system.bounds.size, expected)
            XCTAssertEqual(custom.frame, system.frame)
            XCTAssertEqual(custom.intrinsicContentSize, system.intrinsicContentSize)
            XCTAssertEqual(custom.size(forNumberOfPages: 3), system.size(forNumberOfPages: 3))
        }
        compare(CGSize(width: 120, height: 24))
        custom.preferredIndicatorImage = wide
        system.preferredIndicatorImage = wide
        custom.invalidateIntrinsicContentSize()
        system.invalidateIntrinsicContentSize()
        compare(CGSize(width: 120, height: 24))
        custom.setCurrentPageIndicatorImage(nil, forPage: 1)
        system.setCurrentPageIndicatorImage(nil, forPage: 1)
        compare(CGSize(width: 200, height: 32))
        custom.setIndicatorImage(small, forPage: 2)
        system.setIndicatorImage(small, forPage: 2)
        compare(CGSize(width: 184, height: 32))
        custom.setIndicatorImage(nil, forPage: 2)
        system.setIndicatorImage(nil, forPage: 2)
        compare(CGSize(width: 200, height: 32))
    }

    func testConstrainedMixedImageScrollingAgainstUIKit() async throws {
        guard #available(iOS 26, *) else { throw XCTSkip("需要 iOS 26") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        let normal = indicatorImage(14, 10)
        let wide = indicatorImage(28, 12), tall = indicatorImage(10, 22)
        var pairs: [(QuickLayoutPageControl, UIPageControl)] = []
        // 宽图退出时分别从 4、5、10 个指示器扩展一格。用高图跟踪重叠页的位移与缩放。
        for (index, scenario) in [(120, 3), (140, 4), (250, 8)].enumerated() {
            let frame = CGRect(x: 0, y: index * 100, width: scenario.0, height: 50)
            let custom = QuickLayoutPageControl(frame: frame)
            let system = UIPageControl(frame: frame.offsetBy(dx: 0, dy: 50))
            custom.numberOfPages = 30
            system.numberOfPages = 30
            custom.preferredIndicatorImage = normal
            system.preferredIndicatorImage = normal
            custom.setIndicatorImage(wide, forPage: 1)
            system.setIndicatorImage(wide, forPage: 1)
            custom.setIndicatorImage(tall, forPage: 2)
            system.setIndicatorImage(tall, forPage: 2)
            custom.currentPage = scenario.1
            system.currentPage = scenario.1
            for control in [custom as UIControl, system] {
                window.addSubview(control)
                control.layoutIfNeeded()
            }
            pairs.append((custom, system))
        }
        func visible(_ control: UIControl) throws -> [(size: CGSize, frame: CGRect)] {
            let root = try XCTUnwrap(control.layer.presentation())
            return control.allSubviews(of: UIImageView.self).compactMap { view -> (CGSize, CGRect)? in
                guard let image = view.image, let layer = view.layer.presentation(), !view.isHidden else { return nil }
                let frame = layer.convert(layer.bounds, to: root)
                return frame.width > 0.1 ? (image.size, frame) : nil
            }.sorted { $0.1.midX < $1.1.midX }
        }
        func compare(counts: [Int]) throws {
            for ((custom, system), count) in zip(pairs, counts) {
                let actual = try visible(custom)
                let expected = try visible(system)
                XCTAssertEqual(actual.count, count)
                XCTAssertEqual(expected.count, count)
                for (a, b) in zip(actual, expected) {
                    XCTAssertEqual(a.size, b.size)
                    XCTAssertEqual(a.frame.midX, b.frame.midX, accuracy: 0.6)
                    XCTAssertEqual(a.frame.width, b.frame.width, accuracy: 0.1)
                    XCTAssertEqual(a.frame.height, b.frame.height, accuracy: 0.1)
                }
            }
        }
        try await Task.sleep(for: .milliseconds(350))
        try compare(counts: [4, 5, 10])
        let starts = try pairs.map { pair in
            try XCTUnwrap(visible(pair.1).first { $0.size == tall.size }).frame.midX
        }
        for (custom, system) in pairs {
            custom.currentPage += 1
            system.currentPage += 1
            custom.layoutIfNeeded()
            system.layoutIfNeeded()
        }
        var traces = Array(repeating: [CGRect](), count: pairs.count * 2)
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(13))
            for (i, pair) in pairs.enumerated() {
                for (j, control) in [pair.0 as UIControl, pair.1].enumerated() {
                    let item = try XCTUnwrap(visible(control).first { $0.size == tall.size })
                    traces[2 * i + j].append(item.frame)
                }
            }
        }
        try compare(counts: [5, 6, 11])
        if !UIAccessibility.isReduceMotionEnabled {
            for (i, trace) in traces.enumerated() {
                let start = starts[i / 2]
                let end = try XCTUnwrap(trace.last)
                XCTAssertEqual(start - end.midX, 40, accuracy: 0.6)
                XCTAssertTrue(trace.contains { $0.midX < start - 1 && $0.midX > end.midX + 1 })
                XCTAssertTrue(trace.contains { $0.width > end.width + 0.1 && $0.width < tall.size.width - 0.1 })
            }
        }
        for ((custom, system), page) in zip(pairs, [2, 3, 3]) {
            custom.currentPage = page
            system.currentPage = page
        }
        try await Task.sleep(for: .milliseconds(350))
        try compare(counts: [4, 5, 10])
    }

    @MainActor
    private final class ScrollRecorder: NSObject {
        struct Dot {
            let x: CGFloat
            let scale: CGFloat
        }

        typealias Row = [Int: Dot]
        var frames: [(time: Double, custom: Row, system: Row)] = []
        private let custom: QuickLayoutPageControl
        private let system: UIPageControl
        private let pages: [Int]
        private let interval: Double
        private(set) var changes: [Double] = []
        private var start: CFTimeInterval?

        init(_ custom: QuickLayoutPageControl, _ system: UIPageControl, pages: [Int], interval: Int = 0) {
            self.custom = custom
            self.system = system
            self.pages = pages
            self.interval = Double(interval) / 1000
        }

        private func row(_ control: UIControl) -> Row {
            guard let root = control.layer.presentation() else { return [:] }
            var result: Row = [:]
            for view in control.allSubviews(of: UIImageView.self) where !view.isHidden {
                guard let image = view.image, let layer = view.layer.presentation() else { continue }
                let rect = layer.convert(layer.bounds, to: root)
                let scale = rect.width / image.size.width
                guard scale > 0.005 else { continue }
                // 用原图高度识别页码，复用、移入和移出不会改变身份。
                let page = Int(image.size.height) - 6
                let dot = Dot(x: rect.midX - control.bounds.midX, scale: scale)
                XCTAssertNil(result.updateValue(dot, forKey: page), "同一页重复显示 \(page)")
            }
            return result
        }

        var samplesAfterCommit = false

        func captureCommit(at time: CFTimeInterval) {
            guard let start, let last = frames.last, time - start > last.time else { return }
            frames.append((time - start, row(custom), row(system)))
        }

        @objc func sample(_ link: CADisplayLink) {
            let elapsed = link.timestamp - (start ?? link.timestamp)
            if !samplesAfterCommit || start == nil {
                frames.append((elapsed, row(custom), row(system)))
            }
            if start == nil { start = link.timestamp }
            if changes.count < pages.count && elapsed + 0.002 >= Double(changes.count) * interval {
                let page = pages[changes.count]
                changes.append(elapsed)
                system.currentPage = page
                custom.currentPage = page
                system.layoutIfNeeded()
                custom.layoutIfNeeded()
            }
            if changes.count == pages.count, elapsed > (changes.last ?? 0) + 0.42 { link.invalidate() }
        }

        var report: String {
            func describe(_ row: Row) -> String {
                row.sorted { $0.key < $1.key }.map { page, dot in
                    "\(page)@" + String(format: "%.2f/%.4f", dot.x, dot.scale)
                }.joined(separator: " ")
            }
            return frames.map {
                String(format: "%.4f", $0.time) + "\t" + describe($0.system) + "\t" + describe($0.custom)
            }.joined(separator: "\n")
        }
    }

    private func recordScroll(width: Int, from: Int, pages: [Int], interval: Int = 0,
                              afterCommit: Bool = false) async throws -> ScrollRecorder {
        guard #available(iOS 26, *), !UIAccessibility.isReduceMotionEnabled else {
            throw XCTSkip("需要 iOS 26 且开启动画")
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        let custom = QuickLayoutPageControl(frame: CGRect(x: 0, y: 100, width: width, height: 60))
        let system = UIPageControl(frame: custom.frame.offsetBy(dx: 0, dy: 70))
        custom.numberOfPages = irregularWidths.count
        system.numberOfPages = irregularWidths.count
        for (index, length) in irregularWidths.enumerated() {
            let image = indicatorImage(length, CGFloat(index + 6))
            custom.setIndicatorImage(image, forPage: index)
            system.setIndicatorImage(image, forPage: index)
        }
        custom.currentPage = from
        system.currentPage = from
        for control in [custom as UIControl, system] {
            window.addSubview(control)
            control.layoutIfNeeded()
        }
        try await Task.sleep(for: .milliseconds(330))
        let recorder = ScrollRecorder(custom, system, pages: pages, interval: interval)
        recorder.samplesAfterCommit = afterCommit
        let observer = afterCommit ? UIUpdateLink(view: system) : nil
        observer?.addAction(to: .afterCATransactionCommit) { _, info in
            recorder.captureCommit(at: info.modelTime)
        }
        observer?.isEnabled = true
        defer { observer?.isEnabled = false }
        let link = CADisplayLink(target: recorder, selector: #selector(ScrollRecorder.sample(_:)))
        defer { link.invalidate() }
        link.add(to: .main, forMode: .common)
        try await Task.sleep(for: .milliseconds(550 + interval * (pages.count - 1)))
        let label = "\(width)pt_\(from)_\(interval)_" + pages.map(String.init).joined(separator: "-")
        let attachment = XCTAttachment(string: "秒\tUIKit 页@中心/缩放\tQuickLayout 页@中心/缩放\n" + recorder.report)
        attachment.name = afterCommit ? label + "_commit" : label
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertEqual(recorder.changes.count, pages.count, label)
        let first = try XCTUnwrap(recorder.frames.first)
        let last = try XCTUnwrap(recorder.frames.last)
        for sample in [first, last] {
            XCTAssertFalse(sample.system.isEmpty, label)
            XCTAssertEqual(Set(sample.custom.keys), Set(sample.system.keys), label)
            for (page, dot) in sample.system {
                let other = try XCTUnwrap(sample.custom[page], label)
                XCTAssertEqual(other.x, dot.x, accuracy: 0.5, label)
                XCTAssertEqual(other.scale, dot.scale, accuracy: 0.005, label)
            }
        }
        return recorder
    }

    func testIrregularImageScrollFramesAgainstUIKit() async throws {
        // 分别覆盖扩容、缩容、缩放区由一格变两格和跨多个窗口的跳转。
        let scenarios = [(132, 3, 4, 3), (132, 4, 2, 3), (180, 7, 8, 6), (152, 10, 11, 9), (220, 0, 10, 5)]
        for (width, from, to, anchor) in scenarios {
            let recorder = try await recordScroll(width: width, from: from, pages: [to])
            let label = "\(width)pt \(from) → \(to)"
            let frames = recorder.frames
            let first = try XCTUnwrap(frames.first)
            let last = try XCTUnwrap(frames.last)
            if width == 180, frames.contains(where: { $0.system[10] != nil }) {
                // 起止窗口都没有第 10 页，缩容之前会短暂出现。
                XCTAssertTrue(frames.contains { $0.custom[10] != nil }, label)
            }
            let start = try XCTUnwrap(first.system[anchor]).x
            let end = try XCTUnwrap(last.system[anchor]).x
            let travel = end - start
            XCTAssertGreaterThan(abs(travel), 5, label)
            var positionErrors: [CGFloat] = []
            var scaleErrors: [CGFloat] = []
            var progress: [(time: Double, custom: CGFloat, system: CGFloat)] = []
            for frame in frames where frame.time <= 0.32 {
                let actual = try XCTUnwrap(frame.custom[anchor]).x
                let expected = try XCTUnwrap(frame.system[anchor]).x
                let a = (actual - start) / travel
                let b = (expected - start) / travel
                XCTAssertGreaterThanOrEqual(a, (progress.last?.custom ?? 0) - 0.01, label)
                progress.append((frame.time, a, b))
                positionErrors.append(abs(a - b))
                let pages = Set(frame.custom.keys).union(frame.system.keys)
                for page in pages {
                    let lhs = frame.custom[page], rhs = frame.system[page]
                    scaleErrors.append(abs((lhs?.scale ?? 0) - (rhs?.scale ?? 0)))
                    if let lhs, let rhs {
                        // 消除刷新时差后，每一帧中任意两页的中心间距都应一致。
                        XCTAssertEqual(lhs.x - actual, rhs.x - expected, accuracy: 0.6, "\(label) page=\(page)")
                    }
                }
            }
            // 模拟器上 UIKit 有时隔一次刷新才提交画面。允许相邻帧错位，同时约束整个过程。
            for fraction: CGFloat in [0.25, 0.5, 0.9] {
                let a = try XCTUnwrap(progress.first { $0.custom >= fraction })
                let b = try XCTUnwrap(progress.first { $0.system >= fraction })
                XCTAssertEqual(a.time, b.time, accuracy: 0.04, "\(label) \(fraction)")
            }
            XCTAssertTrue(progress.contains { (0.05...0.95).contains($0.custom) }, label)
            XCTAssertTrue(progress.contains { (0.05...0.95).contains($0.system) }, label)
            XCTAssertLessThan(positionErrors.reduce(0, +) / CGFloat(positionErrors.count), 0.08, label)
            XCTAssertLessThan(scaleErrors.reduce(0, +) / CGFloat(scaleErrors.count), 0.06, label)
        }
    }

    @discardableResult
    private func compareScroll(width: Int, from: Int, interval: Int, pages: [Int]) async throws -> ScrollRecorder {
        let recorder = try await recordScroll(width: width, from: from, pages: pages, interval: interval)
        let label = "\(width)pt \(from) → \(pages), \(interval) ms"
        // 跨过多个窗口时，起止画面可能没有共同页。用每张原图的中心反算整排位移。
        var cursor: CGFloat = 0
        let centers = irregularWidths.map { width in
            defer { cursor += width + 8 }
            return cursor + width / 2
        }
        func position(_ row: ScrollRecorder.Row) throws -> CGFloat {
            let offsets = row.map { centers[$0.key] - $0.value.x }
            let left = try XCTUnwrap(offsets.min(), label)
            let right = try XCTUnwrap(offsets.max(), label)
            XCTAssertEqual(left, right, accuracy: 0.6, label)
            return (left + right) / 2
        }
        var system: [CGFloat] = []
        var custom: [CGFloat] = []
        var scaleErrors: [CGFloat] = []
        let lastChange = try XCTUnwrap(recorder.changes.last)
        for frame in recorder.frames where frame.time <= lastChange + 0.32 {
            system.append(try position(frame.system))
            let current = try position(frame.custom)
            custom.append(current)
            // 两侧有时相差一次提交。位移始终按同一时刻比较，缩放则按相邻刷新内最接近的窗口比较。
            let nearby = recorder.frames.filter { abs($0.time - frame.time) <= 1.0 / 60 + 0.001 }
            let reference = try nearby.min {
                abs(try position($0.system) - current) < abs(try position($1.system) - current)
            }?.system ?? frame.system
            for page in Set(reference.keys).union(frame.custom.keys) {
                let a = frame.custom[page]?.scale ?? 0
                let b = reference[page]?.scale ?? 0
                scaleErrors.append(abs(a - b))
            }
        }
        let upper = try XCTUnwrap(system.max())
        let lower = try XCTUnwrap(system.min())
        let errors = zip(system, custom).map { abs($0 - $1) }
        let span = upper - lower
        XCTAssertGreaterThan(span, 5, label)
        XCTAssertLessThan(errors.reduce(0, +) / CGFloat(errors.count), max(3, span * 0.08), label)
        XCTAssertLessThan(scaleErrors.reduce(0, +) / CGFloat(scaleErrors.count), 0.06, label)
        if pages.count == 1 {
            // 远跳必须实际显示中间页，不能只交换起止两组图片。
            let middle = (lower + upper) / 2
            XCTAssertTrue(custom.contains { abs($0 - middle) < span * 0.35 }, label)
        } else if let first = pages.first, let last = pages.last, last < first {
            // 回到起点附近也必须先有正向位移，再折返。
            let peak = try XCTUnwrap(custom.max())
            XCTAssertEqual(peak, upper, accuracy: max(3, span * 0.1), label)
            XCTAssertGreaterThan(peak, try XCTUnwrap(custom.last) + 5, label)
        }
        return recorder
    }

    func testRapidIrregularPageChangesAgainstUIKit() async throws {
        for (width, from, interval, pages) in [
            (152, 4, 33, [5, 6, 7, 8, 9, 10]), (152, 4, 50, [5, 6, 7, 8]),
            (132, 3, 50, [4, 5, 6]), (180, 7, 67, [8, 9, 10])
        ] {
            try await compareScroll(width: width, from: from, interval: interval, pages: pages)
        }
    }

    func testMidScrollReversalAgainstUIKit() async throws {
        for (width, from, interval, pages) in [
            (152, 4, 67, [5, 2]), (132, 3, 83, [4, 2]), (152, 4, 83, [11, 1]),
            (220, 0, 67, [10, 1]), (152, 4, 50, [5, 2, 6, 1])
        ] {
            try await compareScroll(width: width, from: from, interval: interval, pages: pages)
        }
    }

    func testHighSpeedWindowCommitAgainstUIKit() async throws {
        let displayed = try await compareScroll(width: 180, from: 7, interval: 0, pages: [13])
        try checkHighSpeedFrames(displayed)
        let committed = try await recordScroll(width: 180, from: 7, pages: [13], afterCommit: true)
        try checkHighSpeedFrames(committed)
    }

    private func checkHighSpeedFrames(_ recorder: ScrollRecorder) throws {
        // 起止窗口只共享索引 9。直接比较同一时刻的中心，不移帧、不平均。
        let anchor = 9
        let frames = recorder.frames
        let start = try XCTUnwrap(frames.first?.system[anchor]).x
        let end = try XCTUnwrap(frames.last?.system[anchor]).x
        XCTAssertGreaterThan(start - end, 120)
        var intermediate = 0
        for frame in frames {
            let expected = try XCTUnwrap(frame.system[anchor]).x
            let actual = try XCTUnwrap(frame.custom[anchor]).x
            let phase = recorder.samplesAfterCommit ? "commit" : "display"
            let label = String(format: "180 pt 7 → 13, \(phase) %.1f ms", frame.time * 1000)
            // 误差应小于相邻图片的最小中心间距，能检出 42.5 pt 的单帧错位和提前扩容。
            XCTAssertEqual(actual, expected, accuracy: 10, label)
            if expected < start - 10 && expected > end + 10 { intermediate += 1 }
        }
        XCTAssertGreaterThanOrEqual(intermediate, 2)
    }

    func testDisjointIrregularWindowsAgainstUIKit() async throws {
        for (width, from, to) in [(132, 0, 14), (132, 14, 0), (132, 3, 12), (152, 4, 11)] {
            try await compareScroll(width: width, from: from, interval: 0, pages: [to])
        }
    }

    func testImageReplacementAnimationAgainstUIKit() async throws {
        guard #available(iOS 26, *) else { throw XCTSkip("需要 iOS 26") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        let small = indicatorImage(12, 8), wide = indicatorImage(28, 16)
        enum Change: CaseIterable { case preferred, preferredSelected, normal, selected }
        var pairs: [(Change, QuickLayoutPageControl, UIPageControl)] = []
        for (index, change) in Change.allCases.enumerated() {
            let custom = QuickLayoutPageControl(frame: CGRect(x: 0, y: index * 100, width: 320, height: 50))
            let system = UIPageControl(frame: custom.frame.offsetBy(dx: 0, dy: 50))
            custom.numberOfPages = 5
            system.numberOfPages = 5
            custom.preferredIndicatorImage = small
            system.preferredIndicatorImage = small
            for control in [custom as UIControl, system] {
                window.addSubview(control)
                control.layoutIfNeeded()
            }
            pairs.append((change, custom, system))
        }
        // 按最终位置排序，交叉移动时也跟踪同一张图。
        func frames(_ control: UIControl, presentation: Bool) throws -> [CGRect] {
            let views = control.allSubviews(of: UIImageView.self).filter { $0.image != nil && !$0.isHidden }
            return try views.sorted { $0.convert($0.bounds, to: control).midX < $1.convert($1.bounds, to: control).midX }
                .map { view in
                    guard presentation else { return view.convert(view.bounds, to: control) }
                    let layer = try XCTUnwrap(view.layer.presentation(), "\(type(of: control))")
                    return layer.convert(layer.bounds, to: try XCTUnwrap(control.layer.presentation()))
                }
        }
        func compare(presentation: Bool, inFlight: Bool = false) throws {
            for (change, custom, system) in pairs {
                let actual = try frames(custom, presentation: presentation)
                let expected = try frames(system, presentation: presentation)
                XCTAssertEqual(actual.count, 5)
                XCTAssertEqual(expected.count, 5)
                if inFlight, let first = expected.first {
                    switch change {
                    case .preferred:
                        XCTAssertGreaterThan(first.midX, 128)
                        XCTAssertLessThan(first.midX, 200)
                        XCTAssertEqual(first.width, 28, accuracy: 0.1)
                    case .normal:
                        XCTAssertGreaterThan(first.midX, 112)
                        XCTAssertLessThan(first.midX, 120)
                    case .preferredSelected, .selected:
                        XCTAssertGreaterThan(first.width, 12)
                        XCTAssertLessThan(first.width, 28)
                    }
                }
                for (a, b) in zip(actual, expected) {
                    let context = "\(change) presentation=\(presentation) \(a) vs \(b)"
                    XCTAssertEqual(a.midX, b.midX, accuracy: 1, context)
                    XCTAssertEqual(a.midY, b.midY, accuracy: 1, context)
                    XCTAssertEqual(a.width, b.width, accuracy: 1, context)
                    XCTAssertEqual(a.height, b.height, accuracy: 1, context)
                }
            }
        }
        for _ in 0..<50 where window.layer.presentation() == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(window.layer.presentation())
        try compare(presentation: false)
        UIView.animate(withDuration: 0.8, delay: 0, options: .curveLinear) {
            for (change, custom, system) in pairs {
                switch change {
                case .preferred:
                    custom.preferredIndicatorImage = wide
                    system.preferredIndicatorImage = wide
                case .preferredSelected:
                    custom.preferredCurrentPageIndicatorImage = wide
                    system.preferredCurrentPageIndicatorImage = wide
                case .normal:
                    custom.setIndicatorImage(wide, forPage: 1)
                    system.setIndicatorImage(wide, forPage: 1)
                case .selected:
                    custom.setCurrentPageIndicatorImage(wide, forPage: 0)
                    system.setCurrentPageIndicatorImage(wide, forPage: 0)
                }
                custom.layoutIfNeeded()
                system.layoutIfNeeded()
            }
        }
        try compare(presentation: false)
        try await Task.sleep(for: .milliseconds(240))
        try compare(presentation: true, inFlight: true)
        try await Task.sleep(for: .milliseconds(700))
        try compare(presentation: true)
    }
}

extension PageControlComparisonTests {
    @MainActor private class Trace: NSObject {
        enum Event: Equatable {
            case visibility(Bool), change, should(Int), initial(Int), value(Int)
        }

        var events: [Event] = []
        var times: [CFTimeInterval] = []
        var proposals: [Float] = []
        var allowLoop = false

        func shouldAdvance(to page: Int, progress: Float) -> Bool {
            events.append(.should(page))
            times.append(CACurrentMediaTime())
            proposals.append(progress)
            return page != 0 || allowLoop
        }

        func initial(_ page: Int) -> Float {
            events.append(.initial(page))
            return page == 1 ? 0.25 : 0
        }
    }

    @available(iOS 17.0, *)
    @MainActor private final class SystemTrace: Trace, @preconcurrency UIPageControlTimerProgressDelegate {
        func pageControlProgressVisibilityDidChange(_ progress: UIPageControlProgress) {
            events.append(.visibility(progress.isProgressVisible))
        }
        func pageControlTimerProgressDidChange(_ progress: UIPageControlTimerProgress) {
            events.append(.change)
        }
        func pageControlTimerProgress(_ progress: UIPageControlTimerProgress, shouldAdvanceToPage page: Int) -> Bool {
            shouldAdvance(to: page, progress: progress.currentProgress)
        }
        func pageControlProgress(_ progress: UIPageControlProgress, initialProgressForPage page: Int) -> Float {
            initial(page)
        }
    }

    private final class CustomTrace: Trace, QuickLayoutPageControlTimerProgressDelegate {
        func pageControlProgressVisibilityDidChange(_ progress: QuickLayoutPageControlProgress) {
            events.append(.visibility(progress.isProgressVisible))
        }
        func pageControlTimerProgressDidChange(_ progress: QuickLayoutPageControlTimerProgress) {
            events.append(.change)
        }
        func pageControlTimerProgress(_ progress: QuickLayoutPageControlTimerProgress, shouldAdvanceToPage page: Int) -> Bool {
            shouldAdvance(to: page, progress: progress.currentProgress)
        }
        func pageControlProgress(_ progress: QuickLayoutPageControlProgress, initialProgressForPage page: Int) -> Float {
            initial(page)
        }
    }

    func testCompareDurationReadbackBeforeAndAfterAttachment() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("UIPageControlTimerProgress requires iOS 17") }
        let custom = QuickLayoutPageControl()
        let system = UIPageControl()
        custom.numberOfPages = 3
        system.numberOfPages = 3
        let timer = QuickLayoutPageControlTimerProgress(preferredDuration: 4)
        let reference = UIPageControlTimerProgress(preferredDuration: 4)
        func compare(_ seconds: TimeInterval, page: Int) {
            timer.setDuration(seconds, forPage: page)
            reference.setDuration(seconds, forPage: page)
            for index in 0..<3 {
                XCTAssertEqual(timer.duration(forPage: index), reference.duration(forPage: index))
            }
        }
        compare(8, page: 0)
        custom.progress = timer
        system.progress = reference
        compare(1.5, page: 1)
        compare(6, page: 0)
        timer.preferredDuration = 3
        reference.preferredDuration = 3
        compare(0, page: 0)
        compare(0, page: 1)
    }

    func testCompareTimerIntervalsAndCallbacksWithUIKit() async throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("UIPageControlTimerProgress requires iOS 17") }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 100))
        let custom = QuickLayoutPageControl(frame: window.bounds)
        let system = UIPageControl(frame: window.bounds)
        window.addSubview(custom)
        window.addSubview(system)
        custom.numberOfPages = 2
        system.numberOfPages = 2
        let timer = QuickLayoutPageControlTimerProgress(preferredDuration: 0.5)
        let reference = UIPageControlTimerProgress(preferredDuration: 0.5)
        let actual = CustomTrace()
        let expected = SystemTrace()
        timer.delegate = actual
        reference.delegate = expected
        timer.resetsToInitialPageAfterEnd = true
        reference.resetsToInitialPageAfterEnd = true
        custom.progress = timer
        system.progress = reference
        defer {
            timer.pauseTimer()
            reference.pauseTimer()
            custom.removeFromSuperview()
            system.removeFromSuperview()
        }
        custom.addAction(UIAction { [unowned custom] _ in
            actual.events.append(.value(custom.currentPage))
        }, for: .valueChanged)
        system.addAction(UIAction { [unowned system] _ in
            expected.events.append(.value(system.currentPage))
        }, for: .valueChanged)

        // 显著不同的时长可区分“读回默认值”和真正按默认时长翻页。
        timer.setDuration(1.4, forPage: 0)
        reference.setDuration(1.4, forPage: 0)
        let start = CACurrentMediaTime()
        reference.resumeTimer()
        timer.resumeTimer()
        timer.setDuration(0.15, forPage: 1)
        reference.setDuration(0.15, forPage: 1)
        for _ in 0..<150 where timer.isRunning || reference.isRunning {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(timer.isRunning || reference.isRunning)
        guard expected.times.count == 2, actual.times.count == 2 else {
            return XCTFail("UIKit \(expected.events), QuickLayout \(actual.events)")
        }
        XCTAssertEqual(expected.events, [.visibility(true), .should(1), .initial(1), .value(1), .should(0)])
        XCTAssertEqual(actual.events, expected.events)
        for (name, trace) in [("UIKit", expected as Trace), ("QuickLayout", actual as Trace)] {
            let first = trace.times[0] - start
            let second = trace.times[1] - trace.times[0]
            let report = XCTAttachment(string: "Intervals \(first), \(second)\nCallbacks \(trace.events)\nProgress \(trace.proposals)")
            report.name = name
            report.lifetime = .keepAlways
            add(report)
            XCTAssertEqual(first, 0.5, accuracy: 0.16, name)
            XCTAssertEqual(second, 0.375, accuracy: 0.14, name)
            XCTAssertTrue(trace.proposals.allSatisfy { $0 > 0 && $0 < 1 })
        }
        XCTAssertEqual(timer.currentProgress, actual.proposals.last)
        XCTAssertEqual(reference.currentProgress, expected.proposals.last)
        actual.allowLoop = true
        expected.allowLoop = true
        reference.resumeTimer()
        timer.resumeTimer()
        for _ in 0..<50 where custom.currentPage != 0 || system.currentPage != 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(system.currentPage == 0 && custom.currentPage == 0)
        XCTAssertEqual(Array(expected.events.suffix(3)), [.should(0), .initial(0), .value(0)])
        XCTAssertEqual(actual.events, expected.events)
    }
}

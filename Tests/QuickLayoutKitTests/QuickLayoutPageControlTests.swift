@testable import QuickLayoutKitUIKit
import Testing
import UIKit

@MainActor
struct QuickLayoutPageControlTests {
    private final class Touch: UITouch {
        var point = CGPoint(x: 160, y: 25)
        override func location(in view: UIView?) -> CGPoint { point }
    }

    private func makeControl(image: UIImage? = nil) -> QuickLayoutPageControl {
        let control = QuickLayoutPageControl(frame: CGRect(x: 0, y: 0, width: 320, height: 50))
        control.numberOfPages = 5
        control.currentPage = 2
        control.preferredIndicatorImage = image
        control.layoutIfNeeded()
        return control
    }

    @Test func programmaticChangesClampSilentlyAndRemoveObsoleteImages() {
        let control = makeControl()
        var events = 0
        control.addAction(UIAction { _ in events += 1 }, for: .valueChanged)
        let image = UIImage(systemName: "star.fill")
        control.setIndicatorImage(image, forPage: 4)
        control.setCurrentPageIndicatorImage(image, forPage: 4)
        #expect(control.indicatorImage(forPage: 4) === image)
        #expect(control.currentPageIndicatorImage(forPage: 4) === image)
        control.currentPage = .max
        #expect(control.currentPage == 4)
        control.numberOfPages = 2
        #expect(control.currentPage == 1)
        control.numberOfPages = 5
        #expect(control.indicatorImage(forPage: 4) == nil)
        #expect(control.currentPageIndicatorImage(forPage: 4) == nil)
        control.currentPage = -1
        #expect(control.currentPage == 0)
        control.numberOfPages = -1
        #expect(control.numberOfPages == 0)
        #expect(control.accessibilityValue == nil)
        #expect(events == 0)
    }

    @Test func tapAndDragReportDistinctStates() {
        let control = makeControl()
        var changes: [QuickLayoutPageControl.InteractionState] = []
        control.addAction(UIAction { [unowned control] _ in
            changes.append(control.interactionState)
        }, for: .valueChanged)
        let touch = Touch()
        touch.point.x = 206
        #expect(control.beginTracking(touch, with: nil))
        control.endTracking(touch, with: nil)
        #expect(control.currentPage == 3)
        #expect(control.interactionState == .none)
        touch.point.x = 180
        #expect(control.beginTracking(touch, with: nil))
        touch.point.x = 110
        #expect(control.continueTracking(touch, with: nil))
        #expect(control.currentPage == 0)
        control.endTracking(touch, with: nil)
        #expect(changes == [.discrete, .continuous, .continuous, .continuous])
        #expect(control.interactionState == .none)
    }

    @Test func mirroredAndVerticalTapsRespectDirection() {
        let control = makeControl()
        let touch = Touch()
        control.semanticContentAttribute = .forceRightToLeft
        touch.point.x = 120
        #expect(control.beginTracking(touch, with: nil))
        control.endTracking(touch, with: nil)
        #expect(control.currentPage == 3)
        control.direction = .topToBottom
        control.frame.size = CGSize(width: 50, height: 320)
        touch.point = CGPoint(x: 25, y: 120)
        #expect(control.beginTracking(touch, with: nil))
        control.endTracking(touch, with: nil)
        #expect(control.currentPage == 2)
        control.direction = .bottomToTop
        #expect(control.beginTracking(touch, with: nil))
        control.endTracking(touch, with: nil)
        #expect(control.currentPage == 3)
    }

    @Test func cancellationAndSinglePageDoNotTurnPages() {
        let control = makeControl()
        let touch = Touch()
        control.allowsContinuousInteraction = false
        #expect(control.beginTracking(touch, with: nil))
        touch.point.x = 215
        _ = control.continueTracking(touch, with: nil)
        #expect(control.currentPage == 2)
        control.cancelTracking(with: nil)
        #expect(control.interactionState == .none)
        #expect(control.currentPage == 2)
        control.numberOfPages = 1
        control.hidesForSinglePage = true
        control.layoutIfNeeded()
        #expect(!control.beginTracking(touch, with: nil))
        #expect(control.accessibilityValue == nil)
        #expect(!control.point(inside: touch.point, with: nil))
    }

    @Test func accessibilityRespectsLimitsAndDisabledState() {
        let control = makeControl()
        var events = 0
        control.addAction(UIAction { _ in events += 1 }, for: .valueChanged)
        #expect(control.accessibilityTraits.contains(.adjustable))
        let initial = control.accessibilityValue
        control.accessibilityIncrement()
        #expect(control.currentPage == 3)
        #expect(control.accessibilityValue != initial)
        control.currentPage = 0
        control.accessibilityDecrement()
        control.isEnabled = false
        control.accessibilityIncrement()
        #expect(control.currentPage == 0)
        #expect(events == 1)
    }

    @Test func measuredSizesMatchSystemControl() {
        let control = QuickLayoutPageControl()
        let reference = UIPageControl()
        for count in [0, 1, 5, 8, 10, 30] {
            control.numberOfPages = count
            reference.numberOfPages = count
            reference.layoutIfNeeded()
            if #available(iOS 26, *) {
                let expected = reference.intrinsicContentSize
                #expect(abs(control.intrinsicContentSize.width - expected.width) < 1)
                #expect(abs(control.intrinsicContentSize.height - expected.height) < 1)
                if count > 0 {
                    #expect(abs(control.size(forNumberOfPages: count).width - reference.size(forNumberOfPages: count).width) < 1)
                }
            }
        }
    }

    @Test(arguments: [QuickLayoutPageControl.Direction.leftToRight, .rightToLeft, .topToBottom, .bottomToTop])
    func scrubbingUsesVisibleSlotsAndReversesInPlace(direction: QuickLayoutPageControl.Direction) {
        let control = makeControl()
        let vertical = direction == .topToBottom || direction == .bottomToTop
        let sign: CGFloat = direction == .rightToLeft || direction == .bottomToTop ? -1 : 1
        control.frame.size = vertical ? CGSize(width: 50, height: 320) : CGSize(width: 320, height: 50)
        control.direction = direction
        control.currentPage = 0
        control.numberOfPages = 30
        control.layoutIfNeeded()
        var pages: [Int] = []
        control.addAction(UIAction { [unowned control] _ in pages.append(control.currentPage) }, for: .valueChanged)
        let touch = Touch()
        func place(_ offset: CGFloat) {
            touch.point = vertical ? CGPoint(x: 25, y: 160 + offset * sign) : CGPoint(x: 160 + offset * sign, y: 25)
        }
        place(-79)
        #expect(control.beginTracking(touch, with: nil))
        for x: CGFloat in [-4, -4, -79] {
            place(x)
            #expect(control.continueTracking(touch, with: nil))
            control.layoutIfNeeded()
        }
        control.endTracking(touch, with: nil)
        #expect(pages == [1, 2, 3, 4, 3, 2, 1, 0])
    }

    @Test func leavingEdgeAndCancellingBothStopAutomaticSteps() async throws {
        let control = makeControl()
        control.numberOfPages = 30
        control.currentPage = 0
        let touch = Touch()
        touch.point.x = 81
        #expect(control.beginTracking(touch, with: nil))
        touch.point.x = 310
        #expect(control.continueTracking(touch, with: nil))
        #expect(control.currentPage == 7)
        for _ in 0..<30 where control.currentPage == 7 {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(control.currentPage > 7)
        touch.point.x = 156
        #expect(control.continueTracking(touch, with: nil))
        let stopped = control.currentPage
        try await Task.sleep(nanoseconds: 160_000_000)
        #expect(control.currentPage == stopped)
        touch.point.x = 310
        #expect(control.continueTracking(touch, with: nil))
        control.cancelTracking(with: nil)
        let cancelled = control.currentPage
        try await Task.sleep(nanoseconds: 160_000_000)
        #expect(control.currentPage == cancelled)
        #expect(control.interactionState == .none)
    }

    @Test func manyPagesReuseVisibleIndicatorsAndHoldStillDuringDrag() {
        let control = makeControl()
        control.numberOfPages = 1000
        control.currentPage = 0
        control.layoutIfNeeded()
        let visible = control.subviews.compactMap { $0 as? UIImageView }
        #expect(visible.count == 10)
        let touch = Touch()
        touch.point.x = 81
        #expect(control.beginTracking(touch, with: nil))
        touch.point.x = 156
        #expect(control.continueTracking(touch, with: nil))
        let page = control.currentPage
        #expect(page == 4)
        control.layoutIfNeeded()
        control.endTracking(touch, with: nil)
        #expect(control.currentPage == page)
        #expect(control.subviews.compactMap { $0 as? UIImageView } == visible)
    }
}

extension QuickLayoutPageControlTests {
    private final class Delegate: NSObject, QuickLayoutPageControlTimerProgressDelegate {
        var visibility: [Bool] = []
        var proposedPages: [Int] = []
        var allowsAdvance = true
        var ticks = 0
        var callbacks: [String] = []

        func pageControlProgress(_ progress: QuickLayoutPageControlProgress, initialProgressForPage page: Int) -> Float {
            callbacks.append("initial \(page)")
            return page == 1 ? 0.25 : 0
        }

        func pageControlProgressVisibilityDidChange(_ progress: QuickLayoutPageControlProgress) {
            visibility.append(progress.isProgressVisible)
        }

        func pageControlTimerProgressDidChange(_ progress: QuickLayoutPageControlTimerProgress) {
            ticks += 1
        }

        func pageControlTimerProgress(_ progress: QuickLayoutPageControlTimerProgress, shouldAdvanceToPage page: Int) -> Bool {
            callbacks.append("should \(page)")
            proposedPages.append(page)
            return allowsAdvance
        }
    }

    @Test func manualProgressTracksPageAndScrubbing() {
        let control = makeControl()
        let progress = QuickLayoutPageControlProgress()
        let delegate = Delegate()
        progress.delegate = delegate
        let width = control.intrinsicContentSize.width
        control.progress = progress
        #expect(control.intrinsicContentSize.width > width)
        progress.currentProgress = 2
        #expect(progress.currentProgress == 1)
        progress.currentProgress = -1
        #expect(progress.currentProgress == 0)
        control.currentPage = 1
        #expect(progress.currentProgress == 0.25)
        let touch = Touch()
        #expect(control.beginTracking(touch, with: nil))
        touch.point.x += 30
        #expect(control.continueTracking(touch, with: nil))
        #expect(!progress.isProgressVisible)
        control.cancelTracking(with: nil)
        #expect(delegate.visibility == [true, false, true])
        control.progress = nil
        #expect(control.intrinsicContentSize.width == width)
    }

    @Test func timerSuspendsForWindowAndPreservesExplicitPause() {
        let control = makeControl()
        let window = UIWindow(frame: control.frame)
        let timer = QuickLayoutPageControlTimerProgress(preferredDuration: 4)
        #expect(!timer.isProgressVisible)
        control.progress = timer
        timer.resumeTimer()
        #expect(!timer.isRunning)
        window.addSubview(control)
        #expect(timer.isRunning)
        timer.advance(by: 1)
        control.removeFromSuperview()
        #expect(!timer.isRunning)
        timer.advance(by: 3)
        #expect(timer.currentProgress == 0.25)
        window.addSubview(control)
        #expect(timer.isRunning)
        timer.advance(by: 1)
        #expect(timer.currentProgress == 0.5)

        let touch = Touch()
        for pause in [false, true] {
            touch.point.x = 160
            #expect(control.beginTracking(touch, with: nil))
            touch.point.x += 6
            _ = control.continueTracking(touch, with: nil)
            #expect(!timer.isProgressVisible && !timer.isRunning)
            if pause { timer.pauseTimer() }
            timer.advance(by: 2)
            control.cancelTracking(with: nil)
            #expect(timer.currentProgress == 0.5)
            #expect(timer.isProgressVisible)
            #expect(timer.isRunning == !pause)
        }
        control.removeFromSuperview()
        window.addSubview(control)
        #expect(!timer.isRunning)
        timer.resumeTimer()
        control.progress = QuickLayoutPageControlProgress()
        #expect(!timer.isRunning)
        control.removeFromSuperview()
    }

    private final class PageTimer: QuickLayoutPageControlTimerProgress {
        override func duration(forPage page: Int) -> TimeInterval {
            page == 2 ? 4 : super.duration(forPage: page)
        }
    }

    @Test func timerUsesOverriddenDurationAndDiscardsStaleCallbacks() {
        let control = makeControl()
        let window = UIWindow(frame: control.frame)
        window.addSubview(control)
        defer { control.removeFromSuperview() }
        let timer = PageTimer(preferredDuration: 2)
        control.progress = timer
        timer.resumeTimer()
        timer.advance(by: 2)
        #expect(timer.currentProgress == 0.5)
        #expect(control.currentPage == 2)
        control.addAction(UIAction { [weak control] _ in control?.progress = nil }, for: .valueChanged)
        timer.advance(by: 2)
        #expect(control.currentPage == 3)
        #expect(!timer.isRunning)
        timer.advance(by: 10)
        #expect(control.currentPage == 3)
    }

    @Test func timerReadsDurationAtResumeAndPageChanges() {
        let control = makeControl()
        let window = UIWindow(frame: control.frame)
        window.addSubview(control)
        defer { control.removeFromSuperview() }
        let timer = QuickLayoutPageControlTimerProgress(preferredDuration: 2)
        control.progress = timer
        timer.resumeTimer()
        timer.advance(by: 0.5)
        timer.preferredDuration = 4
        timer.advance(by: 0.5)
        #expect(timer.currentProgress == 0.5)
        timer.pauseTimer()
        timer.resumeTimer()
        timer.advance(by: 1)
        #expect(timer.currentProgress == 0.5)
        timer.preferredDuration = 8
        timer.advance(by: 2)
        #expect(control.currentPage == 3)
        timer.advance(by: 2)
        #expect(timer.currentProgress == 0.25)
    }

    @Test func timerHonorsLoopVetoAndPauseWithoutTickCallbacks() {
        let control = makeControl()
        control.numberOfPages = 2
        control.currentPage = 0
        let timer = QuickLayoutPageControlTimerProgress(preferredDuration: 2)
        let delegate = Delegate()
        timer.delegate = delegate
        timer.setDuration(4, forPage: 0)
        #expect(timer.duration(forPage: 0) == 2)
        timer.setDuration(0, forPage: 0)
        #expect(timer.duration(forPage: 0) == 2)
        let window = UIWindow(frame: control.frame)
        defer { control.removeFromSuperview() }
        window.addSubview(control)
        control.progress = timer
        control.addAction(UIAction { [unowned control] _ in
            #expect(control.interactionState == .discrete)
            delegate.callbacks.append("event \(control.currentPage)")
        }, for: .valueChanged)
        timer.resumeTimer()
        timer.advance(by: 1)
        #expect(timer.currentProgress == 0.5)
        timer.pauseTimer()
        timer.advance(by: 1)
        #expect(timer.currentProgress == 0.5)
        timer.resumeTimer()
        timer.advance(by: 1)
        #expect(control.currentPage == 1)
        #expect(timer.currentProgress == 0.25)
        timer.advance(by: 2)
        #expect(!timer.isRunning)
        #expect(control.currentPage == 1)
        timer.resetsToInitialPageAfterEnd = true
        timer.resumeTimer()
        timer.advance(by: 2)
        #expect(control.currentPage == 0)
        delegate.allowsAdvance = false
        timer.advance(by: 1.75)
        timer.advance(by: 0.25)
        #expect(control.currentPage == 0)
        #expect(!timer.isRunning)
        #expect(timer.currentProgress == 0.875)
        #expect(delegate.proposedPages == [1, 0, 1])
        #expect(delegate.ticks == 0)
        #expect(delegate.callbacks == ["should 1", "initial 1", "event 1",
                                       "should 0", "initial 0", "event 0", "should 1"])
        timer.resumeTimer()
        control.progress = nil
        #expect(!timer.isRunning)
    }
}

extension QuickLayoutPageControlTests {
    /// 对比实际渲染后的圆点投影，不依赖 UIKit 内部的子视图类型。
    @Test func renderedDotsMatchUIKit() throws {
        guard #available(iOS 26, *) else { return }
        for (count, index, rtl) in [(5, 0, false), (5, 3, true), (30, 4, false), (30, 29, false)] {
            let custom = makeControl()
            let system = UIPageControl(frame: custom.frame)
            custom.numberOfPages = count
            system.numberOfPages = count
            custom.currentPage = index
            system.currentPage = index
            custom.direction = rtl ? .rightToLeft : .leftToRight
            system.direction = rtl ? .rightToLeft : .leftToRight
            let actual = try dotRuns(custom)
            let expected = try dotRuns(system)
            try #require(!expected.isEmpty && actual.count == expected.count)
            for (a, b) in zip(actual, expected) {
                #expect(abs(a.range.lowerBound - b.range.lowerBound) <= 2)
                #expect(abs(a.range.upperBound - b.range.upperBound) <= 2)
                #expect(a.selected == b.selected)
            }
        }
    }

    @Test func progressTrackAndFillMatchUIKit() throws {
        guard #available(iOS 26, *) else { return }
        for rtl in [false, true] {
            let custom = makeControl()
            let system = UIPageControl(frame: custom.frame)
            system.numberOfPages = 5
            system.currentPage = 2
            custom.direction = rtl ? .rightToLeft : .leftToRight
            system.direction = rtl ? .rightToLeft : .leftToRight
            custom.progress = QuickLayoutPageControlProgress()
            system.progress = UIPageControlProgress()
            for value: Float in [0, 0.25, 0.5, 0.75, 1] {
                custom.progress?.currentProgress = value
                system.progress?.currentProgress = value
                let actual = try dotRuns(custom, threshold: 200)
                let expected = try dotRuns(system, threshold: 200)
                try #require(actual.count == 1 && expected.count == 1)
                #expect(abs(actual[0].range.lowerBound - expected[0].range.lowerBound) <= 2)
                #expect(abs(actual[0].range.upperBound - expected[0].range.upperBound) <= 2)
                #expect(abs(custom.intrinsicContentSize.width - system.intrinsicContentSize.width) < 1)
            }
        }
    }

    /// 在黑色背景上截取中心扫描线。白色为选中点，灰色为普通点。
    private func dotRuns(_ control: UIControl, threshold: UInt8 = 35) throws -> [(range: Range<Int>, selected: Bool)] {
        control.layoutIfNeeded()
        let width = Int(control.bounds.width)
        let height = Int(control.bounds.height)
        let context = try #require(CGContext(data: nil, width: width, height: height,
                                             bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(UIColor.black.cgColor)
        context.fill(control.bounds)
        control.layer.render(in: context)
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        var runs: [(range: Range<Int>, selected: Bool)] = []
        var start: Int?
        for x in 0..<width {
            let brightness = pixels[(height / 2 * width + x) * 4]
            if brightness > threshold {
                if start == nil { start = x }
            } else if let begin = start {
                let center = (begin + x) / 2
                runs.append((begin..<x, pixels[(height / 2 * width + center) * 4] > 200))
                start = nil
            }
        }
        return runs
    }
}

extension QuickLayoutPageControlTests {
    private func bitmap(_ width: CGFloat, _ height: CGFloat) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        return UIGraphicsImageRenderer(bounds: bounds).image { context in
            UIColor.red.setFill()
            context.fill(bounds)
        }.withRenderingMode(.alwaysOriginal)
    }

    @Test func customImageSizesMatchUIKit() {
        guard #available(iOS 26, *) else { return }
        let configured = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 30))
        let icons: [UIImage?] = [bitmap(6, 4), bitmap(28, 12), bitmap(8, 24), bitmap(70, 20),
                                 bitmap(60, 65), bitmap(64, 60), UIImage(systemName: "star.fill"), configured, nil]
        for icon in icons {
            // 每种图片独立测量，动态替换另测。
            let custom = makeControl(image: icon)
            let system = UIPageControl(frame: custom.frame)
            system.numberOfPages = 5
            system.preferredIndicatorImage = icon
            custom.preferredCurrentPageIndicatorImage = bitmap(36, 18)
            system.preferredCurrentPageIndicatorImage = custom.preferredCurrentPageIndicatorImage
            custom.layoutIfNeeded()
            system.layoutIfNeeded()
            for count in [1, 3, 5, 10] {
                let actual = custom.size(forNumberOfPages: count)
                let expected = system.size(forNumberOfPages: count)
                #expect(abs(actual.width - expected.width) < 0.6)
                #expect(abs(actual.height - expected.height) < 0.6)
            }
            #expect(abs(custom.intrinsicContentSize.width - system.intrinsicContentSize.width) < 0.6)
            #expect(abs(custom.intrinsicContentSize.height - system.intrinsicContentSize.height) < 0.6)
        }
    }

    @Test func firstMeasurementOfPreferredImageMatchesUIKit() {
        guard #available(iOS 26, *) else { return }
        let first = bitmap(12, 8), replacement = bitmap(28, 16)
        for count in [0, 1, 2, 5] {
            let custom = QuickLayoutPageControl()
            let system = UIPageControl()
            custom.numberOfPages = 5
            system.numberOfPages = 5
            custom.preferredIndicatorImage = first
            system.preferredIndicatorImage = first
            let override = bitmap(8, 20)
            custom.setIndicatorImage(override, forPage: 0)
            system.setIndicatorImage(override, forPage: 0)
            _ = custom.size(forNumberOfPages: count)
            _ = system.size(forNumberOfPages: count)
            custom.preferredIndicatorImage = replacement
            system.preferredIndicatorImage = replacement
            #expect(custom.intrinsicContentSize == system.intrinsicContentSize)
            #expect(custom.size(forNumberOfPages: 3) == system.size(forNumberOfPages: 3))
        }
    }

    @Test func replacingPreferredImagesPreservesMeasuredSlots() throws {
        guard #available(iOS 26, *) else { return }
        let initial = bitmap(12, 8), wide = bitmap(28, 16), selected = bitmap(18, 20)
        for direction in [UIPageControl.Direction.leftToRight, .rightToLeft, .topToBottom, .bottomToTop] {
            let custom = makeControl(image: initial)
            let system = UIPageControl(frame: custom.frame)
            system.numberOfPages = 5
            system.currentPage = 2
            system.preferredIndicatorImage = initial
            custom.direction = try #require(.init(rawValue: direction.rawValue))
            system.direction = direction
            if direction == .topToBottom || direction == .bottomToTop {
                custom.frame.size = CGSize(width: 50, height: 320)
                system.frame = custom.frame
            }
            try compareImages(custom, system)
            let measured = system.intrinsicContentSize
            custom.preferredIndicatorImage = wide
            system.preferredIndicatorImage = wide
            #expect(custom.intrinsicContentSize == measured)
            try compareImages(custom, system)
            custom.preferredCurrentPageIndicatorImage = selected
            system.preferredCurrentPageIndicatorImage = selected
            for control in [custom as UIControl, system] {
                control.invalidateIntrinsicContentSize()
                control.setNeedsLayout()
            }
            custom.currentPage = 3
            system.currentPage = 3
            try compareImages(custom, system)
            #expect(custom.intrinsicContentSize == measured)
            custom.setCurrentPageIndicatorImage(nil, forPage: 1)
            system.setCurrentPageIndicatorImage(nil, forPage: 1)
            #expect(custom.intrinsicContentSize != measured)
            try compareImages(custom, system)
        }
    }

    @Test func imageCacheInvalidationMatchesUIKit() throws {
        guard #available(iOS 26, *) else { return }
        let first = bitmap(12, 8), next = bitmap(24, 14), override = bitmap(10, 20)
        let custom = makeControl(image: first)
        let system = UIPageControl(frame: custom.frame)
        system.numberOfPages = 5
        system.currentPage = 2
        system.preferredIndicatorImage = first
        custom.setIndicatorImage(override, forPage: 1)
        system.setIndicatorImage(override, forPage: 1)
        try compareImages(custom, system)
        func replace(_ image: UIImage?) {
            custom.preferredIndicatorImage = image
            system.preferredIndicatorImage = image
        }
        replace(next)
        custom.setIndicatorImage(override, forPage: 1)
        system.setIndicatorImage(override, forPage: 1)
        custom.numberOfPages = 5
        system.numberOfPages = 5
        try compareImages(custom, system)
        custom.setIndicatorImage(nil, forPage: 3)
        system.setIndicatorImage(nil, forPage: 3)
        try compareImages(custom, system)
        replace(first)
        custom.direction = .rightToLeft
        system.direction = .rightToLeft
        try compareImages(custom, system)
        replace(next)
        custom.numberOfPages = 6
        system.numberOfPages = 6
        try compareImages(custom, system)
        replace(nil)
        #expect(custom.intrinsicContentSize == system.intrinsicContentSize)
        custom.setIndicatorImage(nil, forPage: 1)
        system.setIndicatorImage(nil, forPage: 1)
        #expect(abs(custom.intrinsicContentSize.width - system.intrinsicContentSize.width) < 0.6)
    }

    @Test func mixedImageFramesAndPrecedenceMatchUIKit() throws {
        guard #available(iOS 26, *) else { return }
        let custom = makeControl()
        let system = UIPageControl(frame: custom.frame)
        system.numberOfPages = 5
        let normal = bitmap(12, 8)
        let selected = bitmap(30, 5)
        let wide = bitmap(28, 10)
        let tall = bitmap(8, 24)
        let active = bitmap(18, 19)
        custom.preferredIndicatorImage = normal
        system.preferredIndicatorImage = normal
        custom.preferredCurrentPageIndicatorImage = selected
        system.preferredCurrentPageIndicatorImage = selected
        for (page, image) in [(1, wide), (3, tall)] {
            custom.setIndicatorImage(image, forPage: page)
            system.setIndicatorImage(image, forPage: page)
        }
        custom.setCurrentPageIndicatorImage(active, forPage: 3)
        system.setCurrentPageIndicatorImage(active, forPage: 3)
        #expect(custom.indicatorImage(forPage: 1) === wide)
        #expect(custom.currentPageIndicatorImage(forPage: 3) === active)
        #expect(custom.currentPageIndicatorImage(forPage: 1) == nil)
        #expect(custom.indicatorImage(forPage: 0) == nil)

        for direction in [UIPageControl.Direction.leftToRight, .rightToLeft, .topToBottom, .bottomToTop] {
            custom.direction = try #require(QuickLayoutPageControl.Direction(rawValue: direction.rawValue))
            system.direction = direction
            let vertical = direction == .topToBottom || direction == .bottomToTop
            custom.frame.size = vertical ? CGSize(width: 50, height: 320) : CGSize(width: 320, height: 50)
            system.frame = custom.frame
            for page in [0, 1, 3] {
                custom.currentPage = page
                system.currentPage = page
                try compareImages(custom, system)
            }
        }
        custom.setCurrentPageIndicatorImage(nil, forPage: 3)
        system.setCurrentPageIndicatorImage(nil, forPage: 3)
        try compareImages(custom, system)
        custom.setIndicatorImage(nil, forPage: 3)
        system.setIndicatorImage(nil, forPage: 3)
        try compareImages(custom, system)
    }

    @Test func constrainedImageWindowsMatchUIKit() throws {
        guard #available(iOS 26, *) else { return }
        for direction in [UIPageControl.Direction.leftToRight, .rightToLeft, .topToBottom, .bottomToTop] {
            let vertical = direction == .topToBottom || direction == .bottomToTop
            func size(_ along: CGFloat, _ across: CGFloat) -> CGSize {
                vertical ? CGSize(width: across, height: along) : CGSize(width: along, height: across)
            }
            func icon(_ along: CGFloat, _ across: CGFloat) -> UIImage {
                let s = size(along, across)
                return bitmap(s.width, s.height)
            }
            let normal = icon(14, 10), wide = icon(28, 12), tall = icon(10, 22)
            for width: CGFloat in [32, 80, 100, 120, 140, 160, 180, 200, 220, 240, 250, 320] {
                let custom = QuickLayoutPageControl(frame: CGRect(origin: .zero, size: size(width, 52)))
                let system = UIPageControl(frame: custom.frame)
                custom.numberOfPages = 30
                system.numberOfPages = 30
                custom.direction = try #require(.init(rawValue: direction.rawValue))
                system.direction = direction
                custom.backgroundStyle = .prominent
                system.backgroundStyle = .prominent
                custom.preferredIndicatorImage = normal
                system.preferredIndicatorImage = normal
                for (page, image) in [(1, wide), (2, tall)] {
                    custom.setIndicatorImage(image, forPage: page)
                    system.setIndicatorImage(image, forPage: page)
                }
                for page in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 29, 2, 0] {
                    custom.currentPage = page
                    system.currentPage = page
                    try compareImages(custom, system, constrained: true)
                }
                let a = try #require(backgroundFrame(custom))
                let b = try #require(backgroundFrame(system))
                #expect(abs(a.width - b.width) < 0.6 && abs(a.height - b.height) < 0.6)
            }
        }
    }

    private func backgroundFrame(_ control: UIControl) -> CGRect? {
        func visit(_ view: UIView) -> CGRect? {
            if view is UIVisualEffectView { return view.convert(view.bounds, to: control) }
            for child in view.subviews {
                if let frame = visit(child) { return frame }
            }
            return nil
        }
        return visit(control)
    }

    @Test func wideLastPageStaysVisibleAcrossResizes() throws {
        guard #available(iOS 26, *) else { return }
        let custom = QuickLayoutPageControl(frame: CGRect(x: 0, y: 0, width: 140, height: 52))
        let system = UIPageControl(frame: custom.frame)
        custom.numberOfPages = 15
        system.numberOfPages = 15
        for page in 0..<15 {
            let icon = bitmap(page == 14 ? 36 : 12, CGFloat(6 + page))
            custom.setIndicatorImage(icon, forPage: page)
            system.setIndicatorImage(icon, forPage: page)
        }
        for page in [0, 4, 8, 12, 13, 14] {
            custom.currentPage = page
            system.currentPage = page
            try compareImages(custom, system, constrained: true)
        }
        for width: CGFloat in [100, 180, 120, 244, 140] {
            custom.frame.size.width = width
            system.frame.size.width = width
            try compareImages(custom, system, constrained: true)
            #expect(imageFrames(custom).last?.0.width == 36)
        }
    }

    @Test func mixedImagesReverseMidScrollWithoutDuplicates() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 140, height: 52))
        let control = QuickLayoutPageControl(frame: window.bounds)
        control.numberOfPages = 30
        control.preferredIndicatorImage = bitmap(14, 10)
        control.setIndicatorImage(bitmap(28, 12), forPage: 1)
        control.setIndicatorImage(bitmap(10, 22), forPage: 2)
        control.currentPage = 4
        window.addSubview(control)
        control.layoutIfNeeded()
        let before = control.subviews.compactMap { $0 as? UIImageView }
        try #require(before.count == 5)
        for page in [5, 3, 5, 3] {
            control.currentPage = page
            control.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 35_000_000)
        }
        try await Task.sleep(nanoseconds: 350_000_000)
        let after = control.subviews.compactMap { $0 as? UIImageView }
        #expect(after.count == 5)
        #expect(after.filter { $0.image?.size.width == 28 }.count == 1)
        #expect(after.contains(before[1]))
        #expect(after.allSatisfy { !$0.isHidden && $0.transform.a > 0.5 })
    }

    @Test func distantJumpsKeepOnlyVisibleImagesAndCancelOnReload() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 132, height: 60))
        let control = QuickLayoutPageControl(frame: window.bounds)
        let widths: [CGFloat] = [12, 28, 8, 12, 32, 6, 14, 24, 10, 26, 12, 8, 18, 30, 14]
        let images = widths.map { bitmap($0, 12) }
        control.numberOfPages = 300
        for page in 0..<control.numberOfPages {
            control.setIndicatorImage(images[page % images.count], forPage: page)
        }
        window.addSubview(control)
        control.layoutIfNeeded()
        for page in [299, 0, 170, 20] {
            control.currentPage = page
            control.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 50_000_000)
            let views = control.subviews.compactMap { $0 as? UIImageView }
            // 132 点宽最多容纳 8 个最小占位，滚动时两端会同时露出图片。
            #expect((1...10).contains(views.count))
            for (left, right) in zip(views, views.dropFirst()) {
                let spacing = (left.bounds.width + right.bounds.width) / 2 + 8
                #expect(abs(right.center.x - left.center.x - spacing) < 0.01)
            }
        }
        control.numberOfPages = 2
        control.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 350_000_000)
        #expect(control.currentPage == 1)
        #expect(imageFrames(control).map { $0.0 } == images.prefix(2).map(\.size))
    }

    @Test func irregularImagesAtWidthBreakpointsMatchUIKit() throws {
        guard #available(iOS 26, *) else { return }
        let samples: [([CGFloat], [Int])] = [
            ([12, 28, 8, 12, 32, 6, 14, 24, 10, 26, 12, 8, 18, 30, 14],
             [80, 99, 100, 108, 109, 110, 115, 116, 117, 131, 132, 133, 142, 144, 151, 152, 153,
              179, 180, 181, 210, 250, 252, 262, 320]),
            ([11, 17, 23, 9, 41, 10, 24, 13, 6, 20, 35, 18, 12, 15, 28, 22, 7, 40, 6, 18, 9, 16, 30, 12],
             [91, 126, 168, 196, 224, 266, 280, 301, 320]),
            ([22, 13, 9, 11, 6, 8, 12, 13, 32, 10, 14, 26, 40, 36, 12], [77, 112, 119, 126, 133, 210, 238])
        ]
        for (widths, limits) in samples {
            // 每页高度唯一，相同宽度的图片也能按页识别。
            let icons = widths.enumerated().map { bitmap($0.element, CGFloat($0.offset + 6)) }
            for limit in limits {
                let custom = QuickLayoutPageControl(frame: CGRect(x: 0, y: 0, width: limit, height: 60))
                let system = UIPageControl(frame: custom.frame)
                custom.numberOfPages = widths.count
                system.numberOfPages = widths.count
                for (page, icon) in icons.enumerated() {
                    custom.setIndicatorImage(icon, forPage: page)
                    system.setIndicatorImage(icon, forPage: page)
                }
                let jumps = [2, widths.count - 3, 5, 1, widths.count - 1, 0, 8]
                for page in Array(widths.indices) + Array(widths.indices.reversed()) + jumps {
                    custom.currentPage = page
                    system.currentPage = page
                    try compareImages(custom, system, constrained: true)
                    if limit == 180 && page == 8 {
                        // 七格缩成六格后，重绘不能触发第二次滚动。
                        custom.setNeedsLayout()
                        try compareImages(custom, system, constrained: true)
                    }
                }
            }
        }
    }

    private func compareImages(_ custom: QuickLayoutPageControl, _ system: UIPageControl,
                               constrained: Bool = false) throws {
        custom.layoutIfNeeded()
        system.layoutIfNeeded()
        let a = custom.intrinsicContentSize
        let b = system.intrinsicContentSize
        #expect(abs(a.width - b.width) < 0.6 && abs(a.height - b.height) < 0.6)
        let actual = imageFrames(custom)
        let expected = imageFrames(system)
        let context = "size=\(system.bounds.size) page=\(system.currentPage) direction=\(custom.direction)"
        try #require(actual.count == expected.count, "\(context) actual=\(actual.count) expected=\(expected.count)")
        if !constrained { #expect(expected.count == system.numberOfPages) }
        for (lhs, rhs) in zip(actual, expected) {
            #expect(lhs.0 == rhs.0, "\(context)")
            #expect(abs(lhs.1.midX - rhs.1.midX) < 0.6, "\(context)")
            #expect(abs(lhs.1.midY - rhs.1.midY) < 0.6, "\(context)")
            #expect(abs(lhs.1.width - rhs.1.width) < 0.03 && abs(lhs.1.height - rhs.1.height) < 0.03,
                    "\(context) actual=\(lhs.1.size) expected=\(rhs.1.size)")
        }
    }

    private func imageFrames(_ control: UIControl) -> [(CGSize, CGRect)] {
        var frames: [(CGSize, CGRect)] = []
        func visit(_ view: UIView) {
            guard !view.isHidden && view.alpha > 0 else { return }
            if let image = (view as? UIImageView)?.image {
                let frame = view.convert(view.bounds, to: control)
                if frame.width > 0.1 && frame.height > 0.1 { frames.append((image.size, frame)) }
            } else {
                for child in view.subviews { visit(child) }
            }
        }
        visit(control)
        return frames.sorted { control.bounds.width > control.bounds.height ? $0.1.midX < $1.1.midX : $0.1.midY < $1.1.midY }
    }

    @Test func imageTintAndSelectedBoundsMatchUIKit() throws {
        guard #available(iOS 26, *) else { return }
        let normal = bitmap(12, 14)
        let custom = makeControl(image: normal)
        let system = UIPageControl(frame: custom.frame)
        system.numberOfPages = 5
        system.currentPage = 2
        let selected = bitmap(34, 6)
        system.preferredIndicatorImage = normal
        custom.preferredCurrentPageIndicatorImage = selected
        system.preferredCurrentPageIndicatorImage = selected
        custom.currentPageIndicatorTintColor = .white
        system.currentPageIndicatorTintColor = .white
        custom.pageIndicatorTintColor = .darkGray
        system.pageIndicatorTintColor = .darkGray
        let actual = try dotRuns(custom)
        let expected = try dotRuns(system)
        try #require(actual.count == 5 && expected.count == 5)
        for (lhs, rhs) in zip(actual, expected) {
            #expect(lhs.range == rhs.range)
            #expect(lhs.selected == rhs.selected)
        }
        #expect(actual[2].range.count == 12)
        #expect(actual.filter(\.selected).count == 1)
    }

    @Test func wideImagesAlsoChangeTouchBoundaries() {
        let control = makeControl()
        control.preferredIndicatorImage = bitmap(12, 12)
        control.setIndicatorImage(bitmap(36, 16), forPage: 2)
        control.layoutIfNeeded()
        let touch = Touch()
        touch.point.x = 178
        #expect(control.beginTracking(touch, with: nil))
        control.endTracking(touch, with: nil)
        #expect(control.currentPage == 2)
        touch.point.x = 160
        #expect(control.beginTracking(touch, with: nil))
        touch.point.x += 24
        _ = control.continueTracking(touch, with: nil)
        #expect(control.currentPage == 3)
        control.endTracking(touch, with: nil)
    }
}

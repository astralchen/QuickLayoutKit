import Testing
import UIKit
import QuickLayoutKitUIKit

@MainActor
struct QuickLayoutSliderTests {
    private final class Touch: UITouch {
        var x: CGFloat = 0
        var y: CGFloat = 22
        override func location(in view: UIView?) -> CGPoint { CGPoint(x: x, y: y) }
    }

    @Test func holdingEnlargesTheArtworkWithoutMovingTheEndpoints() throws {
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 208, height: 44))
        let thumb = try #require(slider.subviews.last)
        let track = try #require(slider.subviews.first)
        slider.value = 0.5
        slider.layoutIfNeeded()
        let originalThumb = thumb.frame
        let originalTrack = track.frame
        let touch = Touch()
        touch.x = thumb.center.x
        #expect(slider.beginTracking(touch, with: nil))
        slider.layoutIfNeeded()
        #expect(thumb.frame.width > originalThumb.width && track.frame.height > originalTrack.height)
        #expect(thumb.frame.midX == originalThumb.midX && track.frame.width == originalTrack.width)
        touch.x = slider.bounds.maxX + 20
        #expect(slider.continueTracking(touch, with: nil))
        #expect(slider.value == 1)
        slider.cancelTracking(with: nil)
        slider.layoutIfNeeded()
        #expect(slider.value == 0.5)
        #expect(thumb.frame == originalThumb && track.frame == originalTrack)

        slider.semanticContentAttribute = .forceRightToLeft
        touch.x = 4
        #expect(slider.beginTracking(touch, with: nil))
        #expect(slider.value == 1)
        touch.x = 154
        slider.endTracking(touch, with: nil)
        slider.layoutIfNeeded()
        #expect(slider.value == 0.25)
        #expect(thumb.frame.midX == touch.x && thumb.frame.size == CGSize(width: 6, height: 6))
    }

    @Test(arguments: [false, true])
    func referenceAppearanceAndPrecisionDrag(rtl: Bool) async throws {
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 208, height: 44))
        slider.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
        slider.backgroundColor = UIColor(white: 0.06, alpha: 1)
        slider.trackConfiguration = .init(allowsTickValuesOnly: false, ticks: [.init(position: 0.15), .init(position: 0.65)])
        func recordAppearance(_ name: String) {
            guard !rtl else { return }
            let image = UIGraphicsImageRenderer(bounds: slider.bounds).image { context in
                slider.layer.render(in: context.cgContext)
            }
            Attachment.record(image, named: name, as: .png)
        }
        let track = try #require(slider.subviews.first)
        let fill = try #require(track.subviews.first)
        let thumb = try #require(slider.subviews.last)
        slider.value = 0.5
        slider.layoutIfNeeded()
        recordAppearance("timeline-idle")
        #expect(track.frame.height == 2 && thumb.frame.size == CGSize(width: 4, height: 4))
        #expect(fill.backgroundColor == UIColor(white: 154 / 255, alpha: 1))
        #expect(track.backgroundColor == UIColor(white: 54 / 255, alpha: 1))
        let touch = Touch()
        touch.x = 104
        #expect(slider.beginTracking(touch, with: nil))
        recordAppearance("timeline-dragging")
        #expect(track.frame.height == 12 && thumb.frame.size == CGSize(width: 8, height: 16))
        #expect(fill.backgroundColor == UIColor(white: 208 / 255, alpha: 1))
        #expect(track.backgroundColor == UIColor(white: 45 / 255, alpha: 1))
        #expect(thumb.backgroundColor == .white && thumb.layer.cornerRadius == 4)
        touch.y -= 56
        #expect(slider.continueTracking(touch, with: nil))
        #expect(slider.isPrecisionScrubbing && slider.value == 0.5)
        touch.x += rtl ? -40 : 40
        #expect(slider.continueTracking(touch, with: nil))
        #expect(slider.value == 0.55)
        touch.y += 56
        #expect(slider.continueTracking(touch, with: nil))
        #expect(!slider.isPrecisionScrubbing && slider.value == 0.55)
        touch.x += rtl ? -40 : 40
        slider.endTracking(touch, with: nil)
        recordAppearance("timeline-released")
        #expect(slider.value == 0.75 && track.frame.height == 4)
        try await Task.sleep(nanoseconds: 3_200_000_000)
        #expect(track.frame.height == 2 && thumb.frame.size == CGSize(width: 4, height: 4))
    }

    @Test(arguments: [false, true])
    func thumblessStyleUsesTheFullTrackAndRestoresTheThumb(rightToLeft: Bool) throws {
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        slider.semanticContentAttribute = rightToLeft ? .forceRightToLeft : .forceLeftToRight
        let image = try #require(UIImage(systemName: "circle.fill"))
        slider.setThumbImage(image, for: .normal)
        slider.value = 0.5
        #expect(slider.sliderStyle == .default)
        var changes = 0
        slider.addAction(UIAction { _ in changes += 1 }, for: .valueChanged)
        slider.sliderStyle = .thumbless
        slider.layoutIfNeeded()
        let thumb = try #require(slider.subviews.last)
        let track = try #require(slider.subviews.first)
        let fill = try #require(track.subviews.first)
        #expect(thumb.isHidden && slider.currentThumbImage == nil)
        #expect(track.frame.width == 200 && fill.frame.width == 100)
        #expect(changes == 0)
        let touch = Touch()
        touch.x = rightToLeft ? 50 : 150
        #expect(slider.beginTracking(touch, with: nil))
        slider.layoutIfNeeded()
        #expect(thumb.isHidden && track.frame.height == slider.trackHeight * slider.highlightedTrackScale)
        #expect(slider.value == 0.75 && fill.frame.width == 150)
        #expect(fill.frame.minX == (rightToLeft ? 50 : 0))
        touch.x = rightToLeft ? 0 : 200
        slider.endTracking(touch, with: nil)
        #expect(slider.value == 1 && changes == 2)
        slider.accessibilityDecrement()
        let adjustedValue = slider.value
        #expect(adjustedValue < 1 && changes == 3)
        slider.sliderStyle = .default
        slider.layoutIfNeeded()
        #expect(!thumb.isHidden && slider.currentThumbImage === image)
        #expect(track.frame.width < slider.bounds.width && thumb.bounds.size == slider.thumbSize)
        #expect(slider.value == adjustedValue && changes == 3)
    }

    @Test(arguments: [true, false])
    func continuousControlsEventTiming(_ continuous: Bool) {
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 208, height: 44))
        #expect(slider.isContinuous)
        slider.isContinuous = continuous
        slider.maximumValue = 120
        var changes: [Float] = []
        var ended = 0
        slider.addAction(UIAction { _ in changes.append(slider.value) }, for: .valueChanged)
        slider.addAction(UIAction { _ in ended += 1 }, for: .editingDidEnd)
        let touch = Touch()
        touch.x = 54
        #expect(slider.beginTracking(touch, with: nil))
        touch.x = 104
        #expect(slider.continueTracking(touch, with: nil))
        #expect(slider.value == 60)
        #expect(changes == (continuous ? [30, 60] : []))
        touch.x = 154
        slider.endTracking(touch, with: nil)
        #expect(changes == (continuous ? [30, 60, 90] : [90]))
        #expect(ended == 1)
        changes.removeAll()
        touch.x = 4
        #expect(slider.beginTracking(touch, with: nil))
        slider.cancelTracking(with: nil)
        #expect(slider.value == 90 && ended == 1)
        #expect(changes == (continuous ? [0] : []))
        slider.accessibilityIncrement()
        #expect(changes.last == 96)
    }

    @Test func hostCanCustomizeGeometryAndStateImages() throws {
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 240, height: 44))
        slider.trackHeight = 4
        slider.thumbSize = CGSize(width: 12, height: 10)
        slider.highlightedThumbScale = 1.5
        slider.highlightedTrackScale = 1.25
        let normal = try #require(UIImage(systemName: "circle"))
        let held = try #require(UIImage(systemName: "circle.fill"))
        slider.setThumbImage(normal, for: .normal)
        slider.setThumbImage(held, for: .highlighted)
        slider.setMinimumTrackImage(normal, for: .normal)
        slider.setMaximumTrackImage(held, for: .selected)
        slider.isSelected = true
        #expect(slider.currentThumbImage === normal)
        #expect(slider.currentMaximumTrackImage === held)
        let touch = Touch()
        touch.x = 120
        #expect(slider.beginTracking(touch, with: nil))
        slider.layoutIfNeeded()
        #expect(slider.currentThumbImage === held && slider.currentMinimumTrackImage === normal)
        #expect(slider.subviews.last?.frame.size == CGSize(width: 18, height: 15))
        #expect(slider.subviews.first?.frame.height == 5)
        slider.setThumbImage(nil, for: .highlighted)
        #expect(slider.currentThumbImage === normal)
        slider.endTracking(touch, with: nil)
        #expect(slider.subviews.last?.frame.size == slider.thumbSize)
    }

    @Test func trackConfigurationNormalizesTicksAndConstrainsRealValues() {
        typealias Configuration = QuickLayoutSlider.TrackConfiguration
        #expect(Configuration(numberOfTicks: 0).ticks.isEmpty)
        #expect(Configuration(numberOfTicks: 1).ticks.map(\.position) == [0.5])
        #expect(Configuration(numberOfTicks: 5).ticks.map(\.position) == [0, 0.25, 0.5, 0.75, 1])
        let config = Configuration(ticks: [.init(position: 1), .init(position: 0.5, title: "中点"),
                                           .init(position: .nan), .init(position: 0.5), .init(position: -1)])
        #expect(config.ticks.count == 2 && config.ticks.first?.title == "中点")
        let slider = QuickLayoutSlider()
        slider.minimumValue = -20
        slider.maximumValue = 80
        var changes = 0
        slider.addAction(UIAction { _ in changes += 1 }, for: .valueChanged)
        slider.trackConfiguration = .init(enabledRange: 0.25...0.75, numberOfTicks: 5)
        slider.setValue(42, animated: false)
        #expect(slider.value == 30 && changes == 0)
        slider.accessibilityIncrement()
        #expect(slider.value == 55 && changes == 1)
        slider.accessibilityIncrement()
        #expect(changes == 1)
        slider.value = -20
        #expect(slider.value == 5)
        slider.trackConfiguration?.allowsTickValuesOnly = false
        slider.value = 42
        #expect(slider.value == 42)
        slider.trackConfiguration?.enabledRange = 0.30...0.35
        slider.trackConfiguration?.allowsTickValuesOnly = true
        #expect(abs(slider.value - 15) < 0.001)
        slider.trackConfiguration = nil
        slider.value = -20
        #expect(slider.value == -20 && changes == 1)
    }

    @Test(arguments: [false, true])
    func chapterMarksStayInsideTrackAndShowHintWhileHeld(rtl: Bool) throws {
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        slider.sliderStyle = .thumbless
        slider.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
        slider.trackConfiguration = .init(allowsTickValuesOnly: false, neutralValue: 0.5, ticks: [
            .init(position: 0.25, title: "第一章", image: UIImage(systemName: "film")), .init(position: 0.75)
        ])
        slider.value = 0.75
        slider.layoutIfNeeded()
        let track = try #require(slider.subviews.first)
        let fill = try #require(track.subviews.first)
        let marks = try #require(track.subviews.last)
        let hint = try #require(slider.subviews.compactMap { $0 as? UILabel }.first)
        #expect(!marks.isHidden && marks.frame == track.bounds && hint.isHidden)
        #expect(fill.frame.minX == (rtl ? 50 : 100) && fill.frame.width == 50)
        let touch = Touch()
        touch.x = rtl ? 151 : 49
        #expect(slider.beginTracking(touch, with: nil))
        slider.layoutIfNeeded()
        #expect(slider.value == 0.25 && fill.frame.width == 50 && fill.frame.minX == (rtl ? 100 : 50))
        #expect(!hint.isHidden && hint.attributedText?.string.contains("第一章") == true)
        #expect(hint.frame.maxY <= track.center.y && slider.accessibilityValue?.contains("第一章") == true)
        touch.x = rtl ? 120 : 80
        #expect(slider.continueTracking(touch, with: nil))
        slider.layoutIfNeeded()
        #expect(slider.value == 0.4 && hint.isHidden)
        slider.cancelTracking(with: nil)
        slider.layoutIfNeeded()
        #expect(slider.value == 0.75 && hint.isHidden)
        slider.trackConfiguration = nil
        #expect(marks.isHidden)
    }

    @Test func defaultSizingFollowsNativeSliderForFiniteProposals() {
        let native = UISlider()
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 180, height: 60))
        for style: QuickLayoutSlider.Style in [.default, .thumbless] {
            slider.sliderStyle = style
            if #available(iOS 26, *) { native.sliderStyle = style == .default ? .default : .thumbless }
            #expect(slider.intrinsicContentSize == native.intrinsicContentSize)
            for proposal: CGSize in [.zero, CGSize(width: 1, height: 100), CGSize(width: 240, height: 10)] {
                #expect(slider.sizeThatFits(proposal) == native.sizeThatFits(proposal))
            }
            for width: CGFloat in [.infinity, .greatestFiniteMagnitude, .nan, -1] {
                #expect(slider.sizeThatFits(CGSize(width: width, height: 0)) == native.sizeThatFits(.zero))
            }
            slider.sizeToFit()
            #expect(slider.bounds.width == 180 && slider.bounds.height == native.intrinsicContentSize.height)
            #expect(slider.point(inside: CGPoint(x: 90, y: slider.bounds.midY - 21), with: nil))
            #expect(!slider.point(inside: CGPoint(x: -1, y: slider.bounds.midY), with: nil))
        }
    }

    @Test func autoLayoutReservesStableSpaceForHeldArtworkAndTickHint() throws {
        let parent = UIView(frame: CGRect(x: 0, y: 0, width: 280, height: 400))
        let slider = QuickLayoutSlider()
        slider.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(slider)
        NSLayoutConstraint.activate([
            slider.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            slider.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            slider.topAnchor.constraint(equalTo: parent.topAnchor)
        ])
        parent.setNeedsLayout()
        parent.layoutIfNeeded()
        let originalHeight = slider.bounds.height
        slider.trackHeight = 4
        slider.thumbSize = CGSize(width: 40, height: 24)
        slider.highlightedThumbScale = 3
        slider.highlightedTrackScale = 4
        parent.setNeedsLayout()
        parent.layoutIfNeeded()
        #expect(slider.sizeThatFits(.zero) == CGSize(width: 240, height: 120))
        #expect(slider.bounds.height == 120)
        slider.trackConfiguration = .init(ticks: [.init(position: 0.5, title: "中")])
        parent.setNeedsLayout()
        parent.layoutIfNeeded()
        let measured = slider.sizeThatFits(.zero)
        #expect(measured.height > 120)
        #expect(slider.bounds.height == measured.height)
        let touch = Touch()
        touch.x = slider.bounds.midX
        #expect(slider.beginTracking(touch, with: nil))
        slider.layoutIfNeeded()
        let hint = try #require(slider.subviews.compactMap { $0 as? UILabel }.first)
        let thumb = try #require(slider.subviews.last)
        #expect(!hint.isHidden && slider.bounds.contains(hint.frame))
        #expect(slider.bounds.contains(thumb.frame) && hint.frame.maxY <= thumb.frame.minY)
        #expect(slider.sizeThatFits(.zero) == measured)
        slider.cancelTracking(with: nil)
        slider.sliderStyle = .thumbless
        slider.trackConfiguration = nil
        parent.setNeedsLayout()
        parent.layoutIfNeeded()
        #expect(slider.bounds.height == max(originalHeight, 28))
        #expect(slider.sizeThatFits(.zero).width == UISlider().sizeThatFits(.zero).width)
    }

    // 通过普通 import 验证宿主模块可以继承控件，并调整交互区域的高度。
    private final class TallSlider: QuickLayoutSlider {
        override var intrinsicContentSize: CGSize {
            CGSize(width: super.intrinsicContentSize.width, height: 52)
        }
    }

    @Test func programmaticProgressAndAccessibilityRespectBounds() {
        let slider = TallSlider()
        #expect(slider.intrinsicContentSize.height == 52 && slider.sizeThatFits(.zero).height == 52)
        var changes = 0
        slider.addAction(UIAction { _ in changes += 1 }, for: .valueChanged)
        slider.minimumValue = 10
        #expect(slider.maximumValue == 10 && slider.value == 10)
        slider.maximumValue = -1
        #expect(slider.minimumValue == -1 && slider.value == -1)
        slider.maximumValue = 1
        slider.setValue(0.5, animated: true)
        #expect(slider.value == 0.5 && changes == 0)
        slider.value = 3
        slider.value = .nan
        #expect(slider.value == 1 && changes == 0)
        slider.accessibilityStep = 0.25
        slider.accessibilityDecrement()
        #expect(slider.value == 0.75 && changes == 1)
        slider.isEnabled = false
        slider.accessibilityIncrement()
        #expect(slider.value == 0.75 && changes == 1)
    }
}

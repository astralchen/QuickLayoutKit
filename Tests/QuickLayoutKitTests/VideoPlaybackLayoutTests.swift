import AVFoundation
import Testing
import UIKit
@testable import QuickLayoutKitUIKit

@MainActor
struct VideoPlaybackLayoutTests {
    @Test func speedMenuFollowsLanguageChangesDuringPlayback() throws {
        let player = QuickVideoPlayerViewController(player: AVPlayer())
        player.loadViewIfNeeded()
        let surface = try #require(player.view.subviews.compactMap { $0 as? VideoPlaybackSurface }.first)
        player.playbackSpeed = 0.5
        for (language, title, suffix) in [
            ("zh-Hans", "播放速度", "倍"), ("en", "Playback speed", "×"), ("ar", "سرعة التشغيل", "×")
        ] {
            let locale = Locale(identifier: language)
            player.localizationLocale = locale
            let expected = 0.5.formatted(.number.locale(locale)) + suffix
            let menu = try #require(surface.speed.menu)
            #expect(menu.title == title)
            #expect(surface.speed.accessibilityLabel == title)
            #expect(surface.speed.currentTitle == expected)
            #expect(surface.speed.accessibilityValue == expected)
            #expect(menu.children.compactMap { $0 as? UIAction }.filter { $0.state == .on }.map(\.title) == [expected])
        }
    }

    @Test func timecodePadsMinutesAndSeconds() {
        #expect(VideoPlaybackSurface.timecode(0) == "00:00")
        #expect(VideoPlaybackSurface.timecode(65.9) == "01:05")
        #expect(VideoPlaybackSurface.timecode(3599) == "59:59")
        #expect(VideoPlaybackSurface.timecode(3600) == "1:00:00")
    }

    @Test func fullScreenControlsStayInAContinuousRegion() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        let horizontal = VideoPlaybackRegions(bounds: bounds, divisions: [CGRect(x: 0, y: 250, width: 800, height: 12)], rightToLeft: false)
        #expect(horizontal.picture == CGRect(x: 0, y: 0, width: 800, height: 250))
        #expect(horizontal.controls == CGRect(x: 0, y: 262, width: 800, height: 338))
        let safeBounds = bounds.inset(by: UIEdgeInsets(top: 24, left: 12, bottom: 30, right: 20))
        let lowerSafeArea = horizontal.controls.intersection(safeBounds)
        let bar = horizontal.controlRow(in: safeBounds, height: 44)
        #expect(bar.midX == lowerSafeArea.midX && bar.midY == lowerSafeArea.midY)
        #expect(lowerSafeArea.contains(bar))
        for rtl in [true, false] {
            let vertical = VideoPlaybackRegions(bounds: bounds, divisions: [CGRect(x: 350, y: 0, width: 10, height: 600)], rightToLeft: rtl)
            #expect(vertical.picture == vertical.controls)
            #expect(vertical.controls == (rtl ? CGRect(x: 360, y: 0, width: 440, height: 600) : CGRect(x: 0, y: 0, width: 350, height: 600)))
        }
    }

    @Test func accessibilityTextPreservesTouchTargetsInANarrowContainer() {
        var surface: VideoPlaybackSurface!
        UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
            .performAsCurrent { surface = VideoPlaybackSurface() }
        surface.frame = CGRect(x: 0, y: 0, width: 320, height: 200)
        surface.updateTime(elapsed: 3661, duration: 8000)
        surface.layoutIfNeeded()
        for control in [surface.play, surface.expand, surface.slider] as [UIControl] {
            #expect(control.bounds.width >= 44 && control.bounds.height >= 44)
        }
        #expect(surface.slider.frame.midY == surface.play.frame.midY)
        #expect(surface.slider.accessibilityTraits.contains(.adjustable))
        surface.slider.value = 0.5
        surface.slider.accessibilityIncrement()
        #expect(abs(Double(surface.slider.value) * 8000 - 4010) < 0.01)
        surface.slider.accessibilityDecrement()
        #expect(abs(surface.slider.value - 0.5) < 0.00001)
    }

    @Test func longTimelineStaysInOneRowWhenTheContainerShrinks() throws {
        let surface = VideoPlaybackSurface()
        surface.updateTime(elapsed: 3685, duration: 36000)
        surface.frame.size = CGSize(width: 270, height: 180)
        surface.layoutIfNeeded()
        #expect(surface.slider.frame.midY == surface.play.frame.midY)
        #expect(surface.slider.frame.width >= 64)
        #expect(surface.slider.accessibilityValue == "1:01:25 / 10:00:00")
        surface.frame.size.width = 600
        surface.layoutIfNeeded()
        #expect(surface.slider.frame.midY == surface.play.frame.midY)
        surface.fullscreen = true
        surface.speed.setTitle("1.25倍", for: .normal)
        surface.layoutIfNeeded()
        #expect(surface.slider.frame.midY == surface.play.frame.midY)
        #expect(surface.speed.frame.midY == surface.play.frame.midY)
        let time = try #require(surface.slider.superview?.subviews.compactMap { $0 as? UILabel }.first)
        #expect(time.text == "1:01:25 / 10:00:00")
        #expect(time.frame.midY == surface.slider.frame.midY)
        #expect(surface.slider.frame.maxX <= time.frame.minX && time.frame.maxX <= surface.speed.frame.minX)
        surface.frame.size.width = 270
        surface.layoutIfNeeded()
        #expect(surface.slider.frame.midY == surface.play.frame.midY)
        #expect(time.frame.midY == surface.play.frame.midY)
        #expect(surface.expand.frame.maxY <= surface.play.frame.minY)
    }
}

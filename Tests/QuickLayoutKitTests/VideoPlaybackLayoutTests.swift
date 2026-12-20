import AVFoundation
import Testing
import UIKit
@testable import QuickLayoutKitUIKit

@MainActor
struct VideoPlaybackLayoutTests {
    @Test func nativeContainmentAndRebindingUseOneControllerAndSurface() {
        let first = UIViewController()
        let second = UIViewController()
        let player = VideoPlayerViewController(session: VideoPlayerSession())
        first.addChild(player)
        first.view.addSubview(player.view)
        player.didMove(toParent: first)
        #expect(player.displayMode == .inline)
        let surface = player.surface
        player.setInlineContainer(second.view, in: second)
        player.setInlineContainer(second.view, in: second)
        #expect(first.children.isEmpty && second.children.count == 1)
        #expect(player.parent === second && player.view.superview === second.view)
        #expect(surface.superview === player.view)
        player.detach()
        #expect(player.parent == nil && player.view.superview == nil && player.displayMode == nil)
        player.setInlineContainer(first.view, in: first)
        #expect(surface.superview === player.view && first.children.first === player)
    }

    @Test func fullscreenThresholdUsesActualVideoAndWindow() {
        func selects(_ video: CGSize, _ window: CGSize, _ horizontal: UIUserInterfaceSizeClass = .compact,
                     _ vertical: UIUserInterfaceSizeClass = .regular) -> Bool {
            FullscreenPolicyManager.prefersLandscape(video: video, window: window, horizontal: horizontal, vertical: vertical)
        }
        let boundary = CGSize(width: 400, height: 500)
        #expect(selects(CGSize(width: 5, height: 4), boundary))
        #expect(!selects(CGSize(width: 1249, height: 1000), boundary))
        #expect(!selects(CGSize(width: 5, height: 4), CGSize(width: 400, height: 499)))
        #expect(!selects(CGSize(width: 16, height: 9), boundary, .regular))
        #expect(!selects(CGSize(width: 16, height: 9), boundary, .compact, .unspecified))
        #expect(!selects(.zero, boundary))
    }

    @Test func repeatedStopRetainsRateAndClearsCurrentRequest() async {
        let session = VideoPlayerSession()
        session.preferredRate = 1.5
        let item = VideoItem(id: "invalid", url: URL(fileURLWithPath: "/nonexistent-demo-video"))
        session.load(item, startAt: CMTime(seconds: 15, preferredTimescale: 600), autoplay: true)
        session.pause()
        if case .preparing = session.state.playbackState {} else { Issue.record("暂停准备中的视频应保留准备状态") }
        session.stop()
        session.stop()
        await Task.yield()
        let state = session.state
        #expect(state.item == nil && state.intent == .pause)
        #expect(state.progress.position == .zero && state.progress.duration == nil)
        #expect(state.preferredRate == 1.5 && !state.isBuffering)
    }

    @Test func speedMenuFollowsLanguageChangesDuringPlayback() throws {
        let host = UIViewController()
        let player = VideoPlayerViewController(session: VideoPlayerSession())
        player.setInlineContainer(host.view, in: host)
        let surface = try #require(player.view.subviews.compactMap { $0 as? VideoPlaybackSurface }.first)
        player.session.preferredRate = 0.5
        for (language, title, suffix) in [
            ("zh-Hans", "播放速度", "倍"), ("en", "Playback speed", "×"), ("ar", "سرعة التشغيل", "×")
        ] {
            let locale = Locale(identifier: language)
            player.localizationLocale = locale
            let expected = 0.5.formatted(.number.locale(locale)) + suffix
            #expect(surface.speed.accessibilityLabel == title)
            #expect(surface.speed.currentTitle == expected)
            #expect(surface.speed.accessibilityValue == expected)
            player.updateMenuPresentation(usesSystemMenu: true)
            #expect(surface.speed.menu != nil && surface.more.showsMenuAsPrimaryAction)
            let choices = player.speedMenu().children.compactMap { $0 as? UIAction }
            #expect(choices.filter { $0.state == .on }.map(\.title) == [expected])
            player.updateMenuPresentation(usesSystemMenu: false)
            #expect(surface.speed.menu == nil && !surface.more.showsMenuAsPrimaryAction)
            surface.speed.sendActions(for: .touchUpInside)
            let stack = try #require(player.panel?.subviews.compactMap { $0 as? UIStackView }.first)
            let buttons = stack.arrangedSubviews.compactMap { $0 as? UIButton }
            #expect(buttons.filter { $0.accessibilityTraits.contains(.selected) }.map(\.currentTitle) == [expected])
            let marked = buttons.filter { button in
                button.subviews.compactMap { $0 as? UIImageView }.contains { $0.image == UIImage(systemName: "checkmark") }
            }
            #expect(marked.map(\.currentTitle) == [expected])
            player.closePanel()
        }
    }

    @Test func customMoreButtonUsesPrimaryMenuAndRestoresItsOriginalBinding() {
        let player = VideoPlayerViewController(session: VideoPlayerSession())
        player.loadViewIfNeeded()
        let button = UIButton(type: .system)
        button.menu = UIMenu(title: "Original", children: [])
        button.showsMenuAsPrimaryAction = false
        player.bind(button, action: .showMore)
        player.bind(button, action: .showMore)
        #expect(button.menu != nil && button.menu?.title != "Original" && button.showsMenuAsPrimaryAction)
        player.updateMenuPresentation(usesSystemMenu: false)
        #expect(button.menu == nil && !button.showsMenuAsPrimaryAction)
        player.updateMenuPresentation(usesSystemMenu: true)
        #expect(button.menu != nil && button.showsMenuAsPrimaryAction)
        player.unbindControls()
        #expect(button.menu?.title == "Original" && !button.showsMenuAsPrimaryAction)
    }

    @Test func timecodePadsMinutesAndSeconds() {
        #expect(VideoPlaybackSurface.timecode(.nan) == "--:--")
        #expect(VideoPlaybackSurface.timecode(0) == "00:00")
        #expect(VideoPlaybackSurface.timecode(65.9) == "01:05")
        #expect(VideoPlaybackSurface.timecode(3599) == "59:59")
        #expect(VideoPlaybackSurface.timecode(3600) == "1:00:00")
    }

    @Test func timelineReservesBothTimesWhileLoading() throws {
        let surface = VideoPlaybackSurface()
        surface.localization = VideoPlaybackLocalization(locale: Locale(identifier: "zh-Hans"))
        let controls = try #require(surface.slider.superview)
        let time = try #require(controls.subviews.first { $0.accessibilityIdentifier == "playback.time" } as? UILabel)
        let preview = try #require(controls.subviews.flatMap(\.subviews).first { $0.accessibilityIdentifier == "playback.previewTime" } as? UILabel)
        for fullscreen in [false, true] {
            surface.fullscreen = fullscreen
            for width: CGFloat in [402, 270, 220] {
                surface.frame.size = CGSize(width: width, height: 220)
                for duration: Double in [.nan, .infinity, -1, 0] {
                    surface.updateTime(elapsed: 65, duration: duration)
                    surface.layoutIfNeeded()
                    #expect(time.text == "--:-- / --:--")
                    #expect(preview.text == time.text)
                    #expect(surface.slider.accessibilityValue == "时长未知")
                    #expect(time.bounds.width >= time.intrinsicContentSize.width)
                }
                let track = surface.slider.frame
                let reserved = time.frame
                surface.updateTime(elapsed: 65, duration: 750)
                surface.layoutIfNeeded()
                #expect(time.text == "01:05 / 12:30")
                #expect(surface.slider.accessibilityValue == time.text && preview.text == time.text)
                #expect(surface.slider.frame == track && time.frame == reserved)
                #expect(time.bounds.width >= time.intrinsicContentSize.width * time.minimumScaleFactor)
                surface.updateTime(elapsed: 65, duration: 3723)
                surface.layoutIfNeeded()
                #expect(time.text == "0:01:05 / 1:02:03")
                #expect(surface.slider.accessibilityValue == time.text && preview.text == time.text)
                #expect(time.bounds.width >= time.intrinsicContentSize.width * time.minimumScaleFactor)
            }
        }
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
        let parent = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 200))
        window.rootViewController = parent
        let child = UIViewController()
        parent.addChild(child)
        let category = UIContentSizeCategory.accessibilityExtraExtraExtraLarge
        if #available(iOS 17.0, *) { child.traitOverrides.preferredContentSizeCategory = category }
        else { parent.setOverrideTraitCollection(.init(preferredContentSizeCategory: category), forChild: child) }
        let surface = VideoPlaybackSurface()
        child.view = surface
        parent.view.addSubview(surface)
        child.didMove(toParent: parent)
        window.isHidden = false
        defer { window.isHidden = true }
        surface.frame = window.bounds
        window.layoutIfNeeded()
        #expect(surface.traitCollection.preferredContentSizeCategory == category)
        let time = surface.slider.superview?.subviews.first { $0.accessibilityIdentifier == "playback.time" } as? UILabel
        #expect(time?.text == "--:-- / --:--")
        surface.updateTime(elapsed: 3661, duration: 8000)
        surface.layoutIfNeeded()
        for control in [surface.play, surface.expand, surface.slider] as [UIControl] {
            #expect(control.bounds.width >= 44 && control.bounds.height >= 44)
        }
        #expect(surface.slider.frame.maxY <= surface.play.frame.minY)
        #expect(time?.text == "1:01:01 / 2:13:20")
        if let time { #expect(time.bounds.width >= time.intrinsicContentSize.width * time.minimumScaleFactor) }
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

extension VideoPlaybackLayoutTests {
    @Test func trackDimensionsRespectPixelAspectAndRotation() throws {
        var format: CMVideoFormatDescription?
        let extensions = [kCMFormatDescriptionExtension_PixelAspectRatio: [
            kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing: 2,
            kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing: 1
        ]] as CFDictionary
        let status = CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_H264,
            width: 720, height: 576, extensions: extensions, formatDescriptionOut: &format)
        try #require(status == noErr)
        let turn = CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: 576, ty: 1440)
        #expect(VideoPlayerSession.trackDisplaySize(naturalSize: .zero, format: format, transform: turn) == CGSize(width: 576, height: 1440))
        #expect(VideoPlayerSession.trackDisplaySize(naturalSize: CGSize(width: 9, height: 16), format: nil, transform: turn) == CGSize(width: 16, height: 9))
        #expect(VideoPlayerSession.trackDisplaySize(naturalSize: .zero, format: nil, transform: turn) == .zero)
    }

    @Test func twoLineCaptionUsesPictureAndVisibleControlBounds() {
        let picture = CGRect(x: 135, y: 8, width: 190, height: 340)
        let bottomBar = CGRect(x: 0, y: 290, width: 500, height: 60)
        let topButton = CGRect(x: 145, y: 12, width: 44, height: 44)
        let panel = CGRect(x: 255, y: 30, width: 120, height: 300)
        let caption = VideoPlaybackSurface.subtitleFrame(in: picture, avoiding: [bottomBar, topButton, panel]) { width in
            CGSize(width: min(width, 110), height: width >= 100 ? 48 : 96)
        }
        #expect(caption.height == 48 && picture.contains(caption))
        for obstacle in [bottomBar, topButton, panel] { #expect(caption.intersection(obstacle).isEmpty) }
    }
}

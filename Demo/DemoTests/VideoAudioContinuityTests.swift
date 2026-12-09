import AVFoundation
import MediaToolbox
import Testing
import UIKit
@testable import QuickLayoutKitUIKit
@testable import Demo

/// 读取当前播放器的 post-effects 音频，不修改交给下游的样本。
private final class VideoAudioProbe: @unchecked Sendable {
    struct Chunk {
        let range: CMTimeRange
        let hasSignal: Bool
    }

    private let lock = NSLock()
    private var chunks: [Chunk] = []

    func samples() -> [Chunk] { lock.withLock { chunks } }

    func makeTap() throws -> MTAudioProcessingTap {
        let owner = Unmanaged.passRetained(self)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: owner.toOpaque(),
            init: { _, context, storage in storage.pointee = context },
            finalize: { tap in Unmanaged<VideoAudioProbe>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: nil, unprepare: nil,
            process: { tap, requested, _, buffers, supplied, flags in
                var range = CMTimeRange.invalid
                let result = MTAudioProcessingTapGetSourceAudio(tap, requested, buffers, flags, &range, supplied)
                guard result == noErr, supplied.pointee > 0, range.isValid else { return }
                let audio = buffers.pointee.mBuffers
                let bytes = UnsafeRawBufferPointer(start: audio.mData, count: Int(audio.mDataByteSize))
                let signal = bytes.contains { $0 != 0 }
                let probe = Unmanaged<VideoAudioProbe>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                probe.lock.withLock { probe.chunks.append(.init(range: range, hasSignal: signal)) }
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(nil, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap else {
            owner.release()
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return tap
    }
}

@MainActor
struct VideoAudioContinuityTests {
    @Test func playingRoundTripPreservesOneContinuousAudioTimeline() async throws {
        let url = try #require(Demo.VideoItem.titles[0].url)
        let session = VideoPlayerSession()
        let player = VideoPlayerViewController(session: session)
        let host = UIViewController()
        let window = try makeVisibleTestWindow(rootViewController: host)
        defer { session.stop(); window.isHidden = true }
        player.setInlineContainer(host.view, in: host)
        session.load(.init(id: "audio", url: url), startAt: CMTime(seconds: 8, preferredTimescale: 600), autoplay: false)
        let item = try #require(session.player.currentItem)
        let tracks = try await item.asset.loadTracks(withMediaType: .audio)
        try #require(tracks.count == 1)
        let probe = VideoAudioProbe()
        let params = AVMutableAudioMixInputParameters(track: tracks[0])
        params.audioTapProcessor = try probe.makeTap()
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
        session.play()
        try #require(await waitForCondition { session.state.effectiveRate > 0 && probe.samples().count > 4 })
        let start = session.player.currentTime()
        try await player.enterFullscreen()
        try await Task.sleep(for: .milliseconds(350))
        try await player.exitFullscreen()
        let end = session.player.currentTime()
        try #require(await waitForCondition { (probe.samples().last?.range.end ?? .zero) >= end })
        let samples = probe.samples().filter { $0.range.end >= start && $0.range.start <= end }
        try #require(samples.count > 2)
        #expect(end.seconds - start.seconds > 0.3 && samples.contains { $0.hasSignal })
        for (a, b) in zip(samples, samples.dropFirst()) {
            #expect(abs((b.range.start - a.range.end).seconds) <= 0.001)
        }
        #expect(player.surface.playerLayer.player === session.player && session.player.currentItem === item)
    }
}

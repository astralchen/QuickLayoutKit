import UIKit
import AVFoundation

public enum PlayerDisplayMode: Equatable, Sendable {
    case inline
    case enteringFullscreen
    case fullscreen
    case exitingFullscreen
}

public enum PlayerPlaybackState: Sendable {
    case idle
    case preparing
    case playing
    case buffering
    case paused
    case ended
    case failed(any Error)
}

public enum VideoOrientation: Sendable {
    case portrait, landscape, square, unknown
}

public enum PlayerFullscreenOrientation: Sendable {
    case portrait
    case landscape

    var interfaceOrientations: UIInterfaceOrientationMask {
        switch self {
        case .portrait: [.portrait, .portraitUpsideDown]
        case .landscape: .landscape
        }
    }
}

public enum PlayerFullscreenOrientationPolicy: Sendable {
    case automatic
    case landscapeOnly
    /// 请求竖向全屏。正竖屏始终在请求范围内，UIKit 仅在设备和 App 都支持时采用倒竖屏。
    case portraitOnly
}

public struct VideoItem: Sendable {
    public let id: String
    public let url: URL
    public init(id: String, url: URL) {
        self.id = id
        self.url = url
    }
}

public enum VideoPlaybackIntent: Sendable {
    case play, pause
}

public struct VideoProgress: Sendable {
    public let position: CMTime
    public let duration: CMTime?
}

public struct VideoPlaybackSnapshot: Sendable {
    public let item: VideoItem?
    public let intent: VideoPlaybackIntent
    public let playbackState: PlayerPlaybackState
    public let videoOrientation: VideoOrientation
    public let progress: VideoProgress
    public let preferredRate: Float
    public let effectiveRate: Float

    public var isBuffering: Bool {
        if case .buffering = playbackState { return true }
        return false
    }
}

public enum VideoPresentationError: Error {
    case hostUnavailable
    case windowUnavailable
    case notFullscreen
    case fullscreenOrientationUnsupported
    case transitionInProgress
    case pictureInPictureUnavailable
}

public enum VideoPictureInPictureState: Sendable {
    case unsupported, disabled, unavailable, ready, starting, active, stopping
}

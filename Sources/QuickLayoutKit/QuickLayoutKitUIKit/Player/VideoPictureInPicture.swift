import AVKit
import UIKit

@MainActor
public protocol VideoPlayerPictureInPictureDelegate: AnyObject {
    func videoPlayerWillStartPictureInPicture(_ player: VideoPlayerViewController)
    func videoPlayerDidStartPictureInPicture(_ player: VideoPlayerViewController)
    func videoPlayer(_ player: VideoPlayerViewController,
                     failedToStartPictureInPictureWithError error: any Error)
    func videoPlayerWillStopPictureInPicture(_ player: VideoPlayerViewController)
    func videoPlayerDidStopPictureInPicture(_ player: VideoPlayerViewController)
    func videoPlayer(_ player: VideoPlayerViewController,
                     restoreHostForPictureInPictureStopIn scene: UIWindowScene) async -> Bool
}

public extension VideoPlayerPictureInPictureDelegate {
    func videoPlayerWillStartPictureInPicture(_ player: VideoPlayerViewController) {}
    func videoPlayerDidStartPictureInPicture(_ player: VideoPlayerViewController) {}
    func videoPlayer(_ player: VideoPlayerViewController,
                     failedToStartPictureInPictureWithError error: any Error) {}
    func videoPlayerWillStopPictureInPicture(_ player: VideoPlayerViewController) {}
    func videoPlayerDidStopPictureInPicture(_ player: VideoPlayerViewController) {}
    func videoPlayer(_ player: VideoPlayerViewController,
                     restoreHostForPictureInPictureStopIn scene: UIWindowScene) async -> Bool { false }
}

@MainActor
protocol PlayerPiPDriver: AnyObject {
    var possible: Bool { get }
    var availabilityChanged: (() -> Void)? { get set }
    var event: ((PlayerPiPEvent) -> Void)? { get set }
    func setSourceEnabled(_ enabled: Bool)
    func startPictureInPicture()
    func stopPictureInPicture()
}

enum PlayerPiPEvent {
    case willStart, didStart, failed(any Error), willStop, restore((Bool) -> Void), didStop
}

@MainActor
final class SystemPlayerPiPDriver: NSObject, PlayerPiPDriver, @preconcurrency AVPictureInPictureControllerDelegate {
    private let controller: AVPictureInPictureController
    private let source: AVPictureInPictureController.ContentSource
    private var observation: NSKeyValueObservation?
    var possible: Bool { controller.isPictureInPicturePossible }
    var availabilityChanged: (() -> Void)?
    var event: ((PlayerPiPEvent) -> Void)?

    init?(layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported(),
              let controller = AVPictureInPictureController(playerLayer: layer) else { return nil }
        source = AVPictureInPictureController.ContentSource(playerLayer: layer)
        self.controller = controller
        super.init()
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.delegate = self
        observation = controller.observe(\.isPictureInPicturePossible) { [weak self] _, _ in
            Task { @MainActor in self?.availabilityChanged?() }
        }
    }

    func setSourceEnabled(_ enabled: Bool) {
        if enabled && controller.contentSource == nil { controller.contentSource = source }
        if !enabled && controller.contentSource != nil { controller.contentSource = nil }
    }
    func startPictureInPicture() { controller.startPictureInPicture() }
    func stopPictureInPicture() { controller.stopPictureInPicture() }
    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) { event?(.willStart) }
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) { event?(.didStart) }
    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) { event?(.failed(error)) }
    func pictureInPictureControllerWillStopPictureInPicture(_ controller: AVPictureInPictureController) { event?(.willStop) }
    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) { event?(.didStop) }
    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void) {
        if let event { event(.restore(completion)) } else { completion(false) }
    }
}

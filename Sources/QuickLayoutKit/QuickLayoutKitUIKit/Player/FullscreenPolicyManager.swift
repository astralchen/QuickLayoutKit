import UIKit

enum FullscreenPolicyManager {
    static func prefersLandscape(video: CGSize, window: CGSize, horizontal: UIUserInterfaceSizeClass,
                                 vertical: UIUserInterfaceSizeClass) -> Bool {
        guard horizontal == .compact, vertical != .unspecified,
              [video.width, video.height, window.width, window.height].allSatisfy({ $0.isFinite && $0 > 0 }) else { return false }
        return video.width / video.height >= 1.25 && window.height / window.width >= 1.25
    }
}

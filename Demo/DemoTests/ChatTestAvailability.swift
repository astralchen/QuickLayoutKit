import Testing
import UIKit

/// 聊天用例在旧系统中作为跳过项保留在测试清单中。
nonisolated enum ChatTestAvailability {
    static var isSupported: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }
}

/// 按实际刷新节奏观察列表；测试不调用 layoutIfNeeded 或滚动来帮助被测页面通过。
@MainActor
final class ChatInitialFrameProbe: NSObject {
    private let sample: () -> Void
    private var link: CADisplayLink?
    init(sample: @escaping () -> Void) { self.sample = sample }
    func start() {
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }
    func stop() { link?.invalidate(); link = nil }
    @objc private func tick() { sample() }
}

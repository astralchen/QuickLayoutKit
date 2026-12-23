import UIKit

@MainActor @objc public protocol QuickLayoutPageControlProgressDelegate: NSObjectProtocol {
    @objc optional func pageControlProgress(_ progress: QuickLayoutPageControlProgress,
                                            initialProgressForPage page: Int) -> Float
    @objc optional func pageControlProgressVisibilityDidChange(_ progress: QuickLayoutPageControlProgress)
}

@MainActor @objc public protocol QuickLayoutPageControlTimerProgressDelegate: QuickLayoutPageControlProgressDelegate {
    /// 保留 UIKit 的可选方法。与 iOS 26.5 一致，计时更新不会调用它。
    @objc optional func pageControlTimerProgressDidChange(_ progress: QuickLayoutPageControlTimerProgress)
    @objc optional func pageControlTimerProgress(_ progress: QuickLayoutPageControlTimerProgress,
                                                 shouldAdvanceToPage page: Int) -> Bool
}

/// 当前页的进度。切换页面时向代理查询初值，默认从 0 开始。
@MainActor
open class QuickLayoutPageControlProgress: NSObject {
    fileprivate weak var progressDelegate: QuickLayoutPageControlProgressDelegate?
    private(set) weak var control: QuickLayoutPageControl?
    public private(set) var isProgressVisible = false

    open var currentProgress: Float = 0 {
        didSet {
            currentProgress = currentProgress.isNaN ? 0 : min(1, max(0, currentProgress))
            if oldValue != currentProgress { control?.updateProgressFill() }
        }
    }

    func attach(to control: QuickLayoutPageControl?) {
        self.control = control
        guard let control else {
            (self as? QuickLayoutPageControlTimerProgress)?.pauseTimer()
            return
        }
        setVisible(control.interactionState != .continuous)
        updateClock()
    }

    func setVisible(_ visible: Bool) {
        guard isProgressVisible != visible else { return }
        isProgressVisible = visible
        updateClock()
        progressDelegate?.pageControlProgressVisibilityDidChange?(self)
    }

    func updateClock() {}

    func reset(for page: Int) {
        currentProgress = progressDelegate?.pageControlProgress?(self, initialProgressForPage: page) ?? 0
    }
}

// Swift 不允许子类缩窄可写属性类型。用受约束的扩展提供基础代理，计时子类共用同一弱引用。
public extension NSObjectProtocol where Self: QuickLayoutPageControlProgress {
    @MainActor var delegate: QuickLayoutPageControlProgressDelegate? {
        get { progressDelegate }
        set { progressDelegate = newValue }
    }
}

/// 按每页时长自动更新进度。安装到分页控件后调用 `resumeTimer()` 开始计时。
@MainActor
open class QuickLayoutPageControlTimerProgress: QuickLayoutPageControlProgress {
    open var delegate: QuickLayoutPageControlTimerProgressDelegate? {
        get { progressDelegate as? QuickLayoutPageControlTimerProgressDelegate }
        set { progressDelegate = newValue }
    }
    open var resetsToInitialPageAfterEnd = false
    open var preferredDuration: TimeInterval {
        didSet {
            if !preferredDuration.isFinite || preferredDuration <= 0 { preferredDuration = oldValue }
        }
    }
    public var isRunning: Bool { displayLink != nil }

    private var pageDuration: TimeInterval?
    private var displayLink: CADisplayLink?
    private var requested = false
    private var lastTime: CFTimeInterval = 0

    // 运行循环持有 display link，转发器只弱引用进度对象。
    @MainActor private final class Target: NSObject {
        weak var timer: QuickLayoutPageControlTimerProgress?

        @objc func tick(_ link: CADisplayLink) {
            guard let timer, timer.control != nil else {
                link.invalidate()
                timer?.displayLink = nil
                return
            }
            let now = CACurrentMediaTime()
            let elapsed = now - timer.lastTime
            timer.lastTime = now
            timer.advance(by: elapsed)
        }
    }

    public init(preferredDuration: TimeInterval) {
        precondition(preferredDuration.isFinite && preferredDuration > 0)
        self.preferredDuration = preferredDuration
        super.init()
    }

    /// 对齐 iOS 26.5 实测行为。此方法不保存逐页设置，逐页定时可重写 `duration(forPage:)`。
    open func setDuration(_ duration: TimeInterval, forPage page: Int) {}

    open func duration(forPage page: Int) -> TimeInterval {
        preferredDuration
    }

    open func resumeTimer() {
        requested = true
        updateClock()
    }

    open func pauseTimer() {
        requested = false
        updateClock()
    }

    override func attach(to control: QuickLayoutPageControl?) {
        pageDuration = control.map { duration(forPage: $0.currentPage) }
        super.attach(to: control)
    }

    // 暂时离开窗口或拖动只挂起时钟，保留调用方最后一次播放或暂停的选择。
    override func updateClock() {
        guard requested, isProgressVisible, let control, control.window != nil else {
            displayLink?.invalidate()
            displayLink = nil
            return
        }
        guard displayLink == nil else { return }
        // 恢复时按已播放的秒数重新计算进度，暂停期间修改时长不会改变已播放时间。
        let duration = duration(forPage: control.currentPage)
        guard duration.isFinite, duration > 0 else { return }
        if let pageDuration, pageDuration != duration {
            currentProgress = Float(Double(currentProgress) * pageDuration / duration)
        }
        pageDuration = duration
        let target = Target()
        target.timer = self
        let link = CADisplayLink(target: target, selector: #selector(Target.tick))
        lastTime = CACurrentMediaTime()
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    override func reset(for page: Int) {
        lastTime = CACurrentMediaTime()
        pageDuration = duration(forPage: page)
        super.reset(for: page)
    }

    func advance(by elapsed: TimeInterval) {
        guard let link = displayLink, let control, let pageDuration, elapsed > 0 else { return }
        guard pageDuration.isFinite, pageDuration > 0 else { return pauseTimer() }
        let page = control.currentPage
        let previous = currentProgress
        let progress = previous + Float(elapsed / pageDuration)
        // 到达页尾时，代理看到的是上一帧的进度。否决翻页时也停在这一帧。
        if progress < 1 {
            currentProgress = progress
            return
        }
        let count = control.numberOfPages
        let next = page + 1 < count ? page + 1 : 0
        guard count > 0, next != 0 || resetsToInitialPageAfterEnd else {
            pauseTimer()
            return
        }
        let allowed = delegate?.pageControlTimerProgress?(self, shouldAdvanceToPage: next) ?? true
        guard displayLink === link, self.control === control, control.currentPage == page,
              control.numberOfPages == count, currentProgress == previous else { return }
        guard allowed else {
            pauseTimer()
            return
        }
        if next == page {
            reset(for: page)
        } else {
            control.selectDiscretePage(next)
        }
    }
}

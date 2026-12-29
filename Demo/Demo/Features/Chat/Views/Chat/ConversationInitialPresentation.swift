import UIKit

/// 在首个快照产生内容尺寸时就定位到底部，使自适应布局优先测量即将展示的消息。
final class ConversationCollectionView: UICollectionView {
    // 自适应测量可能嵌套多次尺寸和偏移写入，最外层布局结束后才恢复外部定位处理。
    private var layoutDepth = 0

    override func layoutSubviews() {
        layoutDepth += 1
        defer { layoutDepth -= 1 }
        super.layoutSubviews()
        if followsBottom, bounds.height > 0 { alignToBottom() }
    }

    // UIKit 展示首帧后仍可能修正估算行高；收到新的滚动意图或快照后再交还定位。
    private var followsBottom = true
    var initialTimelineIsVisible = false

    /// 无动画跳到远处末条后复用首屏的贴底机制。下一次拖动、辅助功能滚动、定位或快照立即接管。
    func followBottomAfterJump() {
        guard bounds.height > 0, !isDragging, !isTracking, !isDecelerating else { return }
        followsBottom = true
        alignToBottom()
    }

    func releaseBottomAlignment() {
        if initialTimelineIsVisible { followsBottom = false }
    }

    override func scrollToItem(at indexPath: IndexPath, at scrollPosition: UICollectionView.ScrollPosition, animated: Bool) {
        releaseBottomAlignment()
        super.scrollToItem(at: indexPath, at: scrollPosition, animated: animated)
    }

    override func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
        // UIKit 布局中会同步校正偏移。外部主动滚动才结束贴底，避免丢掉后续高度修正。
        if layoutDepth == 0 { releaseBottomAlignment() }
        super.setContentOffset(contentOffset, animated: animated)
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        releaseBottomAlignment()
        return super.accessibilityScroll(direction)
    }

    override var contentSize: CGSize {
        willSet { layoutDepth += 1 }
        didSet {
            defer { layoutDepth -= 1 }
            guard followsBottom, contentSize.height != oldValue.height,
                  bounds.height > 0 else { return }
            alignToBottom()
        }
    }

    var bottomOffset: CGFloat {
        max(-adjustedContentInset.top, contentSize.height - bounds.height + adjustedContentInset.bottom)
    }

    func alignToBottom() {
        if abs(contentOffset.y - bottomOffset) >= 0.5 {
            contentOffset.y = bottomOffset
        }
    }
}

/// 在首批数据与自适应布局稳定后展示时间线，避免暴露初始底部定位过程。
@MainActor
final class ConversationInitialPresentation: NSObject {
    private weak var collectionView: ConversationCollectionView?
    private let onPresent: () -> Void
    private let indicator = UIActivityIndicatorView(style: .medium)
    private var displayLink: CADisplayLink?
    private(set) var waitsForHistory = false
    private var hasAppliedSnapshot = false
    private var previousGeometry: Geometry?
    private(set) var isPresented = false

    private struct Geometry: Equatable {
        let size: CGSize
        let bounds: CGRect
        let insets: UIEdgeInsets
    }

    init(collectionView: ConversationCollectionView, onPresent: @escaping () -> Void) {
        self.onPresent = onPresent
        self.collectionView = collectionView
        super.init()
        collectionView.alpha = 0
        collectionView.accessibilityElementsHidden = true
    }

    isolated deinit { displayLink?.invalidate() }

    func waitForHistory(in host: UIView) {
        guard !isPresented else { return }
        waitsForHistory = true
        host.addSubview(indicator)
        indicator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: host.safeAreaLayoutGuide.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: host.safeAreaLayoutGuide.centerYAnchor)
        ])
        indicator.startAnimating()
    }

    /// 加载失败或空结果同样必须解除等待；发送消息时也立即进入展示流程。
    func finishWaitingForHistory() {
        waitsForHistory = false
        resumeIfNeeded()
    }

    func willApplySnapshot() {
        guard !isPresented else {
            collectionView?.releaseBottomAlignment()
            return
        }
        hasAppliedSnapshot = false
        previousGeometry = nil
    }

    func didApplySnapshot() {
        hasAppliedSnapshot = true
        resumeIfNeeded()
    }

    /// 离开窗口即停止采样；重新挂载时继续尚未完成的首次定位。
    func resumeIfNeeded() {
        guard !isPresented, let collectionView, collectionView.window != nil else {
            stopSampling()
            return
        }
        guard !waitsForHistory, hasAppliedSnapshot, displayLink == nil else { return }
        let link = CADisplayLink(target: WeakTarget(self), selector: #selector(WeakTarget.tick))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func stopSampling() {
        displayLink?.invalidate()
        displayLink = nil
        previousGeometry = nil
    }

    private func positionBeforeDisplay() {
        guard !isPresented, !waitsForHistory, hasAppliedSnapshot,
              let list = collectionView, list.window != nil,
              list.bounds.width > 0, list.bounds.height > 0 else { return }
        UIView.performWithoutAnimation {
            list.layoutIfNeeded()
            // 导航推入时 UIKit 可能还在向估算行高对应的旧位置滚动。只在首屏隐藏时
            // 结束这段动画，避免它在连续两帧贴底后又写回旧偏移。显示后仍由用户和列表控制滚动。
            if #available(iOS 17.4, *), list.isScrollAnimating {
                list.stopScrollingAndZooming()
                previousGeometry = nil
            }
            list.alignToBottom()
            list.layoutIfNeeded()
            let geometry = Geometry(size: list.contentSize, bounds: list.bounds,
                                    insets: list.adjustedContentInset)
            // 连续两次屏幕刷新前布局一致，才允许首帧消息进入可见状态。
            guard geometry == previousGeometry,
                  abs(list.contentOffset.y - list.bottomOffset) < 1 else {
                previousGeometry = geometry
                return
            }
            list.initialTimelineIsVisible = true
            isPresented = true
            list.alpha = 1
            onPresent()
            list.accessibilityElementsHidden = false
            indicator.stopAnimating()
            indicator.removeFromSuperview()
            stopSampling()
        }
    }

    /// CADisplayLink 不持有页面，页面提前释放时无需等待下一帧打破循环引用。
    @MainActor
    private final class WeakTarget: NSObject {
        weak var owner: ConversationInitialPresentation?
        init(_ owner: ConversationInitialPresentation) { self.owner = owner }
        @objc func tick() { owner?.positionBeforeDisplay() }
    }
}

import QuickLayoutKit
import UIKit

/// StickyPagerKit 的频道子页，查询条件和数据更新通过片库模型进入。
final class VideoChannelViewController: QuickLayoutHostingController {
    private let viewModel: VideoLibraryViewModel
    private let channel: VideoChannel
    private let open: (VideoItem) -> Void
    private let collection = VideoCollectionView()

    init(viewModel: VideoLibraryViewModel, channel: VideoChannel, open: @escaping (VideoItem) -> Void) {
        self.viewModel = viewModel
        self.channel = channel
        self.open = open
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        collection.accessibilityIdentifier = "video.shelf." + channel.rawValue
        // 只在纵向为搜索行、频道栏和底栏留出滚动边距。横向安全区由网格布局处理。
        collection.contentInsetAdjustmentBehavior = .scrollableAxes
        setContentScrollView(collection, for: .top)
        setContentScrollView(collection, for: .bottom)
        collection.openVideo = open
        if channel == .saved || channel == .history {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: VideoLibraryStore.didChange, object: viewModel.library)
        }
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 播放检查点只写入存储，返回历史频道时才重绘进度条。
        refresh()
    }

    @objc func refresh() {
        guard isViewLoaded else { return }
        let videos = viewModel.videos(channel)
        let positions = channel == .history
            ? Dictionary(uniqueKeysWithValues: videos.map { ($0.id, viewModel.library.position($0)) })
            : [:]
        collection.backgroundView = videos.isEmpty ? EmptyState(
            text: viewModel.emptyMessage(channel),
            symbol: viewModel.isSearching ? nil : (channel == .history ? "clock" : "bookmark"),
            isSearch: viewModel.isSearching
        ).makeView() : nil
        collection.display(videos: videos, positions: positions)
    }

    override var body: Layout { collection.resizable() }
}

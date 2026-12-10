import AppLocalization
import QuickLayoutKit
import UIKit

/// 各种窗口和折叠姿态共用同一片库视口，搜索行覆盖在频道列表上方。
final class VideoLibraryViewController: LocalizedQuickLayoutHostingController {
    private let viewModel: VideoLibraryViewModel
    private let header = VideoLibraryHeaderView()
    private lazy var pages = VideoChannelPageViewController(viewModel: viewModel) { [weak self] in self?.open($0) }
    private lazy var pagerHost = QuickLayoutViewControllerRepresentable(pages)
    private var pictureInPicturePlayer: VideoDetailViewController?

    init(viewModel: VideoLibraryViewModel = VideoLibraryViewModel()) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.largeTitleDisplayMode = .never
        header.searchDidChange = { [weak self] in self?.viewModel.search($0) }
        header.rowHeightDidChange = { [weak self] height in
            // 分页器继承系统安全区，只额外预留搜索行，避免把状态栏高度计算两次。
            self?.pages.additionalSafeAreaInsets.top = height
        }
        viewModel.didChange = { [weak self] in self?.pages.refreshShelves() }
        reloadLocalizedContent()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        navigationController?.toolbarVisibility(.hidden, animated: animated)
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        header.reloadLocalizedContent()
        navigationItem.backButtonTitle = Localization.text("app.tab.video")
        pages.refreshTitles()
    }

    override var body: Layout {
        pagerHost.resizable().overlay(alignment: .top) {
            header.resizable(axis: .horizontal)
        }
    }

    private func open(_ video: VideoItem) {
        header.endEditing(true)
        let detail: VideoDetailViewController
        if let pictureInPicturePlayer {
            detail = pictureInPicturePlayer
            detail.selectVideo(video)
        } else {
            detail = VideoDetailViewController(video: video, library: viewModel.library)
            detail.pictureInPictureDidChange = { [weak self] player in
                self?.pictureInPicturePlayer = player
            }
        }
        detail.hidesBottomBarWhenPushed = true
        if let section = (splitViewController as? AdaptiveSplitViewController)?.section as? MediaSection {
            section.open(detail)
        } else { navigationController?.pushViewController(detail, animated: true) }
    }
}

#if DEBUG
@available(iOS 17.0, *)
#Preview("视频片库") {
    UINavigationController(rootViewController: VideoLibraryViewController(viewModel: VideoLibraryViewModel(library: VideoPreviewData.makeLibrary())))
}
#endif

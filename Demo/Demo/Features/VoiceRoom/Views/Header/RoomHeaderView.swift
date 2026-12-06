//
//  RoomHeaderView.swift
//  Demo
//
//  VoiceRoom MVVM feature.
//

import AppLocalization
import QuickLayout
import QuickLayoutKit
import UIKit

/// 展示房间头像、标题和在线人数入口的页头视图。
final class RoomHeaderView: TranslucentCardView {

    /// 打开房间资料页的头像按钮。
    private let roomAvatarButton = SymbolButton(frame: .zero)
    /// 显示组件主标题的标签。
    private let titleLabel = LocalizedLabel()
    private let followButton = FollowButton(frame: .zero)
    var followDidTap: (() -> Void)?
    /// 显示标题补充说明的标签。
    private let subtitleLabel = LocalizedLabel()
    /// 显示在线人数并打开观众面板的按钮。
    private let audienceButton = CapsuleTextButton(frame: .zero)
    /// 提示页头可查看更多信息的装饰图标。
    private let moreImageView = UIImageView(
        image: UIImage(systemName: "ellipsis")
    )

    /// 打开房间选项菜单的按钮，提供收起为浮窗和离开房间操作。
    private let exitButton = RoomExitMenuButton(type: .system)

    /// 用户点击在线人数入口时调用的回调。
    var audienceDidTap: (() -> Void)?
    /// 用户点击房间头像入口时调用的回调。
    var roomAvatarDidTap: (() -> Void)?

    /// 使用指定初始矩形创建视图并配置初始外观。
    ///
    /// - Parameter frame: 视图在父视图坐标系中的初始矩形，单位为点。
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureViews()
    }

    /// 从给定解码器初始化视图。
    ///
    /// - Parameter coder: 包含视图归档数据的解码器。
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureViews()
    }

    /// 描述此组件当前内容和布局关系的 QuickLayout 布局。
    override var body: Layout {
        ViewThatFits(in: .horizontal) {
            if !traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
                HStack(spacing: 11) {
                    avatarLayout
                    titleLayout
                    VStack(alignment: .trailing, spacing: 4) {
                        followLayout
                        audienceLayout
                    }
                    if exitButton.menu != nil { exitLayout }
                }
                .padding(12)
                // 360 是单行组合的设计下限；由当前测量提议选择，不读取上一次 bounds。
                .frame(minWidth: 360)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    avatarLayout
                    titleLayout
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        followLayout
                        audienceLayout
                        Spacer()
                        moreLayout
                    }
                    // 辅助功能特大字号不压缩文字，操作入口按行展开。
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            followLayout
                            Spacer()
                            moreLayout
                        }
                        audienceLayout
                    }
                }
            }
            .padding(12)
        }
    }

    private var followLayout: Layout {
        followButton.fixedSize(axis: .horizontal).fixedSize(axis: .vertical)
    }

    func configureFollowing(followTitle: String, followedTitle: String, accessibilityTitle: String,
                            isFollowing: Bool, isRequesting: Bool) {
        followButton.configure(followTitle: followTitle, followedTitle: followedTitle,
                               accessibilityTitle: accessibilityTitle,
                               isFollowing: isFollowing, isRequesting: isRequesting)
        setNeedsQuickLayout()
    }

    /// 页头房间头像入口的布局。
    private var avatarLayout: Layout {
        roomAvatarButton
            .resizable()
            .frame(width: 46, height: 46)
    }

    /// 页头主标题与副标题的布局。
    private var titleLayout: Layout {
        VStack(alignment: .leading, spacing: 3) {
            titleLabel.resizable(axis: .horizontal)
            subtitleLabel.resizable(axis: .horizontal)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 页头在线人数入口的布局。
    private var audienceLayout: Layout {
        audienceButton
            .fixedSize(axis: .horizontal)
            .fixedSize(axis: .vertical)
    }

    /// 房间选项按钮的布局，保留 44 × 44 点的点击区域。
    private var exitLayout: Layout { exitButton.resizable().frame(width: 44, height: 44) }

    /// 在房间菜单关闭后执行操作。菜单未显示时立即执行。
    func afterExitMenuDismisses(_ action: @escaping () -> Void) {
        exitButton.afterDismissal(action)
    }

    /// 配置房间选项菜单及其按钮的本地化辅助功能标签。
    func configureExitMenu(_ menu: UIMenu, label: String) {
        exitButton.menu = menu
        exitButton.accessibilityLabel = label
        setNeedsQuickLayout()
    }

    private var moreLayout: Layout {
        if exitButton.menu != nil { return exitLayout }
        return moreImageView
            .resizable()
            .scaledToFit()
            .frame(width: 22, height: 22)
    }

    /// 更新房间文案、在线人数和各导航入口的辅助功能说明。
    func configure(
        roomTitle: String,
        roomSubtitle: String,
        audience: String,
        audienceAccessibilityHint: String,
        avatarAccessibilityLabel: String,
        avatarAccessibilityHint: String
    ) {
        titleLabel.text = roomTitle
        subtitleLabel.text = roomSubtitle
        configureAudience(title: audience)
        audienceButton.accessibilityHint = audienceAccessibilityHint
        roomAvatarButton.accessibilityLabel = avatarAccessibilityLabel
        roomAvatarButton.accessibilityHint = avatarAccessibilityHint
        setNeedsQuickLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            configureAudience(title: audienceButton.accessibilityLabel ?? "")
            setNeedsQuickLayout()
        }
    }

    private func configureAudience(title: String) {
        audienceButton.configure(
            title: title,
            font: .preferredFont(forTextStyle: .caption1, compatibleWith: traitCollection),
            foregroundColor: .white,
            backgroundColor: UIColor.white.withAlphaComponent(0.14),
            contentInsets: EdgeInsets(
                top: 6,
                leading: 9,
                bottom: 6,
                trailing: 9
            )
        )
    }

    /// 配置子视图的样式、交互和辅助功能属性。
    private func configureViews() {
        // 页头是辅助信息；限制其最大字号，为完整动态字号的公屏正文保留阅读空间。
        maximumContentSizeCategory = .accessibilityMedium
        followButton.accessibilityIdentifier = "liveRoom.follow.button"
        followButton.action = { [weak self] in self?.followDidTap?() }
        roomAvatarButton.configure(
            symbolName: "music.mic.circle.fill",
            symbolSize: 28,
            weight: .semibold,
            tintColor: .systemPink,
            backgroundColor: UIColor.systemPink.withAlphaComponent(0.28)
        )
        roomAvatarButton.accessibilityIdentifier =
            "liveRoom.room.avatar.button"
        roomAvatarButton.action = { [weak self] in
            self?.roomAvatarDidTap?()
        }

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textColor = .white
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 1

        subtitleLabel.font = .preferredFont(forTextStyle: .caption1)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.72)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.numberOfLines = 1

        audienceButton.accessibilityIdentifier = "liveRoom.audience.button"
        audienceButton.action = { [weak self] in
            self?.audienceDidTap?()
        }

        exitButton.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
        exitButton.tintColor = .white
        exitButton.showsMenuAsPrimaryAction = true
        exitButton.accessibilityIdentifier = "liveRoom.exit.menu"
        moreImageView.tintColor = .white
        moreImageView.contentMode = .scaleAspectFit
        moreImageView.accessibilityLabel = Localization.text(
            "liveRoom.action.more"
        )
    }
}

/// 在菜单消失后执行待办操作，使页面快照仅包含房间内容。
private final class RoomExitMenuButton: UIButton {
    private var menuVisible = false
    private var pendingAction: (() -> Void)?

    func afterDismissal(_ action: @escaping () -> Void) {
        if menuVisible { pendingAction = action } else { action() }
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        menuVisible = true
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willEndFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        let finish = { [weak self] in
            guard let self else { return }
            menuVisible = false
            let action = pendingAction
            pendingAction = nil
            action?()
        }
        if let animator { animator.addCompletion(finish) } else { finish() }
    }
}

#if DEBUG
/// 创建展示房间页头的预览控制器。
@MainActor
private func makeRoomHeaderViewPreview() -> UIViewController {
    let view = RoomHeaderView()
    view.configure(
        roomTitle: "预览音乐小屋",
        roomSubtitle: "唱歌 · 聊天 · Preview 专用数据",
        audience: "8,888 人在线",
        audienceAccessibilityHint: "打开在线用户列表",
        avatarAccessibilityLabel: "直播间头像",
        avatarAccessibilityHint: "查看直播间信息"
    )
    view.configureFollowing(followTitle: "关注", followedTitle: VoiceRoomPreviewData.followedTitle,
                            accessibilityTitle: VoiceRoomPreviewData.followedTitle, isFollowing: true, isRequesting: false)
    return QuickLayoutHostingController {
        ZStack {
            StarfieldBackgroundView()
            view.resizable(axis: .horizontal).padding(16)
        }
    }
}

@available(iOS 17.0, *)
#Preview("直播间头部") {
    makeRoomHeaderViewPreview()
}
#endif

//
//  VoiceRoomViewController+Interaction.swift
//  Demo
//
//  VoiceRoom MVVM feature.
//

import AppLocalization
import QuickLayoutKit
import UIKit

extension VoiceRoomViewController {

    /// 为支持浮窗的房间配置选项菜单。选择收起为浮窗时，先收起菜单和已展示的礼物面板。
    func configureExitMenu() {
        guard collapseRoomToFloatingWindow != nil else { return }
        let menu = UIMenu(children: [
            UIAction(title: Localization.text("floatingWindow.collapsePage"), image: UIImage(systemName: "pip.enter")) {
                [weak self] _ in
                self?.roomHeaderView.afterExitMenuDismisses { [weak self] in
                    guard let self else { return }
                    if let sheet = giftSheetViewController {
                        closeGiftSheet(sheet) { [weak self] in self?.collapseRoomToFloatingWindow?() }
                    } else {
                        collapseRoomToFloatingWindow?()
                    }
                }
            },
            UIAction(title: Localization.text("liveRoom.leave"), image: UIImage(systemName: "rectangle.portrait.and.arrow.right"),
                     attributes: .destructive) { [weak self] _ in
                guard let self, navigationController?.topViewController === self else { return }
                navigationController?.popViewController(animated: true)
            },
            UIAction(title: Localization.text("liveRoom.action.cancel")) { _ in }
        ])
        roomHeaderView.configureExitMenu(menu, label: Localization.text("liveRoom.exit.menu"))
    }

    /// 在没有在途关注任务时请求切换关注状态。
    func toggleFollowing() {
        guard followRequestTask == nil else { return }
        followRequestTask = Task { [weak self] in
            guard let self else { return }
            _ = await viewModel.toggleFollowing()
            followRequestTask = nil
        }
    }

    /// 创建房间资料页并推入当前导航栈。
    func pushRoomInformation() {
        // 仅允许当前直播间在无弹层时执行一次 push，避免连续点击造成重复页面。
        guard
            let navigationController,
            navigationController.topViewController === self,
            presentedViewController == nil,
            giftSheetViewController == nil
        else { return }

        let state = viewModel.state
        let informationViewModel = RoomInformationViewModel(
            information: viewModel.roomInformation,
            audienceCount: state.audienceCount
        )
        navigationController.pushViewController(
            RoomInformationViewController(
                viewModel: informationViewModel
            ),
            animated: true
        )
    }

    /// 使用当前观众状态展示在线观众面板。
    func presentAudienceSheet() {
        guard
            presentedViewController == nil,
            giftSheetViewController == nil,
            audienceSheetViewController == nil
        else { return }

        let state = viewModel.state
        let audienceViewModel = AudienceSheetViewModel(
            totalCount: state.audienceCount,
            members: state.audienceMembers
        )
        let viewController = AudienceSheetViewController(
            viewModel: audienceViewModel
        )
        viewController.memberDidSelect = { [weak self, weak viewController]
            member in
            guard let self, let viewController else { return }
            showAudienceProfile(member, dismissing: viewController)
        }
        audienceSheetViewController = viewController
        viewController.presentationController?.delegate = self
        present(viewController, animated: true)
    }

    /// 关闭观众面板后打开所选用户资料页。
    func showAudienceProfile(
        _ member: AudienceMember,
        dismissing sheetViewController: AudienceSheetViewController
    ) {
        guard audienceSheetViewController === sheetViewController else {
            return
        }

        // 先解除选择回调并关闭系统 Sheet，完成后再使用原导航栈 push，
        // 避免半屏弹层转场和导航转场同时执行造成层级或动画异常。
        sheetViewController.memberDidSelect = nil
        audienceSheetViewController = nil
        sheetViewController.dismiss(animated: true) { [weak self] in
            guard
                let self,
                let navigationController,
                navigationController.topViewController === self,
                presentedViewController == nil
            else { return }

            let currentMember = self.viewModel.state.audienceMembers.first { $0.id == member.id }
                ?? member
            let viewModel = AudienceProfileViewModel(member: currentMember)
            navigationController.pushViewController(
                AudienceProfileViewController(viewModel: viewModel),
                animated: true
            )
        }
    }

    /// 提交公屏消息，成功后刷新消息列表并滚动到最新内容。
    func sendPublicMessage(_ message: String) {
        guard viewModel.sendPublicMessage(message) else { return }
        reloadPublicChat(scrollToLatest: true)
        // 发送回调发生在输入条退出的同一事件周期内。主动提交根布局后再滚动，
        // 保证使用默认操作条和最终公屏高度，而不是键盘态的旧 bounds。
        viewIfLoaded?.setNeedsLayout()
        viewIfLoaded?.layoutIfNeeded()
        view.layoutIfNeeded()
        messagesView.commitPendingScrollToLatest()
    }

    /// 为有效占麦用户展示资料卡，必要时显示 PK 房间侧。
    func presentUserCard(for seat: SeatAssignment) {
        guard
            seat.isOccupied,
            presentedViewController == nil,
            giftSheetViewController == nil
        else { return }
        let alert = SeatUserCardViewController.makeAlert(
            seat: seat,
            showsRoom: viewModel.state.stagePresentation.layoutID == .roomPKNine
        )
        presentAlert(alert)
    }

    /// 用本地化文案、关注状态和会话消息刷新公屏。
    func reloadPublicChat(scrollToLatest: Bool) {
        let followTitleKey: String
        switch viewModel.state.pendingFollowingState {
        case true?:
            followTitleKey = "liveRoom.messages.followRequesting"
        case false?:
            followTitleKey = "liveRoom.messages.unfollowRequesting"
        case nil:
            followTitleKey = viewModel.state.isFollowing
                ? "liveRoom.messages.followed"
                : "liveRoom.messages.follow"
        }
        roomHeaderView.configureFollowing(
            followTitle: Localization.text("liveRoom.follow.shortTitle"),
            followedTitle: Localization.text("liveRoom.messages.followed"),
            accessibilityTitle: Localization.text(followTitleKey),
            isFollowing: viewModel.state.isFollowing,
            isRequesting: viewModel.state.pendingFollowingState != nil
        )
        messagesView.configure(
            messages: viewModel.state.publicMessages.map(RoomPublicMessagePresentation.init),
            scrollToLatest: scrollToLatest
        )
    }

}

extension VoiceRoomViewController: UIAdaptivePresentationControllerDelegate {

    /// 在系统交互式关闭面板后清理对应控制器引用。
    func presentationControllerDidDismiss(
        _ presentationController: UIPresentationController
    ) {
        guard
            presentationController.presentedViewController
                === audienceSheetViewController
        else { return }
        audienceSheetViewController = nil
        UIAccessibility.post(
            notification: .layoutChanged,
            argument: roomHeaderView
        )
    }
}

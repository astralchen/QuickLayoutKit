//
//  RoomActionBarView.swift
//  Demo
//
//  VoiceRoom MVVM feature.
//

import AppLocalization
import QuickLayout
import QuickLayoutKit
import UIKit

/// 包裹公屏文本框并提供圆角背景的输入容器。
final class RoomMessageInputView: QuickLayoutView {

    /// 组件布局允许的最小高度，单位为点。
    private static let minimumHeight: CGFloat = 35
    private static let verticalPadding: CGFloat = 6

    /// 接收公屏消息输入的文本框。
    let textField = QuickLayoutTextField().lineLimit(5)
    let clearButton = UIButton(type: .system)

    /// 使用指定初始矩形创建视图并配置初始外观。
    ///
    /// - Parameter frame: 视图在父视图坐标系中的初始矩形，单位为点。
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureView()
    }

    /// 从给定解码器初始化视图。
    ///
    /// - Parameter coder: 包含视图归档数据的解码器。
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureView()
    }

    /// 描述此组件当前内容和布局关系的 QuickLayout 布局。
    override var body: Layout {
        HStack(alignment: .bottom, spacing: 0) {
            // 留白属于输入容器，长草稿滚动时正文仍与上下边框保持距离。
            textField.resizable(axis: .horizontal)
                .padding(.vertical, Self.verticalPadding)
            if !clearButton.isHidden {
                clearButton.resizable().frame(width: 32, height: Self.minimumHeight)
            }
        }
        .frame(minHeight: Self.minimumHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let lineHeight = textField.font?.lineHeight ?? 0
        layer.cornerRadius = min(bounds.height, max(Self.minimumHeight, lineHeight + 2 * Self.verticalPadding)) / 2
    }

    /// 配置组件的基础样式和交互行为。
    private func configureView() {
        accessibilityIdentifier = "liveRoom.message.input.container"
        backgroundColor = UIColor.white.withAlphaComponent(0.12)
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        clipsToBounds = true
        textField.textContainer.lineFragmentPadding = 0
        textField.textContainerInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        clearButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        clearButton.tintColor = .secondaryLabel
        clearButton.accessibilityIdentifier = "liveRoom.message.clear"
        clearButton.isHidden = true
    }
}

/// 在常规操作按钮与公屏消息编辑区域之间切换的底部工具栏。
final class RoomActionBarView: QuickLayoutView, UITextViewDelegate {

    private let glassBackground: UIVisualEffectView? = {
        guard #available(iOS 26.0, *) else { return nil }
        let glass = UIGlassEffect(style: .regular)
        glass.tintColor = UIColor.black.withAlphaComponent(0.35)
        let view = UIVisualEffectView(effect: glass)
        view.cornerConfiguration = .capsule()
        view.isUserInteractionEnabled = false
        return view
    }()

    /// 进入消息编辑状态的按钮。
    private let messageButton = IconTitleButton(frame: .zero)
    /// 显示麦克风操作入口的按钮。
    private let microphoneButton = SymbolButton(frame: .zero)
    /// 打开礼物面板的按钮。
    private let giftButton = SymbolButton(frame: .zero)
    // UIButton 暂时只保留在需要承载 UIMenu 的入口；QuickLayoutButton 不代理菜单 API。
    /// 展示房间业务菜单的按钮。
    private let moreButton = LocalizedButton(type: .system)
    /// 公屏消息编辑区域的输入容器。
    private let messageInputView = RoomMessageInputView()
    /// 提交公屏消息的上箭头按钮。
    private let sendButton = SymbolButton(frame: .zero)
    /// 取消当前消息编辑的按钮。
    private let cancelButton = SymbolButton(frame: .zero)

    /// 公屏消息输入容器中的实际文本框。
    private var messageTextField: QuickLayoutTextField {
        messageInputView.textField
    }

    /// 根据当前内容环境解析的操作控件高度，单位为点。
    private var controlHeight: CGFloat {
        guard traitCollection.preferredContentSizeCategory
            .isAccessibilityCategory
        else { return 35 }
        return max(
            44,
            ceil(UIFont.preferredFont(forTextStyle: .body).lineHeight + 14)
        )
    }

    /// 提交非空消息时调用的回调；参数为规范化后的消息文本。
    var messageDidSend: ((String) -> Void)?
    /// 用户点击礼物入口时调用的回调。
    var giftDidTap: (() -> Void)?
    /// 一个布尔值，指示底部操作栏是否显示消息编辑区域。
    private(set) var isShowingMessageComposer = false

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
        controls.padding(10).background {
            if let glassBackground { glassBackground.resizable() }
        }
    }

    @LayoutBuilder
    private var controls: Layout {
        if isShowingMessageComposer {
            HStack(alignment: .bottom, spacing: 8) {
                messageInputView
                    .resizable(axis: .horizontal)
                    .frame(minWidth: 96, minHeight: controlHeight)
                sendButton
                    .resizable()
                    .frame(width: controlHeight, height: controlHeight)
                cancelButton
                    .resizable()
                    .frame(width: controlHeight, height: controlHeight)
            }
        } else {
            // 操作条在紧凑宽度下仍保持单行。消息入口负责横向压缩，三个
            // 35pt 操作按钮保持固定尺寸，避免两行布局吞掉公屏剩余高度。
            HStack(spacing: 9) {
                messageLayout
                roundButtonsLayout
            }
        }
    }

    /// 常规状态下消息入口的布局。
    private var messageLayout: Layout {
        messageButton
            .resizable()
            .frame(height: controlHeight)
    }

    /// 麦克风、礼物和更多圆形按钮的布局。
    private var roundButtonsLayout: Layout {
        HStack(spacing: 9) {
            microphoneButton.resizable().frame(
                width: controlHeight,
                height: controlHeight
            )
            giftButton.resizable().frame(
                width: controlHeight,
                height: controlHeight
            )
            moreButton.resizable().frame(
                width: controlHeight,
                height: controlHeight
            )
        }
    }

    /// 更新操作按钮文案、输入占位文字及辅助功能描述。
    func configure(
        message: String,
        microphone: String,
        gift: String,
        more: String,
        inputPlaceholder: String,
        send: String,
        cancel: String
    ) {

        messageButton.configure(title: message, symbolName: "message.fill")
        microphoneButton.accessibilityLabel = microphone
        giftButton.accessibilityLabel = gift
        moreButton.accessibilityLabel = more
        messageTextField.attributedPlaceholder = NSAttributedString(
            string: inputPlaceholder,
            attributes: [
                .foregroundColor: UIColor.white.withAlphaComponent(0.68),
            ]
        )
        messageTextField.accessibilityLabel = inputPlaceholder
        messageInputView.clearButton.accessibilityLabel = Localization.text("liveRoom.action.clearInput")
        sendButton.accessibilityLabel = send
        cancelButton.accessibilityLabel = cancel
    }

    /// 设置更多按钮展示的房间业务菜单。
    func setMoreMenu(_ menu: UIMenu) {
        moreButton.menu = menu
    }

    /// 返回礼物飞行起点在指定视图坐标系中的位置；视图不可用时为 `nil`。
    func giftAnimationOrigin(in view: UIView) -> CGPoint? {
        guard giftButton.window != nil else { return nil }
        return giftButton.convert(
            CGPoint(x: giftButton.bounds.midX, y: giftButton.bounds.midY),
            to: view
        )
    }

    /// 配置子视图的样式、交互和辅助功能属性。
    private func configureViews() {
        overrideUserInterfaceStyle = .dark
        accessibilityIdentifier = "liveRoom.actionBar"
        updateComposerAppearance()
        messageButton.accessibilityIdentifier = "liveRoom.message.button"
        messageButton.action = { [weak self] in self?.showMessageComposer() }

        microphoneButton.configure(symbolName: "mic.fill")
        microphoneButton.accessibilityIdentifier = "liveRoom.microphone.button"
        giftButton.configure(symbolName: "gift.fill")
        giftButton.accessibilityIdentifier = "liveRoom.gift.button"
        giftButton.action = { [weak self] in self?.showGiftSheet() }
        configureRoundButton(moreButton, symbolName: "ellipsis")
        // 和其他圆形按钮一起随遮罩变暗，避免系统菜单按钮额外继承呈现者的着色。
        moreButton.tintAdjustmentMode = .normal
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.accessibilityIdentifier = "liveRoom.more.button"

        messageTextField.backgroundColor = .clear
        messageTextField.tintColor = .label
        messageTextField.textColor = .white
        messageTextField.font = .preferredFont(forTextStyle: .body)
        messageTextField.adjustsFontForContentSizeCategory = true

        messageTextField.keyboardAppearance = .dark
        messageTextField.returnKeyType = .send
        messageTextField.enablesReturnKeyAutomatically = true
        messageTextField.delegate = self
        messageTextField.accessibilityIdentifier = "liveRoom.message.input"
        messageInputView.clearButton.addAction(UIAction { [weak self] _ in
            self?.messageTextField.text = ""
            self?.updateInputButtons()
        }, for: .touchUpInside)
        messageTextField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        messageTextField.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )

        if #available(iOS 26.0, *) {
            sendButton.configure(
                symbolName: "arrow.up",
                symbolSize: 22,
                weight: .bold,
                tintColor: .tintColor,
                disabledTintColor: UIColor.white.withAlphaComponent(0.35),
                disabledBackgroundColor: SymbolButton.defaultBackgroundColor
            )
        } else {
            sendButton.configure(
                symbolName: "arrow.up",
                symbolSize: 19,
                weight: .bold,
                tintColor: .black,
                backgroundColor: .tintColor,
                disabledTintColor: UIColor.white.withAlphaComponent(0.48),
                disabledBackgroundColor: UIColor.white.withAlphaComponent(0.10)
            )
        }
        sendButton.accessibilityIdentifier = "liveRoom.message.send"
        sendButton.isEnabled = false
        sendButton.setContentCompressionResistancePriority(
            .required,
            for: .horizontal
        )
        sendButton.action = { [weak self] in self?.sendMessage() }

        cancelButton.configure(symbolName: "xmark")
        cancelButton.role = .cancel
        cancelButton.accessibilityIdentifier = "liveRoom.message.cancel"
        cancelButton.setContentCompressionResistancePriority(
            .required,
            for: .horizontal
        )
        cancelButton.action = { [weak self] in self?.cancelMessage() }
    }

    /// 显示消息编辑区域并请求文本框成为第一响应者。
    private func showMessageComposer() {
        guard !isShowingMessageComposer else { return }
        isShowingMessageComposer = true
        updateComposerAppearance()
        setNeedsQuickLayout()
        layoutIfNeeded()

        messageTextField.becomeFirstResponder()
    }

    /// 提交规范化后的非空消息并退出编辑状态。
    private func sendMessage() {
        let message = normalizedMessageText
        guard !message.isEmpty else { return }
        let handler = messageDidSend
        // 先恢复默认操作条，再通知 Controller 追加消息。这样公屏的“滚动到最新”
        // 请求从一开始就基于最终操作条高度，不会消费键盘态的旧 bounds。
        dismissMessageComposer()
        handler?(message)
    }

    /// 在文本变化时更新发送按钮的可用状态。
    func textViewDidChange(_ textView: UITextView) {
        updateInputButtons()
    }

    /// 取消当前消息编辑并恢复常规操作栏。
    private func cancelMessage() {
        dismissMessageComposer()
    }

    /// 结束消息编辑并通知宿主打开礼物面板。
    private func showGiftSheet() {
        giftDidTap?()
    }

    /// 结束文本输入并恢复常规操作按钮布局。
    private func dismissMessageComposer() {
        messageTextField.text = nil

        updateInputButtons()
        messageTextField.resignFirstResponder()
        isShowingMessageComposer = false
        updateComposerAppearance()
        setNeedsQuickLayout()
    }

    /// 响应键盘发送动作，提交当前消息。
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n", textView.markedTextRange == nil else { return true }
        sendMessage()
        return false
    }

    /// 去除首尾空白与换行后的当前输入文本。
    private var normalizedMessageText: String {
        messageTextField.text?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ) ?? ""
    }

    /// 输入任意文字后可以清空，包含非空白字符时可以发送。
    private func updateInputButtons() {
        let clearButton = messageInputView.clearButton
        let hideClear = messageTextField.text.isEmpty
        if clearButton.isHidden != hideClear {
            clearButton.isHidden = hideClear
            messageInputView.setNeedsQuickLayout()
            setNeedsQuickLayout()
        }
        sendButton.isEnabled = !normalizedMessageText.isEmpty
    }

    /// 为圆形工具按钮设置指定符号和统一样式。
    private func configureRoundButton(_ button: UIButton, symbolName: String) {
        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: symbolName)
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = UIColor.white.withAlphaComponent(0.14)
        configuration.baseForegroundColor = .white
        button.configuration = configuration
    }

    /// 同步编辑状态对应的控件可见性、布局和辅助功能状态。
    private func updateComposerAppearance() {
        if #available(iOS 26.0, *), let glassBackground {
            glassBackground.cornerConfiguration = isShowingMessageComposer
                ? .uniformCorners(radius: .fixed(controlHeight / 2 + 10))
                : .capsule()
            return
        }
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        if isShowingMessageComposer {
            // 输入条会悬浮到键盘上方，使用近不透明背景保证与麦位内容清晰分层。
            backgroundColor = UIColor(
                red: 0.055,
                green: 0.045,
                blue: 0.15,
                alpha: 0.97
            )
            layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.32
            layer.shadowRadius = 14
            layer.shadowOffset = CGSize(width: 0, height: -5)
        } else {
            backgroundColor = UIColor.black.withAlphaComponent(0.18)
            layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
            layer.shadowOpacity = 0
            layer.shadowRadius = 0
            layer.shadowOffset = .zero
        }
    }
}

#if DEBUG
/// 创建展示公屏消息文本框的预览控制器。
@MainActor
private func makeRoomMessageTextFieldPreview() -> UIViewController {
    let view = RoomMessageInputView()
    view.textField.text = "Preview 公屏消息"
    view.textField.textColor = .white
    return QuickLayoutHostingController {
        ZStack {
            StarfieldBackgroundView().resizable()
            view.resizable().padding(16)
        }
        .frame(width: .infinity, height: 72)
    }
}

/// 创建展示公屏输入容器的预览控制器。
@MainActor
private func makeRoomMessageInputViewPreview() -> UIViewController {
    let view = RoomMessageInputView()
    view.textField.attributedPlaceholder = NSAttributedString(
        string: "输入 Preview 消息",
        attributes: [
            .foregroundColor: UIColor.white.withAlphaComponent(0.52),
        ]
    )
    return QuickLayoutHostingController {
        ZStack(alignment: .bottom) {
            StarfieldBackgroundView().resizable()
            view.resizable(axis: .horizontal)
                .frame(height: 35)
                .safeAreaPadding(.horizontal, 16)
                .safeAreaPadding()
        }
    }
}

/// 创建展示房间底部操作栏的预览控制器。
@MainActor
private func makeRoomActionBarPreview() -> UIViewController {
    let view = RoomActionBarView()
    view.configure(
        message: "说点好听的…",
        microphone: "麦克风",
        gift: "礼物",
        more: "更多",
        inputPlaceholder: "输入公屏消息",
        send: "发送",
        cancel: "取消"
    )
    return QuickLayoutHostingController {
        ZStack(alignment: .bottom) {
            StarfieldBackgroundView().resizable()
            view.resizable(axis: .horizontal)
                .safeAreaPadding(.horizontal, 18)
                .safeAreaPadding()
        }
    }
}

@available(iOS 17.0, *)
#Preview("公屏文本框") {
    makeRoomMessageTextFieldPreview()
}

@available(iOS 17.0, *)
#Preview("公屏输入容器") {
    makeRoomMessageInputViewPreview()
}

@available(iOS 17.0, *)
#Preview("直播操作栏") {
    makeRoomActionBarPreview()
}
#endif

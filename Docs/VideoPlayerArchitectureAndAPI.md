# 视频播放器架构与 Swift API 设计

**设计评审稿 · 2026-12-07 · Swift / UIKit / AVFoundation / AVKit**

**页面内播放（inline）**时，视频显示在详情页指定的容器中，用户可以边看边浏览简介、选集或评论。点击「全屏」后，同一播放视图展开到当前 App 窗口。退出时，画面回到详情页，保留当前剧集、进度和播放状态。例如，在全屏中将暂停的视频从 01:30 拖回 01:10，返回详情页后仍停在 01:10。以此为出发点，详情页持有一个播放会话和一个展示控制器。进入全屏只迁移画面与控件；切集才替换播放内容。相同的调用方式覆盖 iPhone、iPad、iPhone Duo 及 App 分屏窗口。

这份文档说明公开接口、所有权、状态转换与调用示例。界面布局、手势细节和视觉验收另见[嵌入播放与全屏播放需求](VideoPlayerFullscreenRequirements.md)。

**画中画（Picture in Picture，PiP）**让用户在系统小窗里继续看同一段视频。用户可以从页面内或全屏进入，在小窗里暂停，再点「返回 App」回到刚才的观看位置。App 内的展示位置与系统小窗的生命周期分别记录，以便恢复时保留剧集、进度和小窗中最后一次播放操作。

## 1. 对象与所有权

| 职责 | 所有者 | 维护的数据及约束 |
|---|---|---|
| 业务观看流程 | 详情页或上层流程对象 | 强持有会话和控制器，提供页面内播放容器、选集、权限判断和地址解析。决定何时保存观看记录并结束会话。 |
| 播放会话 `VideoPlayerSession` | 业务持有，展示控制器也持有 | 拥有一个 `AVPlayer` 和当前媒体项。管理内容、意图、实际阶段、定位、倍速、声音、音轨和字幕选择。内部监听随媒体项更换或会话结束撤销。 |
| 播放视图 | 展示控制器内部 | 一块带 `AVPlayerLayer` 的画面与同向的字幕和交互层。页面内与全屏播放共用同一播放视图。转场中详情页使用占位视图维持布局。 |
| 展示协调与布局 | `VideoPlayerViewController` 内部 | 作为详情页的 UIKit 子控制器，拥有根视图、播放视图、面板和转场。根视图在全屏期间维持原栏布局。布局规则读取当前窗口环境，决定画面朝向、控件布局和焦点恢复位置。 |
| 系统画中画 | 展示控制器中的 AVKit 适配器 | 使用现有 `AVPlayerLayer` 创建并持有 `AVPictureInPictureController`，记录来源场景与展示模式。允许用户离开详情页继续看小窗时，由场景内的观看流程持有会话和展示控制器，直至小窗停止或成功交回页面。 |

一次观看流程使用一个展示控制器和一个会话。默认控件与业务调用走同一组命令。播放观察者只读取会话状态；手势、窗口回调和转场完成事件都不能直接开始或暂停媒体。UIKit 更新及命令提交在主 actor 串行处理，媒体加载和业务地址解析异步进行。[Apple · AVPlayer](https://developer.apple.com/documentation/avfoundation/avplayer) · [Apple · AVPlayerLayer](https://developer.apple.com/documentation/avfoundation/avplayerlayer)

### 实现与目录分工

| 实现位置 | 职责 |
|---|---|
| [VideoPlayerViewController](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/Player/VideoPlayerViewController.swift) | UIKit 父子关系、窗口内全屏容器、切向动画、方向请求合并、PiP 交接状态和结束观看。 |
| [VideoPlayerSession](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/Player/VideoPlayerSession.swift) 与 [PlayerState](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/Player/PlayerState.swift) | 持有唯一的播放器，管理媒体、意图、进度及状态订阅。优先取有效的 `presentationSize`；异步回退使用轨道显示尺寸、像素宽高比、有效画面裁切和首选变换。更换媒体会取消旧读取，并以媒体项身份核对完成结果。 |
| [FullscreenPolicyManager](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/Player/FullscreenPolicyManager.swift) | 按视频的显示比例及窗口有效尺寸计算首次进入的自动方向。 |
| [VideoPlaybackSurface](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/VideoPlaybackSurface.swift) 与 [控件装配](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/Player/VideoPlayerControls.swift) | 承载持续播放的图层、首帧占位、自绘字幕、预览、控件和面板。自定义控件结束触摸跟踪后才替换配置。 |
| [VideoPictureInPicture](../Sources/QuickLayoutKit/QuickLayoutKitUIKit/Player/VideoPictureInPicture.swift) | 公开业务委托，内部适配器独占 AVKit 委托。集成测试可以替换事件来源，生产使用同一播放层创建系统小窗。 |
| [Demo 视频详情](../Demo/Demo/Features/Video/Controllers/VideoDetailViewController.swift) | 负责导航、评论、观看记录、音频会话与业务宿主恢复。 |

系统适配器将 `canStartPictureInPictureAutomaticallyFromInline` 设为 `false`。来源场景即将失去活动状态时，如果用户没有发起 PiP 交接，适配器还会解除 `contentSource`；场景重新激活且业务允许时再接回原播放层。用户已发起的启动、播放及收回继续持有来源。iPhone 14 真机曾在仅设置自动启动开关时从内嵌播放自动浮出小窗，修正后的页面内与全屏退后台均已按真实系统窗口复验。

窗口采样日志使用子系统 `QuickLayoutKit` 和类别 `PlayerPiP`。同一次交接的样本带有交接编号、来源场景、序号、水平类别、尺寸、跨界和观察缺口标记；恢复提交时记录原因及最终方向。来源窗口进入后台时保守地标记观察缺口。测试中主动投递的后台通知和水平类别变化均作为注入证据。[验收进度](VideoPlayerDevelopmentPlan.md#本轮验收进度)

## 2. Swift 接口

代码块采用 Swift 接口声明形式，省略方法体。示例使用框架提供的媒体模型、展示错误及选集协议。宿主可以只使用 `VideoPlayerSession` 和 `VideoPlayerViewController` 两个入口。

### 2.1 内容、快照与播放命令

```swift
import UIKit
import AVFoundation

// MARK: - 1. Player State

public enum PlayerDisplayMode: Equatable, Sendable {
    case inline
    case enteringFullscreen
    case fullscreen
    case exitingFullscreen
}

public enum PlayerPlaybackState: Sendable {
    case idle
    case preparing
    case playing
    case buffering
    case paused
    case ended
    case failed(any Error)
}

public enum VideoOrientation: Sendable {
    case portrait, landscape, square, unknown
}

public enum PlayerFullscreenOrientation: Sendable {
    case portrait
    case landscape
}

public enum PlayerFullscreenOrientationPolicy: Sendable {
    case automatic
    case landscapeOnly
    case portraitOnly
}

public struct VideoItem: Sendable {
    public let id: String
    public let url: URL
    public init(id: String, url: URL)
}

public enum VideoPlaybackIntent: Sendable {
    case play, pause
}

public struct VideoProgress: Sendable {
    public let position: CMTime
    public let duration: CMTime?
}

public struct VideoPlaybackSnapshot: Sendable {
    public let item: VideoItem?
    public let intent: VideoPlaybackIntent
    public let playbackState: PlayerPlaybackState
    public let videoOrientation: VideoOrientation
    public let progress: VideoProgress
    public let preferredRate: Float
    public let effectiveRate: Float

    public var isBuffering: Bool {
        if case .buffering = playbackState { return true }
        return false
    }
}

@MainActor
public final class VideoPlayerSession {
    public init()
    public var state: VideoPlaybackSnapshot { get }
    public var preferredRate: Float { get set }
    public func load(_ item: VideoItem, startAt: CMTime = .zero, autoplay: Bool)
    public func play()
    public func pause()
    public func seek(to position: CMTime)
    public func stop()

    public func states() -> AsyncStream<VideoPlaybackSnapshot>
    public func progressUpdates() -> AsyncStream<VideoProgress>
}
```

- **初始和停止。** 新会话为 `.idle`，意图为 `.pause`，位置为零，时长为 `nil`，常规速度为 1。重复调用 `stop()` 安全；停止后清空当前媒体、临时倍速和待完成请求，保留用户的常规倍速。业务在 `stop()` 前读取快照即可保存观看记录。
- **加载与续播。** 每次 `load` 建立一次独立请求，包括对同一业务 ID 和同一 URL 的重试。`autoplay` 建立初始意图。准备期间调用 `seek` 会更新目标起点。媒体就绪且起点定位完成后，按用户最新意图决定是否开始播放。
- **定位与倍速。** 有限目标截取到有效播放区间，无效时间忽略，连续定位以最后一次为准。定位完成按当时的意图继续。常规倍速接受媒体支持的有限正值，不支持的设置保留原值。`effectiveRate` 表示实际播放速率，暂停或等待时为零；长按临时加速只改变有效速率，松手或退出全屏恢复常规倍速。
- **结束与重试。** 播完进入 `.ended`，再调用 `play()` 从头重播。可恢复错误进入 `.failed` 并保留内容和可恢复位置，重试通过新的 `load` 明确指定起点及意图。旧请求的失败、预览、尺寸和定位结果均不得覆盖新请求。
- **订阅。** 两个流分别向每个订阅者先发当前值，并各自保留最新值。`states()` 用于内容、视频方向、意图、播放状态或速度变化，进入和离开缓冲各属于一次播放状态变化。快照中的进度是发出时的值。`progressUpdates()` 用于时间轴，随时间推进及定位、换集、停止刷新。每次读取 `state` 均返回当前快照。取消消费任务只移除该订阅；会话释放时结束所有流。

#### 视频播放状态

页面内、全屏和画中画共用同一份 `VideoPlaybackSnapshot` 快照。`playbackState` 描述媒体当前所处的七种状态之一，`intent` 记录用户想播放还是暂停。`isBuffering` 是只读计算属性，仅在 `playbackState` 为 `.buffering` 时返回 `true`。例如，缓冲时意图仍为 `.play`，实际速率为零，界面显示等待提示并允许用户点「暂停」。

默认控制栏和拖动预览统一显示“已播时间 / 总时长”。总时长未知时显示 `--:-- / --:--`，预留完整的分秒宽度，旁白读出“时长未知”。取得时长后显示 `01:05 / 12:30` 这样的时间，满一小时的影片两侧都显示小时，如 `0:01:05 / 1:02:03`。

| `PlayerPlaybackState` | 进入条件 | 默认控件与反馈 |
|---|---|---|
| `.idle` 空闲 | 尚未加载，或已执行 `stop()`，此时 `item == nil` | 隐藏时间轴，播放按钮不可用。 |
| `.preparing` 准备中 | 已接受本次加载，正在准备媒体或定位至续播起点 | 显示封面或可用画面。按当前意图显示「暂停」或「播放」，允许用户在首帧前改变主意。 |
| `.playing` 播放中 | 媒体已开始或恢复实际播放 | 显示「暂停」，时间轴随媒体时间推进。 |
| `.buffering` 缓冲中 | 媒体已就绪且意图为播放，因等待媒体数据而尚未起播或暂时停住 | 保留当前可用画面，显示等待提示和「暂停」。 |
| `.paused` 已暂停 | 媒体已就绪，当前意图为暂停 | 保留当前帧，显示「播放」。可拖动进度或进入全屏。 |
| `.ended` 已播完 | 当前媒体自然到达结尾 | 单条显示「重播」。启用连播且有下一集时，新集经 `load` 进入 `.preparing`。 |
| `.failed(error)` 播放失败 | 当前加载或播放遇到需要重试的错误 | 保留出错内容与可恢复位置，显示「重试」。页面内与全屏均可退出错误界面。 |

**状态转换约定**

- **准备完成。** 准备期间点「暂停」，立即把 `intent` 改为 `.pause`，仍保持 `.preparing`。媒体就绪且初始定位完成后读取最新意图：要求暂停则进入 `.paused`；要求播放但还在等数据则进入 `.buffering`；媒体开始实际播放时进入 `.playing`。
- **播放中断与恢复。** 播放因缺少数据停住时，从 `.playing` 进入 `.buffering`。最新意图仍为 `.play` 且媒体实际恢复播放时才回到 `.playing`。用户在缓冲中点「暂停」会立即把意图和状态一起更新为 `.pause`、`.paused`。此时 `isBuffering` 自然变为 `false`，迟到的数据就绪事件不会触发播放。
- **拖动定位。** 手指拖动只更新预览时间，松手才提交 `seek(to:)`。暂停在 01:30 时拖到 01:10，定位完成后仍是 `.paused`。播放中定位到未缓存片段时进入 `.buffering`。定位到已缓存片段且可以连续播放时，保持 `.playing`。
- 自然播完后，直到用户重播、回拖或加载下一集，界面保持 `.ended`。首版约定：从片尾回拖到片中，意图置为 `.pause`，定位后进入 `.paused` 供用户从该位置继续；点「重播」才从片头开始。失败后接受重试即进入新一轮 `.preparing`。
- 进入全屏、进入画中画或 Duo 折叠只改变展示状态。在画中画点「暂停」属于播放命令，直接更新同一会话；恢复 App 后从当前快照渲染，避免用进入小窗前的状态覆盖用户操作。

消费 `states()` 的界面应能独立渲染收到的每份快照。快速从准备进入播放时，订阅者可能只读到最新的 `.playing`。会话将当前媒体项的自然结束事件直接交给展示协调器。由协调器按第 2.3 节决定是否接播，页面与小窗的状态订阅只用于渲染。

### 2.2 展示控制器

```swift
public enum VideoPresentationError: Error {
    case hostUnavailable
    case windowUnavailable
    case notFullscreen
    case fullscreenOrientationUnsupported
    case transitionInProgress
    case pictureInPictureUnavailable
}

public enum VideoPictureInPictureState: Sendable {
    case unsupported, disabled, unavailable, ready, starting, active, stopping
}

@MainActor
public final class VideoPlayerViewController: UIViewController {
    public init(
        session: VideoPlayerSession,
        fullscreenOrientationPolicy: (@MainActor (VideoItem, UITraitCollection) -> PlayerFullscreenOrientationPolicy)? = nil
    )
    public let session: VideoPlayerSession
    public var controlsConfiguration: PlayerControlsConfiguration { get set }
    public var displayMode: PlayerDisplayMode? { get }
    public var effectiveFullscreenOrientationPolicy: PlayerFullscreenOrientationPolicy { get }
    public var fullscreenInterfaceOrientations: UIInterfaceOrientationMask? { get }
    public var targetFullscreenOrientation: PlayerFullscreenOrientation? { get }
    public var currentInterfaceOrientation: UIInterfaceOrientation { get }
    public var subtitleText: String? { get set }
    public var automaticallyPlaysNextEpisode: Bool { get set }
    public weak var episodeSource: (any VideoEpisodeSource)?
    public var allowsPictureInPicturePlayback: Bool { get set }
    public weak var pictureInPictureDelegate: (any VideoPlayerPictureInPictureDelegate)?
    public var pictureInPictureState: VideoPictureInPictureState { get }
    public func pictureInPictureStates() -> AsyncStream<VideoPictureInPictureState>
    public func startPictureInPicture() async throws
    public func stopPictureInPicture() async throws

    /// 便利嵌入入口，配对管理 UIKit 的父子控制器关系及根视图。
    public func setInlineContainer(_ container: UIView, in host: UIViewController)
    public func enterFullscreen(animated: Bool = true) async throws
    public func exitFullscreen(animated: Bool = true) async throws
    public func setFullscreenOrientation(_ orientation: PlayerFullscreenOrientation) async throws
    public func finishViewing() async -> VideoPlaybackSnapshot
    public func detach()
}
```

`setInlineContainer(_:in:)` 指定页面内播放的位置。`enterFullscreen()` 将画面展开至当前 App 窗口，`exitFullscreen()` 将画面送回最近指定的容器。

| 属性 | 唯一来源 | 有效期与示例 |
|---|---|---|
| `session.state.videoOrientation` | 当前媒体实际显示尺寸。宽大于高为横，小于高为竖，相等为方形，无法判断为未知。 | 加载新项先置 `.unknown`，只接受该加载请求的结果。窗口旋转和手动切换不会改变它。 |
| `player.targetFullscreenOrientation` | 实际全屏窗口的宽高方向，用于布局和菜单选中状态。 | 随窗口布局更新，退出或解除绑定后为 `nil`。 |
| `player.currentInterfaceOrientation` | 承载播放器的 `UIWindowScene`。优先读取 `effectiveGeometry.interfaceOrientation`，按系统可用性回退到场景的 `interfaceOrientation`。 | 没有有效场景时为 `.unknown`。系统竖排锁定时可以一直为 `.portrait`，即使播放器目标为 `.landscape`。它描述 UIKit 界面方向；物理持机姿态与分屏窗口宽高分别处理。[Apple · Scene geometry](https://developer.apple.com/documentation/uikit/uiwindowscene/geometry/interfaceorientation) |

例如 iPhone 播放 16:9 电影，系统成功转横后，媒体、全屏和场景均为横向。系统拒绝并维持竖向窗口时，媒体仍为横向，后两项为竖向。

`VideoPlayerViewController` 继承 `UIViewController`。宿主可以调用 `addChild(_:)`，把 `player.view` 放进内容栏并设置布局，再调用 `player.didMove(toParent:)`。也可以调用 `setInlineContainer(_:in:)` 一次完成嵌入，容器此时可以尚未进入窗口。重复绑定同一宿主与容器会复用已有控制器。全屏往返期间，子控制器和根视图留在原栏目，内部播放视图携同一播放层移动到来源窗口，再回到根视图。换绑详情栏时，便利入口负责配对移除与添加。`detach()` 清理展示和父子关系，观看流程以 `finishViewing()` 收尾。

| 调用或事件 | 完成语义 |
|---|---|
| `setInlineContainer(_:in:)` | 首次设置后进入 `.inline`。重复指定同一容器和宿主时，画面保持原位。在 `.inline` 下更换容器，画面随即迁入新位置。在 `.fullscreen` 下更换容器，画面继续全屏，新容器在退出全屏时接收画面。宿主和窗口应属于同一场景。 |
| 进入 / 退出 | 目标位置已就位、可交互且占位已正确处理时，异步调用成功。四种展示状态下的具体行为见下表。 |
| 用户返回 / 业务退出 | 用户返回先关最上层面板，再退全屏。显式 `exitFullscreen()` 一次收起面板并退出。退出使用宿主当前布局定位，恢复详情页锚点和辅助功能焦点。 |
| `detach` 或宿主消失 | 显式解除绑定以 `CancellationError` 结束仍在等待的页面转场；宿主意外消失时返回 `.hostUnavailable`。清理 App 内展示关系和占位，模式与全屏朝向均归 `nil`。已启动的画中画由观看流程继续持有，按第 2.4 节恢复或停止。 |

#### PlayerDisplayMode 状态转换

`.inline` 和 `.fullscreen` 表示画面已就位。两个过渡状态表示本次转场正朝哪个位置进行。协调器在主 actor 上接收命令，在启动动画或调用 AVKit **之前**发布过渡状态。同一按钮按其显示的动作发送固定命令：连续点两次「全屏」产生两个进入请求，明确点「返回」才产生退出请求。

| 当前展示状态 | 调用 `enterFullscreen()` | 调用 `exitFullscreen()` |
|---|---|---|
| `.inline` | 转为 `.enteringFullscreen`，就位后提交 `.fullscreen` | 目标已经就位，立即成功 |
| `.enteringFullscreen` | 加入当前进入转场，共享结果 | 取消进入等待，转为 `.exitingFullscreen`，回到 `.inline` 后退出成功 |
| `.fullscreen` | 目标已经就位，立即成功 | 转为 `.exitingFullscreen`，就位后提交 `.inline` |
| `.exitingFullscreen` | 取消退出等待，转为 `.enteringFullscreen`，回到 `.fullscreen` 后进入成功 | 加入当前退出转场，共享结果 |

先检查下文的画中画互斥条件，再查询上表。画中画未占用展示通道时，未绑定宿主的调用返回 `.hostUnavailable`；宿主存在但进入全屏所需窗口缺失时返回 `.windowUnavailable`。校验失败不改变已有目标。关闭选集等面板的返回手势由面板消费，只有实际发往播放器的退出动作才进入本表。

- **连续反向。** 在首次落位前依次收到“进 A、退 B、进 C”，A、B 各收到一次 `CancellationError`，C 在全屏就位后成功。协调器反转或串行接续同一块画面的转场。只有当前操作可以提交最终模式、释放当前占位和恢复焦点。
- **等待任务取消。** 取消一个调用者的 Swift 任务，只结束它自己的等待并返回 `CancellationError`。已提交的展示动作继续，其他同向调用仍可成功。已经取消的任务在受理前结束，不发起转场。
- **界面转场取消。** 从页面内进入全屏的动画取消后回到 `.inline`，清空全屏朝向并移除占位。从已就位的全屏开始退出、随后放弃手势时，回到 `.fullscreen`，保留全屏宿主、返回占位及与当前布局匹配的朝向。待界面归位后，未达成目标的调用以 `CancellationError` 结束。反向请求若恰好以这个归位位置为目标，在就位后成功。取消期间保留当前播放进度、暂停状态和一份播放视图。
- **回调晚到。** 每次改变目标或解除绑定都使旧操作失效。动画完成、导航恢复等回调须核对其场景、宿主和本次操作。已过期的回调只清理自己拥有的资源，每个调用只完成一次。折叠或分屏期间保持请求的展示位置；全屏内容朝向按第 3 节对应的自动或手动规则落位。换屏或分屏跨界与退出手势重叠时，先使旧方向失效，再按手势完成结果落位。宿主确已消失时按解除绑定规则收尾。

#### 与画中画的交接

画中画独立于 `PlayerDisplayMode`。两个操作在同一时刻竞争时，先被协调器接受的请求先执行。下表的互斥检查优先于“已在全屏／页面内，立即成功”的判断。冲突请求立即返回，动画结束后不会自动补做。

| 当前情况 | 收到命令 | 状态与结果 |
|---|---|---|
| `.enteringFullscreen` 或 `.exitingFullscreen` | 开始画中画 | 返回 `.transitionInProgress`，继续原转场。落位后重新评估画中画入口。 |
| `.inline` 或 `.fullscreen`，画中画可用 | 开始画中画 | 记录已就位的来源位置，先置小窗状态为 `.starting`。启动成功回调到达才置 `.active`。App 内展示模式保持来源值；启动失败恢复控件、重算可用性并返回底层错误。 |
| 小窗 `.starting`、`.active` 或 `.stopping` | 显式进入或退出全屏 | 返回 `.transitionInProgress`，保留当前来源及全屏朝向。用户点「返回 App」或主动收回小窗时，由协调器串行恢复。 |
| 小窗正在启动或停止 | 重复同向／反向的小窗命令 | 同向调用共享完成结果。启动中要求停止、停止中要求启动，均返回 `.transitionInProgress`。小窗已激活时再次启动立即成功。 |

恢复时，来源为 inline 就恢复页面内容器。来源为全屏时优先恢复全屏；原宿主失效后可先在来源场景重建详情页，再还原全屏。此路径使用保存的展示来源和仍有效的方向，不调用首次进入时的自动方向判定。若全屏无法恢复而页面内已就位，则提交 `.inline`；两处均无法显示时向系统报告恢复失败。此时只有协调器可以提交恢复用的展示转换。每个系统恢复请求仅回报一次，过期的恢复工作不能再次迁移播放视图。

### 2.3 选集扩展

```swift
public struct VideoEpisode: Sendable {
    public let id: String
    public let title: String
    public init(id: String, title: String)
}

@MainActor
public protocol VideoEpisodeSource: AnyObject {
    func episodes() -> [VideoEpisode]
    func resolve(_ episode: VideoEpisode) async throws -> VideoItem
}
```

播放器根据 `episodes()` 显示选集入口、当前集和面板，选中后调用 `resolve`。业务处理权限、可播放性和地址解析，成功结果的 `id` 对应所选剧集。解析期间保留原片；仅在有效的新结果返回后调用 `session.load(item, autoplay: true)`。连续选择 A、B 时只提交 B；取消选集、解除绑定、业务已通过其他入口换片或停止时，丢弃失效结果。失败在面板中显示并可重试。播放控制器弱持有数据源，业务在观看流程内持有它。

**连续播放。** `automaticallyPlaysNextEpisode` 属于该观看流程的控制器，默认 `false`。业务决定是否开启。会话确认当前媒体项一次自然播完后，只有展示协调器可以发起接播。它按目录顺序查找当前集的下一项，复用手动选集的解析、权限校验和加载入口。同一次播完的重复通知只消费一次；用户重播同一媒体并再次播完，属于新的一次。页面内、全屏及 PiP 使用同一个开关，接播后按新内容重新求全屏方向配置。

未开启、没有可用数据源、当前集不在目录或已是最后一集时，保留 `.ended` 并提供重播。解析期间保留片尾画面。用户手动选集、重播、定位离开片尾、关闭连播、在小窗明确暂停、直接关闭小窗、换片或结束观看时，使待处理的自动接播失效；迟到的成功或失败均不能改变当前内容。解析失败时保留当前集与重播入口，用户可从选集重试。

**片尾遇到小窗停止。** 协调器在主 actor 上串行提交自动接播与 PiP 事件。从收到小窗即将停止、界面恢复请求或 App 主动收回三者中的首个事件起，暂缓提交自动解析结果。直接关闭、系统停止且交回失败时，先使待接播请求失效，再结算暂停意图。若 A 仍在片尾则保留 A、片尾位置与 `.ended`；迟到的 B 成功或失败均不触发加载、播放或错误面板。若 B 在停止流程开始前已经提交，则暂停当前的 B 并保留其位置。成功返回 App 后，仅在同一次接播仍有效、连播仍开启且播放意图仍为播放时提交 B 一次；返回动作本身不会重新发起接播。

### 2.4 画中画的入口、关闭与恢复

**与 AVKit 的对应关系。** 对业务公开的开关和委托沿用 `AVPlayerViewController` 的命名习惯。底层由自定义播放层创建一个 `AVPictureInPictureController`，其 delegate 由播放器内部适配器独占。业务接收下列提案回调，无需接管系统 delegate。[Apple · AVPlayerViewControllerDelegate](https://developer.apple.com/documentation/avkit/avplayerviewcontrollerdelegate) · [Apple · 自定义播放器接入画中画](https://developer.apple.com/documentation/avkit/adopting-picture-in-picture-in-a-custom-player)

| Apple 接口 | 此播放器的约定 |
|---|---|
| `allowsPictureInPicturePlayback` | 同名属性，默认 `true`。业务可以禁止新的小窗请求。若在已有交接或小窗活动期间改值，本次交接继续，结束后按最新开关刷新入口。这一运行中改值规则属于本提案。[Apple · 允许画中画](https://developer.apple.com/documentation/avkit/avplayerviewcontroller/allowspictureinpictureplayback) |
| `canStartPictureInPictureAutomaticallyFromInline` | 首版约定手动开启。适配器在支持的系统上将该值设为 `false`，业务层暂不提供自动开启开关。播放中的页面内视频或全屏视频进入后台，都不主动发起启动请求。[Apple · 页面内自动进入画中画](https://developer.apple.com/documentation/avkit/avplayerviewcontroller/canstartpictureinpictureautomaticallyfrominline) |
| `playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(_:)` | 保留已就位的来源展示模式。启动小窗不主动关闭来源详情或全屏宿主。用户随后离开页面时，由来源场景的观看流程持有交接记录。 |
| 启停、失败与 UI 恢复委托 | 业务可监听系统实际事件，并在来源宿主需要重建时异步准备可见页面。现有 `startPictureInPicture()`、`stopPictureInPicture()` 是本库为自绘按钮提供的异步命令；`pictureInPictureStates()` 提供最新快照，供按钮渲染。 |

```swift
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
```

协调器先更新相应状态，再在主 actor 上转发生命周期通知。对同一系统事件只转发一次，多个等待同一启动请求的调用者共享结果。命令受理后即置 `.starting`；`willStart` 来自系统通知，`didStart` 才确认 `.active`。本地禁用、暂不可用或转场冲突只使调用失败；若系统已经尝试启动再报告失败，先摘出本次请求的等待者、清理占位并按最新条件发布空闲状态，再转发一次失败委托，让本次所有仍在等待的调用各抛一次同一底层错误。不会发布 `.active` 或转发 `didStart`。`didStop` 只确认系统小窗已停止；有待完成的 UI 交回时继续占用展示通道，状态保持为交接中的 `.stopping`，待落位或确认失败再发布空闲可用性并结算收回命令。

恢复方法默认返回 `false`，其余回调默认空实现。若原宿主仍可见，协调器直接交回；仅在需要业务恢复导航时调用恢复方法。返回 `true` 表示同一来源场景的宿主已可见且完成绑定。最终画面就位后，由内部适配器向 AVKit 的 completion handler 回报一次。若无委托、返回 `false`、来源场景失效或等待期间结束观看，则按现有回退和失败规则收尾。每次等待后核对交接身份，晚到结果不得复活旧画面。

`displayMode` 表示 App 内的展示位置与进出全屏过程，`pictureInPictureState` 表示系统小窗的状态。例如从全屏开始画中画后，两者可以同时是 `.fullscreen` 和 `.active`。小窗由系统布局；双 1.25 转向规则、播放器整体旋转、自定义选集面板和手势只用于 App 内界面。小窗显示系统媒体控件，字幕应使用媒体支持的字幕轨道。保存在 UIKit 视图上的叠加字幕需要单独验证其小窗呈现方式。[Apple · 自定义播放器接入画中画](https://developer.apple.com/documentation/avkit/adopting-picture-in-picture-in-a-custom-player)

| 场景 | API 与用户可见的结果 |
|---|---|
| 显示入口 | 页面内与全屏共用入口规则。空闲时先判断硬件支持，再判断业务开关；`.unsupported` 或 `.disabled` 均隐藏。`.ready` 表示系统允许启动、媒体层就绪、App 内展示已稳定就位且手动切向已结束。支持画中画但暂不满足这些条件时为 `.unavailable`。系统可用性或 App 展示状态变化都刷新状态流，订阅者先收到当前值。点击时仍按第 2.2 节检查冲突。 |
| 用户点击进入 | 记录来源场景、原展示模式和最近容器；继续使用同一媒体项及播放层。收到 AVKit 的启动成功回调后才进入 `.active` 并完成等待；原画面显示「正在画中画播放」。启动失败撤去占位，保留原画面与播放意图，向调用方传递底层错误。 |
| 小窗播放／暂停，App 进后台 | 系统控件的操作同步回会话。用户在小窗暂停，返回后仍停在暂停帧。第一版建议采用**手动开启**：进入后台不主动发起启动请求。后续如支持自动进入，由系统针对用户正在专心观看的内容处理。[Apple · 从页面内播放自动进入画中画](https://developer.apple.com/documentation/avkit/avpictureinpicturecontroller/canstartpictureinpictureautomaticallyfrominline) |
| 用户点「返回 App」 | 在 AVKit 的界面恢复回调中优先使用原场景可见宿主。需要重新打开页面时，调用委托的 `videoPlayer(_:restoreHostForPictureInPictureStopIn:)`，由业务恢复导航、调用 `setInlineContainer(_:in:)`，并在宿主真正可见后返回 `true`。控制器再恢复原全屏或页面内位置；全屏已不可用时回退到可见的页面内容器。最终画面就位才向系统报告成功。无法恢复时报告失败，每次系统请求只完成一次。 |
| 用户点小窗的关闭，或系统终止小窗 | 停止回调本身没有完整的关闭原因。记录本次交回是否仍在进行。若已收到系统恢复请求，或 App 已通过主动收回发起交接，而布局尚未就位，等待本次恢复结果再结算播放意图，避免先收到停止回调就误暂停。恢复成功时保留小窗最后的播放意图；直接关闭且无交回请求，或系统停止且恢复已失败时，默认暂停并保留进度。 |
| App 内主动收回 | 小窗未开启且无交接时，`stopPictureInPicture()` 立即成功。小窗活动时，先在来源场景确认可见宿主，再发起系统停止。发出前无可用宿主，立即抛 `.hostUnavailable`，系统停止调用次数为零，小窗继续。发出后宿主失效，按下表回退或结束；同向等待者共享本次结果。 |
| 转场冲突或离开页面 | 并发请求按第 2.2 节的画中画交接表处理。没有转场冲突且系统条件不满足时返回 `.pictureInPictureUnavailable`。页面消失只解除页面引用，流程继续持有播放层及 AVKit 对象。显式结束观看统一调用下述 `finishViewing()`。 |

#### 系统恢复回报和业务收回命令的完成条件

每次已受理的收回分别记录「收到系统 didStop」和「App 恢复结果」（待定、成功或失败）。只有系统实际提供了恢复 completion 时，适配器才答复它。业务恢复委托返回 `true` 仅表示宿主准备完成，仍需播放器落位。以下两种先后顺序均用于验证协调器，真机另记系统实际顺序。

| 本次事件 | 当下应完成的动作 | 仍需等待的动作 |
|---|---|---|
| 全屏或页面内画面先就位，系统尚未通知停止 | 当前系统恢复 completion 立即收到一次 `true`；若其稍后才到达，则以已确定的结果答复一次。 | 保持 `.stopping`；收到 `didStop` 后转发一次停止委托，再让每个主动收回等待者返回成功。 |
| 已知需要交回 UI，系统先通知停止 | 立即转发一次 `didStop`，保留播放意图和 `.stopping`；此时显式进出全屏仍返回 `.transitionInProgress`。 | 当前画面落位后答复系统恢复 completion，再让等待者成功。无需再等一次停止回调。 |
| 系统停止已发出，原宿主在落位前消失 | 在同一来源场景复查一次。已有可见页面内容器就回退并按成功处理；两处均不可用时，向待答复的系统恢复 completion 回报一次 `false`。 | UI 失败和 `didStop` 两项均已确定时，暂停并保留进度，所有主动收回等待者各抛一次 `.hostUnavailable`。直接关闭且没有交回请求时沿用直接关闭规则。 |

两项均已确定后释放展示通道，按最新业务开关、硬件和系统可用性发布空闲状态。每次结算只取走本次交接的等待者；委托中立即重试所建立的新请求独立结算。明确结束观看取代交接时，按下面的取消规则收尾。

**结束观看。** 场景级观看流程持有会话和控制器直到 `await player.finishViewing()` 返回。协调器受理后先保存结束前的播放快照并暂停，撤销待处理的切集、连播、展示及恢复请求。尚待答复或结束期间新到达的系统界面恢复请求均各答复一次失败；被结束操作取代的展示等待以 `CancellationError` 收尾。整个过程无需宿主，也不会打开详情页。若小窗在启动中，启动失败即可清理，成功则立即请求关闭；小窗活动时请求关闭一次，已在停止时加入现有停止操作。若系统已停止或小窗从未启动，直接清理。完成后解除绑定、停止会话、释放播放层与小窗资源，并返回保存的快照供业务写入观看记录。并发或重复结束共享同一次清理与快照。此接口结束本次观看流程。`detach()` 单独使用仍只解除页面展示关系。

**宿主集成条件。** 采用系统画中画需要正确的媒体播放音频会话以及 Background Modes 中的音频与画中画能力。由 App 统一管理音频会话；播放器按运行时支持及可用性展示入口。系统自动进入、后台播放资格及恢复结果以设备实际行为为准。[Apple · Adopting Picture in Picture in a custom player](https://developer.apple.com/documentation/avkit/adopting-picture-in-picture-in-a-custom-player)

### 2.5 可选的 UIKit 控件与手势配置

`VideoPlayerViewController.controlsConfiguration` 初值为 `PlayerControlsConfiguration()`。配置作用于 App 内的控件层。系统小窗、播放层、字幕、首帧、方向策略及宿主转场仍由各自的所有者管理。以下接口用于组装视图，业务通过已有会话和控制器命令执行播放、定位、切向和画中画。

```swift
public enum PlayerControlsPlacement: Sendable {
    case inline, fullscreen
}

public enum PlayerControlPart: Sendable {
    case playbackButton, timeline, fullscreenButton, moreButton, pictureInPictureButton
}

public enum PlayerControlsSlot: Sendable {
    case overlay
    case part(PlayerControlPart)
}

@MainActor
public protocol PlayerControlFactory: AnyObject {
    func makeDefaultView(for part: PlayerControlPart) -> UIView
    func bind(_ button: UIButton, to action: PlayerControlAction)
}

public enum PlayerControlAction: Sendable {
    case showMore, userBack
}

@MainActor
public protocol PlayerControlsUpdating: AnyObject {
    func updateControls(using player: VideoPlayerViewController)
}

// 整组替换返回的 UIView 可实现此协议，要求铺满可用安全区。
@MainActor
public protocol PlayerFullHeightOverlay: AnyObject {
    var interactiveViews: [UIView] { get }
    var subtitleAvoidanceViews: [UIView] { get }
}

@MainActor
public struct PlayerControlsConfiguration {
    public var allowsDoubleTapSeek = true
    public var allowsLongPressSpeed = true
    public var makeView: ((PlayerControlsSlot, PlayerControlsPlacement, any PlayerControlFactory) -> UIView?)?
    public init() {}
}
```

- **构建顺序。** 先请求当前展示位置的 `.overlay`。返回 `nil` 就使用默认布局，逐项请求 `.part`；某项也返回 `nil` 就使用该项默认控件。返回整组视图时由该视图负责排布。`makeDefaultView(for:)` 直接构建已绑定命令和状态的默认控件，供局部或整组复用，不再调用业务闭包。全屏按钮按位置执行进入或退出；「更多」复用已有面板、选集和方向可用性判断。
- **自绘操作。** 工厂的 `bind(_:to:)` 把自绘按钮绑定到默认按钮使用的协调器命令，同时记录焦点来源。重复绑定同一按钮会替换旧绑定，视图卸载后解绑。`.showMore` 将与默认「更多」相同的菜单装到传入的 `UIButton.menu`，并设置 `showsMenuAsPrimaryAction = true`。解绑时还原业务原有菜单及主操作设置；选集、倍速、方向等条目遵守原策略。从「更多」选择「选集」时用选集面板接替菜单，关闭选集后焦点回到原「更多」按钮。`.userBack` 每次只处理一层：有面板先关闭最上层，全部关闭后再次返回才退出全屏。通过内置按钮、业务按钮、键盘 Esc 触发时结果一致。关闭面板恢复到其触发控件，退出后恢复到页面内全屏入口。业务要一次收起面板并退出时仍调用 `exitFullscreen()`。转场和 PiP 互斥沿用第 2.2 节。
- **原地更新。** 创建并挂载控件后，以及展示模式、有效方向策略、目标方向或 PiP 能力变化时，宿主在主 actor 对实现 `PlayerControlsUpdating` 的自定义槽位根视图调用 `updateControls(using:)`。整组替换由根视图更新自己的子控件。更新已有按钮的可用性、标题或选中态；能力变化不重新调用 `makeView`。默认组件自行更新。时间轴订阅已有进度流，拖动期间显示手指预览值，松手仅提交一次定位，取消拖动丢弃预览。旧进度回调不能将滑块拉回。
- **结构替换与焦点。** 配置变化时，宿主保留最后一次待应用的配置，待展示转场完成或取消、且当前控件触摸跟踪结束后再替换。手势取消时先恢复原展示位置。旧订阅撤销，新视图先读取当前值，再按同一语义操作恢复辅助焦点。自绘操作用绑定角色或在该布局内唯一、跨配置稳定的 `accessibilityIdentifier` 匹配；原操作消失时，全屏优先聚焦可用的退出按钮。视图移除或明确结束观看会取消尚未提交的拖动。业务闭包对宿主使用弱引用。
- **布局与命中。** 默认将整组控件贴在可用安全区底部，按内容自适应高度。实现 `PlayerFullHeightOverlay` 的根视图由宿主铺满该安全区。业务返回当前可交互的子视图及需避让字幕的视图（如带衬底的工具栏）；每轮布局及显隐变化后，宿主将仍可见的避让视图边界转换为字幕层坐标，按各自矩形避让。控件宿主执行命中测试：只有 UIKit 命中已登记的交互视图或其后代时才交给该控件；其余位置透传给底层画面手势或页面内滚动。独立面板优先处理自身区域。字幕避让与触摸命中分别取值，全高透明根视图本身不占用这两片区域。

## 3. 全屏转场与布局

### 业务方向配置与默认值

构造控制器时可省略 `fullscreenOrientationPolicy`。省略或当前没有媒体项时，有效配置为 `.automatic`。业务若传入闭包，以当前内容和**来源 App 窗口**的 traits 求值，对无需限制的组合返回 `.automatic`。`effectiveFullscreenOrientationPolicy` 供宿主读取当前结果。普通 iPhone 专属规则由业务限定在相应观看流程；单凭 `compact / regular` 无法区分普通 iPhone、Duo 外屏和 iPad 窄分屏。

| 有效配置 | 进入或恢复到全屏 | 手动命令与界面 |
|---|---|---|
| `.automatic`（默认） | iPhone 新进入使用双 1.25 规则，iPad 沿窗口展开；恢复使用原展示来源和环境变化记录 | 允许横竖切换 |
| `.landscapeOnly` / `.portraitOnly` | 请求系统采用指定方向，拒绝后沿当前窗口全屏 | 隐藏切向入口；稳定全屏中请求被禁止的方向抛出 `.fullscreenOrientationUnsupported`，目标、画面和播放意图保持原值。请求已生效的允许方向立即成功。 |

Demo 的放映室和自定义转场播放器共用方向配置。普通 iPhone 与 Duo 外屏使用 `.landscapeOnly`，Duo 内屏与 iPad 使用 `.automatic`。判断依据是来源场景所在屏幕的 Size Class，大屏 iPhone 横持时的常规宽度、紧凑高度仍适用仅横屏。内屏全屏期间，Demo 宿主提前向 UIKit 声明外屏可用的两个横向。内屏继续随窗口旋转，合回外屏时系统可直接选择横屏；一旦窗口已经满足该限制，播放器沿用系统选定的横向。使用 `.portraitOnly` 的业务允许正竖屏；倒竖屏能否生效由 UIKit 根据设备和 App 支持的方向决定。

协调器在进入全屏、当前媒体项或窗口环境变化、恢复全屏提交前读取最新配置。先处理跨界或观察缺口对旧手动选择的失效，再在允许范围内提交方向。受限时方向来源记为业务配置；冲突的手动选择和进行中的切向作废，旧动画不能写回。恢复自动配置时，同一窗口延续当前方向并重新开放手动切向；已跨界或本次 PiP 记录不完整时与新窗口同向。来自页面内的小窗仍恢复页面内。以下手动保留和 PiP 方向表均描述自动配置，单方向配置决定请求方向，最终布局以系统实得窗口为准。

下图从竖排详情页的「全屏」按钮开始。策略在点击时读取已知信息，容器只执行本次已确定的目标。全屏内的手动切向复用同一个容器。

```mermaid
flowchart TD
    A["竖排详情页 · 用户点击全屏"] --> M["当前视频显示尺寸：presentationSize 或轨道元数据"]
    M --> V["videoOrientation：竖 / 横 / 方 / 未知"]
    V --> P["FullscreenPolicyManager"]
    W["窗口 Size Class、可用宽高"] --> P
    B["业务方向配置（默认 automatic）"] --> P
    P -->|"仅横向或仅竖向"| S["唯一允许的方向"]
    S --> C
    P -->|"自动：窄高窗口，横片满足双 1.25 条件"| L["请求场景横向"]
    P -->|"自动：其余情况"| G["沿窗口布局选 portrait 或 landscape"]
    L --> C["向来源 UIWindowScene 提交方向请求"]
    G --> C
    U["用户选择且当前配置允许的方向"] --> C
    C --> F["FullscreenContainerView 完成布局与动画"]
    I["当前场景的 currentInterfaceOrientation、安全区"] --> F
```

1. **取得视频显示尺寸。** 会话在加载当前媒体项时预取元数据，点击全屏时读取当时可用的结果。优先采用该项有效的 `presentationSize`；对文件轨道也可异步加载 `naturalSize` 和 `preferredTransform`，以自然显示矩形应用变换后的标准化包围框宽高分类。带镜像、负坐标或平移时同样取包围框；非方形像素按显示尺寸处理。已经校正的播放项尺寸直接使用，避免再旋转一次。流媒体尺寸为零或未就绪时标记未知，后到结果只更新当前项和画面比例。[Apple · AVAssetTrack](https://developer.apple.com/documentation/avfoundation/avassettrack) · [Apple · presentationSize](https://developer.apple.com/documentation/avfoundation/avplayeritem/presentationsize)
2. **确定目标。** 用户点击全屏后，协调器把实际显示宽高与目标窗口环境交给 `FullscreenPolicyManager`。仅在自动配置下从页面内明确进入全屏时执行下述比例判定；重复进入、切集和 PiP 恢复保持原展示上下文。在典型窄高手机上，9:16 竖屏短剧或 MV 取 Portrait；16:9 电影在水平 Size Class 为 `compact`、视频显示宽 ÷ 高 ≥ 1.25 且窗口可用高 ÷ 宽 ≥ 1.25 时取 Landscape。方形、近方形、尺寸未知及水平 regular 窗口默认沿窗口方向。已横向的窗口直接展开。沿窗口方向时按窗口可用宽高确定目标，恰为正方形时同向布局保持零额外转角，横／竖标签先取当前场景的有效界面方向，再取最近有效窗口方向，均未知时记为竖向。已经失效的手动目标不能参与回退。系统锁定不影响手动全屏。
3. **交接。** 在页面内播放容器中保留占位，在同一场景内迁移同一个播放视图。画面、字幕、触点和焦点坐标一起转向。暂停时持续显示当前帧，播放时保持音画推进。成功提交目标模式后才完成等待。转场中窗口变化按最终几何落位。普通动画仅淡出操作层，到位或取消交互退出时恢复控件，并向辅助功能系统发送以当前全屏按钮为目标的布局变化通知。VoiceOver 或切换控制运行时保留操作层。减弱动态效果时直接落位。
4. **返回。** 将画面移回最近指定的页面内容器，移除占位，交还焦点。保留退出当刻的剧集、时间、意图、常规倍速和字幕选择。进入、退出均不调用 `load` 或 `seek`。复用画面是设计手段，转场是否出现黑帧需要逐帧验证。

### 播放视图的首帧与实际画面区域

`VideoPlayerView` 借鉴系统播放器的首帧就绪和画面边界属性，直接从现有 `AVPlayerLayer` 取得显示信息。两项信息都供视图内部消费。会话继续发布七种播放状态，展示协调器继续独立处理全屏转场和 PiP 交回。[Apple · AVPlayerViewController](https://developer.apple.com/documentation/avkit/avplayerviewcontroller)

**首帧与封面。** 初次绑定或提交新的媒体项时，播放视图为该次加载显示封面或占位，读取并持续观察 `isReadyForDisplay`。在主线程核对加载请求、当前媒体项及所绑定的播放层，确认本项首帧已就绪后撤下封面。旧项的通知及封面异步加载结果一律丢弃。选集地址仍在解析时保留原项画面。对没有启用视频轨的媒体，保持占位并让播放控件照常响应。[Apple · AVPlayerLayer.isReadyForDisplay](https://developer.apple.com/documentation/avfoundation/avplayerlayer/isreadyfordisplay)

**播放失败与重试。** 会话进入 `.failed` 时，表面停止加载指示，保持可见的错误提示、重试入口和导航。点「重试」以当前内容和已记录的位置创建新的播放项。新项重新等待自己的首帧。

**控件可访问性。** 默认操作层监听切换控制状态。开启时取消自动收起并显示控件，关闭后重新评估计时条件。全屏容器优先挂到覆盖整窗的可见控制器视图，UIKit 可沿按钮的响应链找到菜单的呈现者。如果上层控制器只占窗口的一部分（例如非全屏 sheet），播放器继续在窗口层覆盖全窗，并使用播放器内面板。宿主支持系统呈现时，默认倍速、更多和工厂绑定的更多按钮均使用 `UIButton.menu`，点按即展开。每次展开时读取当前常规倍率、允许的观看方向及选集能力；选中的系统菜单项使用 `UIAction.State.on`。打开菜单期间暂停自动收起。UIKit 菜单与播放表面均沿当前窗口方向排列。选集使用可滚动面板，保留异步解析和重试。

同一媒体项在页面内、全屏之间迁移或转场取消时，复用现有播放层和已显示帧。暂停、缓冲和宿主布局变化不重置封面。首帧回调只更新显示层，不触发播放命令，也不作为转场成功或退出的前提。

**业务自绘字幕。** 业务在提示开始时设置 `player.subtitleText`，提示结束时设为 `nil`。文本支持换行，绑定到当前 `AVPlayerItem`；同片全屏往返保留，更换媒体项即清除。同一播放表面以有效 `videoRect` 和安全区域为界，避开可见控件、全高控件声明的 `subtitleAvoidanceViews`、面板和拖动预览。空间紧张时可先收起预览图。系统画中画只接收媒体本身的字幕轨，业务文本留在 App 内。

**画面与控件的布局基准。** 布局完成后读取 `AVPlayerLayer.videoRect`，将它从播放层坐标转换到播放表面的内容坐标。默认等比完整显示；画面标记使用该矩形的原点和实际宽高定位。媒体显示比例、播放层边界或显示矩形变化时更新位置。矩形为空或无效时暂时隐藏依赖它的标记，待取得有效区域再显示。退出按钮、时间轴和选集面板按同一内层中的容器安全区布局并命中；字幕继续避让控制条。方向策略仍按视频显示比例和目标窗口求值。[Apple · AVPlayerLayer.videoRect](https://developer.apple.com/documentation/avfoundation/avplayerlayer/videorect)

### 全屏场景方向与宿主接入

`VideoPlayerViewController` 在来源窗口内迁移同一个播放表面。全屏时表面按宿主实际 bounds 和安全区布局。iOS 16 及以上向对应的 `UIWindowScene` 调用 `requestGeometryUpdate`，iOS 15 通过 UIKit 重新评估受支持方向。全屏动画结束即完成 `enterFullscreen()`；系统几何可能稍后改变。布局确认新方向后才更新菜单选中状态。退出时恢复宿主的方向策略，并请求恢复原界面方向。

内嵌宿主可将播放器指定为方向来源，并声明页面内的常态方向。窗口根控制器和全屏模态入口采用[组合容器中的屏幕方向](../README.md#组合容器中的屏幕方向)所示的 UIKit 查询入口。App 配置需允许目标方向。

```swift
extension VideoDetailController: InterfaceOrientationPolicyContainer, InterfaceOrientationPolicyProviding {
    var childForInterfaceOrientationPolicy: UIViewController? { player }
    var interfaceOrientationPolicy: UIInterfaceOrientationMask? { .portrait }
}
```

### 全屏内手动切换方向

`setFullscreenOrientation(_:)` 在窗口已经处于请求方向、或新几何实际到达后成功。UIKit 拒绝或等待超时时返回 `.fullscreenOrientationUnsupported`，留在当前方向全屏。相同方向的并发命令共享结果，反向请求和退出可取消等待。页面内返回 `.notFullscreen`，解除绑定返回 `.hostUnavailable`，进出全屏或画中画交接冲突返回 `.transitionInProgress`。等待过程中视频、字幕、菜单持续沿实际窗口方向绘制。

| 收到的事件 | 协调器的处理 |
|---|---|
| 同一窗口切集、元数据晚到，或水平 Size Class 保持原值的尺寸调整 | 保留手动目标。媒体比例、窗口宽高、垂直 Size Class、安全区或同一内屏的折叠区域变化只触发布局更新。 |
| Duo 内外屏切换，或分屏导致水平 Size Class 跨越 `compact ↔ regular` | 先清除手动选择，再以最新窗口几何设置同向的 `targetFullscreenOrientation`。这次布局跳过首次进入全屏的双 1.25 规则。即使同时收到换集或调尺寸回调，也按此结果落位。 |
| 画中画返回，或退出全屏 | 恢复原全屏或在来源场景重建全屏时，沿用相同的保留／清除规则；画中画期间发生过上述换屏或分屏跨界，旧目标即失效。退出全屏完成后清除本次选择；下次进入按自动规则判断。 |

#### Duo 在画中画期间展开又合回

以外屏竖排窗口、用户手动选横向为例。展开到内屏时旧选择即失效。随后合回外屏，即使尺寸与进入小窗时完全相同，点「返回 App」也应恢复为与外屏同向的全屏。下面的记录由来源场景的观看流程持有，详情页重建时继续沿用，只服务本次 PiP 交接。

**怎样记录。** 协调器在受理启动请求、发起系统小窗之前保存交接编号、来源场景标识、原展示模式，以及当前有效配置、全屏目标和目标来源（业务指定、手动、自动、跟随窗口）。单方向配置的目标即便恰与用户此前选择相同，也记为业务指定。方向管理器给出来源窗口的首个样本，并在场景几何、窗口水平 Size Class、生命周期或观察绑定变化时更新。样本带有同一交接内的递增序号、水平类别和有效窗口宽高。记录延续到恢复布局提交，覆盖小窗启动和停止过程。终止交接后丢弃专属记录，下一次启动重新取基线。

在支持的系统上，由 `windowScene(_:didUpdateEffectiveGeometry:)` 触发重新采样，同时观察来源窗口的水平 Size Class。几何通知也会因调整窗口而触发。若真机已验证该配置下内外屏迁移会更换来源 `windowScene.screen` 对象，可在同一次连续绑定中比较前后对象作为迁移证据；重连后的对象身份不可直接比较。同类别、同对象能否覆盖真实往返，需要真机对照，验证前按证据不足处理。[Apple · 场景几何变化回调](https://developer.apple.com/documentation/uikit/uiwindowscenedelegate/windowscene%28_%3Adidupdateeffectivegeometry%3A%29)

| 收到的证据 | 如何更新本次记录 |
|---|---|
| 来源场景有可靠的显示迁移证据，或来源窗口的有效水平类别发生规定的跨界 | 标记「已跨界」并保留首次证据及序号。外屏 `compact → regular → compact` 在第一次跨界时已足以使旧方向失效。可记录第二次变化，但合回和重复通知都不能清除该标记。分屏产生相同序列时记为水平跨界，单凭类别不给物理屏命名。 |
| 同一显示环境内调尺寸、改变垂直类别、半折或改变安全区 | 更新布局样本，保留手动目标。自动方向继续按普通调尺寸规则处理，窗口变宽时按实得尺寸重新布局。内外屏也可能呈现同一水平类别；若缺少可区分换屏与普通调整的可靠信号，记录可观察性的局限。 |
| 来源窗口的观察断开、样本无效，或来源场景进入后台且无法保证收到完整的环境变化 | 标记「记录不完整」，保留此前已确认的跨界。重新绑定时立即采样；只有覆盖缺口的可靠场景记录才能补全历史。起止几何相同、没有收到回调、小窗仍在播放，都不足以证明期间始终同屏。 |

读取来源 App 窗口的 traits 和几何，忽略系统小窗、页面内播放视图和其他场景的尺寸通知。类别未知时保留上一个有效样本。Apple 将 Size Class、场景几何和折叠保留区用于布局适配；本设计不假定系统提供可回放的开合事件或稳定的物理内外屏编号。若某个系统版本只能取得窗口快照，无法辨别同类别换屏的区间应归为「记录不完整」。[Apple · Preparing your app for iPhone Duo](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo)

**返回时按以下顺序提交。**

1. 核对交接编号与来源场景。按第 2.4 节找到或重建可见宿主。若来源为页面内，或只能回退到页面内，提交 `.inline` 并清空全屏目标。两处宿主均不可用时报告恢复失败。
2. 能恢复全屏时，等来源窗口取得有效几何，将当前样本与上一个有效样本比较，并用当前媒体和窗口再次计算业务配置。仍受限时采用唯一允许的方向。原来源为业务指定、现已解除限制时，同窗且记录完整就延续原横／竖目标并记为自动；已跨界或记录不完整则跟随窗口。其余自动配置按下表决定方向。提交布局前若来了更新，使用最新记录。全程沿用同一播放会话及小窗最后的播放意图。
3. 画面和控件按最终方向就位后，只完成一次系统恢复请求。过期交接的回调不能改写方向。恢复同向后，用户再次手动选择即可建立新目标。

若宿主已报可见，但在等待有效几何或提交布局前又被移除、换窗或断开，协调器立即取消对旧宿主的等待。在来源场景重新核对当前绑定，可见且可交互的页面内容器可承接时提交 `.inline`，否则完成本次恢复并报告失败。此分支只复查一次，旧宿主随后送到的几何或布局回调按交接编号和宿主身份丢弃。

| 本次交接的最终证据（从上到下判定） | 恢复全屏的结果 |
|---|---|
| 任一时刻已确认换屏或水平跨界，包括返回时才发现前后样本跨界 | 清除旧选择，与当前窗口同向，记录原因为「已跨界」。其余时段存在缺口也不改变该结论。 |
| 没有已确认的跨界，但仍有无法补全的观察区间 | 首版按与当前窗口同向恢复，清除旧选择，原因为「记录不完整」。实际从未换屏的用户也可能需要重新选向；这一取舍只影响全屏方向。 |
| 观察连续、能区分所需环境变化，且全程无跨界 | 保留手动语义方向，按最终窗口重算布局。自动来源沿用期间调尺寸后的结果。三条路径都不重新执行进入全屏的双 1.25 判定。 |

### iPhone Duo 的 Device poses

Apple 描述了像书一样半折、放在桌面、以边缘支起等姿态，并建议用 Size Class 适配可用空间。外屏的紧凑宽度和完整内屏的常规宽度是布局起点；折叠区、相机和不对称的系统栏还会改变控件能放置的位置。[Apple HIG · Device poses](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo#Device-poses) · [Apple HIG · Reserved regions](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo#Reserved-regions)

公开 API 中不需要姿态枚举、折叠角度或设备型号。内部布局负责识别**可用区域是否改变**；即使 Size Class 维持原值，安全区或保留区域变化也会触发布局更新。当前展示模式、播放意图、已打开的面板和选中集数都随会话和展示控制器延续。

| 环境变化 | 播放器响应 |
|---|---|
| 外屏横向全屏后展开到完整内屏 | 继续全屏，按新窗口实得尺寸布局字幕与菜单。内屏合回外屏时保持展示模式并先与新窗口同向，下次点击全屏再判断转向。 |
| 像书一样半折，或放在桌面形成上下分区 | 系统提供折叠保留区时，把整条进度条、字幕和关键按钮各自放在完整可用区域。若上下分区适合分开容纳画面和控制条，则视频与字幕在上、控件在下；其余情况只移动受遮挡的元素。 |
| 以边缘支起、相机激活、进入分屏或拖动窗口 | 使用实际窗口、各侧安全区与可用的保留区域重排。自动模式始终跟随实得窗口。导航跟随系统栏，退出与选集始终可达。 |
| 普通 iPhone、iPad 或未提供折叠保留区的环境 | 共用相同布局规则。按 Size Class、可用宽高和安全区布局。保持竖排的手机详情页仅响应手动全屏；iPad 常规宽度按窗口原方向放大。 |

## 4. Swift 使用示例

### 页面内播放、续播与订阅

`prepare` 由详情页在播放容器已加入自身视图树后调用一次。例中从 01:30 的暂停帧打开。播放器默认控件即可进入全屏，宿主也可以在自己的按钮事件中调用异步入口。

```swift
@MainActor
final class VideoDetailViewController: UIViewController {
    private let playback = VideoPlayerSession()
    private lazy var player = VideoPlayerViewController(session: playback)
    private var stateTask: Task<Void, Never>?
    private var episodeSource: (any VideoEpisodeSource)?

    func prepare(in container: UIView, item: VideoItem,
                 episodes: (any VideoEpisodeSource)? = nil,
                 autoplayNextEpisode: Bool = false) {
        episodeSource = episodes
        player.episodeSource = episodes
        player.automaticallyPlaysNextEpisode = autoplayNextEpisode
        player.setInlineContainer(container, in: self)
        let states = playback.states()
        stateTask = Task { [weak self] in
            for await state in states {
                self?.navigationItem.prompt = state.item?.id
            }
        }
        let resumeTime = CMTime(seconds: 90, preferredTimescale: 600)
        playback.load(item, startAt: resumeTime, autoplay: false)
    }

    func showFullscreen() async throws {
        try await player.enterFullscreen()
    }

    // 全屏「更多」面板的方向选项调用此方法。
    func selectFullscreenOrientation(_ orientation: PlayerFullscreenOrientation) async throws {
        try await player.setFullscreenOrientation(orientation)
    }

    func reviewFromOneMinuteTen() async throws {
        playback.pause()
        playback.seek(to: CMTime(seconds: 70, preferredTimescale: 600))
        try await player.exitFullscreen()
    }

    // 由业务在真正关闭观看流程时调用。返回值可存为观看记录。
    func finishViewing() async -> VideoPlaybackSnapshot {
        stateTask?.cancel()
        let lastState = await player.finishViewing()
        episodeSource = nil
        return lastState
    }
}
```

`showFullscreen` 和 `reviewFromOneMinuteTen` 将展示错误交给调用方处理。后一例中定位可异步结束，退出动作不会撤销同一媒体项的定位。常规的 `viewDidDisappear` 也可能由全屏覆盖引起，只有真正关闭观看流程才调用 `finishViewing`。

### 替换课程详情时间轴，重排全屏控件

页面内只替换时间轴颜色。全屏用自绘的「返回」与「更多」按钮复用默认命令，底部保留播放、画中画和时间轴。全高视图把顶部按钮和底部条分别提供给宿主，中间透明区域可单击唤回控件。

```swift
@MainActor
private final class CourseOverlay: UIView, PlayerFullHeightOverlay {
    let back = UIButton(type: .system)
    let more = UIButton(type: .system)
    let bottom = UIStackView()

    private var bottomControls: [UIView] = []
    var interactiveViews: [UIView] { [back, more] + bottomControls }
    var subtitleAvoidanceViews: [UIView] { [back, more, bottom] }

    init(factory: any PlayerControlFactory) {
        super.init(frame: .zero)
        back.setTitle("返回", for: .normal)
        back.accessibilityLabel = "返回"
        more.setTitle("更多", for: .normal)
        factory.bind(back, to: .userBack)
        factory.bind(more, to: .showMore)

        let row = UIStackView(arrangedSubviews: [
            factory.makeDefaultView(for: .playbackButton),
            factory.makeDefaultView(for: .pictureInPictureButton)
        ])
        row.distribution = .fillEqually
        bottom.axis = .vertical
        bottom.addArrangedSubview(row)
        let timeline = factory.makeDefaultView(for: .timeline)
        bottom.addArrangedSubview(timeline)
        bottomControls = row.arrangedSubviews + [timeline]
        for view in [back, more, bottom] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: leadingAnchor),
            back.topAnchor.constraint(equalTo: topAnchor),
            more.trailingAnchor.constraint(equalTo: trailingAnchor),
            more.topAnchor.constraint(equalTo: topAnchor),
            bottom.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottom.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        for button in [back, more] {
            button.titleLabel?.font = .preferredFont(forTextStyle: .body)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
    }

    required init?(coder: NSCoder) { nil }
}

@MainActor
func configureCourseControls(_ player: VideoPlayerViewController) {
    var configuration = PlayerControlsConfiguration()
    configuration.allowsLongPressSpeed = false
    configuration.makeView = { slot, placement, factory in
        switch (slot, placement) {
        case (.part(.timeline), .inline):
            let timeline = factory.makeDefaultView(for: .timeline)
            timeline.tintColor = .systemOrange
            return timeline
        case (.overlay, .fullscreen):
            return CourseOverlay(factory: factory)
        default:
            return nil
        }
    }
    player.controlsConfiguration = configuration
}
```

### 仅为指定内容限制全屏方向

默认接入沿用上例的 `VideoPlayerViewController(session: playback)`。下例由业务传入该观看流程受限的电影 ID，在普通 iPhone 的紧凑宽度窗口启用仅横向。其他观看流程传空集合或直接使用默认初始化方法。

```swift
@MainActor
func makeMoviePlayer(session: VideoPlayerSession,
                     landscapeOnlyMovieIDs: Set<String>) -> VideoPlayerViewController {
    VideoPlayerViewController(session: session, fullscreenOrientationPolicy: { item, windowTraits in
        guard landscapeOnlyMovieIDs.contains(item.id),
              windowTraits.horizontalSizeClass == .compact else { return .automatic }
        return .landscapeOnly
    })
}
```

### 用状态快照更新播放控件

在 `states()` 的订阅中，把每份快照交给同一个渲染方法。示例中的指示器专门表示媒体缓冲。准备期间的主按钮跟随最新意图，播完后提供重播，失败时提供重试。

```swift
@MainActor
func renderPlaybackControls(_ snapshot: VideoPlaybackSnapshot,
                            button: UIButton, bufferingIndicator: UIActivityIndicatorView) {
    bufferingIndicator.hidesWhenStopped = true
    if snapshot.isBuffering {
        bufferingIndicator.startAnimating()
    } else {
        bufferingIndicator.stopAnimating()
    }

    let title: String?
    switch snapshot.playbackState {
    case .idle:       title = nil
    case .preparing:  title = snapshot.intent == .play ? "暂停" : "播放"
    case .playing, .buffering: title = "暂停"
    case .paused:     title = "播放"
    case .ended:      title = "重播"
    case .failed:     title = "重试"
    }
    button.setTitle(title, for: .normal)
    button.isEnabled = title != nil
}
```

### 自定义画中画入口

使用播放器自带按钮时无需额外接线。若详情页有自己的工具栏，下面两个方法可分别用于按钮状态订阅和点击处理。订阅任务随工具栏移除而取消；点击方法抛出的错误可用于恢复按钮和显示失败提示。

```swift
@MainActor
func observePictureInPictureButton(_ button: UIButton,
                                   player: VideoPlayerViewController) -> Task<Void, Never> {
    let states = player.pictureInPictureStates()
    return Task { [weak button] in
        for await state in states {
            button?.isHidden = state == .unsupported || state == .disabled
            button?.isEnabled = state == .ready
            button?.accessibilityLabel = "进入画中画"
        }
    }
}

@MainActor
func didTapPictureInPicture(player: VideoPlayerViewController) async throws {
    try await player.startPictureInPicture()
}
```

**恢复来源页面。** 允许小窗跨页面播放时，由场景观看流程强持有会话、控制器以及下面的委托。业务导航负责在指定场景找到或打开详情页，等待呈现或返回转场完成。仍被模态页覆盖时等待本次导航结果；转场取消、目标失效或已无法呈现时返回 `nil`。示例中的 `isPlaybackHostVisible` 由了解导航栈、分栏和业务遮盖层的宿主实现：只在目标详情实际展示、播放容器可见且能接收操作时返回 `true`。恢复任务结束等待后会在主 actor 上再次核对这些条件，才绑定页面。

```swift
@MainActor
final class VideoPiPHost: VideoPlayerPictureInPictureDelegate {
    typealias Host = (container: UIView, controller: UIViewController)
    let showDetail: @MainActor (UIWindowScene) async -> Host?

    let isPlaybackHostVisible: @MainActor (Host) -> Bool

    init(showDetail: @escaping @MainActor (UIWindowScene) async -> Host?,
         isPlaybackHostVisible: @escaping @MainActor (Host) -> Bool) {
        self.showDetail = showDetail
        self.isPlaybackHostVisible = isPlaybackHostVisible
    }

    func videoPlayer(_ player: VideoPlayerViewController,
                     restoreHostForPictureInPictureStopIn scene: UIWindowScene) async -> Bool {
        guard !Task.isCancelled, let host = await showDetail(scene),
              !Task.isCancelled,
              host.container.window?.windowScene === scene,
              host.container.isDescendant(of: host.controller.view),
              isPlaybackHostVisible(host) else { return false }
        player.setInlineContainer(host.container, in: host.controller)
        return true
    }
}
```

场景观看流程把所持有的实例赋给 `player.pictureInPictureDelegate`，跨越详情页销毁继续持有它。播放器在交接失效时取消当前恢复任务，导航操作也应响应取消；明确结束观看时，流程等待 `player.finishViewing()` 完成后再释放对象。

### 接入业务选集

下面的适配器把剧集目录交给面板，把解析留给传入的业务闭包。详情页和全屏可以共用这份业务目录；只有播放器提交新的 `VideoItem` 后才更新“正在播放”的标记。

```swift
@MainActor
final class EpisodeCatalog: VideoEpisodeSource {
    let entries: [VideoEpisode]
    let resolveURL: @MainActor (String) async throws -> URL

    init(entries: [VideoEpisode],
         resolveURL: @escaping @MainActor (String) async throws -> URL) {
        self.entries = entries
        self.resolveURL = resolveURL
    }

    func episodes() -> [VideoEpisode] { entries }

    func resolve(_ episode: VideoEpisode) async throws -> VideoItem {
        let url = try await resolveURL(episode.id)
        return VideoItem(id: episode.id, url: url)
    }
}
```

### 只订阅时间轴

```swift
@MainActor
func observeTimeline(of session: VideoPlayerSession,
                     render: @escaping @MainActor (VideoProgress) -> Void)
    -> Task<Void, Never> {
    let updates = session.progressUpdates()
    return Task {
        for await progress in updates {
            render(progress)
        }
    }
}
```

时间轴持有返回的任务，移除时调用 `cancel()`。业务标题等低频 UI 使用 `states()`；若只需按一次按钮保存记录，直接读取 `state` 即可。

## 5. 原型验证

| 场景 | 通过条件 |
|---|---|
| 01:30 暂停，进入全屏并定位到 01:10 后返回 | 同一媒体项，定位完成后停在 01:10。音频不重启；播放中的同类往返逐帧检查黑帧和闪屏。 |
| 两次加载同一 ID，或先选第 6 集再选第 7 集 | 迟到的解析、失败、尺寸和定位回调无法覆盖最终选择；新地址解析失败时原片仍可播放。 |
| 自动播放的视频在准备期间点暂停；另一次在缓冲期间点暂停 | 前者保留准备阶段直到就绪，后者立即进入暂停；两者收到后续就绪回调时都保持暂停。 |
| 起播等待数据，或播放中拖到未缓存片段 | 媒体已就绪且意图为播放时进入 `.buffering`，实际播放后进入 `.playing`。分别读取七种状态的快照，只有 `.buffering` 的 `isBuffering` 为 `true`。 |
| 单条视频播完后先回拖，再从片尾点重播 | 回拖到片中后停在目标帧；在片尾点重播从零开始。页面内和全屏使用同一套行为。 |
| 缓冲中暂停、长按临时加速后退出 | 缓冲完成仍暂停；从常规 1.5 倍长按后松手或退出，恢复 1.5 倍。 |
| 分别连点两次「全屏」和两次「退出」 | 每对调用共享一次转场，各自成功一次。最终只有一块页面内播放视图，重复退出不会关闭详情页。 |
| 首次落位前依次进 A、退 B、进 C，延迟 A 的动画回调 | 最终为 `.fullscreen`。A、B 各取消一次，C 成功一次。旧回调不能清除当前全屏朝向或抢走焦点。 |
| 取消两个同向等待任务中的一个；另测进入动画取消、退出手势取消 | 前者剩余任务成功；后两种分别回到 `.inline` 和 `.fullscreen`。检查实际父容器、占位、朝向、焦点，以及退出后仍为同一暂停帧。 |
| 转场中解除绑定或宿主被移除，再送达旧动画回调 | 模式和朝向均为 `nil`，前者调用取消、后者报宿主失效。旧回调不能重建界面或再次完成调用。 |
| 先进全屏再点画中画；反过来先点画中画再进全屏 | 两种顺序都只执行先受理的动作，冲突调用返回 `.transitionInProgress`。落位后需要新的用户请求才启动另一个动作。 |
| 画中画启动失败后点全屏；另测小窗恢复期间原全屏宿主消失 | 前者可继续使用来源播放器；后者按 F7 先尝试在来源场景重建并恢复全屏，再尝试页面内，两处都不可用时只报告一次失败。 |
| 可选配置：省略闭包、仅横向、仅竖向分别进入全屏 | 默认按双 1.25 选向且可切向。另两组均命中唯一方向，禁止的命令只返回 `.fullscreenOrientationUnsupported`，无动画或状态变化。 |
| 配置随切集或窗口变化，PiP 返回时来源宿主重建 | 使用最新媒体项和来源窗口重新求值；单方向优先，恢复自动后按同窗延续或跨界同向处理。页面内恢复的全屏目标为 nil。 |
| 锁竖屏，16:9 进入横向全屏，再手动选择竖向 | 三值从横／横／横变为横／竖／竖；不换媒体项，暂停帧、进度及播放状态持续。退出再进按自动规则。 |
| 同一窗口切集：手动 `.landscape`，由一集竖片切到另一集竖片 | 新项的 `videoOrientation` 从 `.unknown` 更新为 `.portrait`，整个过程的 `targetFullscreenOrientation` 保持 `.landscape`。 |
| 调尺寸，水平 Size Class 不变：手动 `.portrait`，将窗口从窄高拖至宽矮 | 控件与勾选项按实得窗口方向更新。仅垂直 Size Class 改变时同样保留。 |
| 分屏导致水平 Size Class 改变：分别覆盖 `compact → regular` 与 `regular → compact` | 每轮先设置与新窗口不同的手动方向。跨界后目标与新窗口同向；返回旧尺寸或收到旧动画完成回调都不能恢复旧选择。 |
| Duo 外屏 → 内屏、内屏 → 外屏，切换前各设一次手动目标 | 两次均按新窗口同向落位，展示仍为全屏且不改变播放意图。仅在同一内屏半折时保留目标。 |
| 编码 1920 × 1080 且带 90° 转向；另测尺寸为零、刚换集收到旧轨道结果 | 前者按 9:16；未知时直接展开。晚到结果不能改变已选目标，也不能污染下一集。 |
| 手动切向期间点退出、点画中画；Duo 切换显示环境 | 退出优先，小窗冲突有明确结果；新环境与窗口同向，再手动切换可用。 |
| 开启系统竖排锁定，依次播放 5:4、1:1 和带旋转标记的竖片 | 手动全屏可用，边界值与视频显示方向正确。普通转动设备不改变播放模式。 |
| iPad 分屏；Duo 内外屏、书本半折、桌面摆放、边缘支起 | 窗口或保留区域变化时调整布局，播放模式、进度和选集状态延续；字幕与滑块可读、可操作。折叠发生在转场中也能回到当前指定的页面内播放容器。 |
| 从页面内与全屏分别手动进入画中画，小窗内暂停，再点返回 App | 恢复原场景和原展示位置，保留暂停帧、进度与常规倍速；全程只有一路声音。 |
| 画中画期间关闭详情页、调整分屏或折叠 Duo | 小窗继续播放。业务可恢复宿主时回到最新布局；宿主无法恢复时向系统完成一次失败回调。直接关闭小窗遵守暂停策略。 |
| 设备不支持、小窗暂不可用、启动失败或启动时连续点击 | 入口分别隐藏或禁用；失败回到原位置；重复点击只产生一个系统小窗，系统回调与调用结果一致。 |

### 跨场景的状态与回调检查

F1–F20 的操作步骤见[需求文档的跨场景验收](VideoPlayerFullscreenRequirements.md#跨场景验收)。原型执行同一组步骤，同时记录来源场景、展示模式、目标方向和播放意图。F7、F13、F20 按交接编号另记系统启动／停止调用次数、业务委托名称与次数、每个系统恢复 completion 的值和次数、每个业务等待者的返回值或错误。标明真机自然回调或适配器注入事件。

| 用例 | 架构侧通过条件 |
|---|---|
| F1 | 每次从 inline 成功发起进入时运行一次自动策略；全屏内换集或重复进入均不再次运行。 |
| F2 | 显式选择当前自动方向后，来源更新为手动，即使无需动画。普通尺寸刷新按系统确认的窗口几何布局。让相同的尺寸序列发生在 PiP 期间，恢复全屏应得到相同结果。 |
| F3 | 切向中启动 PiP 返回 `.transitionInProgress`；退出或换屏使未完成的旧切向调用以 `CancellationError` 结束。晚到回调不能写回方向。 |
| F4 | 来源为 inline 时恢复为 `.inline`，`targetFullscreenOrientation == nil`；读回同一会话在小窗中的暂停位置。 |
| F5 | 即使恢复时与进入 PiP 时的屏幕和尺寸相同，换屏往返仍使旧目标失效；观察连续且只在同一内屏半折时保留手动目标。无法补全观察缺口时按窗口同向恢复。见[真机用例 F5a–F5e](VideoPlayerFullscreenRequirements.md#duo-画中画换屏真机验收)。 |
| F6 | 分屏水平跨界往返后仍保持失效；水平类别不变的尺寸刷新继续保留手动目标。宿主重建也遵循相同判断。 |
| F7 | 验证全屏、页面内、失败及直接关闭。成功交回另测两种顺序：先落位，系统恢复 completion 先成功；先 didStop，业务停止委托先到、状态仍为 `.stopping`。中途进入全屏被拒绝。两轮均在两项齐备后才完成所有主动收回等待者，每项各一次。 |
| F8 | 换屏后退出手势取消时提交全屏及新窗口同向；退出完成时提交 inline 并清空方向。两条路径均清理失效操作，保持同一会话。 |
| F9 | 分别覆盖 PiP 交接时方向来源为业务指定、返回时仍受限／同窗解除／跨界解除三条路径。断言最终有效配置、目标、方向来源及菜单。 |
| F10 | 宿主已销毁时，两次结束调用返回同一结束前快照；启动中、活动中、停止中均只清理一次，恢复闭包不会重新导航。 |
| F11 | 在竖排详情页请求系统横屏，检查真实窗口、时间轴和「更多」文字的方向；重复验证系统拒绝时的同向布局、选中状态和退出。 |
| F12 | 统计每次自然结束对应的解析和加载次数。关闭或末集为零，开启且有下一集各一次；手选优先，旧自动解析完成后不能提交。 |
| F13 | 发出停止前宿主缺失：零次系统停止，抛 `.hostUnavailable`，小窗保持活动。发出后移除宿主：回退成功或系统停止后暂停保进度、所有等待者各抛一次 `.hostUnavailable`。另测同窗口被遮盖及恢复中 `finishViewing()`：前者待真正可见才绑定，后者对待答系统请求只回报一次失败，收回等待者取消，旧导航和布局回调不能重绑。 |
| F14 | 同一暂停项往返或取消转场时沿用同一播放层与已就绪首帧。观察首帧迟到的切集序列，只有当前加载可以揭开封面；整个过程分别核对播放状态、意图和展示模式。 |
| F15 | 用测试叠加标记核对实际画面矩形与内容坐标转换；在两侧有黑边及调整尺寸后验证标记位置。矩形暂时无效时标记收起，控制条和退出仍可用。 |
| F16 | 默认和局部时间轴均从暂停位置定位至 01:10，再进出全屏。另在播放中定位，以退出时媒体时间为准。各只提交一次 seek。 |
| F17 | 使用全高自定义控件，关闭双击和长按。取消退出手势前连续写入两个配置，只安装最后一次。动作焦点回到同一操作；旧订阅清理。PiP 恢复和 Duo 换屏后仍只有一套控件。 |
| F18 | A 自然结束且 B 解析未提交时开始停止小窗。直接关闭后，迟到的成功和失败均不能提交；保留 A 的片尾和暂停意图。对照轮成功返回 App 且仍想播放，B 只加载一次。 |
| F19 | 自绘更多和返回复用默认面板栈。中间空白命中画面；字幕避开顶部按钮和底部条。拖动时改变 PiP 可用性不会重建时间轴，按钮原地更新，松手仅一次 seek。 |
| F20 | 禁用时直接调用：`.pictureInPictureUnavailable`，系统启动与失败委托均为零。在 `.ready` 连续调用两次，系统仅启动一次；注入系统失败，失败委托一次、两个等待者各收到同一底层错误，`didStart` 为零。重新按最新条件发布可用性，恢复就绪后再次启动可独立成功。另覆盖手动后台策略与小窗中禁用。 |

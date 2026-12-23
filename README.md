# QuickLayoutKit

QuickLayoutKit 是面向 UIKit 的 [QuickLayout](https://github.com/facebookincubator/QuickLayout)
支持库。它保留 UIKit 的视图、控制器和生命周期模型，同时提供声明式布局宿主、滚动视图、
安全区域、内容边距、自适应尺寸、键盘避让和列表复用支持。

## 目录

- [模块与要求](#模块与要求)
- [安装](#安装)
- [设计约定](#设计约定)
- [快速开始](#快速开始)
- [控制器根布局](#控制器根布局)
- [导航栏与工具栏](#导航栏与工具栏)
- [标签栏](#标签栏)
- [页面浮窗](#页面浮窗)
- [宿主视图与按钮](#宿主视图与按钮)
- [滚动视图](#滚动视图)
- [内容边距与安全区域](#内容边距与安全区域)
- [核心布局能力](#核心布局能力)
- [环境、动态字体与布局方向](#环境动态字体与布局方向)
- [列表与内容配置](#列表与内容配置)
- [子视图控制器](#子视图控制器)
- [键盘处理](#键盘处理)
- [诊断](#诊断)
- [Demo 与测试](#demo-与测试)

## 模块与要求

软件包包含三个模块：

- `QuickLayoutKit`：公开产品，重新导出 QuickLayout、核心扩展和 UIKit 集成类型。
- `QuickLayoutKitCore`：不依赖具体宿主的布局算法、尺寸建议、安全区域和布局修饰符。
- `QuickLayoutKitUIKit`：控制器、视图、滚动视图、列表、键盘和 UIKit 环境集成。

运行要求：

- iOS 15.0 或更高版本
- Swift 6.3 或更高版本
- QuickLayout 跟踪 `main` 分支，当前解析的提交记录在 `Package.resolved` 中

## 安装

在 Swift Package 依赖中加入本仓库：

```swift
dependencies: [
    .package(
        url: "https://github.com/astralchen/QuickLayoutKit.git",
        branch: "main"
    )
]
```

为应用目标添加 `QuickLayoutKit` 产品：

```swift
.target(
    name: "App",
    dependencies: [
        "QuickLayoutKit"
    ]
)
```

使用时导入：

```swift
import UIKit
import QuickLayout
import QuickLayoutKit
```

## 设计约定

QuickLayoutKit 使用部分与 SwiftUI 相同的 API 名称和重载形式，目的是让 UIKit 布局代码
更容易阅读。这些名称不表示框架会复制 SwiftUI 的运行时默认间距或逐像素布局结果。
尤其不要为所有可选参数套用同一种 `nil` 解释；`nil` 的含义由各 API 的 QuickLayout
契约决定。

| API 或取值 | 当前契约 |
| --- | --- |
| `VStack`、`HStack`、`Grid / GridRow` 和 `Spacer` | 保持 QuickLayout 的测量、间距和弹性语义 |
| `HGrid`、`VGrid` 和 `GridItem` | 按父建议分配轨道，由 QuickLayout 的 `GridElement` 对齐并放置全部内容 |
| `StackElement.fixedSize(axis:)` | 使用 QuickLayout 的通用实现。等高或等宽需要显式调用 `idealLayout()` |
| `aspectRatio(nil, contentMode:)` | 从元素的理想尺寸推导宽高比 |
| 弹性 `frame` 的最小、理想、最大尺寸为 `nil` | 不为对应项目提供约束；理想尺寸只在父级没有有限建议时作为备用值 |
| `sizeThatFits(_ proposal: ProposedSize)` | 遵循 QuickLayout 规则，`nil`、`.infinity` 和 `.greatestFiniteMagnitude` 均请求该轴的理想长度，`0` 请求最小长度 |
| `safeAreaPadding(..., length: CGFloat = 0)` | 消耗选中边缘继承的安全区域，额外间距为非可选值，默认 `0` |
| `safeAreaInset(..., spacing: CGFloat = 0)` | 为插入内容和安全区域预留空间，间距为非可选值，默认 `0` |
| `safeAreaInset` 内容构建结果为 `nil` | 使用空布局；选中边缘继承的安全区域仍会被消费和预留 |
| `contentMargins(..., nil)` | 不指定所选边缘，不覆盖同一 placement 的既有边距或容器默认值 |
| `QuickLayoutView` 的显式尺寸弹性为 `nil` | 从 `body` 推导对应轴的弹性 |
| `QuickLayoutVisualEffectView` 的 `body` | 自动安装到 `UIVisualEffectView.contentView`，不直接添加到视觉效果视图本身 |
| `QuickLayoutButton.role == nil` | 不发布 destructive/cancel 语义角色，也不会产生隐式样式 |
| 状态或事件 handler 为 `nil` | 不发送相应应用回调；框架自身生命周期继续运行 |
| `QuickLayoutViewControllerRepresentable.setViewController(nil)` | 移除当前子控制器及其视图 |
| representable 的 `DetailedEvent` 可选上下文为 `nil` | 当前事件不涉及该控制器或没有附加诊断原因 |
| `QuickLayoutKeyboardContext(notification:)` 返回 `nil` | 通知缺少 UIKit 的键盘结束 frame，无法建立有效上下文 |
| `QuickLayoutKeyboardAvoider.setActiveView(nil)` | 清除需要自动滚动到键盘上方的目标视图 |
| 列表复用标识符为 `nil` | 原样交给 UIKit，表示该实例没有复用标识符 |
| `QuickLayoutButton` 外观 | 完全由应用的 `body` 和状态回调提供，没有隐式按钮样式 |

进入 QuickLayout 测量时，宽高分别处理。`nil` 和 `.greatestFiniteMagnitude` 转为
`.infinity`，负数、负无穷和 `NaN` 归零。自定义 `LayoutAlgorithm` 收到的无界轴为
`nil`。直接调用 UIKit 原生文本测量时仍可使用 `.greatestFiniteMagnitude` 作为上限。

测量布局请调用 `sizeThatFits` 或 `layoutThatFits`。QuickLayout 在这些入口统一处理
尺寸建议，内部的 `quick_layoutThatFits` 接收已处理的尺寸。QuickLayoutKit 在独立的
UIKit 测量入口和自定义布局传入新建议时执行相同的转换。

当设计要求固定距离时，应明确传入堆栈间距、内边距、内容边距和安全区域附加值。

## 快速开始

创建 `QuickLayoutHostingController` 子类并重写 `body`：

```swift
final class CounterViewController: QuickLayoutHostingController {

    private var count = 0
    private let countLabel = UILabel()
    private let incrementButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()

        countLabel.font = .preferredFont(forTextStyle: .largeTitle)
        countLabel.adjustsFontForContentSizeCategory = true
        countLabel.textAlignment = .center

        incrementButton.setTitle("Increment", for: .normal)
        incrementButton.addTarget(
            self,
            action: #selector(increment),
            for: .touchUpInside
        )
        updateContent()
    }

    override var body: Layout {
        VStack(alignment: .center, spacing: 24) {
            Spacer()
            countLabel
            incrementButton
            Spacer()
        }
        .safeAreaPadding(.all, 24)
    }

    @objc private func increment() {
        count += 1
        updateContent()
    }

    private func updateContent() {
        countLabel.text = "\(count)"
        view.setNeedsLayout()
    }
}
```

影响 `body` 的状态变化后，在视图上调用 `setNeedsLayout()`，控制器可用
`viewIfLoaded?.setNeedsLayout()` 避免提前加载根视图。需要立即读取更新后的布局时，
再调用 `layoutIfNeeded()`。需要动画时，在 `UIView.animate` 闭包中调用
`layoutIfNeeded()`，让参与动画的视图在共同的父视图下完成布局。

对于不需要子类和生命周期处理的简单内容，可以使用闭包初始化方法：

```swift
let titleLabel = UILabel()
titleLabel.text = "Quick Setup"

let viewController = QuickLayoutHostingController {
    VStack(spacing: 12) {
        titleLabel
    }
    .safeAreaPadding(.all, 20)
}
```

### 在布局闭包中省略 `self`

`HStack`、`VStack`、`Grid`、`ScrollView`、`ViewThatFits` 和 `safeAreaInset`
会立即执行内容闭包。在 `body` 里使用这些构建器时，可以直接写成员名。

`QuickLayoutView`、`QuickLayoutHostingController` 和 `GeometryReader` 会保存内容闭包。
如果当前对象也持有布局，直接捕获它或传入它的实例方法可能形成循环引用。
只用固定子视图时可以写 `QuickLayoutView { [titleLabel] in titleLabel }`。
需要读取最新状态时，用 `[weak self]` 捕获，解包后就能省略 `self.`。

```swift
private lazy var header = QuickLayoutView { [weak self] in
    if let self {
        VStack {
            titleLabel
            if showsSubtitle { subtitleLabel }
        }
    }
}
```

`ScrollView` 和 `ArrangementView` 会保留构建出的子布局。嵌套的 `GeometryReader`
内容闭包、`onGeometryChange` 的转换和操作闭包都可能随布局一起保留。
如果 `render` 是控制器的实例方法，写 `[render]` 仍会强引用控制器。
需要回调控制器时，在对应的内层闭包里使用 `[weak self]`。

### 用属性变化触发布局

所有 `UIViewController` 子类都可以用 `@Invalidating(.layout)`。属性值须遵循
`Equatable`。只有值发生变化且根视图已经加载时，才会请求重新布局。

```swift
final class DetailController: UIViewController {
    @Invalidating(.layout) var spacing: CGFloat = 12
}

final class CardController: QuickLayoutHostingController {
    @Invalidating var isTrailing = false
    @Invalidating(.contentSize) var isExpanded = false

    override var body: Layout {
        VStack(alignment: isTrailing ? .trailing : .leading, spacing: 12) {
            titleLabel
            if isExpanded { detailLabel }
        }
    }

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
}
```

在 `QuickLayoutHostingController` 子类中，无参数的 `@Invalidating` 等同于
`@Invalidating(.layout)`，保留已缓存的理想尺寸。仅宿主控制器支持 `.contentSize`，
它还会使根视图的理想尺寸失效。启用尺寸跟踪后，增减内容或改变影响理想尺寸的间距时，
应使用 `.contentSize`。

### 跟踪宿主内容尺寸

iOS 15 起，`QuickLayoutHostingController.sizingOptions` 接受框架自定义的
`QuickLayoutHostingControllerSizingOptions`。默认值为 `[]`。使用 popover 时，可以让
控制器的 `preferredContentSize` 随内容更新：

```swift
let details = QuickLayoutHostingController(sizingOptions: [.preferredContentSize]) {
    detailsLabel.padding(.all, 16)
}
details.modalPresentationStyle = .popover
details.popoverPresentationController?.sourceView = sender
details.popoverPresentationController?.sourceRect = sender.bounds
present(details, animated: true)
```

嵌入 Auto Layout 父视图时，使用 `.intrinsicContentSize` 向父容器提供根视图的固有尺寸：

```swift
let child = QuickLayoutHostingController { titleLabel.padding(.all, 8) }
child.sizingOptions = [.intrinsicContentSize]
addChild(child)
stackView.addArrangedSubview(child.view)
child.didMove(toParent: self)
```

两个选项可以组合，跟踪的都是宽高均未指定时的理想尺寸。手动更新影响尺寸的内容后，
依次调用 `child.viewIfLoaded?.invalidateIntrinsicContentSize()` 和
`child.viewIfLoaded?.setNeedsLayout()`。只启用 `.preferredContentSize` 时也使用这两个调用。
若要计算多行文本在指定宽度下的高度，使用
`sizeThatFits(in: CGSize(width: width, height: .infinity))`。移除 `.preferredContentSize`
会保留最后一次写入的值，移除 `.intrinsicContentSize` 会恢复根视图原有的固有尺寸行为。

将宿主设为 `AlertController` 的 `contentViewController` 或 `headerContentViewController` 时，
默认的 `.automatic` 优先使用子控制器的正数首选高度。需要文字随弹窗宽度换行时，
保留宿主默认的 `sizingOptions = []`，弹窗会用实际可用宽度调用 `sizeThatFits(in:)`。

### Alert 面板宽度

用 `AlertController.panelWidth` 指定面板如何取宽，`maximumPanelWidth` 为所有策略设置可选上限。旧的 `idealLayoutWidth = 360` 迁移为 `.points(360)`，恢复默认使用 `.automatic`。

```swift
// 普通提示随系统字号调整，最多 380 pt。
alert.panelWidth = .automatic
alert.maximumPanelWidth = 380

// 表单在窄窗口用满可用区域，在宽窗口最多 520 pt。
form.panelWidth = .fill
form.maximumPanelWidth = 520

// 日历声明首选宽度，同时保留按最终宽度测量高度的能力。
calendar.preferredContentSize.width = 360
picker.headerContentViewController = calendar
picker.panelWidth = .content

// 按当前呈现区域的比例取宽。也可以用 context.automaticWidth 调整默认值。
preview.panelWidth = .custom { context in context.availableWidth * 0.9 }
preview.maximumPanelWidth = 520
```

`.content` 取头部和正文所需宽度的较大值。正文受内容参考线限制时计入左右内边距。
两者都未声明有效宽度时，面板采用 `.automatic`。`availableWidth` 已扣除安全区和呈现边距，
并按当前分区计算。`automaticWidth` 是应用自定义上限前的默认宽度。`.custom` 可通过
`context.containerTraitCollection` 读取同一次测量的水平尺寸类别、Dynamic Type 字号等容器特征。
Popover 的最终尺寸由 UIKit 分配，可从 `layoutSnapshot?.panelSize` 读取。

## 控制器根布局

SwiftUI 默认在系统安全区域内确定普通页面内容的尺寸和位置。需要让背景延伸到屏幕边缘时，
可以只在背景上使用 `ignoresSafeArea`。[Apple 的 SwiftUI 安全区域示例](https://developer.apple.com/documentation/swiftui/adding-a-background-to-your-view)

QuickLayout 的 `@QuickLayout` 视图以宿主自身的 `bounds` 布局 `body`。宿主铺满父视图时，
内容可以延伸到系统栏下方。使用纯 QuickLayout 时，可以把宿主的四边约束到父视图的
`safeAreaLayoutGuide`，使整个宿主位于安全区内。

QuickLayoutKit 的 `QuickLayoutView` 和以它为根视图的 `QuickLayoutHostingController`
同样以宿主的完整 `bounds` 布局，并在环境中提供当前安全区边距。要让普通内容避开四边安全区，
在内容上使用 `.safeAreaPadding()` 即可。默认额外间距为零。需要全屏背景时，可以只给前景内容
加这个修饰符，让背景使用完整宿主边界。

### 全屏 UIKit 视图

当 `UICollectionView`、`UITableView` 或其他 UIKit 容器负责自身内容边距和安全区域调整时，
可以直接让它成为根内容：

```swift
override var body: Layout {
    collectionView
        .resizable()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
}
```

此模式适用于 `contentInsetAdjustmentBehavior = .automatic` 的系统滚动容器。不要再为同一层级
重复添加 `safeAreaPadding`，否则可能造成双重安全区域间距。

对于需要明确触控高度的 UIKit 控件，应先声明对应轴可伸缩，再设置布局框，例如
`submitButton.resizable().frame(height: 50)`。仅使用 `.frame(height:)`，或仅声明横向
`.resizable(axis: .horizontal)`，不会强制控件本身放弃纵向固有尺寸；布局框高度与实际
按钮高度可能不同。多行文本通常保留纵向固有尺寸，仅允许横向伸缩。

### 背景与页面滚动内容

背景需要延伸到安全区域之外，而页面内容需要滚动时，将背景和滚动视图放入 `ZStack`：

```swift
private let scrollView = QuickLayoutScrollView()
private let backgroundView = UIView()

override var body: Layout {
    ZStack {
        backgroundView
            .resizable()
            .containerRelativeFrame([.horizontal, .vertical])
            .ignoresSafeArea(.container)

        ScrollView(scrollView) {
            VStack(alignment: .leading, spacing: 20) {
                profileView
                overviewView
                activityView
            }
            .padding(.vertical, 12)
        }
        .contentMargins(.horizontal, 16)
        .contentMargins(.bottom, 24)
    }
}
```

背景使用 `ignoresSafeArea`，滚动内容则使用 `contentMargins`。滚动视图仍占据完整根视图，
不会因为内容边距而缩小背景或可滚动区域。

### 外层垂直滚动与内层横向滚动

页面同时包含页眉、横向轮播和页脚时，尤其是在横屏或大字体环境下，应让三者共同位于外层
垂直滚动视图中。不要只让中间轮播滚动，否则页眉或页脚可能超出可见高度且无法到达。

```swift
private let pageScrollView = QuickLayoutScrollView()
private let carouselScrollView = QuickLayoutScrollView(
    .horizontal,
    showsIndicators: false
)

override var body: Layout {
    ScrollView(pageScrollView) {
        VStack(alignment: .leading, spacing: 20) {
            headerLayout
                .safeAreaPadding(.horizontal, 20)

            ScrollView(
                carouselScrollView,
                .horizontal,
                showsIndicators: false
            ) {
                cardsLayout
                    .fixedSize(axis: .vertical)
            }
            .resizable(axis: .horizontal)
            .contentMargins(.horizontal, 16)

            footerLayout
                .safeAreaPadding(.horizontal, 20)
        }
        .padding(.vertical, 16)
    }
}
```

这里的职责划分是：

- 外层垂直滚动视图负责页面在紧凑高度和动态字体下的可达性。
- 页眉和页脚使用 `safeAreaPadding`，因为它们不是横向滚动内容。
- 内层横向滚动视图使用 `contentMargins`，使首尾卡片在安全区域内可达。
- 横向内容使用自然高度；需要等高卡片时，可以先执行理想尺寸布局，再固定交叉轴尺寸。

## 导航栏与工具栏

导入 `QuickLayoutKit` 后，任意 `UIViewController` 都可以配置页面标题和各位置的工具栏内容。

```swift
navigationItem.title = "编辑照片"
navigationItem.largeTitleDisplayMode = .never
navigationItem.hidesBackButton = false

setBarButtonItems(for: .topBarTrailing) {
    doneItem
    if let menuItem { menuItem }
}
navigationItem.titleView = modePicker
setToolbarItems {
    undoItem
    UIBarButtonItem.flexibleSpace()
    trashItem
}
```

按钮位置支持 `.topBarLeading`、`.topBarTrailing` 和 `.bottomBar`。每次调用按 UIKit
数组顺序替换该位置的按钮，保留传入的实例。空闭包清空该组。通过 `navigationItem.titleView` 设置自定义标题视图，
赋值为 `nil` 可恢复系统标题。前缘按钮和系统返回键
需要同时显示时，将 `navigationItem.leftItemsSupplementBackButton` 设为 `true`。
可以使用 `setHidesBackButton(false, animated: true)` 动画显示返回键。`largeTitleDisplayMode` 设为 `.always` 时由导航控制器开启
`navigationBar.prefersLargeTitles`。

从 iOS 16 起，`UINavigationItem.style` 支持 `.navigator`、`.browser` 和 `.editor`。
`titleMenuProvider` 在 UIKit 请求菜单时收到系统建议操作，调用方可以决定保留哪些操作及其顺序。

```swift
if #available(iOS 16.0, *) {
    navigationItem.style = .editor
    navigationItem.titleMenuProvider = { suggestedActions in
        UIMenu(children: suggestedActions + [shareAction])
    }
}
if #available(iOS 17.0, *) {
    navigationItem.largeTitleDisplayMode = .inline
}
if #available(iOS 26.0, *) {
    navigationItem.subtitle = "最近编辑"
}
```

`.never` 使用普通内联标题，`.inline` 请求内联大标题，实际展示遵循 UIKit 的导航布局。
将 `titleMenuProvider` 设为 `nil` 可移除菜单提供者，将 `subtitle` 设为 `nil` 可清除副标题文本。

**文档和可定制工具栏（iOS 16+）**。通过 `documentProperties` 设置已有的 `UIDocumentProperties`，
也可以用文档 URL 创建一份。`setTitle(_:onRename:)` 在 UIKit 提交新标题后通知业务层。
导航项目持有该回调，闭包引用所属控制器时可使用弱引用。再次配置会替换旧回调，
传入 `onRename: nil` 可移除框架安装的代理。

```swift
if #available(iOS 16.0, *) {
    navigationItem.documentProperties = UIDocumentProperties(url: documentURL)
    navigationItem.setTitle(documentTitle) { [weak self] title in self?.saveTitle(title) }
    navigationItem.style = .editor
    navigationItem.customizationIdentifier = "document.editor"
    navigationItem.setBarButtonItemGroups(for: .topBarLeading) { fileGroup }
    navigationItem.setBarButtonItemGroups(for: .center) { formattingGroup }
    navigationItem.setBarButtonItemGroups(for: .topBarTrailing) { editGroup }
    navigationItem.pinnedTrailingGroup = shareGroup
    navigationItem.setAdditionalOverflowItems { exportAction }
}
```

组使用原生 `UIBarButtonItemGroup`。UIKit 以新组替换同侧普通按钮。中央组在
`.editor`、`.browser` 样式下可以显示在中央，在 `.navigator` 下进入溢出菜单。
`pinnedTrailingGroup` 接收单个可选组。空的 `setAdditionalOverflowItems` 闭包清除附加内容，
也可以将 `UIDeferredMenuElement` 赋给 `additionalOverflowItems` 延迟加载菜单项。
`backAction` 接收可选的原生 `UIAction`。

**标题和搜索位置**。iOS 17 起可将 `largeTitleDisplayMode` 设为 `.inline`。
iOS 26 起，可通过 `navigationItem.subtitleView` 和 `navigationItem.largeSubtitleView` 设置副标题视图，赋值为 `nil` 可清除该视图。
使用 `largeTitle` 和 `largeSubtitle` 设置文本，使用 `attributedTitle`、`attributedSubtitle`
和 `largeAttributedSubtitle` 设置富文本。

```swift
if #available(iOS 26.0, *) {
    navigationItem.largeTitle = "资料库"
    navigationItem.subtitleView = filterControl
    navigationItem.preferredSearchBarPlacement = .integratedCentered
    navigationItem.searchController = searchController
    navigationItem.searchBarPlacementAllowsToolbarIntegration = true
    navigationItem.searchBarPlacementAllowsExternalIntegration = false
}
```

如需让搜索以按钮形式收起，可将 `preferredSearchBarPlacement` 设为 `.integratedButton`。
设为 `.automatic` 可恢复自动位置。
启用工具栏整合后，可在
`setToolbarItems` 闭包中使用 `navigationItem.searchBarPlacementBarButtonItem` 指定顺序。
iPadOS 26.5 上将这个系统占位项放入导航栏会触发 UIKit 异常。顶部搜索使用 `preferredSearchBarPlacement` 指定位置。

**滚动和对齐**。iOS 27 起，通过 `navigationItem.navigationBarMinimization` 上的 `minimizationBehavior`、
`safeAreaAdjustment` 和 `restorationBehavior` 设置收起行为、安全区和恢复时机。
UIKit 在 `.onScrollDown` 时支持 `.atScrollEdge` 恢复。iOS 27.1 起使用 `verticalBarCompressionBehavior`
设置垂直栏压缩优先级，iOS 27.2 起使用 `titleAlignment` 指定标题对齐。调用这些属性需要包含相应声明的 SDK。

将已有的 `UISearchController` 赋给 `navigationItem.searchController` 即可安装搜索框，赋值为 `nil` 可以移除。
从 iOS 16 起，`.stacked` 指定标题下方的位置。`hidesSearchBarWhenScrolling` 控制搜索框是否随滚动收起。

```swift
navigationItem.hidesSearchBarWhenScrolling = false
if #available(iOS 16.0, *) {
    navigationItem.preferredSearchBarPlacement = .stacked
}
searchController.searchBar.placeholder = "搜索"
navigationItem.searchController = searchController
navigationItem.backButtonTitle = "目录"
navigationItem.backButtonDisplayMode = .default
```

在来源页面配置返回按钮的标题及显示模式；推入下一页后，UIKit 使用这些设置。
`setNavigationBarAppearance(_:)` 将同一份 `UINavigationBarAppearance` 应用于本页标准、紧凑以及各自的滚动边缘状态，
传入 `nil` 恢复继承导航栏外观。

工具栏按钮、标签项和标签页的列表构建器都支持直接写可选项。非空项按声明顺序保留，
`nil`、`()` 和条件为假的 `if` 各贡献零项。返回 `Void` 的配置语句会正常执行。
如果整个列表都为空（包括 `{}`），会清空目标位置。

`UIViewController.setToolbarItems` 的闭包重载可在页面入栈前配置按钮。
`setBarButtonItems(for: .bottomBar)` 使用同一个入口。

```swift
detail.setToolbarItems(animated: true) {
    previousItem
    UIBarButtonItem.flexibleSpace()
    nextItem
}
```

也可以从导航控制器为当前栈顶页面配置按钮。
页面入栈、出栈时 UIKit 切换到对应页面的按钮。空栈跳过构建，`setTopViewControllerToolbarItems {}` 清空当前页按钮。
工具栏显隐属于整个导航控制器，清空按钮仍保留原来的显隐状态。

```swift
navigationController.setTopViewControllerToolbarItems {
    previousItem
    UIBarButtonItem.flexibleSpace()
    nextItem
}
navigationController.setToolbarHidden(false, animated: true)
```

用 `setToolbarHidden(_:animated:)` 控制底部工具栏显隐，用 `setNavigationBarHidden(_:animated:)` 控制导航栏显隐。
`setToolbarAppearance(_:)` 接受原生 `UIToolbarAppearance`，统一设置标准、紧凑与对应的滚动边缘外观。
直接设置 `UINavigationController` 的 `hidesBarsOnSwipe`、`hidesBarsOnTap`、
`hidesBarsWhenKeyboardAppears` 和 `hidesBarsWhenVerticallyCompact`，分别配置滑动、点击、键盘出现和垂直紧凑时的收起行为。

在 Demo 的「综合页面 → 导航栏与工具栏」中，将「工具栏位置」切到「系统底部」可进入照片预览。
预览通过页面的 `toolbarItems` 提供翻页和收藏操作，由 `UINavigationController` 显示底部栏。
手册封面和全屏预览都支持单指左右滑动翻页，与工具栏箭头、页码和收藏状态同步。封面上的纵向拖动可滚动手册。
手册封面空闲时每 5 秒沿手动翻页方向横向滚动一页，末张继续向前滚动一页回到首张。按住、拖动和惯性滚动结束后重新计时。
搜索、全屏预览、封面移出可视区域或应用处于后台时暂停，开启旁白或「减弱动态效果」时也暂停。
在全屏预览中，照片等比铺满，长图可上下滚动，宽图可用双指横向平移。
双指捏合可在初始大小与 4 倍之间缩放，双击可在 2 倍和初始大小之间切换。
放大后可单指拖动细节，拖到左右边缘后，再向外滑一次即可翻页。
切换照片时重新居中，标题、页码和底栏的位置固定。点右上角的关闭图标回到手册后保留当前路线和收藏状态。

独立的 `UIToolbar` 使用同一个按钮构建器。

```swift
editingToolbar.setItems(animated: true) {
    previousItem
    UIBarButtonItem.flexibleSpace()
    nextItem
}
```

## 标签栏

从 iOS 15 起，可以用 `UITabBarController.setViewControllers` 的闭包重载声明页面，并通过子控制器的
`tabBarItem` 属性设置标签项。重排时传入相同的页面实例，UIKit 会保留仍在列表中的选中页及其导航栈。

```swift
tabController.setViewControllers {
    homeController.tabBarItem = homeItem
    homeController
    if let inboxController {
        inboxController.tabBarItem = inboxItem
        inboxController
    }
    settingsController.tabBarItem = settingsItem
    settingsController
}
```

对于自行创建的 `UITabBar`，用 `setItems` 的闭包重载更新标签项，用 `selectedItem` 指定选中项。

```swift
standaloneBar.setItems {
    libraryItem
    searchItem
}
standaloneBar.selectedItem = libraryItem
```

iOS 18 起，使用原生 `UITab`、`UITabGroup` 或 `UISearchTab` 的页面还可以通过
`tabController.setTabs { … }` 安装这些标签，并通过 `selectedTab` 切换选中项。

## 页面自定义转场

在导航代理设置好后，对容器调用一次 `enableCustomPreferredTransitions()`。业务在目标控制器上声明转场，进入和返回都由这一页的配置决定。全屏模态直接在传给 `present` 的控制器上设置属性。Sheet、Popover 和 Over 各自的专用入口管理自己的呈现与交互。

```swift
navigationController.enableCustomPreferredTransitions()
player.customPreferredTransition = .card(interaction: .pan(direction: .down).excludingTouches(in: progressSlider))
navigationController.pushViewController(player, animated: true)

queue.modalPresentationStyle = .fullScreen
queue.customPreferredTransition = .slide(from: .trailing, interaction: .screenEdgePan(from: .leading))
player.present(queue, animated: true)
```

`.card()` 默认支持下拉返回。`.slide(from:interaction:)` 支持从四个边缘滑入，逻辑边缘跟随布局方向。启用「减弱动态效果」时，两种转场均使用淡入淡出。`excludingTouches(in:padding:)` 按触摸起点保护页面控件，可连续调用。页面可在 UIKit 的 `transitionCoordinator` 完成回调中读取 `isCancelled`，决定返回后的业务行为。

自定义动效可实现 `CustomTransitionAnimation.makeAnimator(using:)`，返回尚未启动的 `UIViewPropertyAnimator`，再通过 `.custom(_:interaction:)` 使用。UIKit 会在挂载页面前读取 `transitionDuration`，默认 0.35 秒。通过 `context.contentView` 获取参与动画的视图，通过 `context.direction` 区分进入与离开，在 `context.addCompletion` 中恢复视图属性。给框架接管的导航容器重新指定代理后，再次启用即可更新转发目标。

`.zoom(options:sourceViewProvider:)` 在 iOS 18 起使用系统 Zoom，更早系统使用对齐快照。来源闭包按当前内容 ID 查找缩略图，详情端对齐矩形使用详情根视图的坐标。Demo「自定义转场」演示从动画展映片单点选封面进入影片详情、播放预告片，以及从队列切换影片。下拉播放器可交互返回，取消手势会保留当前播放状态和进度。

## 页面浮窗

宿主持有一个绑定到当前 `UIWindow` 的 `FloatingWindowController`。栈顶页面可直接使用导航重载。iOS 18 起，收起和恢复分别由 `UINavigationController` 的 pop 和 push 执行系统 Zoom，以可拖动卡片的当前位置为缩放端点。iOS 15–17 使用快照转场。通过 `Configuration.cornerRadius` 设置收起为浮窗后的卡片圆角，默认 14 pt。iOS 26 起，UIKit 用这个值作为同心圆角的最小值，分别计算四个角。更早系统使用此值作为固定半径。自定义转场快照会读取端点各角的实际半径。

缩放端点仍在同一窗口时，即使已滚出屏幕或设置了 `isHidden`，转场仍使用它的实际位置。导航转场的端点是浮窗卡片，原列表封面滚走不影响浮窗恢复。卡片已移除时，组件向 UIKit 返回 `nil`。回调重载中，卡片或显式指定的 `sourceView` 脱离窗口时，快照会在页面中心缩放并淡入淡出。

```swift
var configuration = FloatingWindowController.Configuration()
configuration.cornerRadius = 24
floatingWindow.collapse(page, in: navigationController, contentView: coverView,
                        configuration: configuration)
```

卡片也可以接收一个独立的 `UIViewController`。三个收起入口都支持 `contentViewController:`。浮窗持有传入的控制器并将它挂为卡片容器的子控制器，贴边、展开和恢复重试复用同一实例。关闭、成功恢复或取消收起时会解除挂载。传入原页面或已挂载的控制器时，调用返回 `false`。

```swift
floatingWindow.collapse(page, in: navigationController,
                        contentViewController: miniRoomController)
```

导航重载默认恢复到原栈。语音房通过 `resolveRestoreDestination` 检查收起为浮窗后露出的页面。该页面仍是当前可见的原栈栈顶时，房间回到原栈。在其他位置点开浮窗时，房间在临时全屏导航容器中展开。再次收起为浮窗或离开房间会撤下容器，回到刚才的聊天、视频详情或弹层。

语音房启用 `FloatingWindowController(window:positionStorageKey:usesSeparateWindow:)` 的独立窗口模式。停靠卡片位于同一场景的透明窗口中，后来展示的业务弹层仍可接收卡片以外的触摸和键盘输入。点卡片时，组件将缩放端点移回业务窗口。如果当前有弹层，语音房在其上方全屏展开，再次收起为浮窗后回到原弹层，保留未提交的内容。

在 Demo 的「示例 → 浮窗转场对照」中，用同一张封面对比默认 Push、系统 Zoom 和浮窗。用圆角滑块在 0–54 pt 间调整，初始值为 14 pt。切换模式会保留选值，浮窗卡片也会实时更新。点封面打开详情。Push 和 Zoom 模式用「返回」回到上页。浮窗模式用「收起为浮窗」保留一张可拖动的卡片，点卡片可返回详情。

自定义页面容器可以使用下面的回调重载。收起前先捕获页面，然后在回调里同步移出页面。恢复回调把**同一个控制器**装回可见的导航层级，返回成功后，组件从浮窗当前位置向实际目标区域放大。

```swift
// floatingWindow 是窗口宿主持有的属性
floatingWindow.collapse(page) {
    navigationController.popViewController(animated: false)
} onRestore: { [weak navigationController] original in
    guard let navigationController else { return false }
    navigationController.pushViewController(original, animated: false)
    return true
} onClose: { original in
    // 在这里结束该页面持有的会话
}
```

默认浮窗显示页面快照。拖动时可进入窗口四周的安全区外，松手后整张卡片吸附到安全区内较近的左边缘或右边缘。指定 `sourceView` 可选择要缩放的页面区域，传入 `contentView` 可显示自定义内容并保留其中的按钮交互。`configuration.docking = .allowsEdgeCollapse` 开启向窗口左右边缘外拖动贴边收起，仅进入侧边安全区外仍按普通浮窗停靠。点边缘把手展开浮窗，点浮窗返回页面，点关闭按钮结束展示。宿主也可以直接调用 `restore()` 或 `close()`。

业务可随时对已显示的小窗调用 `collapseToEdge(animated:)` 和 `expandFromEdge(animated:)`。默认的 `.keepsCardVisible` 也支持主动调用。收起后只显示边缘把手，展开会回到小窗；`restore(animated:)` 会恢复原页面。

`state` 和 `floatingWindowController(_:didChangeStateFrom:to:)` 描述整个 UI 生命周期。首次显示为 `.idle → .collapsingToFloatingWindow → .floating`，贴边收起为 `.collapsingToEdge → .collapsedToEdge`，从边缘展开为 `.expandingFromEdge → .floating`。恢复和关闭分别经过 `.restoring` 和 `.closing`。状态变化代理内可以同步读取新值。

导航收起取消时，控制器回到 `.idle`，通过 `didCancelCollapseOf` 告知宿主原页面仍在栈中。`didRestore` 只在浮窗成功返回原页面后发送。宿主拒绝恢复会收到 `.hostDeclined`，目标导航栈暂不可用会收到 `.navigationUnavailable`。两种情况都保留浮窗供重试。

**源码迁移**

- 页面收起入口 `collapseToFloatingWindow`（早期为 `minimize`）改为 `collapse`，早期的自定义容器回调 `onMinimize` 改为 `onCollapse`。
- 代理方法的参数标签 `willShowFloatingWindowFor:` 和 `didShowFloatingWindowFor:`（早期为 `willShow:` 和 `didShow:`）改为 `willCollapse:` 和 `didCollapse:`。协议为两者提供了默认空实现，沿用旧签名可能仍能编译，但收起页面时会调用默认实现。停靠回调 `didDock` 的 `isHiddenAtEdge:` 改为 `isCollapsedToEdge:`，矩形参数对应当前的完整卡片或边缘把手。
- 导航重载中，同步返回目标导航栈的 `restoreNavigationController:` 改为 `restoreDestination:`，通过回调交回目标栈的 `resolveRestoreNavigationController:` 改为 `resolveRestoreDestination:`。显式引用闭包类型时，将 `FloatingWindowController.RestoreNavigationController` 更新为 `FloatingWindowController.RestoreNavigationControllerResolver`。
- 圆角更新方法 `updateCornerRadius(_:)` 改为 `setCornerRadius(_:)`。停靠策略 `.visible` 改为 `.keepsCardVisible`，`.allowsHiding` 改为 `.allowsEdgeCollapse`。
- 早期状态 `.minimized` 涵盖完整浮窗和贴边形态。原 `.minimizing`、`.expanded` 分别对应 `.collapsingToFloatingWindow`、`.floating`。

返回和关闭按钮默认读作「返回页面」和「关闭浮窗」。宿主可以通过 `restoreAccessibilityLabel` 和 `closeAccessibilityLabel` 描述具体业务动作，语音房使用「返回房间」和「离开房间」。

浮窗默认首选尺寸为 104 × 144 pt。通过 `Configuration()` 创建默认配置后，固定尺寸可设置 `configuration.preferredContentSize`，包括 64 × 64 pt 的头像卡片。自适应尺寸用 `contentSizeProvider`，在主线程按候选停靠区域测量。比如一个最长 200 pt 宽的 16:9 视频预览可以这样配置。

```swift
var configuration = FloatingWindowController.Configuration()
configuration.contentSizeProvider = { context in
    let maximum = context.maximumContentSize
    let width = min(200, maximum.width, maximum.height * 16 / 9)
    return CGSize(width: width, height: width * 9 / 16)
}
```

文字卡片可以在闭包里调用 `contentView.sizeThatFits(context.maximumContentSize)` 或用 Auto Layout 测量。内容变化后调用 `floatingWindow.invalidateContentSize()`，同一布局周期的请求会合并。窗口、折叠区域或 trait 变化会自动重新测量，普通拖动沿用当前卡片尺寸。闭包返回非正数或非有限值时使用首选尺寸。可用空间足够时，每个维度至少为 44 pt。

iOS 27.1 起，浮窗可跟随手指经过摄像头区域，拖过活动折叠带可将卡片移到另一侧。松手后卡片贴窗口边缘停靠，并避开摄像头遮挡。姿态变化时优先保留卡片尺寸和停靠侧，超出单侧可用空间的自定义卡片会随之缩小。

## 宿主视图与按钮

### 栈的 `fixedSize`

`fixedSize(axis:)` 沿用 QuickLayout 的通用实现。无论直接调用、先包装还是先擦除类型，
它都只将所选轴的尺寸建议改为 `.infinity`。例如，两个自然高度为 80 pt 和 140 pt 的卡片
放进 `HStack` 后，单独使用 `.fixedSize(axis: .vertical)` 会保留各自的自然高度。

需要等高时，先对栈调用 `.idealLayout()`。QuickLayout 会先测量自然高度，再向可伸展的卡片
提出最高卡片的高度建议。固定高度的卡片保持原尺寸。`VStack` 等宽时使用相同方法并固定水平轴。

```swift
HStack(alignment: .top, spacing: 16) {
    ForEach(cards) { card in
        card.resizable(axis: .vertical)
            .frame(width: 260)
            .frame(maxHeight: .infinity, alignment: .topLeading)
    }
}
.idealLayout()
.fixedSize(axis: .vertical)
.padding(20)
```

Demo 首页的 **FixedSize 实验室** 使用自然高度、撑满容器、内容等高三个状态展示差异。
示例参考 [SwiftDifferently 的 fixedSize 用例](https://www.swiftdifferently.com/blog/swiftui/fixedsize-usecase)。

### `Divider`

`Divider()` 是 `QuickLayoutDivider` 的简写。它沿最近一层栈的交叉轴铺开，在
`VStack` 中横向显示，在 `HStack` 中纵向显示，单独使用时默认横向显示。
线宽为一个物理像素，默认使用系统分隔色，可通过 `backgroundColor` 改色。

```swift
VStack(spacing: 12) {
    titleLabel
    Divider().padding(.horizontal, 16)
    HStack(spacing: 8) {
        countLabel
        Divider()
        dateLabel
    }
    .idealLayout()
    .fixedSize(axis: .vertical)
}
```

这里的 `.idealLayout()` 让竖线与较高的标签等高。仅对整行调用 `.fixedSize(axis: .vertical)`
时，竖线使用 10 pt 的理想长度。对分割线本身调用 `Divider().fixedSize()` 也会保持理想长度。

若同时导入 SwiftUI，可用 `QuickLayoutKit.Divider()` 区分同名类型。
测量时，QuickLayout 的无穷大对应 SwiftUI 的未指定尺寸。

```swift
let line = Divider()
let proposal = ProposedSize(width: 180, height: nil)
line.sizeThatFits(proposal).width             // 180
line.fixedSize().sizeThatFits(proposal).width // 10
line.sizeThatFits(.unspecified).width         // 10
line.sizeThatFits(.infinity).width            // 10
```

`LayoutSubview.sizeThatFits(_:)` 和 `dimensions(in:)` 使用同一约定。
`fixedSize(axis:)` 仅将所选轴改为理想尺寸建议，其余轴继续使用父布局的建议。
栈内 `Spacer()` 沿用 QuickLayout 规则，理想长度为零，紧邻它的两侧不额外插入栈间距。
添加 `layoutValue`、`zIndex` 或几何观察修饰符后，栈仍会把它识别为 `Spacer`。

### `QuickLayoutView`

需要使用 QuickLayoutKit 的 `safeAreaPadding`、`containerRelativeFrame` 或几何环境时，
可复用组件应继承 `QuickLayoutView` 并重写 `body`。上游 `@QuickLayout` 修饰的普通
`UIView` 只安装 QuickLayout 的布局生命周期，不会在自身每次测量／布局时建立
QuickLayoutKit 的安全区与容器上下文；即使外层是 `QuickLayoutHostingController`，
也不能依赖外层临时上下文跨越子视图独立的 `layoutSubviews` 调用。

例如，把 `@QuickLayout class ContentView: UIView` 改为
`class ContentView: QuickLayoutView`，并将 `var body: Layout` 改为
`override var body: Layout`。不要再叠加 `@QuickLayout` 宏。分栏的左右安全区可能不相等，
应在宿主中按边使用 `safeAreaPadding`；滚动页面则使用 `contentMargins`，由滚动宿主
负责视口安全区，避免对同一内容重复扣减。

现有 UIKit 控制器中只有局部区域需要 QuickLayout 时，使用 `QuickLayoutView`：

```swift
let titleLabel = UILabel()
let hostedView = QuickLayoutView {
    VStack(spacing: 8) {
        titleLabel
    }
    .padding(.all, 16)
}

let measuredSize = hostedView.sizeThatFits(
    in: CGSize(width: 320, height: .infinity)
)
```

也可以创建子类并重写 `body`。`QuickLayoutView` 与 `@QuickLayout` 一样，从当前
`body` 推导各轴的尺寸弹性。用 `.resizable(axis:)` 声明可伸缩的轴，用 `.frame(width:)`
或 `.frame(height:)` 固定尺寸。仅在特定容器中需要拉伸时，可在父布局中给视图添加修饰符。

### `QuickLayoutVisualEffectView`

需要在模糊、材质或玻璃效果中承载 QuickLayout 内容时，使用
`QuickLayoutVisualEffectView`。内容会自动安装到 UIKit 要求的 `contentView`：

```swift
let titleLabel = UILabel()
let materialView = QuickLayoutVisualEffectView(
    effect: UIBlurEffect(style: .systemMaterial)
) {
    titleLabel.padding(16)
}
```

该类型接受任意 `UIVisualEffect`，不提供默认效果或样式。也可以创建子类并重写 `body`；
本地化、状态或效果变化影响布局时，调用 `setNeedsLayout()`。

### `QuickLayoutGlassEffectContainer`

iOS 26 起，可以让同一容器中的玻璃元素在靠近时融合。`spacing` 设置玻璃边缘开始融合的距离，
可以在创建后修改，传入 `nil` 恢复 UIKit 默认值。子视图的实际间距由内部布局决定。

```swift
let editButton = UIButton(configuration: .glass())
let moreButton = UIButton(configuration: .glass())
let container = QuickLayoutGlassEffectContainer(spacing: 20) {
    HStack(spacing: 12) {
        editButton.resizable().frame(width: 44, height: 44)
        moreButton.resizable().frame(width: 44, height: 44)
    }
}
```

### `QuickLayoutButton`

`QuickLayoutButton` 是 `UIControl` 和 `HasBody` 宿主。它负责主要操作、按压/启用/选中状态、
辅助功能语义、测量和布局，但不提供默认视觉样式。

```swift
let titleLabel = UILabel()
let backgroundView = UIView()

let button = QuickLayoutButton(
    role: .destructive,
    action: deleteItem
) {
    titleLabel
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background { backgroundView }
}

button.accessibilityLabel = titleLabel.text
button.stateUpdateHandler = { [weak backgroundView] state in
    backgroundView?.alpha = state.isPressed ? 0.72 : 1
}
```

`role` 只提供语义状态，不会自动改变颜色。内部布局变化时，调用 `button.setNeedsLayout()`。
状态或本地化文字变化影响按钮尺寸时，还需调用 `button.invalidateIntrinsicContentSize()`，
按钮会通知父视图重新布局。

### `QuickLayoutTextField`

输入框的宽度或可见高度变化时，会更新自身的固有尺寸，并沿视图层级通知外层
`HasBody` 宿主重新测量和布局。使用 `lineLimit(5)` 时，超过五行后在框内滚动，
可见高度保持不变。若由外层布局统一控制动画，将 `animateHeightChange` 设为 `false`。

## 滚动视图

### 稳定的 UIKit 实例

控制器应持有 `QuickLayoutScrollView`，并在 `body` 中传给 `ScrollView` 函数：

```swift
private let scrollView = QuickLayoutScrollView()

override var body: Layout {
    ScrollView(scrollView, .vertical) {
        contentLayout
    }
}
```

显式实例提供稳定的 UIKit 对象标识，便于设置代理、滚动位置、键盘避让、语义方向和其他
`UIScrollView` 属性。每次重新计算 `body` 时，`ScrollView` 会使用当前构建器内容重新配置
该实例。

也可以直接构建滚动视图：

```swift
let scrollView = QuickLayoutScrollView(
    .vertical,
    showsIndicators: false
) {
    contentLayout
}
```

`QuickLayoutScrollView` 一次只支持一个滚动轴。多个根元素会按滚动轴放入零间距的隐式
`VStack` 或 `HStack`。需要具体间距和对齐方式时，应在构建器中显式提供堆栈。

### 交叉轴尺寸

滚动轴可以填满视口，交叉轴沿用内容的尺寸和弹性。例如，横向轮播中高度固定的卡片
会让视口高度也具有固定弹性。内容为空且整个视口尺寸为零时，QuickLayout 栈会跳过该项的间距。

### 滚动到边缘

```swift
scrollView.scrollTo(.top, animated: true)
scrollView.scrollTo(.bottom, animated: true)
scrollView.scrollTo(.leading, animated: false)
scrollView.scrollTo(.trailing, animated: true)
```

边缘必须与当前滚动轴匹配。内容尚未测量时，请求会延迟到下一次成功布局。水平方向的
`.leading` 和 `.trailing` 会根据当前有效布局方向解析。

## 内容边距与安全区域

### `contentMargins`

`contentMargins` 为滚动视图视口与内容或滚动指示器之间增加距离，不需要用 `padding`
包裹整个滚动内容：

```swift
ScrollView(scrollView) {
    contentLayout
}
.contentMargins(.horizontal, 16)
.contentMargins(.bottom, 24)
```

支持三种位置：

- `.automatic`：同时应用到滚动内容和当前滚动轴的指示器。
- `.scrollContent`：仅应用到滚动内容。
- `.scrollIndicators`：仅应用到滚动指示器。

解析规则与 SwiftUI 一致：同一 placement 的多次调用按所选边缘合并，后一次调用覆盖
同一边缘；一旦为 `.scrollContent` 或 `.scrollIndicators` 提供了显式值，该位置整体使用
显式 placement，不再逐边继承 `.automatic`。例如：

```swift
ScrollView(scrollView) {
    contentLayout
}
.contentMargins(.horizontal, 16, for: .scrollContent)
.contentMargins(.bottom, 24)
```

这段代码为滚动内容设置左右 `16`，为指示器设置底部 `24`；内容不会再从
`.automatic` 继承底部 `24`。如果内容底部也需要 `24`，应再对 `.scrollContent`
显式设置 `.bottom`。

前缘和后缘会根据 `effectiveUserInterfaceLayoutDirection` 解析。滚动视图会把与其相交的
安全区域合并到有效内容边距，因此显式边距是在对应安全区域基础上继续增加的距离。
`containerRelativeFrame` 使用扣除有效边距后的可见视口进行计算。

可选长度重载中的 `nil` 表示不指定所选边缘，不会清除同一位置上更早的值。要明确清除边距，
传入 `0`。有限负值会被保留，非有限值按 `0` 处理。

### `safeAreaPadding`

`safeAreaPadding` 消耗传递到当前元素的安全区域，并可添加额外间距：

```swift
contentLayout
    .safeAreaPadding(.horizontal, 20)
    .safeAreaPadding(.bottom, 12)
```

连续调用会按修饰器顺序逐边累加；不同边缘彼此独立。同一边缘先增加 `8`、再增加 `12`，
最终会在继承安全区域之外再增加 `20`。与 QuickLayout 的 `padding` 一致，有限负值会减少
对应边缘的内边距，非有限值按 `0` 处理。例如前缘安全区域为 10 pt 时，额外传入 −6 pt 后为 4 pt。

`length` 为非可选 `CGFloat`，默认 `0`。无参数调用或只指定边缘会消耗继承的安全区域，
额外间距为零，不采用 SwiftUI 的平台默认间距。安全区域值会在每次测量和布局时重新读取，
因此旋转、系统栏、容器尺寸、键盘和 RTL 变化都使用当前环境。

### `safeAreaInset` 与 `ignoresSafeArea`

```swift
contentLayout.safeAreaInset(edge: .bottom, spacing: 8) {
    actionBar
}

ScrollView(scrollView, .vertical) {
    rowsLayout
}
.contentMargins(.horizontal, 20, for: .scrollContent)
.safeAreaInset(edge: .bottom, spacing: 8) {
    actionBar
}

backgroundView
    .resizable()
    .ignoresSafeArea(.container, edges: .all)
```

`.container` 表示宿主或滚动视口提供的安全区域；`.keyboard` 表示由
`QuickLayoutKeyboardAvoider` 发布的键盘区域。

`safeAreaInset` 按插入内容的测量尺寸预留空间。上下边缘接受水平 alignment，前后边缘
接受垂直 alignment；leading/trailing 随布局方向映射。`spacing` 默认 `0`，有限负值允许
内容重叠；非有限值按 `0` 处理。空内容仍保留选中边缘原有的安全区域。

普通元素使用几何预留，固定尺寸内容可能增加组合后的自然尺寸。直接修饰声明式
`ScrollView(...)` 时，滚动视口保持完整尺寸，预留量交由内容与滚动指示器边距管理。
该路径支持连续的 `safeAreaInset` 和 `contentMargins` 包装；需要固定视口尺寸时，把
`frame` 放在这些修饰器**之后**。其他包装、直接使用 `QuickLayoutScrollView` 实例，或
嵌入任意 UIKit 控制器，继续使用普通几何预留，不隐式修改控制器的 `additionalSafeAreaInsets`。

同边连续调用中，最后写下的修饰器位于最外层、靠近外部安全区域；更早的插入内容依次
向主体方向排列。不同边缘的组合也按嵌套顺序执行。插入内容尺寸变化后应使所属宿主布局
失效。滚动宿主保存最近测量得到的物理预留量，独立重排不会丢失；移除声明或重新挂载时
只撤销所属预留量，保留业务边距。自动安全区域和键盘中已覆盖的部分不重复加入。

插入内容增大、缩小或移除时，若列表原本静止在尾部，会在新布局完成后继续保持尾部可见；
浏览中间内容时保留滚动位置，不主动跳到底部。横向滚动的尾部按 leading/trailing 语义
适配 RTL；拖动或惯性滚动期间不强制贴尾。此行为不改变普通 `contentMargins` 的滚动策略。

键盘随动可在包含列表与插入内容的 `QuickLayoutView` 上启用
`quickLayoutKeyboardSafeAreaBehavior = .followsDockedKeyboard()`。浮动键盘仍由
`QuickLayoutKeyboardAvoider` 按输入框实际遮挡处理。插入栏的背景默认跟随其内容边界，
不会自动延伸到 Home Indicator 区域。本 API 不承诺 SwiftUI 的平台默认间距或所有包装组合的等价性。

Demo 的「安全区域插入内容」页面提供四边、同边叠加、上下组合、动态尺寸、负间距、
键盘输入与无插入场景，支持中文、英文和阿拉伯语。
示例把栏背景与内容分开绘制：最外层底栏的背景向下覆盖容器底部安全区，标题、输入框
仍保持在安全区内；键盘抬起时背景停在键盘上沿。这是示例的装饰行为，不增加列表预留量。

## 核心布局能力

### HGrid 与 VGrid

`VGrid(columns:)` 按行填充，`HGrid(rows:)` 按列填充。尺寸与对齐规则参照 SwiftUI
`LazyVGrid` / `LazyHGrid`，间距参数遵循 QuickLayout 的非可选 `CGFloat = 0` 约定。
内容在构建时全部创建，每轮布局测量全部子元素。
使用现有 `ScrollView` 提供滚动，适合数量有限的卡片、工具面板和表单选项。

```swift
let columns: [GridItem] = [
    GridItem(.fixed(72), spacing: 12, alignment: .topLeading),
    GridItem(.flexible(minimum: 80, maximum: 240)),
]

VGrid(columns: columns, alignment: .leading, spacing: 16) {
    for card in cards {
        card.resizable().frame(height: 64)
    }
}

// 根据实际可用宽度自动决定列数。
VGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
    for card in cards {
        card.resizable().frame(height: 80)
    }
}

HGrid(rows: [GridItem(.fixed(56)), GridItem(.fixed(56))], spacing: 12) {
    for card in cards {
        card.resizable().frame(width: 100)
    }
}
```

- `.fixed` 保留指定尺寸；`.flexible` 在上下限内分配剩余空间，默认最小值为 10。
- `.adaptive` 在分配到的空间内展开多个等宽列或等高行，`maximum` 限制每个单元格的尺寸。
- `GridItem.spacing` 控制到下一列／行的间距；网格的 `spacing` 控制增长方向的行／列间距。
  两者均为非可选 `CGFloat`，默认 0；与 QuickLayout `Grid` 一致，负数和非有限值
  在布局时按 0 处理。末尾没有额外间距。
- `GridItem.alignment` 可以覆盖网格的默认对齐方式。布局遵循当前 LTR / RTL 方向，
  末行或末列不足时保留前面轨道的位置和尺寸。
- 在布局树中查询 `.tag(_:)` 时，可以取得被标记节点的尺寸和位置，包括没有关联
  `UIView` 的节点。标签加在 `padding` 前后，分别对应内容和带内边距的范围。
- 网格接纳交叉轴的可用空间，固定轨道或受 `maximum` 限制的轨道按网格对齐方式放置。
  无界交叉轴建议使用理想尺寸；自适应轨道的理想尺寸为 10 点，`minimum` 用于计算
  有限空间内的重复数量。
- 空内容或空轨道数组都返回 QuickLayout 的空网格，两个轴的尺寸均为零。网格中的 `Spacer`
  和 `Divider` 按 QuickLayout 的行方向测量，外层栈不会改变它们的方向。
- 与现有 `Grid / GridRow` 并存；这里的接口不包含 Section、固定标题或 `pinnedViews`。
  同时导入 SwiftUI 时，可用 `QuickLayoutKitCore.GridItem` 区分同名类型。

#### 网格布局规则和 SwiftUI 对照

- 这是 QuickLayout 的非懒加载布局函数，使用 `Element` 构建器；不是 SwiftUI `View` 的可直接替换类型。
  `GridItem.Size` 支持 `Equatable`，但 `GridItem` 尚未实现 SwiftUI 在 iOS 26 新增的
  `Equatable` 一致性。当前依赖的 QuickLayout `Alignment` 不公开其两个轴，也不支持相等比较，
  因此不能用可靠的公开 API 合成同等比较。
- 单元格按 QuickLayout 的参考线对齐。RTL 下由 `GridElement` 按从右向左的顺序排布水平轨道，
  自定义参考线直接使用 QuickLayout 的坐标。单元格的参考线只用于网格内部放置，
  在网格上添加的 `alignmentGuide` 可参与父栈对齐。
- `HStack` 和 `VStack` 直接构造 QuickLayout 的 `StackElement`。单元素和多元素栈均由
  QuickLayout 计算参考线、尺寸和子元素位置，`alignmentGuide` 也使用 QuickLayout 的实现。
  同时导入 `QuickLayout` 与 `QuickLayoutKitCore` 时，可用 `QuickLayoutKitCore.HStack` /
  `QuickLayoutKitCore.VStack` 或显式 `import func` 消除同名歧义。
- 每次布局按父建议分配一次轨道。测量、分组和放置共用这组轨道。若轨道最小尺寸导致溢出，
  网格报告轨道与间距的实际总长度。缓存提交时保留同一次测量的结果。
- 例如，交叉轴建议为 120 pt，轨道为 `flexible(10...100)`（间距 9）、`flexible(80...120)`、
  `fixed(30)`。三条轨道分别占 40.5、80、30 pt，含间距共 159.5 pt。
  若 11 个元素的增长轴长度为 `20 + index * 3`，行间距为 11 pt，四行最大长度分别为
  26、35、44、50 pt，总长度为 188 pt。横向网格在 RTL 下也按完整宽度定位。
- QuickLayout 对放置坐标做像素对齐，网格总长度保留分数。SwiftUI 的懒网格可能返回估算长度，
  上例在模拟器中曾报告 182 pt。溢出、分数尺寸和缓存放置以
  `Tests/QuickLayoutKitTests/DirectionalGridOverflowTests.swift` 中的 QuickLayout 对照为准。

Demo 的“布局 → HGrid 与 VGrid”页面提供方向、尺寸规则、对齐方式、LTR / RTL
和可用空间控制。网格原生对照位于 `Demo/DemoTests/DirectionalGridTests.swift`；
`AlignmentGuidePropagationTests` 覆盖候选项选择与缓存传播，`SingleChildStackGuideTests`、
`MultiChildStackGuideTests` 和 `ViewThatFitsGuideTests` 对照 QuickLayout 的布局结果。
运行网格单元测试、原生对照和页面 UI 回归：

```sh
sh Scripts/verify-grids.sh
```

脚本通过 `Demo` scheme 的命令行筛选执行 Swift Testing 套件，再通过 `GridRegression`
scheme 执行页面 UI 测试。可用 `GRID_TEST_DESTINATION` 指定其他已安装的模拟器。

### 容器相对尺寸

`containerRelativeFrame` 根据最近的 QuickLayoutKit 容器确定尺寸。控制器根视图和最外层
宿主使用扣除安全区域后的尺寸；滚动视图使用扣除有效边距后的可见视口。普通嵌套
`QuickLayoutView`、栈、`frame` 和 `padding` 继承最近容器，不会替换参考尺寸。
嵌套滚动使用内层视口，宿主独立重排和移动到另一个容器后也会重新读取所属容器。
`count/span` 重载的 `spacing` 遵循 QuickLayout 规则，默认为 `0`。

```swift
heroView.containerRelativeFrame(.horizontal)

cardView.containerRelativeFrame(
    .horizontal,
    count: 3,
    span: 1,
    spacing: 16
)

panelView.containerRelativeFrame(.horizontal) { length, _ in
    max(0, length - 32)
}
```

没有 QuickLayoutKit 宿主时，该修饰符使用直接父元素提出的尺寸作为备用值。
需要按局部预览台或中间 `frame` 的宽度计算比例时，应使用 `GeometryReader` 读取该区域，
而不是将普通嵌套宿主当作新的 `containerRelativeFrame` 容器。

`Demo/DemoTests/ContainerRelativeFrameParityTests.swift` 用原生 SwiftUI 对照最近容器、
双向嵌套滚动、内容边距、安全区域及修饰符顺序，并在 LTR／RTL 下改变尺寸和物理安全边距。
嵌套滚动夹具明确约束非滚动轴，避免双轴相对内容参与自然视口尺寸的循环求解。

### 容器相对尺寸上限

`containerRelativeSize` 将容器相对上限传给内容测量，允许短内容自然收紧，适用于阅读区域、
卡片、媒体、侧栏和面板。构建函数与修饰符均提供基础、逐轴计算、完整尺寸计算三组能力。
固定尺寸、最小尺寸、对齐和实际内容宽高比可与 `frame`、`aspectRatio` 等 API 组合使用。

```swift
// 基础形式：所选轴使用容器上限；省略 axes 时修饰符默认选择双轴。
contentView.containerRelativeSize(.horizontal)

// 逐轴计算：阅读内容限制行宽，保留水平留白。
article.containerRelativeSize(.horizontal) { width, _ in
    min(720, width - 32)
}

// 根据容器宽度选择侧栏上限。
sidebar.containerRelativeSize(.horizontal) { width, _ in
    width < 600 ? width * 0.85 : 320
}

// 完整尺寸计算：同时读取同一个容器的宽高，只应用高度上限。
preview.containerRelativeSize(.vertical, maxSize: { container in
    CGSize(
        width: .infinity,
        height: min(container.height * 0.6, container.width * 9 / 16)
    )
})
```

大写 `ContainerRelativeSize` 声明共享参照容器，以自身收到的父布局建议尺寸为基准，
仅为标记了 `.containerRelativeSize` 的子元素提供上限。

声明和修饰符均保留内容在各轴上的尺寸弹性和布局优先级。修饰符用 QuickLayout 的
`ConstrainedSizeElement` 收紧所选轴的建议。
最终尺寸由父布局分配、上限与内容测量共同决定。栈可能先预测量，再用新的建议尺寸
重新测量；每次均重新计算上限，不缓存前一次测量结果。

```swift
// 基础声明：使用完整容器长度。
ContainerRelativeSize(.horizontal) {
    title.containerRelativeSize(.horizontal)
}

// 逐轴声明：多个元素共享相同上限。
ContainerRelativeSize(.horizontal, length: { width, _ in
    min(560, width * 0.9)
}) {
    VStack {
        title.containerRelativeSize(.horizontal)
        detail.containerRelativeSize(.horizontal)
    }
}

// 完整尺寸声明：统一计算两个轴的上限。
ContainerRelativeSize([.horizontal, .vertical], maxSize: { container in
    CGSize(width: min(560, container.width - 32), height: container.height * 0.8)
}) {
    panel.containerRelativeSize()
}
```

修饰符优先参照最近有效的显式容器，其次使用最近 QuickLayoutKit 宿主的容器尺寸，
最后回退到直接父布局建议尺寸。该上限 API 保留最近宿主的局部尺寸语义，并遵循
安全区域规则；滚动宿主使用有效可见视口，不使用滚动内容长度。

基础修饰符使用显式容器提供的上限；没有显式声明时，以参照容器长度作为上限。
自定义修饰符基于容器原始尺寸计算，结果同时受到显式上限和父布局可用空间的约束。
嵌套声明建立新的完整参照容器，只覆盖所选轴的上限，其他轴继承外层上限，退出后恢复。
空轴集合完全透明，不调用闭包，也不改变后代查找参照容器的结果。

`length` 接收 `(CGFloat, Axis)`，每次测量对每个所选轴调用一次；`maxSize` 接收 `CGSize`，
每次测量调用一次，返回值只应用选中的轴。容器改变尺寸后重新计算，内容只在构建时生成一次。
闭包应无副作用。无界输入也会传入闭包，允许返回有限回退；结果逐轴将有限负数归零，
非有限值和 `.greatestFiniteMagnitude` 表示无界。

比例、封顶和等分都由闭包表达，不提供专用重载。例如 `min(420, width * 0.75)` 表示比例封顶，
`(width - 10 * 3) / 4 * 2 + 10` 表示四等分中两份的上限。这里的间距仅参与计算，
实际元素间距由栈等布局负责。`max(140, width * 0.75)` 设置的是计算所得上限的下界，
不会强制短内容达到 140。

上限通过测量建议传递，不创建固定占位框架或裁剪内容；显式固定尺寸及拒绝收缩的子元素
仍遵循自身布局规则。修饰符顺序决定上限是否包含 padding 等附加空间。

### 弹性框架、宽高比与自适应布局

```swift
cardView.frame(
    minWidth: 240,
    idealWidth: 320,
    maxWidth: 480,
    minHeight: 160,
    alignment: .topLeading
)

videoView.aspectRatio(16.0 / 9.0, contentMode: .fit)
imageView.scaledToFill()

ViewThatFits(in: .horizontal) {
    horizontalLayout
    verticalLayout
}
```

父元素给出的有限尺寸建议优先于理想尺寸。QuickLayoutKit 仅在无界轴上补充
`idealWidth` 或 `idealHeight`，随后由 QuickLayout 的 `FlexibleFrameElement`
处理最小值、最大值、弹性与对齐。需要在可用宽度内伸展时，请使用
`maxWidth: .infinity`。将 `minWidth` 设为 `.infinity` 可能得到无限宽度。

`ViewThatFits` 通过 `fixedSize(axis:)` 查询指定轴的理想尺寸，按声明顺序选择
能够容纳的第一个布局，最后一个布局作为备用项。所选轴均无界时直接测量第一项。
未选视图收起为零尺寸，选中项决定容器尺寸、原点和对外参考线。

### 几何变化

`onGeometryChange` 先把已应用的几何信息转换为 `Equatable` 值，仅在结果变化时执行操作：

```swift
cardView.onGeometryChange(for: CGFloat.self) { geometry in
    geometry.size.width
} action: { [weak cardView] width in
    cardView?.layer.cornerRadius = min(24, width * 0.08)
}
```

首次应用几何信息时会调用一次。仅执行 `sizeThatFits` 测量不会触发操作。

### 自定义布局算法

自定义值类型可以遵循 `LayoutAlgorithm`，在测量阶段返回容器尺寸，再在放置阶段设置每个
`LayoutSubview` 的位置和尺寸建议。使用 `LayoutValueKey` 和
`layoutValue(key:value:)` 可以为直接子元素附加元数据。

算法通过 `LayoutSubview.priority` 读取子元素的优先级。与 QuickLayout 的栈相同，
容器自身的优先级默认为 0。要调整容器在父栈中的空间分配，请将 `layoutPriority(_:)`
应用到容器上。

`position(_:)` 用于设置元素中心位置，与 SwiftUI 一样从布局前缘解析水平坐标：
LTR 中心为 `(x, y)`，RTL 中心在 UIKit 物理坐标中为 `(容器宽度 - x, y)`。
`zIndex(_:)` 用于控制重叠顺序，不随布局方向改变。QuickLayoutKit 宿主
会在移除 `zIndex` 或转移宿主时恢复视图原有的 `layer.zPosition`。

## 环境、动态字体与布局方向

`QuickLayoutEnvironment` 包含有效布局方向、动态字体内容尺寸类别、尺寸类别、界面样式、
显示比例、安全区域边距、布局边距和宿主容器尺寸。遵循
`QuickLayoutEnvironmentUpdating` 的宿主会在环境变化时收到
`quickLayoutEnvironmentDidChange(_:reason:)`。

所有 QuickLayout 宿主和列表复用视图均读取自身的 `effectiveUserInterfaceLayoutDirection`，
在 UIKit 特征、附加、测量和布局回调中更新环境，不会把解析出的方向写回语义属性。
普通内容保持 `.unspecified`；`.playback`、`.spatial` 和显式固定方向保持调用者的选择。
移除再附加、复用、应用 `UIContentConfiguration` 都不会把继承状态固化成强制方向。

App 内切换语言由 App 的本地化协调器提供方向环境：iOS 17+ 在 Scene / controller 边界
使用 `traitOverrides.layoutDirection`；iOS 15/16 使用容器控制器的
`setOverrideTraitCollection(_:forChild:)`、presentation traits 和必要的根视图语义边界。
不要递归覆盖子视图。仅给普通父视图设置 semantic 不能替代整棵控制器树的 trait 环境。

`.unspecified` 表示继承 UIKit 当前环境；App 自己覆盖了方向时，它继承 App 的方向。
恢复系统语言要通过本地化控制器的“跟随系统”设置；清除局部 trait 覆盖则使用
`traitOverrides.remove(UITraitLayoutDirection.self)`。旧系统撤销 App 自有语义边界时
将该边界设为 `.unspecified`，并撤销相应的控制器 trait override。

移除了旧的 `QuickLayoutSemanticDirectionBehavior`、`quickLayoutSemanticDirectionBehavior`、
`quickLayoutDirectionViews` 和列表方向同步方法。接入方应删除对应配置和 override；
离屏测量需要方向时，由测量方提供明确的 trait / 语义环境。QuickLayout 的
`.layoutDirection(...)` 仍用于局部布局算法，文本视图通常保持 `.natural` 对齐。

## 列表与内容配置

框架提供 `QuickLayoutCollectionViewCell`、`QuickLayoutTableViewCell`、
`QuickLayoutTableViewHeaderFooterView` 和 `QuickLayoutCollectionReusableView`。它们支持
QuickLayout `body`、自适应尺寸、环境更新和 UIKit 原生方向继承。

调用 `systemLayoutSizeFitting` 时，单元格和表格的页眉页脚仅在拟合优先级为
`.required` 且目标长度有界的轴上保留目标值。传入 `.infinity` 或
`.greatestFiniteMagnitude` 的轴使用内容测量值。

`QuickLayoutCollectionViewCell` 和 `QuickLayoutTableViewCell` 通过 UIKit 的
`contentConfiguration` 将 `body` 交给可复用的内容视图。需要自定义配置时，可在原生 cell
上设置自己的 `UIContentConfiguration`。集合视图的分组标题继续使用 `QuickLayoutCollectionReusableView`。

集合 cell 和补充视图通过 `quickLayoutFlexibility(for:)` 声明各轴的测量约束，默认两轴
均为 `.fullyFlexible`。原先分别设置两轴属性的子类改为重写这个方法。以下示例保留列表给定的
宽度，高度随内容变化。自定义测量时可以重写 `sizeThatFits(_:)`，布局属性拟合只使用一次测量结果。

```swift
final class MessageCell: QuickLayoutCollectionViewCell {
    private let titleLabel = UILabel()

    override func quickLayoutFlexibility(for axis: Axis) -> Flexibility {
        axis == .horizontal ? .fixedSize : .fullyFlexible
    }

    override var body: Layout {
        titleLabel
            .padding(.all, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    func configure(title: String) {
        titleLabel.text = title
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }
}
```

只调整单元格内部位置时，调用 `setNeedsLayout()` 即可。iOS 16 起，列表启用
`selfSizingInvalidation` 时，可以调用自适应单元格或其 `contentView` 的
`invalidateIntrinsicContentSize()` 请求更新尺寸。iOS 15 上由列表主动更新行高或布局。

自定义 `UIContentConfiguration` 可以直接返回带 `@QuickLayout` 的 `UIView & UIContentView`。
让内容视图在 `body` 中声明布局，宏生成的 `sizeThatFits(_:)` 负责测量。表格行使用
`automaticDimension`，集合布局指定交叉轴尺寸并为滚动轴设置估算值。普通 cell 可以直接复用。

从原内容视图基类迁移时，在初始化方法中保存并应用具体配置，随后通过 `configuration`
接收更新。用 `supports(_:)` 声明可复用的配置类型。内容改变后调用 `setNeedsLayout()`，
尺寸可能变化时再调用 `invalidateIntrinsicContentSize()` 通知 UIKit 重新测量。
如果独立的 Auto Layout 宿主依赖固有尺寸，需要另行实现 `intrinsicContentSize`。

示例见 [卡片内容视图](Demo/Demo/Features/ContentConfiguration/MacroCardContentConfiguration.swift)
和[表格与集合控制器](Demo/Demo/Features/ContentConfiguration/MacroContentConfigurationListViewControllers.swift)。

Demo 主菜单的「内容配置瀑布流」使用原生 `UICollectionViewCell` 承载图文卡片。
切换纵向／横向滚动、点击展开正文、切换语言或系统字号，可以验证自适应尺寸及复用。
页面根据容器自动计算行列数并显示当前数量：纵向最小列宽约 160pt、横向最小行高约 200pt，
最小尺寸随 Dynamic Type 缩放。方向控件保留在顶部，背景及内容 inset 避免滚动内容遮挡控件。
页面将 40 条内容分成四个带标题和圆角背景的 section，每组 10 条。
`UICollectionViewWaterfallLayout` 位于框架的 `QuickLayoutKitUIKit` 模块，`import QuickLayoutKit` 即可使用。
该类型支持继承，UIKit 布局查询和失效覆写点为 `open`。
其构造方式参考 `UICollectionViewCompositionalLayout`：
`init(section:configuration:)` 对所有分组使用同一配置，
`init(sectionProvider:configuration:)` 按 section 返回配置。provider 接收原生
`NSCollectionLayoutEnvironment`，通过 `container.effectiveContentSize` 和 `traitCollection`
设置经 UIFontMetrics 缩放的 `.adaptive(minimum:)`；列数由布局统一解析。全局 `Configuration` 包含 `scrollDirection`、`interSectionSpacing` 和 `contentInsetsReference`。

`Section` 包含 `lanes`、`contentInsets`、`interItemSpacing`、`interLaneSpacing`、
`itemLengthDimension`、`boundarySupplementaryItems` 和 `decorationItems`。
`lanes` 支持混合 `.fixed`、`.flexible`、`.adaptive`，默认两条 `.flexible()`；通过 `resolvedLaneCount(in:)` 查询实际列／行数。
`LaneSize` 遵循 `Sendable`，UIKit 布局、Section 和 provider 保持主 actor 隔离。长度在纵向表示高度、横向表示宽度。
`itemLengthDimension` 使用原生 `NSCollectionLayoutDimension`：`.absolute(50)` 固定长度，
`.estimated(240)` 启用自适应，也支持容器宽高比例；`itemLengthDimensionProvider` 可按条目覆盖。
provider 返回完整配置，返回 nil 时使用 `Section()` 默认值。没有无参初始化或布局级 section 指标。
页面使用 12pt 间距和边距、240pt 估算长度。
布局日志使用系统 `Logger`（`QuickLayoutKit` / `WaterfallLayout`）；DEBUG 下开启 `QuickLayoutDiagnostics.isEnabled` 可查看常规失效日志，非法配置保留警告。
实现、迁移和 1,000／10,000 条性能记录见 [瀑布流布局说明](Docs/WaterfallLayout.md)。

```swift
let background = NSCollectionLayoutDecorationItem.background(elementKind: "section.background")
var section = UICollectionViewWaterfallLayout.Section()
section.lanes = [.adaptive(minimum: 160)]
section.itemLengthDimension = .estimated(240)
section.decorationItems = [background]
let layout = UICollectionViewWaterfallLayout(
    section: section,
    configuration: .init(scrollDirection: .vertical, interSectionSpacing: 12)
)
layout.register(MyBackgroundView.self, forDecorationViewOfKind: "section.background")
```

布局通过 `sizingForItem(at:)` 统一生成 `ItemSizing`：确定的交叉轴约束、无限的自适应
主轴约束以及双轴 `Flexibility`。CellRegistration 将其写入内容配置，卡片设置继承的弹性
属性并在 `body` 固定相应宽度或高度。布局属性仍使用有限估算长度，实际主轴长度由 UIKit
拟合回调返回；页面与布局不提前测量内容。横向卡片使用最多 96pt 高的封面，
文本通过 `ViewThatFits(in: .vertical)` 在不同栏宽中选择能容纳完整内容的布局。

布局支持多 section、边界补充视图固定效果、原生 `UIContentInsetsReference` 和 RTL。
`boundarySupplementaryItems` 使用原生 `NSCollectionLayoutBoundarySupplementaryItem`，
支持主轴两端各一个元素及自定义 kind：纵向 top/bottom、横向 leading/trailing，交叉轴铺满，
主轴使用 absolute 长度；通过 `pinToVisibleBounds` 固定。当前不支持补充视图 estimated、
非零 offset/contentInsets 或 extendsBoundary=false，遇到这些描述会忽略并输出 DEBUG 诊断。
`.automatic` 的 section 边距参考继承全局配置；全局默认 `.none`，仍尊重 adjustedContentInset。
section 与背景使用 `NSDirectionalEdgeInsets`，leading / trailing 随布局方向解析。
`decorationItems` 直接使用 UIKit 描述类型，支持 elementKind、contentInsets 和 zIndex；
背景覆盖 section 自然范围，不随固定 header/footer 移动，不参与内容测量。
配置及装饰描述在解析时复制，外部数据变化后调用 `invalidateSectionConfigurations(reason:)` 重新解析，
仍匹配身份、内容版本、约束与环境的测量会继续复用；普通 `invalidateLayout()` 也会保留这些测量。
需要清除全部测量缓存时，调用 `invalidateMeasurements(reason:)` 强制失效。
`itemMetadataProvider` 提供稳定 ID 和内容版本，与 collection view delegate 解耦。缓存按稳定 ID、内容版本、
约束、尺寸模式、方向和环境区分；内容配置按条目 ID 比较策略并重新配置受影响项。
Debug 控制台筛选 `[ContentWaterfall]` 可查看条目 ID、方向、交叉轴长度、估算与拟合长度、
失效原因；日志不额外测量。

不要遍历 UIKit 私有子视图，也不要在 snapshot 完成后批量写入 cell / contentView 的方向。
组合布局的方向缓存由布局拥有者失效或重建；这一步不需要改写视图的语义属性。

## 子视图控制器

### 组合容器中的屏幕方向

窗口根控制器和可全屏呈现的控制器通过下列入口响应 UIKit 的查询。Tab 使用选中页，Navigation 使用栈顶，折叠的 Split 使用当前导航栈。展开的 Split 和自定义容器可遵循 `InterfaceOrientationPolicyContainer`，通过 `childForInterfaceOrientationPolicy` 指定代表窗口的子控制器。

```swift
override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
    resolvedInterfaceOrientationPolicy ?? super.supportedInterfaceOrientations
}
```

页面或容器遵循 `InterfaceOrientationPolicyProviding` 后，可用 `interfaceOrientationPolicy` 返回允许的方向。子页面返回 `nil` 时逐级继承宿主，返回 `.all` 时明确允许所有方向。嵌入播放器的页面可以指定播放器为方向来源，并在页面上声明内嵌时的策略。策略变化时调用 `invalidateInterfaceOrientationPolicy()` 通知 UIKit。App 的方向配置仍需包含目标方向。

使用 `QuickLayoutViewControllerRepresentable` 将已经创建的子视图控制器放入 QuickLayout
`body`：

```swift
final class ParentViewController: QuickLayoutHostingController {
    private let child = ChildViewController()
    private lazy var childView =
        QuickLayoutViewControllerRepresentable(child, parent: self)

    override var body: Layout {
        childView
            .resizable()
            .frame(maxWidth: .infinity)
    }
}
```

未明确传入父控制器时，representable 视图会进入层级后从 UIKit 响应者链解析父控制器。
调用 `childView.setNeedsLayout()` 会把布局请求转发给已加载的子视图，保留未加载视图的延迟加载行为。
需要延迟创建子控制器时，使用 QuickLayout 的 `LazyView`。子控制器的
`preferredContentSize` 变化后，调用 `invalidateChildLayout()` 触发重新测量。

### 视频播放器

`VideoPlayerViewController` 是 UIKit 视图控制器。详情页持有一个播放会话，把子控制器嵌入内容栏。用户点击全屏后，画面移至来源窗口。退出时继续使用同一媒体项、进度和倍速。

```swift
import QuickLayoutKit
import UIKit

@MainActor
final class FilmPage: UIViewController {
    private let session = VideoPlayerSession()
    private lazy var playback = VideoPlayerViewController(session: session)

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(playback)
        playback.view.frame = view.bounds
        playback.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(playback.view)
        playback.didMove(toParent: self)
    }

    func play(id: String, url: URL) {
        session.load(.init(id: id, url: url), autoplay: true)
    }
}
```

也可以用 `playback.setInlineContainer(container, in: self)` 完成上述嵌入。进入全屏时子控制器的根视图留在详情页，同一播放层随内部画面移至窗口。通过 `session.states()` 观察播放状态，通过 `session.progressUpdates()` 更新时间轴。业务可调用 `try await playback.enterFullscreen()` 和 `exitFullscreen()`。手机全屏通过来源场景请求系统方向。详情页可按[组合容器中的屏幕方向](#组合容器中的屏幕方向)接入，全屏时采用播放器的声明，退出后恢复当前宿主的策略。系统拒绝时按当前窗口全屏，原生按钮菜单与时间轴始终同向。系统画中画由用户手动开启，App 配置音频会话及后台音频能力。跨页面播放时由来源场景持有播放器并提供恢复委托，观看结束时从 `await playback.finishViewing()` 取得保存进度的快照。[全屏转场实验](Experiments/VideoFullscreenTransition/VideoFullscreenTransition.xcodeproj)

需要业务字幕时，在当前媒体的提示开始时设置 `playback.subtitleText`，结束时设为 `nil`。两行字幕可用换行符分隔；布局会跟随实际画面，并避开自定义控件登记的遮挡视图。媒体自带的字幕轨沿用 AVFoundation 的选择和渲染。[播放器架构与 API](Docs/VideoPlayerArchitectureAndAPI.md) · [验收进度](Docs/VideoPlayerDevelopmentPlan.md#本轮验收进度)

### 分页控件

`QuickLayoutPageControl` 直接继承 `UIControl`。点按当前指示器两侧可逐页切换。长按进入连续交互，手指保持不动时页码不变。
拖动时每跨过一个圆点就翻一页。页数较多时，拖到可见范围边缘并停留会继续翻页，向外拖得越远翻页越快。松手或取消手势后停止。
用户翻页时发送 `.valueChanged`，回调里可读取 `interactionState` 区分单次翻页和连续拖动。程序设置
`currentPage` 或修改 `numberOfPages` 不会发送事件，可以直接与分页滚动视图双向同步。

```swift
let pages = QuickLayoutPageControl()
pages.numberOfPages = 5
pages.hidesForSinglePage = true
pages.pageIndicatorTintColor = .systemGray4
pages.currentPageIndicatorTintColor = .systemBlue
pages.setIndicatorImage(UIImage(systemName: "house.fill"), forPage: 0)
pages.addAction(UIAction { [weak pages] _ in
    guard let pages else { return }
    print(pages.currentPage, pages.interactionState)
}, for: .valueChanged)
```

默认方向 `.natural` 跟随界面布局方向，也可通过 `direction` 指定水平或纵向顺序。
`backgroundStyle` 决定长按效果。`.automatic` 显示胶囊背景，`.prominent` 将背景与圆点一起放大，`.minimal` 仅放大圆点。
通过 `preferredIndicatorImage` 和 `preferredCurrentPageIndicatorImage` 分别指定普通与选中图标。
选中时依次查找该页选中图、该页普通图、全局选中图、全局普通图，均未设置时显示圆点。
传入 `nil` 可清除对应的覆盖。普通图决定布局，相邻图片间隔 8 点。选中图填入普通图的位置，切页时其他指示器保持原位。
位图按模板着色，SF Symbols 默认采用脚注字号和小号比例。Demo 的「自定义图标」可切换圆点、星标、选中图和混合尺寸。

页数较多时，控件根据可用宽度和连续图片的实际尺寸确定背景宽度，纵向排列则使用可用高度。
滚过较宽的图片后，同一背景可以容纳更多指示器。可见数量为 4～5 个时，仍有隐藏页的一端缩小一格，
6 个及以上时缩小两格。连续使用不同宽度的图片时，窗口起点由滚动前的容量决定，
再从新起点按相邻占位的半宽和剩余空间重新计算容量。因此相同宽度下逐页滚动与直接跳页的结果可能不同。
滚动过程中保留重叠页的中心间距，边缘图片随滚动位置缩放。快速切页时，控件保留当前页码的动画位置和速度，
反向后可能先沿原方向继续移动一小段。跨多页时按每一帧的可见范围加载中间图片。
在 iOS 17 及以上，页码变化由系统 `Spring` 驱动，边缘缩放使用 `UnitCurve`。更早系统使用相同参数计算。
在 iOS 18 及以上，控件通过 `UIUpdateLink` 在 Core Animation 提交前按视图的模型时间推进滚动。
更早的系统和 Mac Catalyst 使用 `CADisplayLink`。滚动中可见数量增加时，若选中页仍贴着原窗口的尾端，窗口会保留小数位置。

动态换图遵循 iOS 26.5 的实测行为。首次测量全局普通图后，直接替换 `preferredIndicatorImage` 会保留旧占位，
新图从旧占位的左上角绘制。`layoutIfNeeded()` 和 `invalidateIntrinsicContentSize()` 不会清除这份尺寸缓存。
逐页设置或清除图片、改变页数或实际排列方向会重新测量。若要让其他指示器平滑移位，在 `UIView.animate` 中逐页换图并调用父视图的 `layoutIfNeeded()`。

```swift
pages.preferredIndicatorImage = UIImage(systemName: "heart")
pages.preferredCurrentPageIndicatorImage = UIImage(systemName: "heart.fill")
pages.setIndicatorImage(UIImage(systemName: "house"), forPage: 0)
pages.setCurrentPageIndicatorImage(UIImage(systemName: "house.fill"), forPage: 0)
```

需要手动更新进度时，将 `QuickLayoutPageControlProgress()` 赋给 `progress`，再设置
`currentProgress`（0 到 1）。也可以用定时进度自动翻页。

```swift
final class PageTimer: QuickLayoutPageControlTimerProgress {
    override func duration(forPage page: Int) -> TimeInterval {
        page == 0 ? 6 : super.duration(forPage: page)
    }
}

let timer = PageTimer(preferredDuration: 4)
timer.resetsToInitialPageAfterEnd = true
pages.progress = timer
timer.resumeTimer()
```

离开页面时可调用 `pauseTimer()`，返回时再调用 `resumeTimer()`。
计时器按屏幕刷新更新进度。调用 `resumeTimer()` 后，控件进入窗口才开始计时，暂时离开窗口会挂起计时。
长按或连续拖动时进度条收起，松手后恢复。如果页码没变，计时从中断处继续。如果翻到了其他页，则从新页的初始进度开始。
主动调用过 `pauseTimer()` 的计时器会保持暂停。自动翻页发送 `.valueChanged`，回调内的 `interactionState` 为 `.discrete`。
`QuickLayoutPageControlProgressDelegate` 提供每页初始进度和可见性变化通知。
`QuickLayoutPageControlTimerProgressDelegate` 可以决定是否允许翻到下一页。否决后计时器停在上一帧的进度，恢复播放后会再次询问。

计时行为以 iOS 26.5 的系统控件实测为准。`setDuration(_:forPage:)` 保留接口，调用后默认实现仍返回 `preferredDuration`。
需要逐页时长时可按上例重写 `duration(forPage:)`。计时器在开始、恢复和切页时读取时长，播放中修改默认时长不会改变本页的计时速度。
计时过程中不会逐帧调用 `pageControlTimerProgressDidChange(_:)`。需要同步画面时，可以在子类中为 `currentProgress` 添加 `didSet` 观察器。
在 Demo 的「滚动与输入 → 分页控件」中可以与系统 `UIPageControl` 对照操作，打开「自动翻页」可观察进度。
选择 30 页和「不等宽」，可在 131、132、133、152、180、220 点之间切换，比较相邻宽度下的可见页数和滚动效果。
选择百分比可手动设置进度并退出自动翻页。选择「独立测试」后，两个控件分别记录页码、最近一次翻页的交互类型和事件数。
在 iOS 17 及以上，两侧各用自己的计时器，可以分别打断和恢复。播放按钮可同时暂停或继续，重置按钮让两边回到首页。
在 Xcode 选择 `PageControlRegression` 方案运行计时器和手势对照测试。测试会比较两侧的时长读回值、实际翻页间隔和代理回调顺序。
UI 测试报告附件记录翻页顺序、长按缩放、切页位移、淡出时长与手势前后的进度采样。
连续不等宽图片的滚动测试使用同一个 `CADisplayLink` 采样两侧的呈现层，附件按页记录每帧中心位置和缩放比例。
快速连续切页、中途反向和跨页跳转分别验证整排位移、图片间距、缩放和最终可见范围。
180 点宽、从索引 7 跳到 13 的用例还会在显示回调和提交后分别跟踪索引 9，逐帧检查同一时刻的中心位置差。

### 通用数值滑块

`QuickLayoutSlider` 是可跨模块继承的 `UIControl`。通过 `value` 读取或设置当前数值，默认范围为 0 到 1。可通过
`minimumValue` 和 `maximumValue` 指定数值范围。使用 `setValue(_:animated:)` 可以平滑更新位置。
默认使用 2 点高的深灰轨道、浅灰色填充部分和 4 点白色圆点。按住时轨道向上展开到 12 点，圆点变为 8 × 16 点的白色胶囊。上移 44 点后，水平拖动以四分之一速度精调，移回轨道可继续正常拖动。松手后轨道短暂保持 4 点高，再收回细线。取消时恢复按下前的数值。可分别设置 `minimumTrackTintColor`、
`maximumTrackTintColor` 和 `thumbTintColor`。支持从右到左布局和旁白调节。

Auto Layout 由容器指定宽度。固有高度以当前系统的标准滑块为基准，并为按住后的轨道、滑块和可选刻度提示预留空间。
`sizeThatFits(_:)` 接受可用宽度，宽度过窄或无界时返回最小可用宽度；返回高度与固有高度一致。
手指拖动时尺寸保持稳定，默认纵向触摸区域至少为 44 点（受父视图命中范围限制）。

通过 `slider.sliderStyle` 选择 `QuickLayoutSlider.Style`。`.default` 显示轨道和滑块，
`.thumbless` 只显示轨道，按住时轨道仍会加粗。

使用 `QuickLayoutSlider.TrackConfiguration` 配置轨道内部的刻度。位置、可选区间和填充起点
都用 0 到 1 的比例表示。`numberOfTicks: 5` 会生成包含两端的五个等距刻度，也可自定义刻度位置。

```swift
let slider = QuickLayoutSlider()
slider.trackConfiguration = .init(
    allowsTickValuesOnly: false,
    neutralValue: 0,
    enabledRange: 0...1,
    ticks: [
        .init(position: 0, title: "低"),
        .init(position: 0.5, title: "中"),
        .init(position: 1, title: "高")
    ]
)
```

连续模式支持在刻度之间自由取值，拖到刻度附近会轻微吸附并显示刻度提示。手指拖到或快速跨过可选刻度时提供一次系统选择触感；停留在同一刻度不会重复触发。
离散模式（`allowsTickValuesOnly: true`，默认）将赋值和拖动吸附到最近的可用刻度，
旁白逐个调节。可选区间内没有刻度时使用区间内的连续值。两种模式均从 `neutralValue` 向当前值填充。
将 `slider.trackConfiguration` 设为 `nil` 可恢复连续调节。
[原生 UISlider 对照示例](Experiments/SliderTrackConfiguration.playground) 可在 Xcode 中打开，并选用 iOS 26 及以上的模拟器。

`isContinuous` 默认开启。设为 `false` 时，滑块仍跟手移动，松手后才发送数值变化。
监听 `.editingDidBegin` 和 `.editingDidEnd` 获取拖动的开始与结束事件，监听 `.valueChanged` 读取新值。
触摸取消时，宿主可通过 `.touchCancel` 恢复预览。旁白调节会直接发送 `.valueChanged`。

例如，宿主可以将范围设为 0 到 100，并指定按住时的外观。

```swift
let slider = QuickLayoutSlider()
slider.maximumValue = 100
slider.isContinuous = false
slider.trackHeight = 3
slider.thumbSize = CGSize(width: 10, height: 10)
slider.highlightedThumbScale = 1.8
slider.highlightedTrackScale = 2
slider.minimumTrackTintColor = .systemPink
slider.setThumbImage(UIImage(systemName: "circle.fill"), for: .highlighted)
slider.setValue(45, animated: false)
```

`setMinimumTrackImage(_:for:)` 和 `setMaximumTrackImage(_:for:)` 支持可拉伸轨道图片。
子类可重写 `trackRect(forBounds:)` 和 `thumbRect(forBounds:trackRect:value:)` 调整布局。

## 键盘处理

`QuickLayoutKeyboardObserver` 观察 UIKit 键盘通知并发布 `QuickLayoutKeyboardContext`。
键盘通知中的框架是屏幕坐标；调用 `resolved(in:)` 后才会得到相对于具体视图或滚动视图的
实际相交高度，从而正确处理浮动键盘、分离键盘、iPad 多窗口和外接键盘切换。

普通 `QuickLayoutView` 和 `QuickLayoutHostingController` 可以选择自动把底部停靠键盘
发布为 `.keyboard` 安全区域：

```swift
quickLayoutKeyboardSafeAreaBehavior = .followsDockedKeyboard(
    usesBottomSafeArea: true
)
```

`usesBottomSafeArea` 为 `true` 时，键盘隐藏、浮动、分离或未与宿主相交时，键盘区域
使用宿主的底部安全区域；为 `false` 时使用宿主底边。停靠键盘显示时，两种配置都会
发布键盘与宿主的完整相交高度。该能力不添加额外视觉间距，需要时应在布局中显式使用
`padding`。

宿主仍使用 `QuickLayoutKeyboardContext` 提供键盘高度与动画参数；内部只借助系统
`UIKeyboardLayoutGuide` 判断键盘是否确实停靠在当前窗口，从而区分贴底的分离键盘，
并避免其他窗口的键盘通知污染当前宿主。该 Layout Guide 不承载 QuickLayout 页面布局。

iOS 17 起，可以设置 `quickLayoutKeyboardDismissPadding`，扩大键盘上方可提前开始滚动
收起手势的区域。该属性直接转发 `UIKeyboardLayoutGuide.keyboardDismissPadding`，不改变
`.keyboard` 安全区域，也不添加布局间距；滚动视图仍需按需要设置
`keyboardDismissMode`，例如 `.interactive`：

```swift
scrollView.keyboardDismissMode = .interactive
quickLayoutKeyboardDismissPadding = inputBar.bounds.height
```

布局可以分别选择容器与键盘区域。例如，下列底部内容只采用键盘区域，不重复采用容器
底部安全区域：

```swift
actionBar
    .safeAreaPadding(.bottom, 0)
    .ignoresSafeArea(.container, edges: .bottom)
```

`QuickLayoutKeyboardAvoider` 把键盘相交高度应用到滚动视图边距，并保持当前输入视图可见：

```swift
let avoider = QuickLayoutKeyboardAvoider(scrollView: scrollView)
avoider.safeAreaStrategy = .ignore
avoider.extraBottomPadding = 12
avoider.setActiveView(textField)
```

可用安全区域策略：

- `.ignore`：只使用解析后的键盘相交高度。
- `.add`：在键盘高度上增加滚动视图底部安全区域。
- `.subtractExisting`：从键盘高度中减去现有底部安全区域。

如果外部代码修改了滚动视图基础边距，应调用 `captureCurrentInsetsAsBase()`，再让避让器继续
叠加键盘值。重新采集时，仍含键盘增量的底边保留原基线；显式替换的底边作为新基线。

宿主需要持有避让器。调用 `stop()`、释放避让器或为同一滚动视图创建新避让器时，会移除旧实例施加的键盘增量。`QuickLayoutScrollView` 在每次布局后自动检查当前容器几何，即使
窗口缩放没有产生新键盘通知，也会重新计算遮挡与安全区域。普通 `UIScrollView` 的宿主应在
`viewDidLayoutSubviews()` 或 `layoutSubviews()` 中调用 `avoider.refreshGeometry()`。
单纯滚动且避让量未改变时不会重新定位输入框。

## 诊断

```swift
QuickLayoutDiagnostics.isEnabled = true
QuickLayoutDiagnostics.reset()

let snapshot = QuickLayoutDiagnostics.snapshot()
print(snapshot.totalLayoutPasses)
```

诊断默认关闭，只应在调试或测试时启用。

## Demo 与测试

本地开发统一打开仓库根目录的 `QuickLayoutKit.xcworkspace`，在同一工作空间中管理
QuickLayoutKit Swift Package 和 Demo 工程：

```sh
open QuickLayoutKit.xcworkspace
```

选择 `Demo` scheme 运行示例应用；选择 `QuickLayoutKit` scheme 构建库或运行库测试。
工作空间同时提供 `ChatRegression`、`MediaBenchmark`、`RoomPK` 和
`VoiceRoomGiftEffects` 共享 scheme，用于对应功能的回归与性能验证。
Demo 通过本地路径依赖根目录的软件包，修改库源码会直接参与 Demo 构建。
工作空间的依赖版本记录在 `QuickLayoutKit.xcworkspace/xcshareddata/swiftpm/Package.resolved`；
根目录的 `Package.resolved` 用于独立使用 Swift Package 的场景。

Demo 的 AppLocalization 接入使用 `LocalizationUpdate` 和 UIKit 原生方向类型。
可选语言来自主资源包；窗口由 `SceneDelegate` 显式注册、同步和注销，协调器直接参与
语言切换事务，不再转发完成通知。独立预览宿主需要显式注册自己的窗口才能接收内容刷新。
iOS 17+ 由 Scene 的 `traitOverrides.layoutDirection` 传播方向，普通页面继承 traits；
iOS 15/16 则由窗口协调器同步语义边界和现有父容器／呈现控制器的 trait override。
导航容器在所有系统版本同步语义方向，局部固定方向仍由业务组件直接声明。
`Localization.applyBoundary(_:to:)` 仅用于旧系统的 App 自有边界，接受原生
`UISemanticContentAttribute`，不递归覆盖子视图。`.unspecified` 恢复 UIKit 继承，
与语言菜单的“跟随系统”不同；后者由 `LocalizationController` 重新解析支持的系统语言。
Demo 的 App 文案使用 `LocalizedLabel` 按有效方向解析 leading 文本对齐；显式居中、
代码 LTR 保持各自策略。`LocalizedTextField` 使用原生文本对齐，让表单输入、占位提示
及空文本光标统一跟随 leading；不改写草稿、Unicode 书写方向或选区。`LocalizedButton` 在方向变化时重新安装本按钮的配置，清除旧的
图文排列缓存。参数编辑用的 `LocalizedSlider` 保持外层控件身份与 `.unspecified`，
仅在方向变化且未拖动时重建内部原生 UISlider，并在轨道首次生成前设置这个内部控件
的语义方向；保留数值、范围、禁用状态和 valueChanged 转发。媒体时间轴仍使用独立的
播放语义。这些是已复现的控件渲染适配，不递归改写任意子视图，也不属于框架宿主的职责。
依赖初始方向与视口尺寸的展示逻辑使用 `viewIsAppearing(_:)`；它在视图加入层级、traits
更新后执行，并兼容到 iOS 13。不要在 `viewWillAppear` 提前读取方向后给子视图补写语义。
列表采用原生注册和布局 API；App 表单采用逻辑 leading 对齐，语言切换不重写草稿或选区。
用户文本的双向书写顺序仍交给原生文本系统。聊天和目录的阅读位置由 Demo 的 `CollectionReadingAnchor` 配合业务 ID 维护。

Demo 应用支持 iOS 15.0 及以上版本。`Chat` 功能使用 iOS 26 API，仅在 iOS 26
及以上显示入口；其他演示页面保留 iOS 15 兼容路径。Xcode 预览要求 iOS 17，聊天预览要求
iOS 26。当前 Demo 单元测试和 UI 测试目标的最低版本为 iOS 17；聊天相关用例在 iOS 26
以下明确跳过。iOS 15/16 的运行时兼容性需另用可运行该系统的设备或测试宿主验证，不能
以新系统上的构建或条件分支检查代替。

Demo 展示全屏集合视图根布局、背景与垂直滚动页面、外层垂直滚动与内层横向轮播、横屏和
安全区域、动态字体、等高卡片、列表自适应尺寸、运行时 LTR/RTL 切换、键盘避让和子控制器
包含关系。`SafeAreaPaddingViewController` 提供 10 种 `safeAreaPadding` 组合，并显示实时
安全区域与页面 frame；`ContentMarginsViewController` 分别验证内容和滚动指示器的
placement、覆盖顺序及 QuickLayout `nil` 契约。

运行 Swift Package 测试：

```sh
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme QuickLayoutKit \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

验证 Demo 构建：

```sh
Scripts/verify-demo-build.sh
```

Demo 的单元测试和界面测试通过工作空间中的共享 `Demo` scheme 运行，例如：

```sh
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

可用 `xcrun simctl list devices booted` 查看已启动的模拟器，将目标改为
`-destination 'platform=iOS Simulator,id=<UDID>' -parallel-testing-enabled NO`，在同一台设备上串行运行。
聊天输入和表单用例需要屏幕键盘。运行前在 Simulator 的 I/O → Keyboard 菜单中取消勾选
Connect Hardware Keyboard，测试后恢复原设置。横向视频草稿的尺寸测试使用内置素材。
另一个系统照片选择器用例需要首个可见视频为横向素材，未显示视频时会跳过。

编译、单元测试、界面测试、模拟器运行和真机验证属于不同验证层级，应分别记录结果。

## 二维几何查询与 iPhone Duo

### ArrangementView

`QuickLayoutKit.ArrangementView` 接收主、辅两块内容。容器使用 `.arrangementViewStyle` 选择排列方式，子内容通过修饰符表达尺寸偏好。

```swift
QuickLayoutKit.ArrangementView {
    stageView.resizable()
        .splitArrangementLayoutRatio(idealHorizontal: 0.54)
} secondary: {
    chatView.resizable()
}
.arrangementViewStyle(.split)
```

iOS 15 起统一使用 QuickLayout 自行排列主、辅内容；在 iOS 27.1 及以上还可以读取 UIKit 报告的活动分隔区。支持 `.automatic`、`.split`、`.overlay` 及自定义样式。完整签名、环境读法与兼容边界见 [ArrangementView API 对照](Docs/ArrangementView.md)。

### GeometryReader

`GeometryReader` 根据自身的实际几何构建内容，支持条件、循环和多个直接子元素：

```swift
GeometryReader { proxy in
    card.resizable()
        .frame(width: proxy.size.width * 0.5, height: proxy.size.height * 0.6)
}
.frame(height: 240)
```

它接受父布局的有限尺寸建议，未指定的轴使用 **10 点**理想长度；子内容不会撑大
Reader。多个直接子元素分别按顶部前缘叠放，RTL 时前缘位于右侧；默认不裁剪溢出。
放在垂直滚动内容中时，通常需要 `.frame(height:)`；只包一层 Reader 不会自动获得
整个滚动视口的高度。`.fixedSize()` 则使用 10 × 10 的理想尺寸。

闭包在主线程测量阶段执行，每次 Reader 测量生成完整内容节点树；不会在应用阶段再次
测量内容，业务视图直接挂在外层宿主。父布局（如 Grid）仍可能用不同建议多次测量。
`size` 和局部矩形立即对应本轮建议；安全区域、其他坐标空间及 Anchor 查询使用最近一次
已应用的快照，首次测量时按缺失信息回退。实际几何变化会使宿主在后续布局周期更新。
内容闭包应只返回布局声明，不执行挂载视图或修改业务状态等副作用。
Reader 使用现有不可变 `GeometryProxy` 快照，不提供 SwiftUI 的属性图或 `@State` 协调；
业务 UIView 应保存在控制器或宿主属性中，避免每次构建都创建新视图。需要捕获拥有该
Reader 的对象时使用弱引用，避免闭包循环持有。只需观察既有元素时使用 `.onGeometryChange`。

同时导入 SwiftUI 时，使用 `QuickLayoutKit.GeometryReader` 或
`QuickLayoutKitUIKit.GeometryReader` 区分同名类型。Demo 的 Geometry 页面包含
GeometryReader 场景，可调宽度并切换 LTR/RTL；另有“自适应网格”场景，用 Reader 的
可用宽度把 6 张卡片排成 1～4 列。卡片目标最小宽度为 104 点、间距为 12 点，
可通过宽度和内边距滑杆观察换列，末行保留空列，RTL 从右侧开始排列。

### 几何快照与变化观察

`GeometryProxy` 是布局应用后的不可变 `Sendable` 快照。`transform` 不访问实时 UIKit 状态，
可把几何数据转换为业务需要的 `Equatable & Sendable` 值；不要把不断变化的完整快照用于
不需要逐帧更新的业务。尺寸测量不会发送通知，首次应用会回调一次，后续只在转换结果变化时回调。

```swift
card.resizable()
    .onGeometryChange(for: CGRect.self) { proxy in
        proxy.frame(in: .named("content"))
    } action: { oldFrame, newFrame in
        // 首次调用 oldFrame == newFrame。
    }
    .coordinateSpace(.named("content"))
```

坐标空间支持 `.local`、`.global`、`.named(...)`、`.scrollView` 和 `.scrollView(axis:)`。
名称需要满足 `Hashable & Sendable`；最近的同名祖先作用域生效，纯布局元素也可以声明空间。
`frame(in:)` 将元素边界转换到目标坐标空间；`bounds(of:)` 则把目标空间边界转换回元素的局部空间。
找不到空间时，前者使用全局空间，后者返回 `nil`。全局空间以当前 UIKit 窗口为参考，窗口之间不互相解析。
QuickLayout 滚动容器使用声明的滚动轴，普通 `UIScrollView` 使用可滚动范围及对应 bounce 设置识别轴。
几何坐标使用 UIKit 的二维方向：x 向右、y 向下；当前元素的 `.local` 原点归零。
坐标查询不会因为 RTL 自动镜像。Anchor 的固定点/矩形使用来源坐标，单位点的 leading/trailing
遵循来源方向：UIView 使用有效 UIKit 方向，纯布局绑定使用 QuickLayout 方向。

原生 Anchor 不依赖 SwiftUI 的 Preference 系统。UIView 可以调用 `geometryAnchor(.bounds)`；
纯布局先保存一个稳定的 `Anchor<CGRect>(.bounds)`，再以 `.geometryAnchor(anchor)` 绑定元素。
在 `transform` 中使用 `proxy[anchor]` 或 `proxy.resolve(anchor)` 查询。下标要求来源仍在当前有效视图树中；
来源可能已卸载或迁移到其他窗口时使用 `resolve(_:)`，它会返回 `nil`。支持矩形、点、单位点和数组/可选 Source。
不要在每次 body 重建时创建新的 Anchor；旧快照冻结当时的坐标，不会随来源视图移动而变化。

```swift
let marker = Anchor<CGRect>(.bounds) // 由宿主持有
// body:
content.geometryAnchor(marker)
// onGeometryChange 的 transform 中：
let markerFrame = proxy.resolve(marker)
```

容器信息通过 `.geometryContainer(GeometryContainerValues(...))` 显式提供，该修饰符不修改绘制和布局。
每个字段分别使用最近的非 nil 祖先配置。`contentMargins` 未配置时，查询最近 UIKit 宿主的 `layoutMarginsGuide`；
这与滚动容器 `.contentMargins(..., for: .scrollContent)` 的配置入口不同，后者的既有行为保持不变。

| 查询 | 最低系统 | 原生数据来源 |
|---|---|---|
| `size`、`safeAreaInsets`、坐标空间、Anchor | iOS 15 | 已应用布局及 UIKit 视图树 |
| `containerCornerInsets` | iOS 26 | 显式声明的四角区域与当前元素的重叠；未提供时为零 |
| `concentricCornerRadii`、`concentricCornerRadii(in:)` | iOS 27 | 显式圆角或 UIKit 可确认的有效圆角；缺少来源时为 nil |
| `contentMargins(for: .container, edges:)` | iOS 27.1 | 声明的容器内容范围或宿主布局边距；未选择的边缘为零 |
| `reservedRegions(kind:options:layoutDirectionBehavior:)` | iOS 27.1 | UIKit 真实系统保留区域 |

圆角查询不读取私有屏幕参数，也不根据安全区推算设备圆角。原生同心圆角使用相邻边中较大的内缩距离，
结果限制在查询矩形短边的一半；它不实现 SwiftUI 任意 `Shape` 的几何推导。
容器圆角元数据以查询坐标中的点值使用，适合轴对齐容器；跨缩放或旋转容器时不保证系统形状的同心性。
UIKit 的有效圆角无法完整表达 SwiftUI 的窗口控件等系统角内缩，调用方需要时应显式提供元数据。
这些边界意味着调用形式和可用的二维几何语义对齐，并不保证所有 SwiftUI 系统容器返回完全相同的数值。

```swift
if #available(iOS 27.1, *) {
    canvas.onGeometryChange(for: [ReservedRegion].self) { proxy in
        proxy.reservedRegions(
            kind: .division,
            options: .includeInactive,
            layoutDirectionBehavior: .fixed
        )
    } action: { regions in
        // 根据 isActive 决定是否避让；frame 已包含 margins，不要再次 inset。
    }
}
```

`.occlusion` 表示遮挡，`.division` 表示分隔；默认只返回活动区域，`.includeInactive` 可以查询非活动区域。
区域 ID 映射系统的稳定值标识，不使用位置或数组下标。镜像默认在 RTL 下执行；`.fixed` 保留 UIKit 物理坐标，
`.mirrors(in:)` 指定执行镜像的布局方向。按物理坐标在 UIKit 上绘制区域时应使用 `.fixed`。

观察器会响应布局、安全区、方向、边距、窗口迁移、滚动及 Duo 区域变化。每个活动窗口共享一个显示链接，
用来发现祖先移动等未触发子视图布局的变化；几何不变时不会再次执行 transform，结果相等时不会执行 action。
进入后台或移除最后一个观察者后停止显示链接。action 造成的重入会合并到后续更新。

Demo 的“几何观察”入口提供坐标空间、Anchor、容器和 Duo 四组实验，支持调整内容宽度、边距、RTL 和查询选项。
容器场景使用显式数据；Duo 场景只展示真实系统结果，空列表表示当前画布没有相交的保留区域，不能据此推断设备没有该区域。
同时导入 SwiftUI 时，可使用 `QuickLayoutKitCore.GeometryProxy`、`QuickLayoutKitCore.Anchor` 等模块限定名消除同名类型歧义。
自动化结果、已知基线失败及设备姿态验证边界见 [二维几何验证记录](Docs/GeometryValidation.md)。

## 许可证

详见 [LICENSE](LICENSE)。

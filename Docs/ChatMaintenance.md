# Demo 私聊维护记录

2026-12-25 · 基线 [`07f2bb6`](https://github.com/astralchen/QuickLayoutKit/commit/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1) · [开发入口](../Demo/Demo/Features/Chat/README.md) · [正式合并结果](ChatDatabasePreMergeReview.md#p4-a1-正式合并结果)

当前使用账号隔离的 v5 数据库和 `MockIMProvider`，保留外部 IM 适配接口。聊天入口要求 iOS 26，代码仍在 Demo 目标内。维护时先找具体受影响的路径，再决定验证范围。

## P4-N 最终合并决策

2026-12-25，核对 [PR #3](https://github.com/astralchen/QuickLayoutKit/pull/3) 的基线 `316df36` 和候选 `cab29a8`。L-R1 已解决，验收后源码未变。建议授权后压缩合并，当前仍保留独立维护分支。详见[决策依据](ChatMaintenanceAcceptance.md#p4-n-最终合并决策)及 [Squash 提交说明](ChatMaintenanceAcceptance.md#n3-squash-提交说明)。

## P4-M 跨窗口删除与第二次审查

2026-12-25，[PR #3](https://github.com/astralchen/QuickLayoutKit/pull/3) 的 L-R1 已解决。修复提交 `fc44cec`。详见[分阶段验收](ChatMaintenanceAcceptance.md#p4-m-跨窗口删除与第二次审查)、[风险清单](ChatMaintenanceAcceptance.md#m5-发布与剩余风险)和[第二次审查](ChatMaintenanceAcceptance.md#m6-第二次正式审查)。

- 同一账号环境的所有窗口按联系人共用设置和整会话删除的提交顺序。保留窗口内的原顺序和退出等待。新增目录入口应在主线程同步登记任务，再异步提交。
- 删除成功清除旧设置，失败从主库恢复，清空记录保留设置。旧版复现 0/1，修正后 iPhone 14 模拟器 8/8、iPad 双场景 1/1。模拟后台、数据库版本、依赖及 Demo 场景配置不变。

## P4-L 维护版本与 PR 审查

2026-12-25，业务和测试代码以 `a374ff4` 为准。本轮整理文档并核对 [PR 验收范围](ChatMaintenanceAcceptance.md#p4-l-维护版本与-pr-审查)。继续使用模拟后台，不拆包，不合入主分支。

**首次审查发现 L-R1，M 阶段已修正**　同账号两个窗口交叉执行编辑与删除时，排队的设置可能越过另一个窗口的删除事务。重登后会话已隐藏，发新消息后旧备注及置顶重现。复现条件、临时测试及建议见[风险清单](ChatMaintenanceAcceptance.md#l3-验收证据与剩余风险)。本轮其他 5 项补测通过。

维护分支已推送并创建正式 [PR #3](https://github.com/astralchen/QuickLayoutKit/pull/3)。本轮未变更产品和测试源码。[正式审查](ChatMaintenanceAcceptance.md#l6-正式审查结论)建议先解决 L-R1，继续保留模拟后台。

## P4-K 主分支同步与集成验收

2026-12-25，`codex/chat-maintenance` 从 `849be69` 合入主分支 `316df36`，合并提交 `5a22427`。J-R1 已完成本次竖屏集成验证。详见[键盘与 Sheet 实测](ChatMaintenanceAcceptance.md#k3-键盘sheet输入栏与预览)和[剩余风险](ChatMaintenanceAcceptance.md#k5-分批验收与剩余风险)。

- 键盘展开后自定义 Sheet 的拖动起点、输入框避让与回弹分别核对。聊天照片面板使用系统 Sheet，另走实际短拖、换档、关闭、重开及切回键盘。
- 关闭预览后可以直接续写，离开聊天时不抢回焦点。应用切回前台时，UI 测试等原关闭按钮可点击后操作。
- 会话结束时关闭页面缩略图加载，取消在途任务并清理缓存。单个文件失效和内存警告仍允许重新加载。首批同一临时文件的 9 次读取失败在补测中未复现。
- iPhone 14 模拟器分批验证，按最后结果去重 19/19 通过。未扩展到全量回归、真机或性能复测。

## P4-J 维护分支阶段验收

2026-12-25，完成 [J1 至 J6 验收报告](ChatMaintenanceAcceptance.md)及[剩余风险清单](ChatMaintenanceAcceptance.md#j6-剩余风险与合并建议)。从 `96b3a8c` 审查维护侧 8 次提交、34 个文件和主分支独有的 4 个文件。10 个依赖版本与工作区锁文件一致，未发现需要删除的遗留文件。

- B-04 已复现并修正。窗口断开时，账号接管本窗口已排队的草稿及设置任务。正常退出先等待写入完成，再关闭原账号数据库。默认 Demo 仍为单场景。
- iPad 分栏转场期间若安全区占满列表宽度，保留上一次有效几何。后续有效布局仍恢复消息宽度和阅读位置。
- iPhone 14 与 iPad Pro 13 英寸模拟器分批验证，去重后 20/20 个方法通过，含 2 个 UI 方法。转场及日志的复核过程见[验证记录](ChatMaintenanceAcceptance.md#j5-验证记录)。当时尚未集成主分支的键盘和 Sheet 修复，后续见 [P4-K](#p4-k-主分支同步与集成验收)。

## P4-I 连发回执与长文缓存

2026-12-24，起点 `codex/chat-maintenance` 的 `b533c4b`。延续 P4-H 的[交互测试](../Demo/DemoTests/ChatScaleTests+Lifecycle.swift)和临时连发场景。每批先在独立账号完成 20 次普通进入、每次 5 段输入和 1 次发送，然后在另一会话预置 75 条短文和 1 条富文本，16 次进入后依次发送长文和短文。模拟后台关闭自动回复及额外延迟。单条从进入发送动作计到提交结束、输入清空、内容匹配且末条可见。整轮包含两次输入和最后的队列排空。P50、P95 均按向上取整的秩取值，单位毫秒。16 轮的 P95 等于最大值，各段嵌套，不能相加。

### I1 回执交错

- 定位批 `iBefore` 中第二条可见 P50 / P95 为 102.25 / 234.06。最慢一轮点击约 3 毫秒后开始处理状态刷新，94 毫秒结束本次同步渲染，166 毫秒才进入仓储入队，168 毫秒返回，171 毫秒开始渲染新消息。单看写入时间无法解释这次等待。
- 主对照原版 `iPair` 中，第二条可见前发生一次状态刷新的 13 轮 P50 为 110.12，两次刷新的 3 轮为 183.97。期间正文测量 P50 分别为 36.48、97.60。只刷新一次也可能慢，最慢一轮 267.76，包含 5 次长文边界计算。这里统计的是渲染回调和可见性检查的交错，未给回执另加延迟。

### I2 列表刷新

核查[会话渲染](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift)和[文本单元格](../Demo/Demo/Features/Chat/Views/Chat/TextBubbleCell.swift)。送达状态变化会改变进度、标签或重试区域的高度。保留串行列表提交、尺寸失效、原有定位与阅读锚点，继续用现有的正文相等检查跳过重复赋值。16 轮原版共配置 232 次，实际重写正文 184 次。第二条可见前 41 次长文边界计算中，14 次没有页内记录，另有 15 次因属性不同失效。短文和时间戳会占用原先限定的末 6 项，较早的长文还会参与布局。

### I3 复用率及内存

按视图自己的尺寸缓存未命中后，实际进入页内长文宽度查询的次数计算命中率。无页内记录的请求单列，不能算作命中。每次使用完整富文本属性和精确建议宽度匹配。

| 主对照，16 轮合计 | 原版 | 优化版 |
|---|---:|---:|
| 连发整轮命中 / 查询 | 64 / 194（33.0%） | 82 / 208（39.4%） |
| 第二条可见前命中 / 查询 | 4 / 31（12.9%） | 1 / 17（5.9%） |
| 整轮无记录的长文计算 | 40 | 0 |
| 整轮长文边界计算次数 | 170 | 126 |
| 整轮长文边界计算累计耗时 | 3425.27 | 2586.33 |
| 第二条可见前长文边界计算次数 | 41 | 16 |
| 轮次起止采样最多记录数 / 宽度数 | 3 / 8 | 6 / 17 |
| 采样最多快照 UTF-16 单元数 | 3564 | 9495 |

第二条单独的命中率下降，实际查询和重算次数也减少。整轮统计包含输入和回执处理，命中率不等同于第二条的耗时改善幅度。

计时结束后用 768 个单属性样本、每条 3 个宽度放大分配差异。用 `malloc_zone_statistics` 的在用字节增量除以样本数估算单版本成本。1184 个 UTF-16 单元时约 2812 → 2875 字节，8192 个单元时约 20724 → 20784 字节。两批释放后与起点的差值均小于 26 KiB（绝对值）。这项实验只测单版本，实际属性分段、双版本及分配器会影响结果。主对照中，轮次起止采样的最大快照正文量按每单元 2 字节折算约 7.0 → 18.5 KiB，附加对象另计。进程物理占用从长文组起点至每 4 轮分别为 54、115、123、123、97 MiB 和 54、93、118、91、115 MiB，含 UIKit、数据库和测试框架，无法直接归因于缓存。

### I4 局部调整

- [会话页](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift)倒序检查末 12 项，只为其中最近的 6 条合格长文保留记录。按富文本分段统计长度，超出限制提前退出，避免为筛选拼接整段正文。
- [正文宽度记录](../Demo/Demo/Features/Chat/Views/Chat/MessageBodyTextView.swift)在同一正文的两种属性之间切换时，保留最近使用的版本。每版最多 3 个宽度，超过 4096 个单元只留一版。每条仍限 8192 个 UTF-16 单元，每页最多 49152 个单元。正文、方向或环境变化会失效，视图只弱引用记录，高度继续由 UIKit 测量。无新增持久化数据。
- 由原有的 `DeliveryStatusView.configure` 统一设置和清空状态文字，移除单元格的重复写入，保留辅助功能、进度及失败重试。

### I5 低负载 Release 对照

Xcode 27.3、专用 iPhone 14 模拟器 iOS 26.5、同一工作区和 Demo 方案。核对 10 个依赖锁定版本，沿用[性能脚本](../Scripts/test-chat-performance.sh)源文件范围。arm64、Release、`-O`、全模块优化、`ENABLE_TESTABILITY=YES`、`ONLY_ACTIVE_ARCH=YES`，限定 3 个构建任务。两版使用相同的事件与计时边界，缓存内部计数按各自数据结构读取。临时内存实验首次编译遇到闭包返回类型推断错误，显式指定 `CGFloat` 后两版均采用相同实验。每次仅串行执行 `ChatScaleTests/repeatedConversation()`。

每秒记录主机负载，启动前连续 5 秒 CPU 空闲率最低 55%、平均至少 70%，最后的 1 分钟负载均值不超过 16。定位批运行中空闲率为 25%～72%。保存原版构建产物，优化版构建结束后相邻执行 `iPair` 和 `iAfter`。起测负载均值分别为 4.60、3.57，计时中空闲率分别为 43%～72%（平均 61.0%）、50%～72%（平均 65.5%）。未筛掉首次和慢样本。

| 主对照 P50 / P95 | 每版次数 | 原版 | 优化版 |
|---|---:|---:|---:|
| 普通首屏 | 20 | 226.43 / 289.97 | 195.15 / 242.04 |
| 普通短文发送 | 20 | 31.43 / 45.55 | 27.77 / 46.79 |
| 长文首屏 | 16 | 404.66 / 468.97 | 405.05 / 441.80 |
| 连发第一条可见 | 16 | 150.05 / 220.76 | 128.21 / 198.43 |
| 连发第二条可见 | 16 | 116.01 / 267.76 | 87.10 / 111.84 |
| 连发整轮 | 16 | 444.26 / 679.91 | 399.69 / 525.70 |

第二条和整轮 P50 分别下降 24.9% 和 10.0%。两次运行各有 13 轮在第二条可见前处理一次状态刷新，单看这组 P50 为 110.12 → 93.38。其余 3 轮原版均处理两次，优化版均未处理，回执交错分布变化会影响尾部，不能把最大值降幅直接归因于缓存。每轮到排空时都记录到两次发送和两次状态渲染。普通短文 P95 增加 1.24，长文首屏中位数基本持平。

**补测与限制**　因主对照优化版没有两次状态刷新都落在第二条可见前的样本，使用同一优化版测试包补测 `iRepeat`。起测负载均值 11.77，计时期间空闲率降至 15%～58%（平均 38.0%）。16 轮整轮命中 95 / 250（38.0%），无记录长文计算仍为 0。第二条 P50 / P95 为 158.24 / 348.27，整轮 601.37 / 745.81。其中 3 轮发生两次状态刷新，第二条 P50 为 210.56。最慢一次在第 2 和第 282 毫秒开始状态渲染，期间 5 次计算长文边界。该批负载与主对照差异较大，单列记录。高负载下仍会出现长尾，无法证明两次回执交错的耗时已稳定降低。

**交互回归**　4 批 Release 性能用例各 1/1，逐批检查 60 条消息确认、0 条草稿、普通页面和订阅释放，逐轮核对连发与回执次数。移除探针后，Debug 模拟器 `iVerify` 11/11，含 10 个单测和 1 个 UI 测试。覆盖[缓存版本与字数边界、动态字号、系统识别和宽度拟合](../Demo/DemoTests/ChatTextDetectionTests.swift)、[时间线淘汰与删除、快速回执和重试视图](../Demo/DemoTests/ChatMessageStatusTests.swift)、分页锚点与发送回底、长文菜单连续 8 次关闭后的气泡恢复。均为 0 跳过、0 运行时警告。未执行全量 UI、真机和真实 IM 测试。

**最终构建**　去掉临时探针后以相同参数执行 Release `build-for-testing` 通过，构建日志无编译警告，Demo 和 DemoTests 二进制均未检出本轮探针标记。

### I6 P4-D 至 P4-I 收尾

| 阶段 | 已验证的结果与适用范围 |
|---|---|
| D | 复核目录去重并定位首次返回和附件预览焦点风险。Debug 数据用于定位，不参与跨阶段计时比较。 |
| E | 保护返回入口和预览焦点，暂停离屏更新。单组 Release 记录首屏、输入、短发送 P95 为 472.54、17.34、206.43。 |
| F | 减少同步插入时的页面布局及重复正文测量。相邻 Release 对照中，普通发送 P95 从 210.69 降到 105.08。 |
| G | 复用多宽度测量，减少续写布局。长消息首屏 P50 从 515.82 降到 450.06，第二条可见仍有波动。 |
| H | 提前准备发送按钮并引入页内长文宽度记录。首次输入 P50 从 9.46 降到 4.58，第二条 P50 从 103.10 升到 141.66。 |
| I | 用连发阶段的实测查询、重算和属性切换情况调整记录范围。主对照普通进入、100 次分段插入、普通短发送的原用例 P95 分别为 289.96 → 242.04、7.05 → 5.60、45.55 → 46.79。与上表相邻探针存在微小计时差。 |

各阶段负载、采样和用例范围有区别，只使用同一阶段内的成对结果判断收益。至此结束这一轮针对模拟聊天布局的优化。保留普通发送尾部、回执交错和快照占用为后续观察项。若出现可重复的实际交互问题，再用对应场景定位，不继续扩大缓存或调整回执时机。

## P4-H 普通首屏、发送按钮与连续发送

2026-12-24，从维护分支 `14ccfa4` 开始。沿用 v5 数据库、`MockIMProvider` 与 Demo 目标。以下时间用毫秒表示，P50、P95 按排序后向上取整的秩取值。分段有嵌套，不能相加。每批 16 轮时 P95 就是最大值。

### H1 负载与样本

- Xcode 27.3，arm64，iOS 26.5 专用 iPhone 14 模拟器。先启动模拟器，编译和测试串行，不关闭其他项目的进程或设备。核对缓存中的 10 个依赖与锁文件。
- 参照[性能脚本](../Scripts/test-chat-performance.sh)，两版都使用同一工作区、Demo、Release、`-O`、全模块优化、`ENABLE_TESTABILITY=YES`、`ONLY_ACTIVE_ARCH=YES`、3 个构建任务和相同的测试源范围。保存原版产物，复测直接使用各版的 `.xctestrun`，关闭并行测试。两版的临时探针只缓冲事件名与单调时钟，结束后统一输出，不记录正文。普通段沿用[会话交互用例](../Demo/DemoTests/ChatScaleTests+Lifecycle.swift)，长短连发为本轮临时扩展。
- 每秒读取主机 CPU 空闲率和 1 分钟负载均值。起测前连续 5 个样本的空闲率最低 20%、平均至少 45%，最后一个负载均值不超过 16。启动后继续记录，主机负载仍可能突升。首批按本机单调时钟偏移对齐，负载仅用于批次判断。
- 每批在独立临时目录运行，关闭自动回复和模拟延迟。预置 40 条，20 次创建真实窗口内的会话页，等首批 38 条、草稿恢复和首屏展示完成。每次分 5 段插入多语文本，再发送、排空队列、关闭页面，检查控制器和订阅释放、最终 60 条确认、0 条草稿。计时不含应用冷启动。
- 同批另一会话预置 75 条短文与 1 条带粗体和斜体的长文。16 次进入，每次发送由中英阿文本、表情、网址、电话、金额和日期重复 16 次构成的长文，紧接着发短文。每条从点击处理入口计到提交结束、输入清空、末条内容匹配且可见，约每 5 毫秒检查。整轮从长文插入前计到两条发送后服务队列排空，包含两次输入，不等待全部动画结束。

### H2 普通首屏

首批基线的仓储读取 P50 / P95 为 0.41 / 0.56，首批历史同步提交为 145.18 / 185.37，列表提交完成回调到展示标志置位为 23.87 / 35.35。20 次进入共创建 412 个正文视图，累计到每次进入的创建时间为 26.25 / 35.09，配置单元格为 16.36 / 21.66，气泡布局为 51.40 / 64.76。优先减少视图重复配置和布局，保留分页、首屏两帧几何稳定判断及贴底逻辑。

### H3 首次显示发送按钮

首批首次输入的文字替换 P50 为 0.60，控件状态更新为 0.06，输入栏局部布局为 9.34。其中操作区为 6.47，发送按钮自身布局为 2.00。后续 80 次同状态输入没有再次触发该按钮布局。计时范围为程序调用 `insertContents` 的同步工作，无法据此推断逐键输入、玻璃效果合成或淡入动画完成时间。单独核对控制器创建和进入至首次输入结束的耗时，观察提前布局的成本。

### H4 连发与回执

首批基线最慢的一次第二条发送为 402.10。点击后约 3 毫秒开始处理上一条的状态刷新，约 193 毫秒进入新消息渲染，约 258 毫秒再次收到状态刷新。这段时间正文测量累计 220.82。同一视图已有尺寸缓存，单元格复用和重建仍会反复测量上一条长文。回执和发送存在交错，不能将整个等待时间归给数据库或某条回执。

### H5 局部优化

- [正文视图](../Demo/Demo/Features/Chat/Views/Chat/MessageBodyTextView.swift)合并后一次设置系统识别类型。[文字气泡](../Demo/Demo/Features/Chat/Views/Chat/TextBubbleView.swift)直接写入最终富文本，边界和尖角方向相同时复用遮罩。空尺寸和重用时重置几何。
- [输入栏](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Configuration.swift)配置时按现有操作区尺寸预布局尚未挂载的系统发送按钮。保留原有挂载时机、淡入淡出、焦点及键盘处理。
- [会话视图](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift)只为时间线末 6 项中长度为 256 至 8192 个 UTF-16 单元的文本保留页内记录。每条至多保留一个富文本快照和 3 个精确建议宽度下的边界宽度。属性、正文、方向或特征环境改变时重新测量，重建视图仍由 UIKit 拟合高度。代价是页面存续期内额外持有有限的正文副本。视图弱引用记录，消息删除、移出尾部或页面释放会解除持有，不增加落盘数据。保留原发送、回执和列表刷新顺序。

### H6 同条件对照与验收

下表按实际运行顺序列出全部批次，均为同一个 Release 用例，每批 1/1 通过，0 跳过、0 运行时警告。每批 16 轮连发均有 2 次发送渲染和 2 次状态渲染。前三批主机空闲率差异大，hB 中途 4 个样本为 0%，hB2 有 30/31 个为 0%。因此只补测了最后一组原版和优化版，使用这组负载最接近且无满载采样的结果做主要对照。所有批次保留首次进入和慢样本，不合并不同负载的分位数。

| 批次 | 起测负载 | 计时期间 CPU 空闲率范围 / 均值 | 普通首屏 P50 / P95 | 首次输入 P50 / P95 | 连发整轮 P50 / P95 |
|---|---:|---:|---:|---:|---:|
| hA 原版 | 15.71 | 34–68% / 55.0% | 226.72 / 290.80 | 10.48 / 12.51 | 556.18 / 773.76 |
| hB 优化 | 15.35 | 0–62% / 35.9% | 212.15 / 243.09 | 4.98 / 5.52 | 599.17 / 723.61 |
| hB2 优化 | 9.57 | 0–1% / <0.1% | 327.88 / 463.52 | 7.36 / 11.20 | 812.78 / 1068.99 |
| hA2 原版 | 15.87 | 56–76% / 70.0% | 196.17 / 212.16 | 9.46 / 11.17 | 546.51 / 726.14 |
| hB3 优化 | 10.11 | 58–73% / 68.3% | 195.76 / 223.42 | 4.58 / 5.42 | 493.21 / 651.73 |

| 场景 | 每版次数 | hA2 P50 / P95 | hB3 P50 / P95 |
|---|---:|---:|---:|
| 控制器创建 | 20 | 6.82 / 7.48 | 6.21 / 9.33 |
| 首批历史同步提交 | 20 | 119.14 / 131.64 | 121.36 / 138.94 |
| 首次输入操作区 | 20 | 5.47 / 6.62 | 2.96 / 3.52 |
| 其中发送按钮布局 | 20 | 2.10 / 2.44 | 0.01 / 0.02 |
| 开始进入至首次输入结束 | 20 | 205.51 / 222.09 | 200.43 / 228.00 |
| 同状态续写 | 80 | 1.50 / 1.85 | 1.49 / 1.92 |
| 普通发送可见 | 20 | 28.54 / 30.91 | 27.86 / 33.74 |
| 长文首屏 | 16 | 431.03 / 477.99 | 419.30 / 467.12 |
| 连发第一条可见 | 16 | 173.29 / 349.48 | 146.09 / 262.16 |
| 连发第二条可见 | 16 | 103.10 / 352.37 | 141.66 / 238.27 |
| 整轮正文测量累计 | 16 | 312.76 / 433.65 | 258.47 / 347.45 |

- 普通首屏中位数基本持平，P95 增加 11.26，主对照两批的最慢样本均为首次进入，562.08 → 422.04。优化缩短了首次输入的同步布局。计入控制器创建后，进入至首次输入结束的中位数下降 5.08，P95 增加 5.91。普通发送 P95 也略升，未证明这些路径稳定提速。
- 两条连发整轮中位数下降约 9.8%，16 轮边界计算或查询的总时间从 4310.66 降到 3374.83。第二条的 P95 下降，中位数上升 38.56，均值从 121.35 升至 151.10。第二条可见前重叠两次状态渲染的轮数从 2 增至 4，期间正文测量 P50 从 37.01 升到 64.23。样本不足以确定因果，保留为后续跟踪项。没有延迟回执、合并消息或调整显示条件。

**定向回归**　移除临时探针后，Debug 模拟器 `hVerify` 通过 13/13，含 11 个 Swift Testing 测试和 2 个 UI 测试。首屏覆盖空会话、1 条和 60 条。另检查首次切换与快速清空、键盘和输入焦点、长文菜单、收发方向、动态字号、系统识别与复用、快速状态刷新。新增测试覆盖[宽度、属性和长度限制](../Demo/DemoTests/ChatTextDetectionTests.swift)及[回执复用与删除释放](../Demo/DemoTests/ChatMessageStatusTests.swift)。修正测试中弱引用的可变性编译警告后，`hCache` 单项复测 1/1。两份结果均无跳过和运行时警告。未跑全量 UI、真机或真实 IM 测试。

**最终构建**　按相同 Release 参数重新执行 `build-for-testing` 通过，构建日志无编译警告。确认 Demo 和 DemoTests 二进制均已移除临时计时标记。

## P4-G 首屏、长消息与输入栏布局

2026-12-24，从维护分支 `37723b3` 开始。保留 v5 数据库、模拟后台和 Demo 目标。前后两版用相同的临时计时点记录阶段和单调时钟，结束后统一输出，不记录正文。下文用毫秒表示时间，P50 和 P95 按样本排序后向上取整。各阶段有嵌套与并行，分位数不能相加。

### G1 首屏

复用[交互用例](../Demo/DemoTests/ChatScaleTests+Lifecycle.swift)的真实窗口，先准备 40 条消息，随后 20 次创建会话页，每次等首批 38 条消息、草稿恢复和首屏展示都完成。这是同一进程内进入会话，不含应用冷启动。

| 优化前的分段 | P50 | P95 |
|---|---:|---:|
| 开始至控制器创建完成 | 6.38 | 9.75 |
| 开始至窗口挂载完成 | 9.74 | 15.46 |
| [仓储读取](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift)，含行转换 | 0.39 | 0.60 |
| 开始至时间线首次回传 | 28.66 | 80.65 |
| 首批历史同步提交 | 147.60 | 192.93 |
| 从提交开始至列表完成回调 | 164.11 | 233.97 |
| 完成回调布局结束至首屏可见标志置位 | 24.00 | 30.82 |
| 完整进入 | 226.71 | 340.24 |

[首屏控制器](../Demo/Demo/Features/Chat/Views/Chat/ConversationInitialPresentation.swift)在 20 次进入中采样 40 次。保留连续两帧几何一致和贴底判断。首批列表提交和布局是主要耗时，查询、分页条数、可见性门槛均保持原样。

### G2 长消息

在同一隔离账号的另一会话预置 75 条短文和 1 条含粗体与斜体的长消息。每组追加 8 轮，长文由中文、英文、阿拉伯文、表情、网址、电话、金额和日期组成，重复 16 次。保留系统识别。长消息首屏每轮正文测量累计 P50 为 259.73，其中富文本边界计算 225.50，UITextView 拟合 33.86。在这段数据上没有将系统识别单独计时，不能把耗时归因于某类识别器。

另用缩短的 Debug 诊断 `widthProbe` 核对缓存未命中时的建议宽度与编辑失效。相同视图在一次文本编辑期间会反复遇到 268.5、1、248 等不同宽度，切回时原先的单条记录已被覆盖。宽度是观测值，代码不依赖设备或这些数值。诊断不参与 Release 对照。

### G3 输入栏

100 次同步批量插入按每轮首段和后四段拆开。首次由麦克风切换到发送按钮时，20 个样本的输入栏内部布局 P95 为 13.89，随后父视图布局为 0.15。其余 80 个样本分别为 1.35 和 0.03。两组均未在该区间触发消息列表布局。长文首次插入会改变高度并调整消息区，8 轮中高度测量 P50 为 9.97，同步列表布局累计 P50 为 66.37。

### G4 分页与连续发送

每轮长消息首屏结束后加载更早记录，窗口从 38 条扩至 58 条。等待模型与列表更新，再依次跳到第 23、8、32、16 号索引并回到底部，每步执行布局。随后先发送长文，再紧接着发送短文，每条均等待正文匹配、输入栏清空、提交结束且消息可见，最后排空队列。快速跳转测量的是非动画定位与同步布局，真实拖动和重试另由 UI 用例覆盖。

### G5 局部优化

- [正文测量](../Demo/Demo/Features/Chat/Views/Chat/MessageBodyTextView.swift)每个视图最多保存三种精确建议宽度的结果。超限时移除最早写入的一项。文本存储完成编辑、环境特征或方向改变时清空本视图全部记录。缓存不持有正文、附件或其他会话。
- [输入栏](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Rendering.swift)在空闲、无附件或媒体、无录音提示的文字编辑中更新占位符、发送权限和辅助功能。只有可发送状态变化时才主动请求操作区重新布局。保留真实高度变化、草稿和选区处理，涉及内联附件的编辑（含删除最后一张卡片）及其他模式仍走完整更新。

### G6 Release 对照与回归

同一台 `QLK-H-Chat14`（iPhone 14、iOS 26.5 模拟器），Xcode 27.3，QuickLayoutKit 工作区的 Demo 方案，arm64 Release、`-O`、全模块优化、`ENABLE_TESTABILITY=YES`、`ONLY_ACTIVE_ARCH=YES`、3 个构建任务。两套缓存均核对 10 个依赖的锁定版本及检出状态。按[性能脚本](../Scripts/test-chat-performance.sh)的源文件范围在同一 DerivedData 构建，两版使用相同探针与临时长文扩展。用各自的 xctestrun 串行运行 `ChatScaleTests/repeatedConversation()`。临时账号、无模拟延时、关闭自动回复，约每 5 毫秒检查可见条件。

首轮长消息改善，普通输入和连续第二条消息结果不一致，因此保留两版安装包，各复核一次。四次依次为 `gBefore`、`gAfter`、`gCheck`（原版）、`gFollow`（优化版）。每次 1/1，0 跳过、0 运行时警告，普通段逐次检查页面和绑定释放、60 条消息确认及草稿清空。另有 `widthProbe` 1/1。下表按版本合并原始探针样本，包含首次进入和所有慢样本，不对各轮的 P95 求平均。

| 指标 | 每版次数 | 原版 P50 / P95 | 优化版 P50 / P95 |
|---|---:|---:|---:|
| 普通首屏正文测量累计 | 40 | 28.62 / 37.12 | 19.20 / 26.51 |
| 普通首屏完整进入 | 40 | 255.71 / 340.24 | 258.16 / 557.30 |
| 短文首段插入 | 40 | 11.19 / 15.16 | 11.72 / 31.38 |
| 短文续写的输入栏内部布局 | 160 | 0.98 / 1.73 | 0.71 / 1.17 |
| 短文所有批量插入 | 200 | 2.35 / 13.52 | 1.87 / 12.85 |
| 普通短文发送至清空且可见 | 40 | 36.10 / 69.45 | 34.68 / 118.47 |
| 长消息会话首屏 | 16 | 515.82 / 666.02 | 450.06 / 634.40 |
| 向前分页 | 16 | 303.71 / 441.63 | 271.93 / 396.47 |
| 快速跳转并回底 | 16 | 462.44 / 664.09 | 380.85 / 527.00 |
| 长文插入 | 16 | 99.88 / 164.35 | 78.98 / 125.27 |
| 长文发送至清空且可见 | 16 | 233.90 / 383.45 | 207.71 / 366.08 |
| 紧接长文的第二条短文发送 | 16 | 145.94 / 222.06 | 190.24 / 247.54 |

普通首屏实际重测从 4,444 次降至 2,594 次，长消息首屏 604 → 446，分页 955 → 596，快速跳转 5,195 → 3,102。两版每轮长短连发均观察到两次发送和两次回执刷新。没有合并、跳过或延后回执。

**仍需跟踪的波动**　普通首屏四次独立运行的 P95 依次为 340.24、325.09、321.70、557.30。最后一组第 12 轮约在第 33 毫秒结束读取，第 56 毫秒开始提交，第 395 毫秒同步返回，第 506 毫秒进入完成回调，第 557 毫秒满足进入条件。同一轮输入首段与短发送也偏慢。这些数据不能证明普通首屏、首次按钮切换或普通短发送的尾部已改善。正文测量只是首屏开销的一部分。保留原按钮挂载、交叉淡入淡出与首帧贴底规则。

第二条短文的可见时间有时包含上一条的回执处理。逐轮对照中，两次原版 P50 为 158.38、133.43，优化版为 191.60、123.41，方向不一致。长消息组每版仅 16 个样本，P95 等于样本最大值。结果仅描述本机模拟器，不推断真机表现。

### 定向交互回归

移除所有临时计时与长文诊断后，Debug `gVerify` 通过 13/13（11 个宿主方法和 2 个 UI 方法），0 跳过、0 运行时警告。新增交替宽度测试首轮有一处冗余非空断言的编译警告，删除该断言后单独运行 `gRecheck` 1/1，未再报告该警告。

- [正文测试](../Demo/DemoTests/ChatTextDetectionTests.swift)在交替宽度下对照新视图的尺寸，覆盖修改字体、正文替换、复用、系统识别标记、大字号和左右方向。
- [输入测试](../Demo/DemoTests/ChatComposerFocusTests.swift)覆盖键盘空白、续写、退格、占位符、发送权限、辅助功能、焦点及批量换行。另测按钮交叉淡入淡出、快速清空、听写与提示打断、组合输入及删除附件。
- [历史测试](../Demo/DemoTests/ChatHistoryTests.swift)覆盖 0、1、60 条消息首次可见时贴底，向前分页保留阅读位置、发送后回到底部。
- [键盘 UI](../Demo/DemoUITests/ChatAttachmentPreviewUITests.swift)覆盖四行展开、删除、再次展开并发送后的高度和键盘。[分页 UI](../Demo/DemoUITests/ChatHistoryPaginationUITests.swift)从正常入口快速下滑，触发首次失败、显式重试、加载更早一页、到达历史尽头并发送，检查消息可见且可点。

最后使用移除计时点后的源码和同一组 Release 参数重新构建，`gFinalBuild` 通过。核对应用和宿主测试可执行文件均无临时计时标记，未将本次构建计入性能结果。

## P4-F 输入、发送与渲染性能

2026-12-24，维护分支基线 `7fe1fa2`。专用 iPhone 14 模拟器 `QLK-H-Chat14`、iOS 26.5。使用相同的临时计时点，按单调时钟记录阶段和时间，结束后统一输出。没有记录消息文本。下文 P50/P95 均取排序后向上取整的样本，单位为毫秒。阶段存在嵌套、异步交错，不能相加。

### F1 批量输入

[交互基准](../Demo/DemoTests/ChatScaleTests+Lifecycle.swift)每轮向真实窗口中的输入栏连续插入五段文字，包含中文、英文、阿拉伯文和表情。测量的是 `insertContents` 同步耗时。键盘逐键输入走另一条委托路径，不能从这组数推算打字延迟。

| 基线 100 次 | P50 | P95 |
|---|---:|---:|
| 事务准备至 UITextInput 替换完成 | 0.93 | 2.60 |
| 属性写入和选区更新 | 0.06 | 0.19 |
| 附件核对与恢复输入样式 | 0.06 | 0.15 |
| 测量正文和高度上限 | 0.22 | 0.97 |
| 按钮与占位符更新 | 0.15 | 0.38 |
| 草稿变更回调，不含异步写盘 | 0.05 | 0.13 |
| 高度通知回调，含消息区布局 | 1.95 | 19.07 |

[批量插入](../Demo/Demo/Features/Chat/Views/Composer/ComposerView+Editor.swift)测量完文字后还无条件调用 `refreshRecordingHintLayout()`。100 次插入全部触发高度回调，其中页面布局 P95 为 18.99。原生键盘的 `textViewDidChange` 已按实际高度通知。

### F2 发送与观察

| 基线 20 次 | P50 | P95 |
|---|---:|---:|
| 点击处理同步返回 | 0.20 | 0.43 |
| 点击至进入消息仓储，含草稿排队和任务调度 | 4.77 | 33.11 |
| 入队调用，含等待写连接和事务提交 | 2.07 | 5.43 |
| 其中 SQLite 写事务闭包 | 0.88 | 1.69 |
| 入队返回至绑定收到首份变化 | 0.07 | 4.07 |
| 点击至绑定收到首份变化 | 8.77 | 43.88 |
| 检查快照并清空已提交的输入栏 | 2.74 | 4.79 |
| 首份变化至清空且末条可见 | 130.81 | 211.45 |

[提交](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift)与观察分别调度。首份变化后的区间还包括主线程排队、列表更新、草稿清空和可见性检查。保留草稿版本保护、入队事务和观察顺序。

### F3 回执和列表

基线 20 次发送在排空前观察到 20 次 `sentMessage` 和 20 次 `messageStatus`。窗口内重新生成展示状态的全部 100 次调用 P95 为 0.52。发送与回执的 [render](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift) 同步调用 P95 分别为 152.32 和 114.03。它们包含列表提交和同步布局工作，不代表 GPU 绘制时间。回执可能在可见性检查之后才处理。

ListKit 按行身份和内容变化刷新，回执可能让上一条的状态消失，或改变重试入口与高度。保留串行差异提交、阅读锚点和末尾跟随。未修改时间线生成规则。正文未变时气泡原本就保留系统识别结果，但每次拟合仍会重新计算富文本边界并调用 UITextView 测量。

### F4 多会话资源

[分栏](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift)按联系人保留会话，当前有五个联系人。每个页面的[图片加载器](../Demo/Demo/Features/Chat/Support/MediaImageLoader.swift)按解码字节限制缩略图为 16 MiB，原图不入此缓存。五个页面的预算相加为 80 MiB，不代表进程占用。释放会话会取消请求并清缓存，内存警告也会清缓存。保留切换时的草稿和页面复用策略。

### F5 局部优化

- 纯文字批量插入仍执行原生替换、选区、草稿和控件更新。仅实际高度变化通知页面。插入前后任一侧存在内联附件时完整刷新，覆盖替换最后一张卡片的情况。
- [正文视图](../Demo/Demo/Features/Chat/Views/Chat/MessageBodyTextView.swift)只保存最近一次测量结果，比较宽度、环境特征和方向。自身文本存储完成编辑时失效，包括只改属性。测量始终按无限高度拟合，不缓存正文副本或整行高度。

### F6 同条件 Release 对照

两版均使用 Xcode 27.3、QuickLayoutKit 工作区的 Demo 方案、arm64 模拟器 Release、`-O`、全模块优化、`ENABLE_TESTABILITY=YES`、`ONLY_ACTIVE_ARCH=YES`、3 个构建任务和同一份 DerivedData。核对 10 个依赖的锁定版本，沿用[性能脚本](../Scripts/test-chat-performance.sh)的源文件范围。两版先构建，再用各自的 xctestrun 单独串行执行 `ChatScaleTests/repeatedConversation()`，不与本轮其他构建或测试并行。首次临时探针使用了部署下限以上的锁，编译未通过。换用 NSLock 后，两版采用相同探针。

F1 至 F3 使用首次基线 `before` 定位。期间主机有其他任务，为减少负载变化的影响，保留原测试包，在优化版构建完成后连续执行 `beforePaired` 和 `after`。对照使用这两轮，另列首次基线，不合并样本。

| 指标 | 首次基线 P95 | 对照基线 P50 / P95 | 优化后 P50 / P95 | 相邻两轮 P95 降幅 |
|---|---:|---:|---:|---:|
| 进入会话，20 次 | 543.69 | 470.58 / 537.34 | 325.28 / 405.80 | 24.5% |
| 批量插入，100 次 | 21.13 | 3.82 / 25.58 | 2.76 / 15.43 | 39.7% |
| 发送至输入栏清空且末条可见，20 次 | 271.01 | 115.02 / 210.69 | 43.81 / 105.08 | 50.1% |
| 发送列表同步提交，20 次 | 152.32 | 97.87 / 148.34 | 31.34 / 47.98 | 67.7% |
| 回执列表同步提交，20 次 | 114.03 | 75.96 / 102.75 | 23.04 / 31.46 | 69.4% |

前三项 P95 沿用原基准的计时边界，P50 和分段数据取相邻探针，存在微小取时差。同行插入的页面高度回调由 100 次降至 0 次，草稿回调和高度测量各保留 100 次。仍会布局输入栏及其父视图，这一段优化后 P95 为 13.28。前后均有 20 次发送和 20 次回执渲染。

每组以 40 条消息起步，使用临时账号、零模拟延时、关闭自动回复，按 5 毫秒间隔检查可见性。每组 20 次打开后页面和绑定都释放，结束时确认 60 条消息、0 草稿。三次运行均 1/1，0 跳过、0 运行时警告。进程物理占用从起点至每五次的样本分别为 `52/68/72/75/76`、`58/73/77/77/79`、`66/75/76/77/77` MiB。只确认本轮对象释放，不能由这些样本断言内存下降。模拟器负载、异步调度和样本量会影响尾部耗时，这些结果不代表真机、网络或线上分位数。

移除计时点后用 Debug 运行 `verify`，10 项宿主和 2 项 UI 共 12/12，0 失败、0 跳过、xcresult 运行时警告 0。日志有 Xcode 调试器版本查询 `noURL` 提示，未发现窗口展示、转场配对或 SQLite 文件使用中被移除的诊断。

- [输入栏窗口](../Demo/DemoTests/ChatComposerFocusTests.swift)核对纯空白不可发送、追加中文与表情、英文替换选区、草稿回调及高度增减。原有内联附件顺序、富文本发送重置测试通过。
- [正文测量](../Demo/DemoTests/ChatTextDetectionTests.swift)覆盖同宽修改字体、替换与清空正文、识别标记、左右方向、宽窄切换和复用。另测动态字号与快速回执移除上一条的状态。
- [图片缓存](../Demo/DemoTests/ChatMediaPipelineTests.swift)用临时生成的 PNG 验证切换复用、删除只清目标会话、退出账号清余下缓存。保留加载器引用检查主动回收，同时复核合并请求、取消与内存警告。
- [键盘 UI](../Demo/DemoUITests/ChatAttachmentPreviewUITests.swift)验证四行输入、删除收回、再次展开并发送，输入栏底边保持对齐、发送后键盘仍在。[消息菜单 UI](../Demo/DemoUITests/ChatMessageMenuUITests.swift)连续开合 8 次，关闭后逐次核对正文、位置和蓝色气泡覆盖比例。检查的是关闭后的稳定帧，不覆盖动画的每一帧。

最后以同一组 Release 参数从移除探针后的源码重新构建，`cleanSource` 通过。确认应用和宿主测试可执行文件均不含临时计时标记。此步只验证构建，不计入性能样本。

## P4-E 返回、预览与离屏更新

2026-12-24，基线 `d1e5da2`，专用 iPhone 14 模拟器 `QLK-H-Chat14`、iOS 26.5。真实 UI 走 Debug 隔离账号，性能测试单独使用 Release。两套构建均核对 10 个依赖的锁定提交与检出状态，沿用单次构建的宏和插件验证参数。模拟器测试串行执行。

### E1 首次返回

P4-D 录屏中返回按钮出现按压态，详情仍在。新增检查沿用[首次打开 Alex 用例](../Demo/DemoUITests/ConversationNavigationUITests.swift)，进入详情后只点一次原生返回按钮，依次检查输入框退出、原会话行和聊天标签可点。失败时附上返回后的截图。原应用在 `e12` 中通过，未复现上轮偶发失效。

[分栏控制器](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift)在选择会话及页面显示完成时都会更新导航栏。此前窄屏每次都向 UIKit 设置空的前缘按钮数组。现在只在发现聊天侧栏按钮时撤下它，其余情况沿用原生返回区域。未替换系统返回按钮、手势或导航栈。此项减少了不必要的写入，尚无证据证明重复写入就是 P4-D 失效的原因。

### E2 预览关闭与焦点

- [草稿 UI 用例](../Demo/DemoUITests/ChatAttachmentPreviewUITests.swift)分别验证图片正常关闭、文档按 Home 后重新激活再关闭。首轮 `e12` 在按 Home 后立即断言后台状态失败，尚未检查键盘。改为等待系统确认应用已进入后台，`probe` 两个场景均通过。用例先确认预览关闭，再检查键盘、原文及不重新点按输入框即可续写 `Keep draft next`。
- [窗口用例](../Demo/DemoTests/ChatAttachmentPreviewTests.swift)在预览期间切走聊天，发现原关闭回调会在离开时短暂重新开始编辑，随后输入框又结束编辑。只看最终键盘状态会漏掉这次焦点变化。该场景与正常从后台返回后主动关闭分开验证。

### E3 Release 交互测量

使用[性能脚本](../Scripts/test-chat-performance.sh)的 Release 测试源文件范围、`ENABLE_TESTABILITY=YES` 和独立账号。编译依赖期间完成局部修复，确认 Demo 编译时已包含本轮 4 个业务文件。构建结束后串行执行 [repeatedConversation](../Demo/DemoTests/ChatScaleTests+Lifecycle.swift)，`e3` 1/1，0 跳过、0 运行时警告。

| 计时边界 | 样本 | P95 毫秒 |
|---|---:|---:|
| 创建详情至 38 条首屏呈现、草稿恢复 | 20 | 472.54 |
| 同步插入一段文字或表情 | 100 | 17.34 |
| 触发发送至输入清空、末条可见 | 20 | 206.43 |

单个进程内反复创建窗口中的详情，服务使用关闭自动回复、无额外延迟的 `MockIMProvider`。20 轮每轮结束均确认页面和时间线绑定弱引用释放。起点及每五轮进程占用依次为 67、73、78、80、77 MiB。40 条预置与 20 条新消息全部确认，草稿表为空。末次占用比起点高 10 MiB，现有数据不足以归因为泄漏。进入耗时不含应用冷启动，发送计时结束于本地可见。输入采样只涵盖同步插入，无帧耗时分解。这里没有同构建条件的修改前对照，不据单组数值判定提速或退化。

### E4 离屏订阅

[双会话用例](../Demo/DemoTests/ChatSynchronizationTests.swift)在同一导航栈中从 Lin 切到 Chen。让两页依次收到开始、结束、再开始输入的提示，每次等到前台页观察到对应状态。再通过仓储向离屏会话写入一条消息，确认仍能收信。计数范围仅为 Lin 的 `messageStatus` 渲染回调。

### E5 局部修复

- [预览关闭](../Demo/Demo/Features/Chat/Controllers/ChatViewController+AttachmentPreview.swift)沿用现有预览代次。切换会话、移除文档草稿或退出已使本次请求失效时，只清理预览引用，跳过旧选区和焦点恢复。
- [页面](../Demo/Demo/Features/Chat/Controllers/ChatViewController.swift)在即将显示时订阅输入提示，完全消失后再取消。重进时[绑定层](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift)从服务接收当前快照，内容相同则不发布。翻页不再启动输入提示订阅。消息观察、回执、草稿与阅读位置仍沿用原有生命周期。

| 专项观察 | 修改前 `probe` | 修改后 `verify` |
|---|---:|---:|
| 离开文档预览期间额外开始编辑 | 1 次 | 0 次 |
| 离屏期间的输入提示渲染 | 3 次 | 0 次 |
| 包含返回后当前提示在内的累计渲染 | 3 次 | 1 次 |

修改前两个新增用例均失败。修改后两个用例均通过，离屏收信及返回时仍在输入的状态也已核对。同批还验证了会话切换删除和 6 个宽度下的详情、草稿、设置与侧栏按钮。此处的两个详情共用同一窗口，未模拟系统销毁多个 Scene。

### E6 定向回归

`verify` 4 项宿主、2 项 UI 共 6/6，0 跳过。日志可核对两次直接续写、一次 Home 与应用激活。再以同一个 Debug 测试包执行 `back` 两轮，每轮均独立启动、进入 Alex、只点击一次系统返回按钮并通过。合计修改后 3 次首次返回都通过。两个结果包均无运行时警告，日志未发现窗口展示失败、转场未配对和使用中的 SQLite 文件被删除。模拟器有系统启动指标与输入候选诊断，未用于本轮性能计算。

回归脚本自动发现两个新增方法，宿主清单 501 个方法，UI 清单仍为 102 个方法。本次没有执行全量测试、真机或双 Scene 专项。P4-D 的 Debug 采样和 P4-E 的 Release 采样应分开看，不能据二者的差异推算优化比例。

## P4-D 交互与性能审查

2026-12-24，从维护分支 `836c15c` 开始。先用 Debug 构建和独立账号走真实 UI 流程，再用宿主用例检查界面上无法直接判断的阅读位置、释放时机、回执和通知次数。使用 iPhone 14 模拟器、iOS 26.5，核对了锁文件中的 10 个依赖版本。沿用单次构建的宏及插件验证参数，未改依赖配置。

### 审查范围

| 阶段 | 实际交互 | 对应实现与判断依据 |
|---|---|---|
| D1 | 首次打开 Alex、返回、切换和重新打开会话 | [ChatSection](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) 按联系人复用详情。切换时保留草稿，删除时结束该会话。测量关闭释放时区分仍由目录持有的页面和已结束的页面。 |
| D2 | 向上翻历史、故障重试、到顶后继续拖动、发送回到底部 | [时间线](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift)首屏 38 条，每页 20 条，窗口上限 238 条。[翻页逻辑](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift)在加载中拦截重复请求。阅读位置按原消息相对视口的纵坐标核对。 |
| D3 | 输入文字、打开图片与文档草稿、关闭后继续编辑 | [草稿协调器](../Demo/Demo/Features/Chat/Support/ChatDraftCoordinator.swift)对普通输入防抖 300 毫秒。目录先接收本地快照，清空和离开时及时提交。重点核对原文与键盘焦点。 |
| D4 | 发送失败、长按重试、再次打开菜单 | [消息操作](../Packages/ChatKit/Sources/ChatStorage/ChatConversationActions.swift)按会话和消息身份检查失败状态。分开检查本地显示、待发完成和模拟回执。 |
| D5 | 图片和文档预览、视频横滑、缩略图选页、隐藏控件 | [预览控制器](../Demo/Demo/Features/Chat/Controllers/AttachmentPreviewController.swift)在翻页时暂停原图加载，仅允许稳定当前页加载原图。包内大图单独检查释放及缩略图缓存。 |
| D6 | 置顶、筛选未读、标记已读、删除、按名称搜索后重开 | [列表](../Demo/Demo/Features/Chat/Controllers/ConversationListController.swift)在窄屏详情打开时延后刷新，列表可见时立即提交快照。统计[目录](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift)发给窗口的变更通知，区分本地编辑与数据库回传。 |

### 交互实测

- 首轮 `audit` 共 7 项，5 通过、2 失败、0 跳过。7 项均记录了数据库入口。中文历史分页实际点按一次重试，到达最早记录后继续拖动仍显示结束文案，发送后新消息可点。长按失败气泡重发后再次打开菜单，复制可用，重发入口消失。视频翻页、置顶与未读筛选、删除取消及确认、新建发送和搜索重开通过。
- D1 首轮录屏中，返回按钮在 (38, 69) 收到按压后仍停在 Alex 详情，聊天标签未恢复可点。专用模拟器 `QLK-H-Chat14` 复用原应用和断言，`media` 中该项通过。保留首次失败，原因待确认。
- D3 图片草稿通过。文档草稿第一次关闭时，XCTest 记录另一应用进入前台、Demo 重新激活，失败时的界面层级仍包含预览关闭按钮。专用模拟器 `focus` 原用例 1/1，两种预览关闭后键盘都出现，正文均保留 `Keep draft`。未调整键盘策略、放宽断言或增加重试。

### 性能采样

复用[交互与资源用例](../Demo/DemoTests/ChatScaleTests+Lifecycle.swift)，用例所在进程以单调时钟采样。下表为 Debug 模拟器观察值，未作为 Release 性能对比。两项直接挂载详情或预览页，不经过会话目录，因此不能据此计算目录优化带来的耗时变化。

| 采样点 | 次数 | P95 毫秒 |
|---|---:|---:|
| 创建详情至呈现 38 条消息并恢复草稿 | 20 | 461.24 |
| 同步插入一段多语言正文或表情 | 100 | 18.58 |
| 触发发送至编辑器清空且末条可见 | 20 | 206.51 |
| 包内大图缩略图可见，含缓存命中 | 20 | 0.69 |
| 激活原图至解码可用 | 20 | 136.19 |

首次 `interaction` 与另一批测试在同一模拟器上重叠，宿主收到 SIGKILL，没有可用样本。单独执行 `timing` 1/1，20 轮退出后详情和时间线绑定均释放，40 条预置加 20 条新消息全部确认，草稿表为空。起点及每五轮进程占用为 58、54、62、63、61 MiB。`media` 中原图每轮离屏后均释放，占用为 47、48、48、48、48 MiB，缩略图缓存失效前后为 4,368,128 和 0 字节。资源样本与首批交互的进程中断处于同一测试时段，耗时仅供定位。

### D6 目录通知去重

仓储的 `removeDuplicates()` 只比较数据库返回的记录。本窗口已先显示草稿或置顶状态，数据库提交后记录确实变了，但合并当前编辑后的目录可能和上次完全相同。原实现仍通知列表和设置页更新。

[双目录用例](../Demo/DemoTests/ConversationDirectoryTests.swift)使用同一隔离账号的两个目录实例。先打开未入库的 Maya，再开始计数。每次写入后等待另一方看到提交，不依赖固定延时。

| 累计至 | 修复前通知次数 | 修复后通知次数 |
|---|---:|---:|
| 本地草稿、置顶及另一目录修改备注 | 5 | 3 |
| 再删除刚入库的 Maya | 6 | 4 |

[目录观察](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift)在合并排队设置与选中会话草稿后比较完整的 `ConversationEntry` 字典，当前最多 5 个联系人。每批仍登记已入库联系人、更新回滚依据并处理删除。内容相同时仅省略 `changed`，不影响独立的删除回调。首次入库后再删除的回调为 1 次。若以后开放大规模联系人，需重新评估主线程比较成本。

修复前 `baseline` 3/4，唯一失败为上述计数。修复后 `final` 宿主 5 个方法、展开 7/7，覆盖计数、切换与删除、错误弹窗、并发置顶与换图、壁纸失败回滚。新增方法已由回归脚本自动发现，当前 499 个宿主方法为静态清单数。

同批 UI 3/3，覆盖 Alex 首次进入及返回、创建发送后搜索重开、置顶与未读筛选及删除重建。合计 8 个方法展开 10/10，无跳过。结果包未报告运行时警告，日志未发现窗口展示失败、转场未配对或 SQLite 文件使用中被删除。模拟器有启动指标上报失败日志，未使用该指标。各批次存在重叠，不能相加。双目录用例未销毁系统 Scene，B-04 仍待专项验证。

## 资料与脚本清单

### 日常入口

| 需求 | 入口与范围 |
|---|---|
| 排查数据或文件 | [数据库指南](ChatDatabaseGuide.md)与[建表代码](../Packages/ChatKit/Sources/ChatStorage/ChatSchema.swift)。主库决定引用关系，派生索引和模拟服务日志各有用途。 |
| 查看后台约定 | [IM 接入指南](ChatIMIntegrationGuide.md)涵盖账号范围、可选能力、回执、错误和恢复。默认后台在 [ChatEnvironment](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift) 内创建。 |
| 选取用例 | [回归脚本](../Scripts/test-chat-regression.py)读取 [ChatRegression scheme](../Demo/Demo.xcodeproj/xcshareddata/xcschemes/ChatRegression.xcscheme)。用 `--list` 查看分组，`--test` 仅接受 UI 主清单中的方法。宿主单项用 Xcode 的完整测试标识。 |
| 修改选择器或报告解析 | [脚本自测](../Scripts/test_chat_regression.py)验证清单与结果处理。改业务代码时无需重复执行脚本自测。 |

在仓库根目录可只列清单，以下命令都不会启动模拟器。

```sh
python3 Scripts/test-chat-regression.py --list
python3 Scripts/test-chat-regression.py --profile host --list
```

P4-A 静态清点得到 UI 102 项，分为 chat 37、menu 21、pad 2、preview 38、save 1、smoke 3。宿主 493 个方法，包括 P3-P 新增的两个粘贴方法。P3-O 的 491/491 是此前完整执行结果，不能据清单将其改写为 493/493。手机 `ui` 和 `full` 不含 iPad 组。粘贴与相册用例会影响设备状态，按脚本说明使用专用模拟器。

### 专项工具

| 入口 | 何时使用 |
|---|---|
| [隔离清单](../Scripts/chat-isolated-tests.txt) | 46 个指定宿主方法，存储 10、媒体 13、契约 23。用于隔离验证，独立于自动发现的宿主清单。 |
| [双场景](../Scripts/test-chat-scenes.sh) | iPad 多窗口生命周期发生变化时使用，脚本生成独立的场景清单和应用标识。 |
| [性能基准](../Scripts/test-chat-performance.sh) | 数据量、深分页或启动出现性能问题时按需运行 Release 基准。 |
| [媒体基准](../Scripts/media-benchmark/README.md)与[配对素材生成器](../Scripts/make-live-photo-fixture.swift) | 用于媒体专项。保留现有样本、测量脚本和[历史结果](../Scripts/media-benchmark/results)，日常回归不重新生成样本。 |
| [房间公屏验证](../Scripts/verify-public-chat.sh) | 面向 RoomPK、公屏消息与关注交互。私聊修改不默认执行此脚本。 |

### 历史材料与仍在使用的文件

- [实施方案](ChatDatabaseAndIMImplementation.md)按阶段保存执行记录。17 份 `ChatRegression*Results.md` 中，[P0 报告](ChatRegressionP0Results.md)的表格仍由脚本解析。移动文件或改变列格式时先核对 `inventory()`。其余报告保留各轮结果，查最近一次完整 UI 回归看 [P3-O](ChatRegressionP3OResults.md)，原生粘贴修复后看 [P3-P](ChatDatabaseAndIMImplementation.md#p3-p--r7-原生网址粘贴与第四次审查)。
- [拆包评估](ChatPackageReview.md)及[逐文件清单](ChatPackageInventory.md)记录 P3-G 的依赖快照。出现第二个实际调用方后再评估。原[自适应 UI 规格](ChatUIDesignSpec-2026-11-04.md)和[移动 IM 数据库设计参考](mobile_wechat_database_design_field_comments.md)保留为设计资料，当前行为以 Demo 源码及相应验收记录为准。

## P4-B1 模块职责与维护边界

基线包含 163 个聊天 Swift 文件。按目录核对源码和引用，重点沿启动、收发、目录、草稿和退出路径阅读实现。B1 至 B4 保留静态审查时的判断，后续处理见 [P4-C 实施记录](#p4-c-实施记录)。

| 入口 | 谁负责什么 | 后续修改时注意 |
|---|---|---|
| [ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) 与 ChatEnvironment | 会话协调登录意图和窗口，环境决定账号根目录、开库、适配器和关闭顺序。 | 区分窗口断开、临时断网和结束登录。共享账号连接不能随某个详情关闭。 |
| [ChatService](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) 与 [IMProvider](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) | 服务协调订阅、重连、补拉、待发和已读补报。适配器负责通信，按协议声明额外能力。 | 同一 actor 在等待期间可重入。保持登录标识、断线代次和补拉完成代次各自的含义，避免把它们合并为一个在线标记。 |
| [ChatMessageRepository](../Packages/ChatKit/Sources/ChatStorage/ChatMessageRepository.swift) 与 [ChatDatabase](../Packages/ChatKit/Sources/ChatStorage/ChatDatabase.swift) | 仓储负责事务和消息身份，数据库负责连接池、账号与版本检查。 | 不将发件、草稿版本、回执或媒体引用拆成独立的页面写入。 |
| [ChatSection](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift) 与 [ConversationDirectory](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift) | 每个场景管理导航、详情缓存和目录。设置先更新窗口，再按字段排队提交。 | P4-C 已将失败后的单联系人回读封装到仓储的 `inboxRow`。删除会话仍排在同窗口的设置写入之后。 |
| [ChatTimelineBinding](../Demo/Demo/Features/Chat/ViewModels/ChatTimelineBinding.swift)、[ChatViewModel](../Demo/Demo/Features/Chat/ViewModels/ChatViewModel.swift) 与 [ConversationView](../Demo/Demo/Features/Chat/Views/Chat/ConversationView.swift) | 绑定层转换数据库快照，模型生成呈现信息，视图处理滚动、阅读位置和命中。 | 详情按联系人缓存。先测离屏订阅和界面刷新次数，有实测开销再改，避免破坏切回会话时的阅读位置。 |

## P4-B2 数据库与 IM 调用链

| 场景 | 关键路径与检查结果 |
|---|---|
| 首次进入 | `ChatEnvironment.launchEnvironment` 选择默认账号或隔离环境。开库后创建仓储和后台，`ChatService.start` 订阅、连接、补拉并恢复待发。默认模拟服务先补拉再清理媒体，避免误删未收到的语音回复。 |
| 发出消息 | [编辑器提交](../Demo/Demo/Features/Chat/Controllers/ChatViewController+Interaction.swift) → `ChatTimelineBinding.submit` → [DatabaseDraftStore.submit](../Packages/ChatKit/Sources/ChatStorage/ChatDraftRepository.swift) → `ChatService.submit/send` → `enqueue`。消息、发件任务和有版本条件的草稿清除同事务提交。随后 [发件队列](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift)领取任务，由后台确认。入队成功和远端确认是两个时间点。 |
| 接收与恢复 | 事件和增量补拉经服务、仓储进入主库。重连在同步后恢复待发，重复恢复请求按断线代次协调。回执补拉失败保留游标，[本机已读](../Packages/ChatKit/Sources/ChatStorage/ChatReadState.swift)和远端补报分开处理。 |
| 列表与详情 | [ChatTimeline](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift) 的 `inbox` 按联系人读取摘要，`timeline` 按窗口读取详情。两者均对输出去重并仅缓冲最新快照。它们需要不同数据，不能据订阅数量判定重复查询。 |
| 清空与删除 | [删除事务](../Packages/ChatKit/Sources/ChatStorage/ChatConversationActions.swift)保留消息去重身份。删除整个会话才清理设置、背景、草稿并使旧草稿版本失效。清空记录保留壁纸。 |

### P4-B 静态审查结论（修复前）

**1. 已确认的提示错误，优先修正。** [目录](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift#L265)的观察失败、设置回滚和删除失败共用 `observationFailed`。[窗口](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift#L56)固定使用 [imessage.draft.restoreFailed](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Localizable.xcstrings#L14189)，简体中文为“草稿无法恢复”。用户设置壁纸或删除会话失败时会得到与操作无关的提示。建议携带失败操作类型，分别提供目录读取、设置保存和会话删除文案，保留真正的草稿恢复提示。验证三种失败的提示映射，加一条模拟器可见提示检查。

**2. 退出时排队设置可能未提交，先定向复现。** [目录写入](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift#L225)等待前一笔后才调用 `ChatService.update`。[关闭流程](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Environment/ChatEnvironment.swift#L128)先停止服务，再等待窗口返回的任务。如果第二笔此时才进入 [update](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Services/ChatService.swift#L581)，会被 `requireSession` 拒绝。退出时目录已清空待提交状态，失败回调可能提前返回。等待任务结束不能证明写入成功。[已有 logout 场景](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/DemoTests/ConversationDirectoryTests.swift#L421)直接重置目录，未覆盖这一整条关闭路径。

建议先在隔离账号暂停第一笔写入，排入第二次改备注，走实际 `session.logout()`，释放第一笔后重开旧账号检查最终值，并确认新账号无旧数据。若复现，将退出前已接收的本地写入与停用后的新请求分开，保留旧服务拒绝网络操作的保护。普通 Demo 启动没有主动换号步骤。

**3. 新壁纸原图可能在保存失败后遗留。** [应用壁纸](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Controllers/ChatBackgroundController.swift#L179)先由 [storePhoto](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Models/ChatPreferences.swift#L60) 落盘，再排队更新数据库。[设置事务](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Repositories/ChatSettingsRepository.swift#L79)成功后只检查被替换的旧图，失败回滚没有处理本次新写入的文件。启动清理只覆盖 `Media/`。建议用有效新图触发写入事务失败，检查文件、旧图和数据库引用。若复现，回收范围只限本次创建且确认无人引用、没有待提交使用的文件，禁止扫描清理整个目录。

**4. 多窗口断开后立即退出存在等待空档，按需验证。** [disconnectWindow](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift#L92)先解除窗口注册，再结束详情并触发草稿保存。紧接着退出时，[账号关闭](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift#L88)仅向仍注册的窗口收集任务。[现有双场景测试](https://github.com/astralchen/QuickLayoutKit/blob/07f2bb65c2c7ad85c123556f541fb02b6ceaa0b1/Demo/DemoTests/ChatSceneTests.swift#L210)显式等待了草稿操作。默认 [Info.plist](../Demo/Demo/Info.plist) 关闭多场景，待调整该能力时，再用专项配置验证关闭窗口后立即退出并重开草稿，不额外等待测试对象。

B 阶段后三项为静态推断。C 阶段已复现其中的排队设置和壁纸遗留问题，详见下文。P3 留下的原生粘贴偶发超时和两条实况照片线程优先级警告继续按[原记录](ChatDatabasePreMergeReview.md#p3-q-最终合并决策)跟踪。

## P4-B3 中文注释与命名审查

现有注释已解释发件入队、断线代次、媒体引用和草稿版本冲突。后续修改对应代码时，建议优先补齐以下契约，避免在实现尚未验证时写入过强的保证。

| 位置 | 建议写清的约定 |
|---|---|
| `ConversationDirectory.observationFailed` | 明确错误来自观察、设置保存还是会话删除。改为带操作类型的回调时同步调整名称，区分数据回滚与提示展示。 |
| `ChatSection.leaveAccount`、`ChatEnvironment.close(after:)` | 说明返回的任务涵盖设置与草稿，标明停止接收新操作的时点、等待范围和失败处理。任务完成与事务成功应分别描述。 |
| `ChatTimelineBinding.submit` | 说明末条客户端 ID 用于识别当前窗口发出的消息，任务成功表示本地入队，送达状态随后由观察更新。 |
| `ChatWallpaperStore.storePhoto` | 说明成功返回时只写入文件，数据库引用尚未提交。后续若引入失败清理，应标明新文件的所有权和移交时点。 |

## P4-B4 遗留代码与文件去留

| 对象 | 结论 |
|---|---|
| 旧存储和模拟发送 | 应用源码未找到旧 `ChatDraftStore`、`MessageSending` 或 `ChatTestViewModel` 引用。[MessageSending](../Demo/DemoTests/MessageSending.swift) 与[模拟回复](../Demo/DemoTests/ChatTestViewModel+Replies.swift)位于测试目录，保留独立渲染用的 `ChatImmediateActions`。 |
| [ChatLegacyMedia](../Packages/ChatKit/Sources/ChatStorage/ChatLegacyMedia.swift) | [时间线](../Packages/ChatKit/Sources/ChatStorage/ChatTimeline.swift)仍需读取当前库中仅有关联表的媒体。保留该实现及[专项用例](../Packages/ChatKit/Tests/MigrationTests/ChatLegacyMediaTests.swift)，不引入旧库迁移。 |
| `MockVendorIM`、`MockServerIM` | 保留[适配器契约测试](../Packages/ChatKit/Tests/MigrationTests/ChatAdapterTests.swift)和指南示例使用的模拟实现。默认启动继续创建 `MockIMProvider`。 |
| 启动参数和诊断 | 隔离账号参数受 DEBUG 保护，启动基准限模拟器，模拟发送暂停限 Debug 模拟器。保留有明确调用方的入口。 |
| 仅检出声明的符号 | 对照 Demo、测试和 Scripts 中的 Swift 引用，逐一核对文字扫描只命中一次的方法。6 个候选均为系统委托回调，涉及录音、Quick Look、滚动、编辑和转场，不能依据文本命中数删除。 |

本轮没有确认可安全删除的业务文件。保留历史报告、工具和原分支。

## P4-C 实施记录

2026-12-24，基于 `codex/chat-maintenance` 的 `64396da`，继续使用 v5 主库和 `MockIMProvider`。复现使用 iPhone 14、iOS 26.5 模拟器上的独立目录和临时 SQLite 触发器。触发器只由[测试代码](../Demo/DemoTests/ConversationDirectoryTests.swift)创建。分阶段统计见[实施方案](ChatDatabaseAndIMImplementation.md)。

| 问题 | 处理与验证 |
|---|---|
| B-02 退出时排队设置 | 暂停第一笔备注，第二笔排队后退出。修复前重开只看到第一笔。现在[目录](../Demo/Demo/Features/Chat/ViewModels/ConversationDirectory.swift)在接收时生成不可变编辑，重置时解除环境绑定，关闭连接池前等待原账号队列。修复后重开看到第二笔，新账号没有该备注。直接调用已停止的服务仍被拒绝。 |
| B-01 失败提示 | [窗口](../Demo/Demo/Features/Chat/Controllers/ChatSplitViewController.swift)按读取、设置保存和删除分别提示。模拟器窗口实测三种失败，中文、英文、阿拉伯语资源均已补齐。草稿恢复路径保留原提示。 |
| B-03 失败遗留新图 | 修复前，旧图与记录已回滚，但新文件仍存在。现在[账号环境](../Packages/ChatKit/Sources/ChatRuntime/ChatEnvironment.swift)共享新图登记。[设置仓储](../Packages/ChatKit/Sources/ChatStorage/ChatSettingsRepository.swift)在数据库写队列确认没有引用后，仅由最后一个失败的使用者回收新图。已有图、无关文件及仍在排队的共享图均受保护。 |
| B-04 多窗口断开后立即退出 | 当时待验证，后续见 [P4-J](#p4-j-维护分支阶段验收)。两个目录共享壁纸的用例未模拟系统销毁 Scene 和账号退出交叠。默认场景配置未变化。 |

清理范围见[媒体与退出](ChatDatabaseGuide.md#媒体与退出)。不扫描历史文件，不对进程中断前的未提交文件作回收保证。以后若只修改上述某一条路径，优先运行对应方法，按改动范围增补验证。

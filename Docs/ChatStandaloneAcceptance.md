# P7-F 聊天独立消费试验验收报告

2026-12-29 · [试验方案](ChatStandaloneTrial.md) · [示例](../Examples/ChatStandalone/README.md) · [风险](ChatStandaloneRisks.md) · [拆包清单](ChatModularizationChecklist.md#p7-f-独立消费试验)

**结论**　独立 iOS 工程能用候选包公开接口打开空库、持久化收发、重启恢复和切换账号。仓库外可单独解析和构建。建议进入 P7-G 评估，现有 Demo 继续使用原实现。未批准正式迁移和发布。

## F1 版本和隔离

建立分支前执行 `git fetch origin refs/heads/main:refs/remotes/origin/main` 并以 `git ls-remote` 核对主线和同名分支。工作区当时干净。从 `origin/main` 使用 `--no-track` 新建 `codex/chat-standalone-trial`。本地 main、远端跟踪引用与本轮起点均为 `f41b2170751a2a2b1ffe35997af166cc86718d69`。

工程相对引用 `../../Packages/ChatKit`。构建不需要根工作区、Demo 或额外搜索路径。App 使用独立 Bundle ID 和账号目录，接口测试用随机临时根。没有读取原有账号数据库、系统相册或麦克风。

## F2 构建和接口

- Xcode 27.3、Swift 6.4.4、Swift 6 语言模式。包清单 tools 6.2，应用与包按 iOS 15 编译。SwiftPM 从本机 Git 缓存产生新的检出。原 Demo、候选包、示例及仓库外重新生成的解析记录均指向 GRDB 7.12.0 的 `92a554cd0d5e8d67cb18993c6054e73fe42c066c`。包与工程的 originHash 各自计算，版本和 revision 一致。
- 应用显式选择三个产品。ChatCore 仅导入系统模块。ChatMock 依赖 ChatCore 和 GRDB，ChatRuntime 依赖 ChatCore、ChatStorage 和 GRDB。ChatStorage 依赖 ChatCore 和 GRDB。独立包没有 UI 产品、Demo 资源或布局库依赖。
- 对实际编译的四个模块分别执行 `swift-symbolgraph-extract -minimum-access-level public`。ChatCore 仅有 ChatBackend，ChatMock 仅有 LocalChatMock，ChatRuntime 有 ChatClient、ChatClientError、ChatMessages、ChatMessageSnapshot。ChatStorage 的公开符号为零。核对公开声明没有暴露仓储、连接池、GRDB、内部服务或传输协议。
- 初次调试构建暴露系统列表对齐枚举不适用和测试局部变量顺序问题，修正后运行。Xcode 的测试库按 iOS 17 编译，随后仅将工程的两个测试目标下限改为 17。最终 `build-for-testing` 成功，原链接版本警告消失，保留 Xcode 未依赖 AppIntents 的元数据跳过提示。两项公开接口测试运行于调整测试下限前，包内恢复测试独立运行。调整布局后仅复验受影响的 UI 用例。

## F3 和 F4 模拟器结果

iPhone 17、iOS 27.3、arm64。两份 xcresult 由 xcresulttool 汇总，示例 3 项，包内 1 项，合计 **4 通过、0 失败、0 跳过**。修正布局后单独复跑 testRestart 也通过，未重复计入用例数。

| 用例 | 实际断言 |
|---|---|
| [roundTrip](../Examples/ChatStandalone/Tests/ChatClientTests.swift) | 空会话首帧为空。外发 ID 与入队返回值一致，两条方向、内容、会话、顺序正确且 ID 不同。关闭重开保持同一组 ID，limit 为 1 时只返回最后一条 |
| [testRestart](../Examples/ChatStandalone/UITests/ChatStandaloneUITests.swift) | 等首帧就绪，复验输入框比按钮宽且高度至少 44 点。实际输入唯一文本并点击发送，取得外发和新回复的标识。终止再启动应用，两条标识保留，本轮正文和对应回复各一条 |
| [windowsAndAccounts](../Examples/ChatStandalone/Tests/ChatClientTests.swift) | 重复打开拒绝，空白与非法上限拒绝。两路首帧后取消一路，另一路继续接收。并发关闭、已关拒写、B 初始为空、B 发消息后返回 A 仅见 A 的 ID，旧迭代器和重新迭代旧序列均结束 |
| [reconnectThenLoseConfirmation](../Packages/ChatKit/Tests/ChatRuntimeTests/RecoveryTests.swift) | 断线后重试，服务收取后丢确认。共两次尝试、一个 clientID、一次成功查询。观察始终只有一个本地 ID，确认不伪造送达回执 |

## F5 仓库外消费与成本

在临时目录仅放两个独立目录的构建输入，不带原解析锁、.swiftpm、根包或 Demo。重新解析后得到同一个 GRDB 提交。没有手动增加资源路径或编译选项来查找模块。另建相同入口与配置、空控制器、无包依赖的 UIKit 应用作参考。两者分别使用新 DerivedData，顺序构建，目标均为同一台 iPhone 17 模拟器、Release、4 个构建任务、仅当前架构。第一次增量仅在外部副本 AppDelegate.swift 末尾增加空行。

| 项目 | 墙钟时间 | 未压缩 .app 文件字节和 |
|---|---:|---:|
| 空宿主首次构建 | 32.80 秒 | 87,556 |
| 独立示例首次构建 | 156.72 秒 | 增量后统一计量 |
| 独立示例增量 | 7.48 秒 | 7,179,416 |
| 输入栏修正后的独立示例 | 13.85 秒（增量） | 7,179,480 |

最终体积差 7,091,924 字节，约 6.76 MiB，包含宿主页面、聊天代码、GRDB、隐私资源及签名。两份产物 MinimumOSVersion 都为 15.0。系统一分钟负载在前三次开始时分别约 513、574、548，期间有其他任务。时间包含解析、编译和签名，首次构建允许复用 SwiftPM 仓库缓存。只记录单次观测，不能据此归因性能差异或预测设备下载体积。

**实际启动复核**　首次安装时模拟器服务连接中断。确认该模拟器已关机后，重新启动同一设备再安装仓库外 Release 产物。示例读回先前测试的外发文本、已读状态和模拟回复。截图发现发送按钮占据过多横向空间。仅调整示例的水平布局优先级和输入框最小高度，重新构建安装后检查到输入框填满剩余宽度，按钮仍留有触控空间。

## F6 对原工程的影响

对照分支起点及 E16 的 `1a33e03`，Demo 目录无差异。根包、原工作区及四份原有 Package.resolved 无变更。两个新增解析锁各自服务于试验包和独立工程。排查绝对路径、符号链接、私有测试导入、原工程引用、个人配置及构建产物。复用 [E16 历史定向验证](ChatModularizationAcceptance.md#e16-定向回归) 的 9 个方法、10 个实例，本轮未重跑 Demo。未验证最低系统运行、真机、多场景 UI 或正式数据迁移，见[风险清单](ChatStandaloneRisks.md)。

本机临时证据目录为 `/private/tmp/qlk-f.3bKqu0nZ`，其中 `test2.xcresult`、`fault2.xcresult` 和 `layout-ui.xcresult` 分别记录示例测试、故障测试和 UI 复验。`cost.log`、`layout.log`、`release.png` 与 `api/` 保留成本、修正后构建、页面与公开符号证据。系统可能回收临时目录，工程构建不依赖这些文件。

## 复核命令

从仓库根目录运行，先设置 SIM 为可用模拟器的 UDID。每次生成独立结果目录。包内用例从包目录选择 ChatKit-Package，示例工程自动生成的 ChatRuntime Scheme 没有测试动作。

```sh
D=$(mktemp -d)
X=Examples/ChatStandalone
P=Packages/ChatKit
DEST="platform=iOS Simulator,id=$SIM"
xcodebuild -project "$X/ChatStandalone.xcodeproj" -scheme ChatStandalone -destination "$DEST" \
  -configuration Debug -derivedDataPath "$D/debug" -jobs 4 -skipPackageUpdates \
  -parallel-testing-enabled NO -resultBundlePath "$D/app.xcresult" test
(cd "$P" && xcodebuild -scheme ChatKit-Package -destination "$DEST" -configuration Debug \
  -derivedDataPath "$D/debug" -skipPackageUpdates -jobs 4 -parallel-testing-enabled NO \
  -only-testing:ChatRuntimeTests -resultBundlePath "$D/recovery.xcresult" test)
mkdir -p "$D/outside"
tar --exclude=xcuserdata --exclude=.swiftpm --exclude=.build --exclude=Package.resolved \
  -cf - "$X" "$P" | tar -xf - -C "$D/outside"
(cd "$D/outside" && /usr/bin/time -p xcodebuild -project "$X/ChatStandalone.xcodeproj" \
  -scheme ChatStandalone -destination "$DEST" -configuration Release -jobs 4 \
  -derivedDataPath "$D/release" -skipPackageUpdates ONLY_ACTIVE_ARCH=YES build)
git diff --check
git diff --exit-code HEAD -- Demo Package.swift Package.resolved QuickLayoutKit.xcworkspace Sources Tests Experiments
```

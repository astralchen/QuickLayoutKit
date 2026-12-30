# 本地聊天独立示例

用 Xcode 打开本目录的 `ChatStandalone.xcodeproj`，选择 **ChatStandalone** 和 iOS 模拟器运行。复制到仓库外时，请在同一根目录下保留 `Examples/ChatStandalone` 和 `Packages/ChatKit` 两层路径。工程通过 `../../Packages/ChatKit` 查找本地包。无需打开根工作区、启动后台或配置密钥、相册与录音权限。

- 工程使用 Swift 6，[本地包](../../Packages/ChatKit/Package.swift)声明 Swift tools 6.2，应用及库的部署目标为 iOS 15。工程的两个测试目标按本次 Xcode 测试框架要求设置为 iOS 17。本轮实测 iOS 27.3 模拟器。
- 工程通过相对路径引用本地包，只选择 ChatCore、ChatRuntime、ChatMock。首次构建需要下载 GRDB 7.12.0 或具备对应的 SwiftPM 缓存。运行时使用本机模拟端。
- 初次打开账号 A 的空会话，发送一行文字。列表应只有一条外发和一条模拟回复。切换到 B，在相同会话发送另一条文字，切回 A 检查历史。终止并重新运行默认打开 A。输入草稿只在当前进程按账号保留。
- App 的 Bundle ID 为 `org.quicklayoutkit.trial.ChatStandalone`。数据在自身沙盒的 `Library/Application Support/Standalone/<账号摘要>/`。不要指向其他应用的数据库。删除示例 App 可清除它的模拟数据，不影响 Demo。
- 在工程中执行 Test 运行六项无宿主接口测试及一项重启 UI 测试。退出前者会清理随机临时目录，后者会在示例账号 A 保留本轮收发记录。运行包内恢复测试时可单独选择 `ChatKit-Package` 方案，或从仓库工作区的 Demo 方案选择 `MigrationTests`、`ChatRuntimeTests`。

独立示例界面继续使用文本客户端。完整会话接口由 [ChatSessionTests](Tests/ChatSessionTests.swift) 以普通调用方身份验证。完整聊天页面、多窗口、附件和系统权限由 [Demo 宿主](../../Demo/Demo/Features/Chat/README.md)负责。两个工程使用同一份运行源码。

## 账号与会话约定

- 新账号由宿主提供稳定的 Unicode NFC 键。已有非规范账号仍按原字节登录，不能将旧键自动转成 NFC 重新建库。遇到等价双目录、错绑或无法核实的旧库时，保留目录并核对来源。
- 账号根目录只供本客户端使用。已验证的规范账号可能包含空的 `.nfc-<目录摘要>` 标记。不要移动单个数据库文件。
- 观察和发送都需要对方的会话标识。空白或本人会话返回 `invalidInput`。不要将无效输入当作网络故障重试。
- 当前工程显式选择三个产品。仓库外已验证仅选择 ChatRuntime 和 ChatMock 也能完成文本接入，ChatCore 仍通过依赖图提供。参见[宿主合同](../../Docs/ChatPackageOwnership.md)。

## 接入方式

```swift
import ChatCore
import ChatMock
import ChatRuntime
import Foundation

func example(root: URL) async throws {
    let client = try await ChatClient.open(account: "A", root: root, backend: LocalChatMock.backend())
    do {
        let stream = try await client.messages(in: "peer-1", limit: 50)
        let id = try await client.send(text: "你好", to: "peer-1")
        for try await page in stream {
            if page.contains(where: { $0.id == id }) { break }
        }
    } catch {
        await client.close()
        throw error
    }
    await client.close()
}
```

此片段只等本地入队可见。实际页面持续观察，按完整快照更新，不在发送完成后手动追加。一个账号只打开一个客户端，多个订阅可以独立取消。切换前等待旧客户端关闭。发送结果不明确时先重新读取历史，避免重复入队。

[正式迁移与验收](../../Docs/ChatPackageMigrationAcceptance.md) · [剩余风险](../../Docs/ChatPackageRisks.md) · [历史试验方案](../../Docs/ChatStandaloneTrial.md)

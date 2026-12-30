# P7-F 聊天独立消费试验方案

2026-12-29 · `codex/chat-standalone-trial` · [验收清单](ChatModularizationChecklist.md#p7-f-独立消费试验) · [结果](ChatStandaloneAcceptance.md) · [风险](ChatStandaloneRisks.md)

本文记录 F 阶段的原始文本范围。当前候选包还提供[普通宿主接口](ChatPackageOwnership.md#i-阶段宿主接入)，完整应用的隔离接入见[I 阶段结果](ChatPackageHostAcceptance.md)。

## 试验要回答的问题

仅给一个 iOS 应用本地包、可写目录和稳定账号，能否从空库完成真实持久化、观察、模拟收发、重启恢复与账号切换？把工程拿到仓库外能否重建？运行时不依赖真实 IM、密钥、Demo、联系人种子或宿主资源。继续以 Demo 为现有产品实现，试验不改变其编译输入。

## F1 隔离和来源

从 `main@f41b2170751a2a2b1ffe35997af166cc86718d69` 建立试验分支。[候选包](../Packages/ChatKit/Package.swift)和[示例](../Examples/ChatStandalone/README.md)分别置于根包源目录外。根工程、工作区及原有解析结果不追加引用。移除试验时只需停止使用这两个独立目录，Demo 无数据迁移或回滚步骤。

冻结基线 [Chat](../Demo/Demo/Features/Chat) 下 36 份同名源文件，另加四份入口与快照代码。为验证跨目标可见性，只在试验副本调整模块导入、包内访问及必要的构造器。包使用真实的建库、发件任务、时间线、服务及模拟日志逻辑。未建立链接、生成时读取 Demo 或在应用中模拟数据库。原件仍为唯一生产维护来源。

| 目标 | 来源与试验增量 | 直接依赖 |
|---|---|---|
| ChatCore | Models 的七份语义文件，Transport 的 IMProvider、IMAttachmentCodec，新增不透明的 ChatBackend | 系统模块 |
| ChatStorage | Database、Repositories、Storage 和 IMMediaFingerprint 共 20 份，时间线从同一批查询行带回稳定的 message_id | ChatCore、GRDB |
| ChatRuntime | Services 及 ChatEnvironment 共六份，新增 ChatClient、ChatMessages。账号切换由示例负责 | ChatCore、ChatStorage、GRDB |
| ChatMock | MockIMProvider 移除宿主启动参数，新建 LocalChatMock | ChatCore、GRDB |
| ChatRuntimeTests | 仅测试时注入离线及确认丢失的替身，不导出故障接口 | ChatCore、ChatRuntime |

## F2 消费合同

公开三个库产品。ChatStorage 只作内部目标。最低编译目标 iOS 15，语言 Swift 6，工具清单 6.2。精确固定 GRDB 7.12.0，核对工程与包独立解析结果。检查公开符号、外部可构造性和应用的实际链接输入。禁止在宿主使用私有测试入口、自定义搜索路径或隐式资源。

- `ChatClient.open(account:root:backend:)` 接收稳定账号、本地专属目录和 `LocalChatMock.backend()`。目录按账号摘要隔离。用非阻塞文件锁拒绝重复打开，失败释放，进程退出由系统回收锁。只在可信的私有沙盒下使用。
- `messages(in:limit:)` 建立有界查询，默认 50 条，允许 1 至 10000 条。每个迭代器独立登记。直接包装底层最新帧缓冲，保持旧到新顺序，迭代取消不影响其他窗口。快照保留文本、文案键、富文本纯文及附件类型，不带本地路径。错误按非法输入、占用、关闭、存储或后台故障分类，取消保留原语义。
- `send(text:to:)` 只承诺消息与发送任务共同入库。用返回的持久 ID 对应观察结果。确认、送达、已读各自独立。禁止仅因未收到确认就重复发送。
- `close()` 封闭新提交，等待已登记的写入，停止观察和服务、关闭索引与主库后释放锁。多个关闭调用共享任务。示例采用单场景、切换互斥和实例身份检查，窗口测试用同一客户端的两路观察。

## F3 至 F6 验收顺序

1. **F3** 在随机空目录验证收发与有界历史。通过 UI 实际终止并重启进程，核对同一发送及回复标识。
2. **F4** 并行订阅后取消一个，验证另一路仍可接收。并发关闭后 A → B → A，核对历史及旧序列失效。故障仅由包内测试模拟，检查断线重试沿用同一请求号，服务接受后丢确认通过查询收敛。
3. **F5** 只复制示例及候选包到仓库外，排除缓存、个人设置及解析锁。用新构建目录重新解析并构建 Release。对照同入口空 UIKit 应用，记录体积、首次和增量构建成本。负载不稳定时只列原始样本。
4. **F6** 核对 Demo、根包、四份原锁、工作区和测试输入。若无变化复用 E16 定向结果，列明未重跑项。任何隐式依赖、串号、重复发送或旧订阅复活都会阻止试验通过。正式迁移、版本和发布另由 P7-G 决策。

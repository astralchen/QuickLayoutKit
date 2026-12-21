# 第三方 IM 与自建后台接入指南

聊天页面使用本地消息和目录观察。默认实现仍是 [MockIMProvider](../Demo/Demo/Features/Chat/Transport/MockIMProvider.swift)。两种外部后台共用 [IMProvider 协议](../Demo/Demo/Features/Chat/Transport/IMProvider.swift)，无需改变气泡、编辑器或数据库结构。本页描述已有接口与待实现的生产接入职责。仓库没有集成真实厂商 SDK、服务地址或生产凭证。

## 在账号入口注入

每次登录创建一个适配器实例。使用 [ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) 串行切换，等待旧账号关闭。传入同一已登录账号会复用原环境，切换供应商时先显式注销。不同服务下同名用户如果身份不同，宿主应给账号 ID 加入服务和租户范围，避免复用旧游标。

```swift
@MainActor
func openChat(account: String, provider: any IMProvider, credential: Data?) async throws {
    // 适配器实现 IMAuthentication 时须提供凭证。旧账号退出和新账号连接由会话协调。
    _ = try await ChatEnvironment.session.login(
        account: account, transport: provider, credential: credential
    )
}
```

当前为一对一模型。出站发送者为登录账号，入站发送者须等于会话 ID。服务端 ID 和客户端 ID 非空，若提供序号则必须为正。Demo 列表只映射 `ChatContact` 中的联系人，真实接入还要实现账号和联系人映射，不能直接把群聊 ID 当作联系人。使用 `await ChatEnvironment.session.logout()` 结束登录。临时断线调用服务的 `disconnect()` 和 `reconnect()`，保留草稿、队列和补拉进度。

| 业务入口 | 第三方 SDK 适配 | 自建服务适配 |
|---|---|---|
| `connect / disconnect` | 绑定本次登录的 SDK 回调，解绑旧监听 | 建立或关闭该账号的连接与事件订阅 |
| `send` | 保存客户端请求与 SDK 消息 ID 的对应关系 | 以客户端 ID 提交消息，持久化后返回稳定服务端 ID |
| `lookup` | 用客户端 ID 查询发送结果 | 按账号和客户端 ID 查询原确认 |
| `changes` | 将同步令牌和离线页映射为 `IMBatch` | 按不透明游标返回增量页，不跨账号复用 |
| `events` | 将回调按顺序写入单一 `AsyncStream<IMEvent>` | 将推送数据映射为消息、回执、输入状态、连接和补拉通知 |

## 消息与同步规则

- `IMSendRequest` 含会话、发送者、客户端 ID、语义正文、时间和可选资源映射。时间使用毫秒。一个客户端 ID 对应同一个请求。返回的 `IMEnvelope.request` 必须匹配该请求，服务端 ID、序号和服务端时间放在信封字段。接受确认、送达和阅读分别处理。
- `IMBody` 支持文本、富文本、内容本地化键及带类型和版本的扩展载荷。模拟回复关联字段由模拟端使用。第三方不支持自定义载荷时应明确拒绝或在适配层约定可逆编码。
- 每次启动先订阅事件，再连接、补拉、恢复在途任务并继续发送。普通事件只有一个消费者。重连需要处理重复、乱序和先推送后确认。窗口只观察本地库，不分别订阅厂商事件。
- `changes(after:limit:)` 非空页必须给出未重复的下页游标，最后返回空页。消息与游标同事务提交。支持连续序号时还要保证会话内序号有效。历史页限定原会话，使用独立向前游标，最后一页可返回空游标。两种游标不能混用。
- 连接失败、明确拒绝、未知发送结果分别映射到 `offline`、`rejected` 和 `unknownResult`。只有能够确定未提交时才返回离线。无法确定是否提交时先查询或补拉，缺少幂等保障时禁止自动重复提交未知结果。

## P3-A1 接口审查

以下约束来自当前 Demo 的调用链。接入方先把 SDK 回调或自建协议转换成业务对象，再交给账号服务。Swift 的 `Codable` 表示只用于当前项目的编解码，外部接口仍需约定字段、版本、兼容策略和错误码。

| 边界 | 现有行为 | 适配器必须保证 |
|---|---|---|
| [登录和切换](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) | 非本机演示环境重复登录同一账号时复用服务，传入的新凭证和适配器不会替换旧实例。切换先撤下窗口、关闭旧服务与库 | 租户和账号联合确定本地身份。更换后台时退出旧服务，使用独立账号目录，不能复用旧同步进度 |
| [订阅和重连](../Demo/Demo/Features/Chat/Services/ChatService.swift) | `start` 只订阅一次。普通事件串行处理，授权过期可越过耗时事件。临时断线清空输入状态，重连先拉后发 | 临时 `disconnect` 后原事件流仍须可用。重连不会重新获取 `events`。停止登录后丢弃旧回调，不向其他账号转投 |
| [请求和确认](../Demo/Demo/Features/Chat/Transport/IMProvider.swift) | 同一账号跨会话共用客户端 ID 空间。直接确认按完整请求比较，包含客户端时间、正文、可选回复关联与资源映射。服务端时间单列 | 保留原请求，正文规范化、服务器时间和厂商 ID 不得改写原请求。二进制载荷按字节比较。确认丢失时按原 ID 查询 |
| [推送和重放](../Demo/Demo/Features/Chat/Repositories/ChatMessageRepository.swift) | 合并按客户端 ID、会话内服务器 ID 和序号查重，校验发送者及方向。已存在的消息不覆盖正文。消息、未读和增量进度在同一事务提交 | 同一身份必须始终对应同一内容。推送和补拉不会逐字段比较既有正文，接入层须防止不同内容共用身份 |
| [正文和资源](../Demo/Demo/Features/Chat/Storage/ChatMediaRecords.swift) | 当前自定义正文只解码 `demo.attachment` 版本 1，支持媒体组、链接、文件和音频。资源引用为账号内标识 | 不透传未定义的自定义类型、沙盒路径或仅对服务端有效的本地化键。未知版本可能阻塞整页，先定义兼容或拒绝策略 |

**分页边界**　当前服务每次请求 100 条。增量以账号为范围，非空页须给出新游标，空页结束且不提交新游标。仅返回新游标的空页不能表达跳过一段事件。历史以会话为范围，非空末页可无游标，错误会话和循环游标会被拒绝。两个方向的游标均由适配器解释，业务层不做数值运算。

**模拟端对照**　[跨会话契约测试](../Demo/DemoTests/ChatProviderContractTests.swift)按甲、乙、甲交错发送。两个会话的首条序号均为 1。断线后用原客户端 ID 查询与重发，确认不变。跨会话复用该 ID 会被拒绝。从第一批的账号游标只应拉到甲的第二条，从甲的历史游标只应读到甲的第一条。

## 能力协商

**P3-A2 审查**　`ChatService.capabilities` 返回 `availableCapabilities`。后者去掉适配器自行声明的历史、鉴权和媒体传输三位，再按实际实现的协议补回。其余五位直接信任声明。当前没有与远端自动协商版本的握手流程。

| 能力 | 来源 | 默认模拟端 | 实际使用和降级 |
|---|---|---|---|
| `idempotentSend` | 声明 | 有 | 同客户端 ID 必须去重。手动重试未知结果依赖此保证，进程中断后自动重放已提交请求还需要查询明确返回空 |
| `lookup` | 声明 | 有 | 按客户端 ID 查询原确认。无能力时仍须实现方法，可抛 `unsupported`。单有查询能力不能保证重放安全 |
| `continuousSequence` | 声明 | 有 | 每个会话要求正序号，跟踪连续水位。无此保证仍可用增量游标，无序号消息按服务端时间和本地行号排序 |
| `history` | `IMHistoryTransport` | 有 | 配合连续序号修补缺口。仅实现历史协议不会启动缺口补拉。聊天页向前翻页继续读取本地库 |
| `receipts` | 声明 | 有 | 描述送达和已读事件。服务收到事件就处理，不按该位过滤。回执可早于确认，页面在确认后才显示。向远端上报已读的 `IMReceiptTransport.markRead` 仍预留，本机已读只更新库 |
| `localMedia` | 声明 | 有 | 只允许共享当前账号目录的模拟端使用。不会自动识别错误声明，外部适配器必须关闭 |
| `mediaTransfer` | `IMMediaTransport` | 无 | 替身验证上传、下载、取消和恢复。进度按已完成资源数计。没有传输和共享目录时，本地文件发送失败，无本地资源的链接仍可提交 |
| `authentication` | `IMAuthentication` | 无 | 替身验证登录、注销和过期退出。实现后登录必须提供凭证。`refreshCredential` 仍预留，不会自动续期，凭证不进入聊天主库或日志 |

资源上传使用同账号稳定资源 ID，原件、缩略图和配对视频都要覆盖。远端 ID 不得使用本地路径。完整上传后才提交消息。下载写入指定临时文件并响应取消，失败不得推进增量游标。退出账号后取消网络操作，丢弃旧回调。

**能力范围之外**　输入状态只有入站事件和窗口订阅。没有发出输入状态、远端撤回、删除漫游或多端已读同步的基础方法。页面删除和清空是本机操作。不能从本机多窗口同步推导出多端同步，也不能从模拟日志推导出服务端持久性。

## 已验证的接入范围

2026-12-17，iPhone 14 模拟器和真机的 [隔离清单](../Scripts/chat-isolated-tests.txt) 各通过 46/46，其中 `contract` 各 23/23。模拟器核心组另跑 40/40，方法有重叠。设备、限制和复跑命令见[实施记录](ChatDatabaseAndIMImplementation.md#iphone-14-隔离验证与-im-接入契约)。

| 契约 | 验证方法 | 覆盖内容 |
|---|---|---|
| 账号生命周期 | [ChatAccountTests](../Demo/DemoTests/ChatAccountTests.swift) 5 项 | 登录复用、过期退出、切换和旧连接或确认迟到 |
| 本地发件与恢复 | [ChatServiceTests](../Demo/DemoTests/ChatServiceTests.swift) 8 项 | 离线队列、回滚重试、冲突、重复和迟到结果 |
| 适配器能力差异 | [ChatProviderContractTests](../Demo/DemoTests/ChatProviderContractTests.swift) 7 项 | 幂等及查询能力组合、回执乱序、重复页、缺口、输入状态和上传中断 |
| 媒体下载 | [ChatTransferTests](../Demo/DemoTests/ChatTransferTests.swift) 3 项 | 中断取消与恢复、下载中授权失效、无效资源引用 |

这些结果来自本地模拟端及能力受限的测试替身。接入真实 SDK 或自建服务后仍需按以下顺序验证真实回调、服务端去重和媒体传输。

## 接入验收顺序

1. 运行 `python3 Scripts/test-chat-regression.py --run "$RUN" --device "$PHONE" --profile core --output "$OUT/core"`。对照 `ChatProviderContractTests`、`ChatTransferTests` 和 `ChatAccountTests`，核对功能子集、失联确认、重复页、缺口、鉴权和媒体取消。
2. 将新适配器注入独立测试账号，分别测试断线前后、进程重开、上传中断、推送重放以及 A → B → A。检查消息身份、未读、同步游标、发件队列和文件引用。项目内契约测试使用模拟服务和测试替身，真实后台需要单独联调。
3. 使用完整宿主与聊天 UI 清单复核可见顺序、草稿恢复、发送重试、预览和长按菜单。记录服务版本、能力集合、测试账号范围和未覆盖项。切换回模拟端应使用独立账号，保留原库供核对。

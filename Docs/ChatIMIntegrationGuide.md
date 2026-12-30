# 第三方 IM 与自建后台接入指南

聊天页面使用本地消息和目录观察。默认实现仍是 [MockIMProvider](../Packages/ChatKit/Sources/ChatMock/MockIMProvider.swift)。两种外部后台共用 [IMProvider 协议](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift)，无需改变气泡、编辑器或数据库结构。本页描述已有接口与待实现的生产接入职责。仓库没有集成真实厂商 SDK、服务地址或生产凭证。

## 在账号入口注入

**P7-L 接入边界**　[ChatDemoAssembly](../Demo/Demo/Features/Chat/Environment/ChatDemoAssembly.swift) 装配本机模拟端、示例联系人及语音回复。应用通过 ChatSession 访问账号能力。IMProvider、凭证和直接仓储注入仅用于包内和测试，不是公开的第三方 SDK 接入接口。

[ChatAccountSession](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) 串行切换登录。未指定新后台且账号原始字节一致时可复用当前非演示登录。显式指定后台会先退出并等待原实例关闭。下面示例使用 Demo 的账号装配入口。

```swift
import ChatMock
import ChatRuntime

@MainActor
func openChat(account: String) async throws {
    _ = try await ChatSession.session.login(account: account, transport: LocalChatMock.backend())
}
```

当前为一对一模型。出站发送者为登录账号，入站发送者须等于会话 ID。服务端 ID 和客户端 ID 非空，若提供序号则必须为正。Demo 列表只映射 `ChatContact` 中的联系人，真实接入还要实现账号和联系人映射，不能直接把群聊 ID 当作联系人。使用 `await ChatSession.session.logout()` 结束登录。包内的临时断线调用服务的 `disconnect()` 和 `reconnect()`，保留草稿、队列和补拉进度。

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
| [登录和切换](../Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift) | 未指定新后台的非演示登录按账号字节复用。初始登录校验账号绑定，续期走显式入口。切换先撤下窗口、关闭旧服务与库 | 租户和账号联合确定本地身份。更换后台时退出旧服务，使用独立账号目录，不能复用旧同步进度 |
| [订阅和重连](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) | `start` 只订阅一次。普通事件串行处理，授权过期可越过耗时事件。临时断线清空输入状态，重连先拉后发 | 原流存活时复用。若结束，适配器须在下次读取 `events` 时提供可在连接前订阅的新流。宿主在离线后调用 `reconnect()`。停止登录后丢弃旧回调，不向其他账号转投 |
| [请求和确认](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) | 同一账号跨会话共用客户端 ID 空间。直接确认按完整请求比较，包含客户端时间、正文、可选回复关联与资源映射。服务端时间单列 | 保留原请求，正文规范化、服务器时间和厂商 ID 不得改写原请求。二进制载荷按字节比较。确认丢失时按原 ID 查询 |
| [推送和重放](../Packages/ChatKit/Sources/ChatStorage/ChatMessageRepository.swift) | 合并按客户端 ID、会话内服务器 ID 和序号查重，校验发送者及方向。已存在的消息不覆盖正文。消息、未读和增量进度在同一事务提交 | 同一身份必须始终对应同一内容。未完成的发件按原请求核对，后续重放比较原始请求摘要，接入层须防止不同内容共用身份 |
| [正文和资源](../Packages/ChatKit/Sources/ChatStorage/ChatMediaRecords.swift) | 当前自定义正文只解码 `demo.attachment` 版本 1，支持媒体组、链接、文件和音频。资源引用为账号内标识 | 不透传未定义的自定义类型、沙盒路径或仅对服务端有效的本地化键。未知版本可能阻塞整页，先定义兼容或拒绝策略 |

**分页边界**　当前服务每次请求 100 条。增量以账号为范围，非空页须给出新游标，空页结束且不提交新游标。仅返回新游标的空页不能表达跳过一段事件。历史以会话为范围，非空末页可无游标，错误会话和循环游标会被拒绝。两个方向的游标均由适配器解释，业务层不做数值运算。

**P3-C 增量契约**　每页最多 100 条。非空页的游标不能为空串，也不能在本轮重复。空尾页只接受 `nil` 或请求时的游标。仅当服务端明确拒绝旧检查点时，适配器才从 `changes` 抛出 `IMSyncFailure.cursorExpired`。普通断网、解码失败、无权限和历史页错误都不能转换为该信号。

服务对非空检查点最多回到起点一次，要求适配器能从 `nil` 安全重放，并维持原消息的身份和内容。首个有效替代页与新检查点一起提交。起点确认无消息才删除匹配的旧消息检查点。重放失败保留最近成功进度，不清空本机消息、删除标记或会话水位。服务端无法提供可重放记录时，应明确报错，不能用空页冒充完整结果。

**模拟端对照**　[跨会话契约测试](../Demo/DemoTests/ChatProviderContractTests.swift)按甲、乙、甲交错发送。两个会话的首条序号均为 1。断线后用原客户端 ID 查询与重发，确认不变。跨会话复用该 ID 会被拒绝。从第一批的账号游标只应拉到甲的第二条，从甲的历史游标只应读到甲的第一条。

## 能力协商

**能力来源（P7-B 更新）**　`ChatService.capabilities` 返回 `availableCapabilities`。后者先移除自行声明的历史、鉴权、媒体传输及本机媒体四位，再按实际协议补回。`IMAccountMediaProvider` 只供模块内共用账号目录的模拟端遵循，当前唯一实现为 `MockIMProvider`。远端模拟端和注入适配器不能靠声明 `localMedia` 获权。其余四位由适配器声明。当前没有与远端自动协商版本的握手流程。

| 能力 | 来源 | 默认模拟端 | 实际使用和降级 |
|---|---|---|---|
| `idempotentSend` | 声明 | 有 | 同客户端 ID 必须去重。手动重试未知结果依赖此保证，进程中断后自动重放已提交请求还需要查询明确返回空 |
| `lookup` | 声明 | 有 | 按客户端 ID 查询原确认。无能力时仍须实现方法，可抛 `unsupported`。单有查询能力不能保证重放安全 |
| `continuousSequence` | 声明 | 有 | 每个会话要求正序号，跟踪连续水位。无此保证仍可用增量游标，无序号消息按服务端时间和本地行号排序 |
| `history` | `IMHistoryTransport` | 有 | 配合连续序号修补缺口。仅实现历史协议不会启动缺口补拉。聊天页向前翻页继续读取本地库 |
| `receipts` | 声明 | 有 | 描述送达和已读事件。服务收到事件就处理，不按该位过滤。回执可早于确认，页面在确认后才显示。本人已读上报与回执补拉分别按 `IMReceiptTransport`、`IMReceiptHistoryTransport` 是否实现判断 |
| `localMedia` | 内置模拟端 | 有 | 仅 `MockIMProvider` 可直接读取本机资源。其他适配器即便声明此能力也会被移除 |
| `mediaTransfer` | `IMMediaTransport` | 无 | 可注入独立的模拟媒体库验证上传、下载、过期、取消和恢复。进度按已完成资源数计。没有传输和共享目录时，本地文件发送失败，无本地资源的链接仍可提交 |
| `authentication` | `IMAuthentication` | 无 | 登录时提供凭证，宿主主动调用 `ChatAccountSession.refreshCredential()`。明确失效时退出，凭证不进入聊天主库或日志 |

资源上传使用同账号稳定资源 ID，原件、缩略图和配对视频都要覆盖。远端 ID 不得使用本地路径。完整上传后才提交消息。下载写入指定临时文件并响应取消，失败不得推进增量游标。退出账号后取消网络操作，丢弃旧回调。

**能力范围之外**　输入状态只有入站事件和窗口订阅。没有发出输入状态、远端撤回或删除漫游的基础方法。页面删除和清空是本机操作。不能从本机多窗口同步推导出多端同步，也不能从模拟日志推导出服务端持久性。

## P3-A3 错误模型

先区分出错的操作和是否可能已经提交消息。`IMProvider` 使用普通 `throws`，适配器、解码器和数据库都可能抛出 `IMFailure` 以外的错误。授权过期是事件，取消由任务和登录生命周期处理。

### 发送请求的处理

下表只描述 [ChatService.sendPending](../Packages/ChatKit/Sources/ChatRuntime/ChatService.swift) 中 `provider.send` 抛错、当前登录仍有效的情况。若可查询且取得完全匹配的确认，正常合并并移除任务。表中“未知”表示未取得确认。所有重试都要保留原客户端 ID。

| 错误 | 提交语义或典型来源 | 单条查询 | 无确认时的当前处理 |
|---|---|---|---|
| `offline` | 能确定本次未提交 | 否 | 重新排队。当更新的连接已完成补拉且仍在线时继续发送，否则结束本轮。不能把提交后的超时归入此类 |
| `rejected` | 服务明确拒绝，确认未接受 | 否 | 明确失败，允许用户重试。错误本身不会触发自动重发 |
| `unknownResult` | 确认丢失、结果不明 | 有能力才查 | 未知，等待查询结果或后续同步确认 |
| `identityConflict` | 同一身份关联不同请求 | 有能力才查 | 未知。不能用新客户端 ID 掩盖冲突 |
| `unsupported` | 提交时适配器报告能力不支持 | 有能力才查 | 未知。应尽量在提交前识别能力缺失 |
| `invalidContent` | 提交时适配器报告内容无效 | 有能力才查 | 未知。不要把本机入队校验和该分支混用 |
| 其他错误 | 如未映射的网络超时 | 有能力才查 | 未知。不能从异常类型推断提交一定没有发生 |

[发件箱](../Packages/ChatKit/Sources/ChatStorage/ChatOutbox.swift)使用消息和任务两组状态。下表仅列发送任务 `job_type=1`。令牌标记本次尝试，客户端 ID 标记同一条消息，二者不可替换。

| 结果 | 消息状态 / 任务状态 | 尝试令牌 | 页面与恢复 |
|---|---|---|---|
| 排队 / 在途 | 0 / 0 或 1 / 1 | 排队清除，在途持有 | 均显示发送中。启动时先补拉。已进入提交阶段的在途任务，仅在可查询、查无记录且允许幂等时自动重放 |
| 明确失败 | 3 / 3 | 清除 | 显示失败，可重新排队 |
| 未知 | 3 / 3 | 保留 | 同样显示失败。手动重试先补拉，再按能力查询。只有具备幂等能力且无冲突、无查询异常时才允许继续提交，详见下表 |
| 已确认 | 2 / 任务移除 | 随任务移除 | 接受不等于对方送达。收到相应事件后才显示送达或已读 |

### 相同错误在其他阶段的区别

- **连接与登录**　缺少必需凭证抛 `rejected`。首次启动过程中连接或同步失败会停止本次服务。已登录时收到离线事件保留队列，收到 `authorizationExpired` 则退出。不得用普通离线代替凭证过期。
- **提交前**　入队校验或草稿版本冲突会回滚。缺少本地文件所需的传输能力时直接标记失败。上传时离线重新排队，其他上传错误在当前登录有效时按失败处理。只有尚未进入提交的中断上传可按资源进度直接恢复。
- **确认和同步**　返回的请求与原请求不一致时，当前发送记为未知，记录 `identityConflict`，继续处理后续任务。确认匹配后若合并事务失败，可能留下在途任务。增量页非法或下载失败不提交该页进度。历史补页失败不回滚已完成的增量页。
- **诊断与展示**　发送任务在 `payload_json.issue` 记录错误分类，`lookup` 单独记录单条查询的异常、查空或冲突。重新领取清除旧诊断，确认或删除移除任务。部分即时错误仍可从 `lastError` 读取。详情重试提示与草稿提示分开，不保存原始厂商错误、凭证或正文。

## P3-B 发送与恢复规则

适配器必须区分查询成功但无结果和查询失败。前者返回 `nil`，后者抛错。连接超时或凭证失效不等于确认请求不存在。查询必须返回原始请求和稳定服务端身份。增量或推送已合并确认时无需再发。

| 补拉后仍未知 | 手动重试 | 重启核对提交中的任务 |
|---|---|---|
| 查询命中且请求匹配 | 合并确认 | 合并确认 |
| 仅有幂等能力 | 允许沿用原 ID 重试 | 保留未知，等待用户操作 |
| 具有查询能力且查空 | 仅有幂等保障时重放 | 仅有幂等保障时重放 |
| 查询失败或确认冲突 | 阻止本次重发，冲突等待有效确认 | 保留未知及原尝试令牌 |
| 两项均无 | 等待增量确认 | 保留未知 |

**重启边界**　表中自动重放只覆盖在途任务。已显示为未知的失败任务启动时只核对，不重复自动发送。明确拒绝只按用户操作重试。未提交的上传从已保存的资源进度继续。重叠重试以同一消息为单位去重。旧菜单点击不能重新提交已确认消息。

**查询期间的确认与删除**　手动重试等待单条查询时，推送、补拉或其他窗口可能已结束原任务。查询未能确认消息时，先核对任务状态和原尝试令牌。若该尝试已失效，忽略旧查询的错误，不提示失败或重发。仍有效的尝试继续按上表处理。参见 [P5-B 复现与验收](ChatDatabaseAndIMImplementation.md#p5-b-消息发送与迟到事件)。

**一致性检查**　发件任务的确认必须匹配正文、时间、资源映射及身份。成功合并时保存下载改写前的请求摘要，避免用下载后的本机文件名与原始资源标识比较。摘要使用当前 Swift 编码和排序键，只供本地比对，不能作为服务端签名。更改编码时需单独管理版本。没有历史摘要的已确认行，首次重放仍只能按既有身份匹配。

## P3-C 断线与恢复规则

- 上传或发送在途时发生重连，旧请求可能晚于新连接的补拉返回。明确离线时按尝试令牌归还任务。如果原任务已确认或删除，服务仍在线时继续处理下一条。如果确实归队，必须等新一轮重连补拉完成才能在本轮继续领取，重复的入队通知不会触发同一代次的离线重试。未知结果仍按 P3-B 核对。

- 一个登录实例只有一个事件消费者。临时断线保留存活的流，恢复在线事件会触发补拉。事件流自然结束时先排空队列，再转为离线。宿主观察到断流离线后调用 `reconnect()`，适配器应在下一次取流时提供新订阅。同一次断线的重连请求共用恢复任务，先同步再继续发送。恢复过程中再次断线并请求重连时，等待旧请求退出，再按新一轮连接补拉和排空队列。仅断线不会自行重试。没有后台轮询或定时重连。退出或授权过期后必须新建登录实例。
- `connection` 与 `syncState` 独立。连接可用时同步仍可失败。同步空闲仅表示这一轮已返回，未补齐的序号以数据库会话水位为准。明确失效时的重放规则见上方增量契约。
- 声明连续序号且实现历史接口时，即使增量为空也检查会话缺口。每页最多 100 条，必须属于当前会话。历史游标不能是空串或形成循环，空页用 `nil` 结束。某会话的坏页不阻止其余会话补齐，整轮仍报告错误。退出、取消或明确离线会终止后续请求。
- 未知正文类型、未知版本或下载失败会阻止当前增量页提交。适配器须补足解码映射、修正上游数据或恢复下载，再发 `syncRequired` 或显式调用 `synchronize()`。首次启动失败时需要重新登录。推送事件必须另有持久化的增量记录，才能补回漏推和进程中断期间的数据。

## P3-D 已读与回执接入规则

| 通路 | 对接要求 |
|---|---|
| 实时送达、对方已读 | `IMEvent.delivered` 与 `IMEvent.read` 携带会话和发件客户端 ID。可先于确认到达，已读优先。只处理本机已有的有效发件，漏推依靠持久日志补回 |
| 本人阅读上报 | 实现 `IMReceiptTransport.markRead`，以当前已登录身份、会话、入站消息服务端 ID 表达读到此条。重复请求、旧请求和超时后的再次请求必须安全。服务端要校验消息归属和方向，按会话顺序取较新的位置 |
| 回执增量 | 实现 `IMReceiptHistoryTransport.receipts(after:limit:)`。每个客户端独立维护不透明游标。非空页必须有新的非空游标，空尾页返回原值或 `nil`。单页最多 100 条。消息与回执游标不能混用 |
| 本人的其他客户端已读 | 在回执页返回 `ownRead`，指向具有稳定正序号的入站消息。服务端须提供同一会话中各端一致的客户端 ID、服务端 ID 和顺序。缺少这种顺序保证时不要返回本人水位。不要把本人的阅读位置映射成对方已读 |

正式适配器在其他端阅读后应向在线客户端发 `syncRequired`。离线客户端登录或重连时先补消息再补回执。模拟端在同一进程内对共享同一日志的连接发同步提示。跨进程通过启动或下一次同步读取持久记录。模拟日志限单个账号，不能将不同账号指向同一文件。

清空前缺失的历史消息在补拉时仅保存已删除的消息身份，避免跨会话回执被阻塞。删除后的发件确认即使没有序号，也必须提供稳定的服务端 ID。无序号发件可处理对方送达和已读，其他客户端的本人阅读位置仍要求有效序号。

本机按有效入站序号保存阅读位置，补拉更早消息不会恢复未读。没有上报能力时不排队补报。回执页中身份未知或不一致时保留该页之前的游标，修正或补齐后再次同步。回执补拉和阅读上报的错误分别可查 `lastReceiptError` 与 `lastReadReportError`，不回滚已提交的本机阅读。若适配器没有实现可选接口，保留原有本机阅读和实时回执行为。手动标为未读只设置本机提醒。

## P3-E 媒体传输与过期

默认 Demo 继续使用本机 `MockIMProvider`。隔离测试可将 [MockRemoteIMProvider](../Packages/ChatKit/Tests/MigrationTests/Support/MockRemoteMedia.swift) 注入 `ChatService`，传入账号和单独的模拟服务根目录。同一账号的两个客户端各自创建主库和媒体目录，只共享模拟服务根目录。模拟端在账号的 `Remote/` 下保存 `events.db` 与 `media.db`，不需要相册、麦克风或网络权限。

| 环节 | 接入约定 |
|---|---|
| 命名 | 载荷只存受管文件名。远端标识作为不透明值使用，不能拼接为本地路径。原图、缩略图、视频、实况配对视频、语音和文档分别映射，按唯一资源计数 |
| 上传与恢复 | 同账号相同资源名及内容返回相同标识，内容变化必须拒绝。每完成一项即保存进度。取消时保留已完成项，单项从头重传。进入提交阶段后保持原请求，按 P3-B 规则处理未知结果 |
| 下载 | 实现 `IMMediaTransport` 时只向指定新文件写入。可实现 [IMVerifiedMediaTransport](../Packages/ChatKit/Sources/ChatStorage/IMMediaFingerprint.swift)，按远端标识返回上传时固定的长度与 SHA-256。校验通过后发布，损坏缓存可由新副本替换。只提供基础协议时无法检测等长篡改 |
| 过期 | `IMMediaFailure.expired` 表示内容确已失效。未提交任务可用相同原件恢复原标识，适配器必须核验原始摘要。接收方遇到过期资源时保留原游标，等待上游恢复后重试。已入库消息不因重复事件触发下载 |
| 回收 | 删除本地消息不删除模拟端文件。账号启动时核对全部本地引用后回收，保留其他消息、缩略图和草稿仍在用的资源。模拟端 `expire(remoteID:)` 用于隔离演练，没有自动过期定时器 |

模拟端按账号目录隔离，真实后台仍须校验会话权限、下载授权、身份绑定与内容保留策略。测试示例见 [ChatRemoteMediaTests](../Packages/ChatKit/Tests/MigrationTests/ChatRemoteMediaTests.swift)。

## P3-F 适配器接入与续期

以下两种模拟适配器复用 [独立媒体库](../Packages/ChatKit/Tests/MigrationTests/Support/MockRemoteMedia.swift)，只用于本地验证，默认 Demo 仍由 `MockIMProvider` 提供消息。真实接入需要另行确认 SDK 回调、服务鉴权、权限范围和数据保留。

| 契约 | [MockVendorIM](../Packages/ChatKit/Tests/MigrationTests/Support/MockVendorIM.swift) | [MockServerIM](../Packages/ChatKit/Tests/MigrationTests/Support/MockServerIM.swift) |
|---|---|---|
| 身份及消息 | SDK 文本、二进制扩展，映射联系人与客户端 ID | 内存 JSON 报文，幂等键必须与客户端 ID 一致 |
| 提交后超时 | 不承诺查询和幂等，按原 ID 从增量页核对 | 按账号和客户端 ID 查询，同内容重试返回原确认，内容冲突拒绝 |
| 增量和历史 | 保留增量游标，隐藏服务端序号，无历史和回执协议 | 连续序号、历史分页、已读上报及独立回执游标 |
| 账号与媒体 | 主动续期、撤权事件、媒体传输和指纹校验 | 同左 |

### 在隔离目录验证

以下示例在 MigrationTests 的主线程运行，使用共享的测试夹具。每次登录创建新的适配器，两个客户端可使用不同的 `clientRoot` 和同一个 `serverRoot`。模拟目录中的账号与联系人映射必须稳定，不能把未知发送者当作当前联系人。

```swift
let session = FixtureAccountSession(root: clientRoot)
let directory = try MockIMDirectory(
    account: "demo", user: "user-01", peers: ["alex": "peer-07"]
)
let ticket = Data(UUID().uuidString.utf8)
let adapter = try MockServerIM(root: serverRoot, directory: directory, credential: ticket)
let environment = try await session.login(account: "demo", transport: adapter, credential: ticket)
let service = try await environment.service.value
try await session.refreshCredential()
await session.logout()
```

替换为 `MockVendorIM` 可验证受限 SDK 路径。两种模拟端都按账号保存事件日志，不负责向另一真实用户的账号投递。用 `autoReply: true` 验证入站映射，用 `failNextSend` 注入一次故障。模拟票据仅演练凭证轮换，没有真实签发、服务端校时或定时刷新。

### 续期及账号切换

- 宿主根据到期时间或 SDK 提醒主动调用 `session.refreshCredential()`。同一次登录的并发续期只调用一次适配器，成功不重连、不清空任务。临时离线返回 `offline`，由宿主择机重试。
- 只有本次登录明确不能继续时，续期才返回 `rejected`。撤权推送直接发出 `authorizationExpired`。两者均停止原服务并退出。普通发件被拒绝不等同于登录失效。
- [IMAccountBinding](../Packages/ChatKit/Sources/ChatCore/IMProvider.swift) 的 `boundAccount` 须与登录账号相同，`storageScope` 须在服务、租户和远端账号之间保持唯一，禁止包含票据。两个模拟端使用各自固定的后台名和远端用户标识。接入同类服务的不同部署时须加入稳定部署标识。
- 同账号未指定新适配器时复用当前登录。显式传入另一范围时先关闭旧窗口及账号库。相同范围的新凭证不会通过重复登录生效，须调用续期或退出后重新登录。
- 核对 [ChatAdapterTests](../Packages/ChatKit/Tests/MigrationTests/ChatAdapterTests.swift) 和 [ChatAccountTests](../Packages/ChatKit/Tests/MigrationTests/ChatAccountTests.swift)。模拟端成功只证明本地契约成立，生产接入仍需测试真实凭证失效、跨用户投递、重复回调及提交后断网。

## 已验证的接入范围

2026-12-21，[P3-F 最终验收](ChatDatabaseAndIMImplementation.md#p3-f6--完整宿主与接入验收)两轮聊天宿主各 477/477，含 IM 相关 71/71。两个新增账号方法及十个适配器方法按参数展开三轮 42/42。默认后台定向 UI 10/10、跨进程 UI 4/4。壁纸测试补充转场检查后独立 5/5 并通过全组复跑。

2026-12-21，[P3-E 最终验收](ChatDatabaseAndIMImplementation.md#p3-e6--媒体回归与阶段验收)在 iPhone 14 模拟器首轮宿主 464/465，录音启动超时项独立复测 3/3，同一构建全组重跑 465/465，含 IM 相关 59/59。独立模拟媒体专项按参数展开三轮 33/33。默认模拟后台定向 UI 16/16，跨进程 UI 4/4。关闭实况预览时的线程优先级警告在单独复测时也出现。

2026-12-21，[P3-D 最终验收](ChatDatabaseAndIMImplementation.md#p3-d6--完整聊天回归与验收)在 iPhone 14 模拟器通过聊天宿主 458/458，含 IM 相关 52/52。定向 UI 10/10、跨进程 UI 4/4。[已读专项](../Packages/ChatKit/Tests/MigrationTests/ChatReceiptTests.swift)另各重复 5 次通过。模拟客户端使用不同主库和事件流，共享同一账号的模拟服务日志。真实网络的权限控制与推送时序仍须单独联调。

2026-12-21，[P3-C 最终验收](ChatDatabaseAndIMImplementation.md#p3-c6--完整聊天回归与验收)在两台 iPhone 14 模拟器上通过完整聊天宿主 448/448，含 IM 相关 42/42。定向 UI 10/10，跨进程 UI 4/4。新增的 [9 项同步测试](../Demo/DemoTests/ChatSynchronizationTests.swift)另各重复 5 次通过。覆盖模拟后台和故障替身，接入真实服务时仍须验证实际回调、游标有效期及历史保留范围。

2026-12-21，[P3-B 最终验收](ChatDatabaseAndIMImplementation.md#p3-b6--完整宿主与发送相关交互验收)在 iPhone 14 模拟器上通过聊天宿主 439/439，含账号、服务、适配器和传输四个套件共 33/33。定向 UI 10/10，跨进程 UI 3/3。仅涵盖模拟后台和测试替身。

2026-12-21，[P3-A 模拟器审查](ChatDatabaseAndIMImplementation.md#p3-a--im-接入前审查)在 iPhone 14 模拟器上逐阶段重建测试包。最终聊天宿主 432/432，包含账号、服务、适配器和传输四个套件的 **26/26** 个方法。与下方历史清单相比新增跨会话查重与续拉、声明能力与实际协议不一致、发送失败处置三个方法。发送失败方法的七组参数全部通过。复跑当前契约请使用下方 `--profile core`，固定隔离清单仍为原来的 23 项契约。

### 历史隔离验收

2026-12-17，iPhone 14 模拟器和真机的 [隔离清单](../Scripts/chat-isolated-tests.txt) 各通过 46/46，其中 `contract` 各 23/23。模拟器核心组另跑 40/40，方法有重叠。设备、限制和复跑命令见[实施记录](ChatDatabaseAndIMImplementation.md#iphone-14-隔离验证与-im-接入契约)。

| 契约 | 验证方法 | 覆盖内容 |
|---|---|---|
| 账号生命周期 | [ChatAccountTests](../Packages/ChatKit/Tests/MigrationTests/ChatAccountTests.swift) 5 项 | 登录复用、过期退出、切换和旧连接或确认迟到 |
| 本地发件与恢复 | [ChatServiceTests](../Packages/ChatKit/Tests/MigrationTests/ChatServiceTests.swift) 8 项 | 离线队列、回滚重试、冲突、重复和迟到结果 |
| 适配器能力差异 | [ChatProviderContractTests](../Demo/DemoTests/ChatProviderContractTests.swift) 7 项 | 幂等及查询能力组合、回执乱序、重复页、缺口、输入状态和上传中断 |
| 媒体下载 | [ChatTransferTests](../Packages/ChatKit/Tests/MigrationTests/ChatTransferTests.swift) 3 项 | 中断取消与恢复、下载中授权失效、无效资源引用 |

这些结果来自本地模拟端及能力受限的测试替身。接入真实 SDK 或自建服务后仍需按以下顺序验证真实回调、服务端去重和媒体传输。

## 接入验收顺序

1. 运行 `python3 Scripts/test-chat-regression.py --run "$RUN" --device "$PHONE" --profile core --output "$OUT/core"`。对照 `ChatProviderContractTests`、`ChatTransferTests` 和 `ChatAccountTests`，核对功能子集、失联确认、重复页、缺口、鉴权和媒体取消。
2. 将新适配器注入独立测试账号，分别测试断线前后、进程重开、上传中断、推送重放以及 A → B → A。检查消息身份、未读、同步游标、发件队列和文件引用。项目内契约测试使用模拟服务和测试替身，真实后台需要单独联调。
3. 使用完整宿主与聊天 UI 清单复核可见顺序、草稿恢复、发送重试、预览和长按菜单。记录服务版本、能力集合、测试账号范围和未覆盖项。切换回模拟端应使用独立账号，保留原库供核对。

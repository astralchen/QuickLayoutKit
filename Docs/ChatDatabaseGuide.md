# 聊天数据库、消息与媒体维护指南

本指南对应 Demo 的 v5 账号库。建表依据见 [ChatSchema.swift](../Demo/Demo/Features/Chat/Database/ChatSchema.swift)，复测记录见[实施方案](ChatDatabaseAndIMImplementation.md)。新增表或字段时同时检查迁移、观察查询、删除路径和重开测试。表存在并不代表 Demo 已开放对应功能。

## 一个账号有哪些数据

普通启动使用 `Application Support/Chat/Local` 下的 `local-demo` 账号。登录会话使用 `Chat/Sessions`，专用压测使用 `Chat/Performance/<UUID>`。各自根目录下的账号目录由账号字符串的 UTF-8 数据取 SHA-256 得到。每个窗口有独立的选择、输入和阅读位置，服务和连接池按登录会话共享。

P3-F 新增可选的 `IMAccountBinding`。对声明此协议的后台，在根目录下使用 `Providers/<后台范围摘要>/<账号摘要>/`，两个摘要分别由稳定范围及本地账号取 SHA-256。主库、媒体、派生索引、壁纸和同步检查点随范围隔离。默认入口及未声明范围的适配器继续使用原路径。范围与凭证轮换无关，切换范围不会复制旧数据。见 [P3-F 适配器接入与续期](ChatIMIntegrationGuide.md#p3-f-适配器接入与续期)。

| 相对账号目录的位置 | 用途与恢复依据 |
|---|---|
| `Database/main.db` | 主库，保存消息、草稿、任务、同步进度和媒体关系。开库启用外键，检查版本和账号。未知版本或归属错误时停止打开，保留原始数据。 |
| `Database/search.db` | 全文检索与范围索引。由主库重建，`job_type=6` 负责增量变更。首次构建耗时与增量查询分开计量。 |
| `Database/file_index.db` | 文件查询的派生数据。媒体存留依据仍来自主库引用。 |
| `Media/`、`Wallpapers/` | 由账号管理的资源和会话背景。消息与草稿引用相对资源名，重开时用本次账号目录解析。 |
| `mock.db` | 默认模拟服务自己的持久日志，用于断线补拉和结果核对。注入外部适配器时由适配器维护远端状态。 |

[开库代码](../Demo/Demo/Features/Chat/Database/ChatDatabase.swift)仅在新空库创建 v5。旧开发库不导入。排查数据问题应先停写和关闭连接池或使用一致性备份，不能单独拷贝仍有 WAL 写入的主文件作为完整现场。不得以清空账号目录代替处理新数据故障。

## 常用关系与读取

| 场景 | 主库关系和不变量 |
|---|---|
| 目录 | `conversation.last_message_id` 指向末条消息，外连接偏好、背景和草稿。隐藏会话不进列表。Demo 用支持的联系人 ID 订阅，仓储保留全量目录读取。 |
| 消息 | `local_id` 用于本地行定位，`message_id` 连接正文和资源。客户端 ID 在账号内唯一，服务端 ID 和序号各自在会话内唯一。不同键命中不同记录时整批回滚。 |
| 分页 | 使用 `sort_bucket / timeline_order / local_id` 复合游标。时间线取 38 条起步，每页 20 条，最多保留 238 条。窗口边界在同一快照内查询。 |
| 草稿 | `conversation_local_state.draft_revision` 防止其他窗口覆盖更新。正文和附件引用由 `draft` 与 `draft_attachment` 共同保存。版本冲突保留新草稿。 |
| 同步 | `sync_checkpoint` 保存增量游标，`conversation_sync_state` 保存会话水位。确认、推送、历史页和增量页共用合并规则。只有支持连续序号的后台才按序号补缺。 |

### 会话摘要、设置与删除

- 列表按置顶、末条时间、联系人 ID 排序。末条时间读取 `conversation.last_message_time`，有服务端时间时优先使用，详情仍显示消息原时间。排查排序问题时同时核对 `last_message_id`、`last_message_time` 和 `sort_ts`。
- 单条 `chat_background.color_value` 解码失败时，该会话暂用系统壁纸，保留原值并提示加载失败。持续损坏期间同一订阅不重复提示。其他会话继续刷新，用户重新选择有效壁纸后可恢复。
- 整会话删除时在同一事务内递增 `conversation.extra_json.deletionRevision`，缺省为 0。已读取会话的窗口在提交设置、手动未读、清空或整会话删除时传入所见版本，仓储在写入前核对。过期操作返回 `IMFailure.identityConflict`。仅清空记录会推进 `conversation_local_state.generation`，保留删除版本、草稿、设置和壁纸。草稿仍单独核对 `draft_revision`。详见 [P5-E 验收记录](ChatDatabaseAndIMImplementation.md#p5-e-会话管理与账号隔离)。

## 消息从发送到确认

1. 输入栏通过 `DatabaseDraftStore.submit` 排在先前草稿任务之后。`ChatService.submit` 准备附件，由 `ChatMessageRepository.enqueue` 在同一事务内写消息、正文、发件任务、摘要并消费预期草稿版本。事务失败不能清空输入。
2. [发件仓储](../Demo/Demo/Features/Chat/Repositories/ChatOutbox.swift)按本地顺序领取任务。每次尝试用独立的 `attempt_id`，上传进度只允许当前令牌更新。网络调用在事务外执行。
3. 接受确认前核对原请求。确认成功后删除对应发件任务。送达、已读由独立回执推进。详情页仅在活动窗口显示最新入站消息时推进本人已读，列表也可主动标为已读。
4. 收件时先完成必要的媒体准备，再同事务写入消息、会话摘要、未读和增量游标。删除保留去重身份，迟到推送不能复活已删消息。清空历史保留编辑中的草稿，删除会话同时清除其草稿和设置。

| `message.send_status` | 发件任务 `job_type=1` | 处理 |
|---|---|---|
| 0 | 待发 | 等待领取或重连 |
| 1 | 已领取 | 重启先核对结果，未提交的上传可续传 |
| 2 | 已确认的发件任务已移除 | 送达与阅读状态单独维护 |
| 3 | 失败 | 明确拒绝可手动重试。结果未知保留令牌，无幂等保障时先补拉核对，不能盲目重发 |

## 阅读位置与回执

- `message.read_status` 和 `conversation.unread_count` 分别保存入站消息阅读状态和可见未读数。`conversation_local_state.manual_unread` 是本机提醒，远端阅读不会清掉该提醒。
- `message_receipt` 保存对方送达与已读证据，按消息、接收人和回执类型去重。回执页及 `sync_checkpoint` 中的 `receipt` 游标一起提交，独立于消息进度。
- `pending_job` 的类型 7 使用 `read.<会话 ID>` 保存每个会话最新的待补报位置，`ref_id` 指向本机消息 ID。实际传输使用消息对应的服务端 ID。成功按任务与消息身份一起清理，删除目标同时清理该任务。
- 有序消息的本人水位保存在 `conversation.extra_json.readThroughSeq`。迟到历史按此水位计算未读，不能拿它替代 `last_contiguous_seq`。模拟端的 `read_position` 和 `receipt_log` 在 `mock.db` 中按需创建。主库仍为 v5。
- 入站消息首次补齐序号时保留原行号。原消息已读时，按新序号推进阅读位置并处理更早的可见未读。原消息未读且序号落在已有阅读位置内时，只扣减一次。上述变更随整页事务提交，保留本机手动提醒及待上报任务。
- 最新入站消息尚无序号时，本机标读使用本次已读过的最大有效入站序号。没有有效序号就不推断阅读位置。已读上报仍用实际尾条的服务端 ID。
- 重连检查历史缺口时，从连续水位和清空边界中较大的一项向后查找。清空不改账号增量游标，单条删除不扩大清空范围。见 [P5-C 审查和验证](ChatDatabaseAndIMImplementation.md#p5-c-消息接收与已读一致性)。

## 媒体与退出

遇到单条已存附件解码失败时，先保留原始记录和账号内的文件。目录与详情使用已有的不可用提示，搜索索引跳过无法提取的链接内容。此时启动清理缺少完整的引用集合，推迟本轮媒体回收，后续启动重新检查。待发附件直接提交前仍需校验，损坏时将该条标记为 `invalidContent`，后续消息继续发送。草稿摘要无法解析时只省略该条摘要，详情恢复仍会报告错误。参见 [P5-A 审查和验证](ChatDatabaseAndIMImplementation.md#p5-a-数据可靠性与异常恢复)。

默认后台仍由 `MockIMProvider` 读取账号内文件。隔离测试可注入 `MockRemoteIMProvider`，模拟端两个库位于独立根目录，主库仍为 v5。上传进度按完整资源保存，含缩略图和实况配对视频。下载校验失败不发布该页，恢复上游资源后重试。删除本地消息不会使远端资源过期。完整规则见 [P3-E 媒体传输与过期](ChatIMIntegrationGuide.md#p3-e-媒体传输与过期)。

文件先写临时文件再移入账号目录，数据库提交失败时撤销本批新增文件。页面副本通过文件租约保护异步草稿任务。上传记录远端资源 ID，下载按请求与资源身份生成本地名，拒绝非法路径。模拟端启动先补拉，再由 [ChatMediaRecords.swift](../Demo/Demo/Features/Chat/Storage/ChatMediaRecords.swift)核对载荷、图片、语音、视频、文件、媒体组、实况配对视频、缩略图和草稿引用。只回收受管理的无引用文件。

### 草稿提交和共享附件

- 编辑防抖、实际入队的保存操作和数据库修订分别计数。旧操作的失败不能使内容恰好相同的新提交失效。跨窗口仍按读取时的修订号提交，确认替换后也要重新检查版本。
- 从草稿恢复时，同一个账号资源在页面内可以共用一个副本。移除附件前先更新剩余条目的登记，再检查其他草稿和已提交附件的引用。最后一个文件租约释放时再次核对。媒体组只登记就绪项，发送仍要求整组完成导入。
- 账号启动回收文件时，同时检查 `draft.content_json` 中的资源名和 `draft_attachment` 关联。关联缺失但快照有效时保留原件。快照无法解码或资源名无效时推迟整轮媒体回收，可能暂时增加磁盘占用。该检查不会修复关联行或覆盖草稿。详见 [P5-D 验收记录](ChatDatabaseAndIMImplementation.md#p5-d-草稿与附件可靠性)。

自选壁纸单独保存在账号的 `Wallpapers/` 目录。清空记录和删除单条消息保留壁纸。更换壁纸或删除整个会话时，[设置仓储](../Demo/Demo/Features/Chat/Repositories/ChatSettingsRepository.swift)在同一事务内核对原文件名和剩余引用。只有提交成功、最后一个引用已移除，才尝试删除对应的 `UUID.jpg` 普通文件。回滚、其他会话仍在使用、路径异常或同名目录都不会触发删除。此操作不扫描其他文件，也不追溯清理历史遗留图片。

自选照片先写入新文件，再提交设置。账号环境记录各窗口排队中的新图，任一提交成功后由数据库引用管理。若全部失败，设置仓储在写队列内重新检查引用和排队状态，仅尝试回收本次导入的无引用普通文件。引用查询失败时保留文件。无法据此清理进程意外终止前的孤立文件。

窗口断开时，停止本窗口的订阅并将已入队的设置和草稿任务交给原账号，其他窗口继续收发。退出账号时，先撤下仍连接的窗口内容并解除目录绑定，停止收发，再等待当前窗口和已断开窗口的写入任务结束，随后关闭派生库与主库。旧服务拒绝新请求，已接收的编辑仍写入原账号。待补报的阅读进度保留到后续登录。排队任务结束不保证写入成功，磁盘错误仍可使事务失败。验证步骤见[维护验收报告](ChatMaintenanceAcceptance.md#j4-b-04-修正)。

## 如何验证

在独立模拟器上从仓库根目录运行以下命令，`RUN` 指 Debug 测试清单，`PHONE` 指设备 UDID，`OUT` 指本次独立输出目录。查看输出目录下的逐项报告，检查未执行项、SQLite 文件删除警告和 UIKit 转场警告。

```sh
python3 Scripts/test-chat-regression.py --run "$RUN" --device "$PHONE" --profile recovery --output "$OUT/recovery"
python3 Scripts/test-chat-regression.py --run "$RUN" --device "$PHONE" --profile core --output "$OUT/core"
```

恢复组覆盖中断发送、重启、迟到回执、媒体回收、账号切换和草稿冲突。需要验证目录规模时另按实施方案 H5-G 运行 Release 百万行基准。

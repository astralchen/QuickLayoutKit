# P7-J 聊天模块测试归属与兼容策略

> 以下为迁移前的阶段记录。P7-L 的正式归属及验证命令见[本地包迁移验收](ChatPackageMigrationAcceptance.md)。旧生成器与补丁可在迁移前提交 `329da28` 中复查。

2026-12-30 · [验收记录](ChatPackagePreflight.md) · [风险清单](ChatPackageRisks.md) · [接口合同](ChatPackageOwnership.md)

## J1 原测试归属

基线为 `f41b2170751a2a2b1ffe35997af166cc86718d69`。所有搬移都在临时目录内完成。检查单位是原始文件，另按文件核对 Swift Testing 和 XCTest 方法名、断言及显式失败调用次数。未将参数组合、辅助方法或资源文件算作额外执行。静态匹配不等同于测试发现或运行证明。

| 归属 | 原文件 | 方法声明 | 断言及检查调用 |
|---|---:|---:|---:|
| 迁入包的 MigrationTests | 14 | 103 | 781 |
| 完整宿主 DemoTests | 167 | 1,340 | 10,917 |
| 保持原样的 DemoUITests | 55 | 328 | 2,576 |

前两行合计 181 份原单测文件。归属包含测试帮助文件和非聊天测试。另行生成的测试夹具不计入原文件数。逐文件清单由[核对脚本](../Experiments/ChatMigrationRehearsal/audit_tests.py)输出。检查会拒绝原主文件重复、丢失、方法名或检查数量变化及 UI 源码变化。它无法自动判断每条断言的业务语义，仍需人工审查和定向执行。

## J2 隔离包内测试

| 原测试文件 | 方法 | 检查 | 代表场景 |
|---|---:|---:|---|
| ChatAccountTests | 10 | 90 | 已接收写入、切换账号 |
| ChatAdapterTests | 10 | 78 | 服务商与自建后台的本机替身切换 |
| ChatDatabaseTests | 4 | 19 | 重开与账号隔离 |
| ChatLegacyMediaTests | 2 | 24 | 危险及缺失路径 |
| ChatMediaRecoveryTests | 7 | 68 | 只回收未提交副本 |
| ChatReceiptTests | 17 | 106 | 离线已读合并及重启 |
| ChatReconnectTests | 4 | 19 | 发送中重连 |
| ChatRecoveryTests | 8 | 80 | 中断发件恢复与身份保持 |
| ChatRemoteMediaTests | 8 | 85 | 包内配对素材上传与重放 |
| ChatSearchIndexTests | 13 | 71 | 缺失索引检查点 |
| ChatSemanticContractTests | 2 | 18 | 旧消息、草稿和附件 JSON |
| ChatServiceTests | 12 | 81 | 事务回滚及重试身份 |
| ChatTransferTests | 3 | 30 | 连接与失效引用 |
| ChatWindowTests | 3 | 12 | 两个阅读窗口共享已提交消息 |

生成规则（基线 `329da28` 的 `test_ownership.py`）从固定提交读取 4 个模拟适配器和注入协议的账号协调器，将其命名为 FixtureAccountSession。它仅用于检验旧协议与候选服务的协作，不能代替实际宿主登录验证。3 组媒体用例以 Bundle.module 获取同一份 AttachmentPreviewResources.bundle，只打进临时测试目标。没有把约 109 MiB 的素材加入交付产品。

[测试装配](../Packages/ChatKit/Tests/MigrationTests/Support/TestBackend.swift)与共用的完整性、重连帮助方法归测试目标。需要应用资源的 ChatStoredDraftTests、真实窗口、导航、输入法、预览、壁纸和多场景用例继续由 DemoTests 承担。混合测试可在 Debug 中使用测试导入检查 SQL 或操纵故障，应用文件只能导入公共产品。正式迁移前应减少混合测试中的内部导入，避免把临时 SwiftPM 目标或跨模块可见性视作发布合同。

适配保留原断言含义。过期编辑改为检查 ChatClientError.identityConflict，包内部事务仍检查 IMFailure。阻塞退出测试在同一草稿顺序链追加可控任务。语音回归使用可控合成器和候选持久化方法，覆盖合成成功及失败回退。示例历史导入测试保留原资源准备帮助方法，应用实际引导另由 ChatBootstrapTests 覆盖。

## J3 模拟器故障注入

旧的 SimulatorFaults.patch 已退役。[宿主夹具](../Demo/Demo/Features/Chat/Environment/SimulatorFixtures.swift)仅随 `prepare_demo.py --faults` 放进临时应用。生成器仅为临时工程和临时包清单追加 CHAT_REHEARSAL 条件，包源码原样复制。默认清单不定义该条件，Release 和真机也不会编译这些调试入口。

| 宿主触发条件 | 作用与隔离 |
|---|---|
| 指定测试账号且 QLK_CHAT_HOLD_SEND 为 1 | 暂停本次登录的首个发件，终止进程后用同一账号恢复 |
| 指定测试账号且 QLK_CHAT_MISSED_REPLY 为 1 | 只写首条回复的模拟日志并通知已读，下一次启动补拉 |
| 随机回归账号和 -imessage-fail-first-send | 第一次发件拒绝，后续按同一身份重试 |
| 随机回归账号和 preview-unavailable | 在首批样本中替换文件引用，指向新的不存在的相对路径，不删除任何原件 |

模拟器选项随账号后台或首批样本传递。默认包不解析进程参数，没有全局可变故障状态。调试宿主仍需传入匹配的测试账号。测试资料和账号目录不可指向日常数据。

## J4 公共 API 与兼容策略

- ChatCore 保留 24 个顶层类型，ChatRuntime 10 个，ChatMock 1 个。ChatStorage 仍是内部目标。公开图按顶层类型计数，不把初始化器、重载、扩展或编译器合成成员当作独立产品。
- 将 MediaDraftItemContent、MediaDraftItemPresentation、MediaDraftPresentation 和动态角标移回隔离宿主。生成器从原 MediaAttachment.swift 提取展示逻辑，保持原导入状态、媒体比例、失败反馈及显示条件。候选包只负责稳定的媒体数据。原 Demo 的源文件未动。
- 草稿 JSON 仍含 version，编码版本仍为 1。宿主构造器不再接受格式版本，版本字段为包内可见。保留 revision 与显式冲突确认，关闭时拒绝新命令。原文本入口保留既有错误分类，完整会话细分离线、冲突和结果未知，结果未知时不盲目重发。
- 这些更改涉及未发布的 I 阶段候选 API。使用旧候选的试验宿主需移除显式版本参数，并自行持有展示值。当前生产 Demo 和旧库无需执行迁移。
- 保留 Swift tools 6.2、Swift 6、iOS 15 编译下限和 GRDB 7.12.0 精确依赖。壁纸能力需 iOS 16，完整聊天界面及部分资源交互需 iOS 26。未在最低系统和最低工具链运行，暂不承诺二进制 ABI、其他版本的 GRDB 或真实后台接入。后续按公共签名、错误语义、持久化格式分别评估兼容性。版本确定后，破坏性源码变化需显式迁移说明和主版本评审。

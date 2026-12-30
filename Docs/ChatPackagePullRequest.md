# 将聊天核心、自有数据库和模拟后台迁入仓库内 ChatKit，接入 Demo 与独立示例

## 变更目的

让完整 Demo 和独立 iOS 示例共用一套聊天实现。Demo 继续负责联系人、窗口、键盘、输入栏、附件预览和系统权限。独立示例演示纯文本收发、重启和账号切换。保留自有 v5 数据库与本机模拟后台，不接入真实第三方 IM，不发布独立版本。

## 主要变更

- 新增仓库内本地 Swift Package。ChatCore 提供模型，ChatRuntime 提供客户端与会话，ChatMock 提供模拟后台工厂，ChatStorage 保持包内使用。QuickLayoutKit 根产品无新增依赖。
- 原 Demo 的 36 份实现迁出，包内合计 44 份运行源码。保留账号目录、消息编码和媒体相对路径。补齐账号目录互斥、旧账号键核验、窗口观察取消及关库交接。
- 将 14 份白盒单测迁入 MigrationTests，167 份原单测留在 DemoTests，55 份 UI 测试文件保持不变。更新测试选择器，兼容工具只从固定基线读取旧版原件。

## 验收摘要

| 验证 | 结果 |
|---|---|
| 完整 Demo 与 ChatStandalone | Xcode 27.3，arm64，常规 Release 模拟器构建通过 |
| 接口隔离 | 35 个公开顶层类型。Release 拒绝 10 项普通越界访问、3 项显式 SPI 和 5 项测试导入，指定故障标记命中 0/11 |
| 模拟器回归 | L、M 合计去重 34 个方法、43 个实例通过，失败 0、跳过 0。含 5 项 UI、iPad 双窗口、旧写新读及旧版读回 |
| 旧媒体重开修正 | 停止观察并关闭原池后重开。M 定向复测 3 个方法、4 个实例通过，运行时警告 0。已计入上一行 |
| 合并前复核 | 回归脚本 20/20。核对 46 项隔离清单、五份锁、八份测试媒体和六份既有结果包。最后整理只改文档和注释，未重复跑模拟器 |

## 请重点审查

1. 账号退出时，草稿和设置的已接收写入是否都在释放目录锁前完成。旧窗口能否影响删除后重建的会话。
2. 媒体共享引用、关库重开和异常保全。测试用旧版代码、资源和故障入口是否继续与应用隔离。
3. DemoTests 对 ChatStorage 的传递可见性。升级工具链后须复核，避免为白盒测试公开存储产品。

## 剩余风险及回退

- L-W1 的两次早期 GRDB 读池等待在定向复测中未重现。L-W2 的 iPad 双窗口用例通过，控制台仍有 6 条像素缓冲区日志，根因待确认。
- 验收限模拟器与隔离数据库。未验证真实用户目录切换、真机归档、最低系统、完整 UI 或性能预算。
- 出现串库、已提交内容丢失、重复发送或媒体误删时停止切换。等待所有写入与会话关闭，保留主库、WAL、SHM、媒体、壁纸、模拟日志及账号标记。用最新副本验证迁移前 `329da28` 的 Demo 可读后再整体回退。新旧版本禁止同时写入同一目录。

## 审查材料

[实施记录](https://github.com/astralchen/QuickLayoutKit/blob/03713fead0dfdfd7cb4a8b4f658fa8895d4a5740/Docs/ChatDatabaseAndIMImplementation.md) · [拆包方案](https://github.com/astralchen/QuickLayoutKit/blob/03713fead0dfdfd7cb4a8b4f658fa8895d4a5740/Docs/ChatModularizationPlan.md) · [阶段清单](https://github.com/astralchen/QuickLayoutKit/blob/03713fead0dfdfd7cb4a8b4f658fa8895d4a5740/Docs/ChatModularizationChecklist.md) · [完整验收报告](https://github.com/astralchen/QuickLayoutKit/blob/03713fead0dfdfd7cb4a8b4f658fa8895d4a5740/Docs/ChatPackageMigrationAcceptance.md) · [合并前审查](https://github.com/astralchen/QuickLayoutKit/blob/03713fead0dfdfd7cb4a8b4f658fa8895d4a5740/Docs/ChatPackagePreMergeReview.md) · [剩余风险](https://github.com/astralchen/QuickLayoutKit/blob/03713fead0dfdfd7cb4a8b4f658fa8895d4a5740/Docs/ChatPackageRisks.md)

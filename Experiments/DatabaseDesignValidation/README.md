# IM 数据库设计 XCTest

这套独立的 iOS XCTest 验证 [IM 数据库设计](../../Docs/mobile_wechat_database_design_field_comments.md)中的 GRDB 实现。准备脚本提取文档里的 Swift 和 v3 SQL，主项目的 `Package.swift` 无需引入测试依赖。

## 运行

使用 Xcode 27.2 或具备 Swift 6.1 及相应 iOS 运行时的 Xcode。测试宿主的部署目标是 iOS 17.4。首次运行需要网络获取固定提交的 GRDB v7.12.0。加密配置另下载 SQLCipher 4.11.0 Community 的官方 XCFramework，并按其 SwiftPM 校验值验证下载内容。

从仓库根目录运行明文模拟器测试。模拟器名称和运行时可用 `xcrun simctl list devices available` 查询。

```sh
./Experiments/DatabaseDesignValidation/run-xctest.sh plain 'platform=iOS Simulator,name=iPhone 15 Pro,OS=17.4'
```

运行加密真机测试前，将已信任的 iPhone 接入 Xcode，启用开发者模式并保持解锁。使用包含该设备的开发签名团队和描述文件。`xcrun devicectl list devices` 可以查询设备 ID。

```sh
./Experiments/DatabaseDesignValidation/run-xctest.sh cipher 'platform=iOS,id=DEVICE_UDID' DEVELOPMENT_TEAM=TEAM_ID
```

Xcode 还需要自动管理描述文件时，可在确认团队权限后附加 `-allowProvisioningUpdates`。要单独运行某个用例，可追加 `-only-testing:DatabaseDesignTests/DatabaseDesignTests/testMigratesVersion2AndPreservesAutoincrementWatermark`。

脚本会输出本次 `.xcresult` 的路径。运行目录、依赖缓存和结果都放在本实验的 `.build/` 下。可以在 Xcode 中打开结果包查看断言与日志，或用 `xcrun xcresulttool get test-results summary --path RESULT_PATH` 查看摘要。

## 覆盖范围

| 用例 | 验证内容 |
|---|---|
| 建库与重开 | 主库 39 张表、搜索库、文件索引库、完整性及外键检查 |
| v1 → v3 | WAL 中已提交的更新、可选扩展表、缺少 `edited_at` 的编辑历史、内容与媒体映射 |
| v2 → v3 | 生成列迁移、原 JSON 文本、游标与任务保留、已删除行的自增水位 |
| 迁移回滚 | 重复消息、重复全局设置、缺失载荷。回滚后目标库为空，源快照字节一致 |
| 消息与搜索 | 三种身份键、确认重放、9,001 条可见消息的索引分页、中文 FTS5、编辑与删除 |
| 加密配置 | 三库独立 Keychain 密钥、缺失或错误密钥拒绝、SQLCipher 3 旧库迁移、错误快照密钥回滚 |

`Fixtures/` 保存旧版建表 SQL 与合成数据。每个测试独立创建数据库，使用当前构建配置写入和迁移旧库。加密测试使用随机 Keychain 测试密钥，结束时删除本次创建的条目和临时数据库。

错误密钥用例会触发 SQLCipher 的 `hmac check failed` 日志，XCTest 断言会检查返回的 SQLite 错误码和目标库状态。

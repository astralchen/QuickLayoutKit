# 手机微信级 IM 本地数据库详细设计

> 说明：微信手机端真实完整数据库表结构没有官方公开。本文分为两部分：
>
> 1. **公开可确认信息**：基于腾讯官方 WCDB 资料和公开项目中可观察到的事实。
> 2. **工程化设计方案**：基于移动 IM、微信级聊天产品的通用工程实践整理，可用于自研 IM、本地聊天存储、仿微信消息系统设计。

---

## 一、公开可确认的信息

腾讯官方公开资料中可以确认：

- 微信内部使用 **WCDB** 作为移动端数据库框架。
- WCDB 基于 **SQLite** 和 **SQLCipher**。
- WCDB 支持：
  - 数据库加密
  - 全文搜索
  - 字段升级
  - 数据迁移
  - 损坏修复
  - 数据压缩
  - 多线程安全访问
- 公开分析工具中，Android 微信用户目录下常见核心数据库文件，例如 `EnMicroMsg.db`。

因此可以合理判断，微信移动端数据库并不是简单的一张聊天记录表，而是接近下面这种结构：

- 核心消息数据库
- 联系人/会话/索引表
- 媒体资源文件目录
- 搜索索引库
- 加密与迁移层
- 数据修复与压缩机制

---

## 二、整体数据库分层设计

如果设计一个“手机微信级”的 IM 本地数据库，建议拆成以下几层。

### 1. 账户层

每个登录账号使用独立目录和数据库连接。每个 `main.db` 只登记一行当前账号 `user`，消息参与者使用服务端用户 ID。

推荐目录结构：

```text
account_xxx/
  main.db
  search.db
  file_index.db
  media/
  cache/
```

好处：

- 多账号切换简单
- 退出登录时可单独清理
- 避免账号之间串数据
- 加密密钥可按账号管理

---

### 2. 主业务库 main.db

存储第四节和第十八节的普通表。会话、消息头、内容、会话摘要、未读计数、同步位点、媒体资源与持久化任务在同一库中完成事务提交。

---

### 3. 搜索库 search.db

存储第九节的 `fts_message`。索引由主库内容派生，按主库任务队列异步维护，可以清空并重建。联系人、群名和文件的独立全文索引作为后续扩展。

---

### 4. 文件索引库 file_index.db

存储第十节的 `media_file_index`，用于按路径反查资源。持久化的路径、上传下载状态和服务器资源标识由 `main.db.media_resource` 管理，文件索引从主库和磁盘重建。

---

### 5. 缓存层

缓存层不要求强一致，可以丢失后重建。

适合存储：

- 头像缓存
- 会话列表 UI 快照
- 最近表情
- 已解码富文本
- 可丢弃的上传进度展示

---

## 三、核心实体关系

推荐核心实体：

- `user`
- `contact`
- `conversation`
- `conversation_member`
- `message`
- `message_text`
- `message_image`
- `message_voice`
- `message_video`
- `message_file`
- `message_receipt`
- `message_reaction`
- `message_revoke`
- `message_payload`
- `media_resource`
- `draft`
- `sync_checkpoint`
- `conversation_sync_state`
- `pending_job`

### 核心关系

- `user` 持有联系人、会话和账号级配置。会话目标及成员的服务端 ID 可以指向尚未同步到通讯录的对象。
- `conversation` 持有消息、群成员、草稿和会话同步位点。最新消息字段是同库投影，按有效消息顺序维护。
- 消息内容以 `message.message_id` 为子表主键与外键。一条消息最多有一条与其 `msg_type` 对应的内容，由入库事务校验。媒体内容再引用 `media_resource.media_id`。
- 回执、反应、撤回、置顶、编辑历史和本地状态依附消息。收藏的原消息 ID 是来源线索，收藏内容按自己的生命周期保存。
- 搜索库和文件索引库只持有跨库标识。跨库变更通过主库任务和可重建索引收敛。

---

## 四、核心表结构设计

### 建库顺序与字段约定

当前结构版本为 3。使用第二十节的 GRDB 建库函数，主库事务执行第四节和第十八节的建表及索引，再写入当前账号和 `PRAGMA user_version = 3`。第九节和第十节的 DDL 分别用于 `search.db` 和 `file_index.db`。

- 未特别说明的时间戳统一使用 Unix 毫秒。时长使用毫秒，宽高使用像素，文件体积使用字节。通知时段使用设备本地时钟 `HH:mm`。
- 布尔字段使用 `NOT NULL` 和 `CHECK` 约束为 0 或 1。支持继承的通知开关使用 `NULL` 表示采用账号设置。
- `user_id` 表示本地库所属账号。`sender_id`、`member_id`、`recipient_id`、`actor_id`、`operator_id` 表示服务端业务参与者。
- 行尾 `--` 是文档字段注释。枚举值和默认值由对应章节与 DDL 定义。

## 1. 用户表 user

```sql
CREATE TABLE user (
    user_id              TEXT NOT NULL PRIMARY KEY,           -- 当前账号的服务端用户 ID
    wxid                 TEXT UNIQUE,                         -- 微信号/业务账号唯一标识
    nickname             TEXT,                                -- 用户昵称
    avatar_url           TEXT,                                -- 头像远程地址
    gender               INTEGER,                             -- 账号协议的性别值，未提供时为空
    region               TEXT,                                -- 地区信息
    signature            TEXT,                                -- 个性签名
    remark               TEXT,                                -- 当前账号的本地备注
    mobile               TEXT,                                -- 手机号，建议脱敏或加密存储
    extra_json           TEXT,                                -- 扩展字段，存放暂未结构化的业务数据
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    created_at           INTEGER                        -- 创建时间，Unix 毫秒时间戳
);

CREATE UNIQUE INDEX idx_user_single_account ON user((1));
```

### 字段说明

| 字段 | 说明 |
|---|---|
| `user_id` | 当前账号的服务端用户 ID |
| `wxid` | 用户唯一标识，可理解为业务账号 ID |
| `nickname` | 昵称 |
| `avatar_url` | 头像地址 |
| `gender` | 性别 |
| `region` | 地区 |
| `signature` | 个性签名 |
| `remark` | 当前账号的本地备注 |
| `mobile` | 可为空的手机号，按应用的数据保护策略存储 |
| `extra_json` | 扩展字段 |
| `updated_at` | 更新时间 |
| `created_at` | 创建时间 |

---

## 2. 联系人表 contact

```sql
CREATE TABLE contact (
    contact_id           TEXT NOT NULL PRIMARY KEY,           -- 联系人记录 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    wxid                 TEXT NOT NULL,                       -- 通讯录统一命名空间内的服务端对象 ID
    nickname             TEXT,                                -- 用户昵称
    remark               TEXT,                                -- 联系人备注名
    avatar_url           TEXT,                                -- 头像远程地址
    type                 INTEGER NOT NULL,                    -- 联系人类型枚举
    is_starred           INTEGER NOT NULL DEFAULT 0 CHECK (is_starred IN (0, 1)), -- 是否星标/特别关注，0 否 1 是
    is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)), -- 联系人是否逻辑删除，0 否 1 是
    source               INTEGER,                             -- 服务端联系人来源码，未知时为空
    extra_json           TEXT,                                -- 扩展字段，存放暂未结构化的业务数据
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    created_at           INTEGER                        -- 创建时间，Unix 毫秒时间戳
);

CREATE UNIQUE INDEX idx_contact_user_wxid ON contact(user_id, wxid);
CREATE INDEX idx_contact_user_updated ON contact(user_id, updated_at);
```

### type 建议枚举

| 值 | 含义 |
|---|---|
| 1 | 好友 |
| 2 | 群 |
| 3 | 公众号 |
| 4 | 系统账号 |
| 5 | 陌生人 |

---

## 3. 会话表 conversation

```sql
CREATE TABLE conversation (
    conversation_id      TEXT NOT NULL PRIMARY KEY,           -- 会话 ID，单聊/群聊/系统会话的唯一标识
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    biz_type             INTEGER NOT NULL,                    -- 会话业务类型枚举
    target_id            TEXT NOT NULL,                       -- 会话目标 ID，单聊为对方用户 ID，群聊为群 ID
    title                TEXT,                                -- 标题
    avatar_url           TEXT,                                -- 头像远程地址
    last_message_id      TEXT,                                -- 本会话最后可见消息的 message_id，无消息时为空
    last_message_time    INTEGER,                             -- 最后一条消息时间
    last_message_digest  TEXT,                                -- 最后一条消息摘要文本
    unread_count         INTEGER NOT NULL DEFAULT 0 CHECK (unread_count >= 0), -- 当前会话未读入站消息数
    is_pinned            INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1)), -- 是否置顶，0 否 1 是
    is_muted             INTEGER NOT NULL DEFAULT 0 CHECK (is_muted IN (0, 1)), -- 是否免打扰，0 否 1 是
    is_hidden            INTEGER NOT NULL DEFAULT 0 CHECK (is_hidden IN (0, 1)), -- 是否隐藏会话，0 否 1 是
    sort_ts              INTEGER NOT NULL,                    -- 会话列表排序时间，无可见消息时回退到会话创建时间
    extra_json           TEXT,                                -- 扩展字段，存放暂未结构化的业务数据
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    created_at           INTEGER,                             -- 会话创建时间
    FOREIGN KEY (conversation_id, last_message_id)
        REFERENCES message(conversation_id, message_id) DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX idx_conversation_user_sort
    ON conversation(user_id, is_pinned DESC, sort_ts DESC, conversation_id DESC)
    WHERE is_hidden = 0;
CREATE UNIQUE INDEX idx_conversation_user_target ON conversation(user_id, biz_type, target_id);
```

### biz_type 建议枚举

| 值 | 含义 |
|---|---|
| 1 | 单聊 |
| 2 | 群聊 |
| 3 | 系统会话 |
| 4 | 服务号/订阅号 |

### 设计重点

会话表应当冗余以下字段：

- `last_message_id`
- `last_message_time`
- `last_message_digest`
- `unread_count`
- `sort_ts`

这样会话列表可以直接读取，不需要每次从消息表实时聚合。

---

## 4. 群成员表 conversation_member

```sql
CREATE TABLE conversation_member (
    id                   INTEGER PRIMARY KEY AUTOINCREMENT,   -- 自增主键 ID
    conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 会话 ID，单聊/群聊/系统会话的唯一标识
    member_id            TEXT NOT NULL,                       -- 群成员用户 ID
    display_name         TEXT,                                -- 成员在群内的显示名称
    role                 INTEGER DEFAULT 0,                   -- 群成员角色枚举
    join_time            INTEGER,                             -- 入群时间
    extra_json           TEXT,                                -- 扩展字段，存放暂未结构化的业务数据
    UNIQUE(conversation_id, member_id)
);
```

### role 建议枚举

| 值 | 含义 |
|---|---|
| 0 | 普通成员 |
| 1 | 管理员 |
| 2 | 群主 |

---

## 5. 消息主表 message

消息主表只存公共字段，不建议把所有消息类型字段都塞进一张大表。

```sql
CREATE TABLE message (
    local_id             INTEGER PRIMARY KEY AUTOINCREMENT,   -- 本库生成的整数行号，搜索索引使用同一 rowid
    message_id           TEXT NOT NULL UNIQUE,                -- 本地稳定 UUID，确认发送后保持不变
    conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 所属会话
    sender_id            TEXT NOT NULL,                       -- 服务端发送者 ID
    client_msg_id        TEXT UNIQUE CHECK (client_msg_id <> ''),                         -- 客户端发送 UUID，重试沿用，未知时为空
    server_msg_id        TEXT CHECK (server_msg_id <> ''),                                -- 会话内唯一的服务端 ID，未确认时为空
    seq                  INTEGER CHECK (seq IS NULL OR (typeof(seq) = 'integer' AND seq > 0)),             -- 会话内唯一的已确认服务端正序号，未确认时为空
    msg_type             INTEGER NOT NULL CHECK (msg_type BETWEEN 1 AND 13), -- 内容类型，见类型表
    direction            INTEGER NOT NULL CHECK (direction IN (1, 2)), -- 1 发出，2 收到
    send_status          INTEGER NOT NULL CHECK (send_status IN (0, 1, 2, 3)), -- 发送状态，收到或已确认的消息为 2
    delivery_status      INTEGER NOT NULL DEFAULT 0 CHECK (delivery_status IN (0, 1, 2)), -- 发送消息的投递状态
    read_status          INTEGER NOT NULL DEFAULT 0 CHECK (read_status IN (0, 1)), -- 当前账号对入站消息的已读状态
    revoke_status        INTEGER NOT NULL DEFAULT 0 CHECK (revoke_status IN (0, 1)), -- 0 正常，1 已撤回
    is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)), -- 本机隐藏标记，0 否 1 是
    quoted_message_id    TEXT,                                -- 原引用消息的本地 message_id，可保留失效引用
    reply_to_message_id  TEXT,                                -- 回复目标的本地 message_id，可保留失效引用
    server_time          INTEGER,                             -- 服务端时间，ACK 前可为空
    local_time           INTEGER NOT NULL,                    -- 本地首次创建或接收时间，重试保持原值
    edit_version         INTEGER NOT NULL DEFAULT 0 CHECK (edit_version >= 0), -- 内容版本，0 表示原版
    edited_at            INTEGER,                             -- 最近一次生效的编辑时间，未编辑时为空
    extra_json           TEXT,                                -- 消息头扩展 JSON

    sort_bucket          INTEGER NOT NULL DEFAULT 1,          -- 1 待确认，0 有服务端序号
    sort_seq             INTEGER NOT NULL DEFAULT 0,          -- 已确认时为 seq，待确认时固定为 0
    CHECK (sort_bucket = CASE WHEN seq IS NULL THEN 1 ELSE 0 END),
    CHECK (sort_seq = coalesce(seq, 0)),
    UNIQUE (conversation_id, message_id)
);

CREATE INDEX idx_message_visible_page ON message(conversation_id, sort_bucket DESC, sort_seq DESC, local_id DESC)
    WHERE is_deleted = 0;
CREATE UNIQUE INDEX idx_message_server_msg_id ON message(conversation_id, server_msg_id)
    WHERE server_msg_id IS NOT NULL;
CREATE UNIQUE INDEX idx_message_conversation_seq ON message(conversation_id, seq)
    WHERE seq IS NOT NULL;
```

### msg_type 建议枚举

| 值 | 类型 |
|---|---|
| 1 | 文本 |
| 2 | 图片 |
| 3 | 语音 |
| 4 | 视频 |
| 5 | 文件 |
| 6 | 名片 |
| 7 | 位置 |
| 8 | 系统消息 |
| 9 | 服务端独立撤回提示 |
| 10 | 表情 |
| 11 | 引用消息 |
| 12 | 卡片消息 |
| 13 | 通话记录 |

### direction 建议枚举

| 值 | 含义 |
|---|---|
| 1 | 发出 |
| 2 | 收到 |

### send_status 建议枚举

| 值 | 含义 |
|---|---|
| 0 | 待发送 |
| 1 | 发送中 |
| 2 | 发送成功 |
| 3 | 发送失败 |

### delivery_status 建议枚举

| 值 | 含义 |
|---|---|
| 0 | 未投递 |
| 1 | 已投递服务器 |
| 2 | 已到达对端设备 |

### read_status 建议枚举

| 值 | 含义 |
|---|---|
| 0 | 未读 |
| 1 | 已读 |

---

## 6. 文本消息表 message_text

```sql
CREATE TABLE message_text (
    message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE, -- 本消息的稳定 ID
    text                 TEXT NOT NULL,                       -- 原始文本
    mentions_json        TEXT,                                -- @ 成员的服务端用户 ID 数组
    at_all               INTEGER NOT NULL DEFAULT 0 CHECK (at_all IN (0, 1)), -- 是否 @ 全体成员
    rich_text_json       TEXT                           -- 富文本结构 JSON，格式由消息协议版本决定
);
```

### 字段说明

| 字段 | 说明 |
|---|---|
| `message_id` | 与消息头一对一对应的稳定本地 ID |
| `text` | 文本内容 |
| `mentions_json` | @ 用户列表 |
| `at_all` | 是否 @ 所有人 |
| `rich_text_json` | 富文本扩展数据 |

---

## 7. 图片消息表 message_image

```sql
CREATE TABLE message_image (
    message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE, -- 本消息的稳定 ID
    media_id             TEXT NOT NULL REFERENCES media_resource(media_id) -- 本地媒体资源 ID
);

CREATE INDEX idx_message_image_media ON message_image(media_id);
```

---

## 8. 语音消息表 message_voice

```sql
CREATE TABLE message_voice (
    message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE, -- 本消息的稳定 ID
    media_id             TEXT NOT NULL REFERENCES media_resource(media_id), -- 本地媒体资源 ID
    transcript           TEXT -- 语音转写文本，未转写时为空
);

CREATE INDEX idx_message_voice_media ON message_voice(media_id);
```

---

## 9. 视频消息表 message_video

```sql
CREATE TABLE message_video (
    message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE, -- 本消息的稳定 ID
    media_id             TEXT NOT NULL REFERENCES media_resource(media_id) -- 本地媒体资源 ID
);

CREATE INDEX idx_message_video_media ON message_video(media_id);
```

---

## 10. 文件消息表 message_file

```sql
CREATE TABLE message_file (
    message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE, -- 本消息的稳定 ID
    media_id             TEXT NOT NULL REFERENCES media_resource(media_id), -- 本地媒体资源 ID
    file_name            TEXT,                                -- 展示文件名，保留原始文件名
    file_ext             TEXT -- 原文件扩展名，不含点
);

CREATE INDEX idx_message_file_media ON message_file(media_id);
```

---

## 11. 消息已读回执表 message_receipt

```sql
CREATE TABLE message_receipt (
    id                   INTEGER PRIMARY KEY AUTOINCREMENT,   -- 自增主键 ID
    message_id           TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE, -- 消息 ID，本地全局唯一
    recipient_id         TEXT NOT NULL,                       -- 发出该回执的服务端收件人 ID
    receipt_type         INTEGER NOT NULL,                    -- 回执类型，送达或已读
    receipt_time         INTEGER,                             -- 回执时间
    UNIQUE(message_id, recipient_id, receipt_type)
);
```

### receipt_type 建议枚举

| 值 | 含义 |
|---|---|
| 1 | 已送达 |
| 2 | 已读 |

---

## 12. 消息反应表 message_reaction

```sql
CREATE TABLE message_reaction (
    id                   INTEGER PRIMARY KEY AUTOINCREMENT,   -- 自增主键 ID
    message_id           TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE, -- 消息 ID，本地全局唯一
    actor_id             TEXT NOT NULL,                       -- 添加该反应的服务端用户 ID
    reaction             TEXT NOT NULL,                       -- 表情回应内容，例如 👍 或 emoji key
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    UNIQUE(message_id, actor_id, reaction)
);
```

用于实现：

- 点赞
- 表情回应
- Emoji reaction

---

## 13. 撤回记录表 message_revoke

```sql
CREATE TABLE message_revoke (
    message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE, -- 消息 ID，本地全局唯一
    operator_id          TEXT NOT NULL,                       -- 操作者用户 ID
    revoke_time          INTEGER NOT NULL,                    -- 撤回时间
    reason               TEXT,                                -- 原因说明
    replace_text         TEXT                           -- 撤回后展示的替代文案
);
```

### 撤回逻辑建议

撤回不建议物理删除原消息，而是：

1. `message.revoke_status = 1`
2. 插入 `message_revoke`
3. UI 渲染为撤回提示
4. 如果撤回的是最后一条消息，更新会话摘要

例如：

- 你撤回了一条消息
- 对方撤回了一条消息
- 管理员撤回了一条成员消息

---

## 14. 草稿表 draft

```sql
CREATE TABLE draft (
    conversation_id      TEXT NOT NULL PRIMARY KEY REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 会话 ID，单聊/群聊/系统会话的唯一标识
    text                 TEXT,                                -- 文本消息内容
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);
```

每个会话最多一份草稿，以本表为准。会话列表可按会话主键关联草稿。清除草稿时删除草稿行。

---

## 15. 同步游标表 sync_checkpoint

```sql
CREATE TABLE sync_checkpoint (
    biz_key              TEXT NOT NULL PRIMARY KEY,           -- 账号级数据流，如 contact、conversation 或 message
    cursor               TEXT,                                -- 该数据流的服务端不透明游标，首次同步时为空
    updated_at           INTEGER                        -- 游标最后更新时间
);

CREATE TABLE conversation_sync_state (
    conversation_id      TEXT NOT NULL PRIMARY KEY REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 会话 ID
    last_contiguous_seq  INTEGER NOT NULL DEFAULT 0 CHECK (last_contiguous_seq >= 0), -- 已连续确认的序号水位，0 表示从未同步
    updated_at           INTEGER                        -- 最近一次推进水位的时间
);
```

账号级游标随同步批次提交。会话级水位仅在缺口确认补齐后推进，已存在的最大 `seq` 可以暂时大于连续水位。

---

## 16. 本地任务表 pending_job

```sql
CREATE TABLE pending_job (
    job_id               TEXT NOT NULL PRIMARY KEY,           -- 本地任务 ID
    job_type             INTEGER NOT NULL CHECK (job_type BETWEEN 1 AND 7), -- 任务类型，见下表
    ref_id               TEXT CHECK (job_type = 7 OR ref_id IS NOT NULL), -- 关联的 message_id 或 media_id，同步任务允许为空
    payload_json         TEXT,                                -- 任务参数 JSON，搜索任务包含 local_id
    status               INTEGER NOT NULL DEFAULT 0 CHECK (status IN (0, 1, 2, 3)), -- 0 待执行，1 执行中，2 成功，3 终止失败
    retry_count          INTEGER NOT NULL DEFAULT 0 CHECK (retry_count >= 0), -- 已重试次数
    next_retry_at        INTEGER,                             -- 到期后可重试，空值表示立即可运行
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);

CREATE INDEX idx_job_status_retry ON pending_job(status, next_retry_at);
CREATE UNIQUE INDEX idx_job_search_message ON pending_job(ref_id) WHERE job_type = 6;
```

| `job_type` | 任务 |
|---|---|
| 1 | 消息重发 |
| 2 | 图片上传 |
| 3 | 视频及其他媒体上传 |
| 4 | 媒体下载 |
| 5 | 缩略图生成 |
| 6 | 消息索引更新或删除 |
| 7 | 消息补偿同步 |

类型 1 的 `ref_id` 指向 `message_id`，类型 2–5 指向本地 `media_id`，类型 6 指向 `message_id`，类型 7 允许空值。只领取 `status = 0 AND (next_retry_at IS NULL OR next_retry_at <= :now)` 的任务。可重试失败恢复为 0 并填写下次执行时间，补偿上次进程留下的执行中任务时沿用原业务幂等键。

---

## 17. 其他消息内容表 message_payload

```sql
CREATE TABLE message_payload (
    message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE, -- 本消息的稳定 ID
    schema_version       INTEGER NOT NULL CHECK (schema_version >= 0), -- 0 为导入的旧载荷，1 为本节定义的载荷
    payload_json         TEXT NOT NULL                         -- 已由写入方解析和校验的 JSON 文本
);
```

第 1 版载荷的必填键如下。写入前调用第二十节的 `IMPayloadJSON.validatedV1`，并绑定其返回的原文本。读取时用 Swift 解码，未知字段随原文本保留。迁移生成的第 0 版载荷使用同节的 `encode`。

| `msg_type` | 必填键 |
|---|---|
| 6 名片 | `user_id`，服务端名片对象 ID |
| 7 位置 | `latitude`、`longitude`，WGS 84 十进制度 |
| 8 系统消息 | `code`，系统事件类型 |
| 9 独立撤回提示 | `text`，提示文本，仅用于服务端独立下发的提示消息 |
| 10 表情 | `emoji_id`，消息协议中的表情标识 |
| 11 引用消息 | `text`、`quoted_digest`，回复正文和原消息快照 |
| 12 卡片 | `card_type`、`title`，卡片类型和标题 |
| 13 通话记录 | `call_id`、`result`，服务端通话 ID 和结果 |

---

## 18. 媒体资源表 media_resource

```sql
CREATE TABLE media_resource (
    media_id             TEXT NOT NULL PRIMARY KEY,           -- 本地稳定资源 ID，上传前即可分配
    remote_media_id      TEXT,                                -- 服务端资源 ID，上传确认后回填
    legacy_media_id      TEXT,                                -- v1 原资源标识，仅用于兼容导入
    kind                 INTEGER NOT NULL CHECK (kind IN (1, 2, 3, 4)), -- 1 图片，2 语音，3 视频，4 文件
    local_path           TEXT,                                -- 相对于账号 media 目录的本地路径
    thumb_path           TEXT,                                -- 相对于账号 media 目录的缩略图路径
    cdn_url              TEXT,                                -- 服务器资源 URL，可在失效后更新
    md5                  TEXT,                                -- 内容校验或缓存去重提示
    format               TEXT,                                -- 文件格式或编码，如 jpg、amr、mp4
    width                INTEGER CHECK (width >= 0),          -- 图片或视频宽度，单位像素
    height               INTEGER CHECK (height >= 0),         -- 图片或视频高度，单位像素
    duration_ms          INTEGER CHECK (duration_ms >= 0),    -- 语音或视频时长，单位毫秒
    size_bytes           INTEGER CHECK (size_bytes >= 0),     -- 文件大小，单位字节
    upload_status        INTEGER NOT NULL DEFAULT 0 CHECK (upload_status IN (0, 1, 2, 3)), -- 上传状态
    download_status      INTEGER NOT NULL DEFAULT 0 CHECK (download_status IN (0, 1, 2, 3)) -- 下载状态
);
```

上传和下载使用各自的状态，值均为 0 未开始、1 进行中、2 完成、3 失败。成功上传后更新服务器资源字段，文件索引只派生已知本地路径。

---

## 五、为什么消息要“头表 + 内容分表”

不建议把文本、图片、视频、语音、文件、位置、卡片、引用消息全部塞到 `message` 一张表里。

### 单表问题

- 字段太多
- 空字段太多
- 索引浪费
- 表迁移困难
- 会话列表读取变慢
- 不同消息类型扩展困难

### 内容归属

`msg_type` 1–5 依次使用 `message_text`、`message_image`、`message_voice`、`message_video`、`message_file`，6–13 使用 `message_payload`。内容表以 `message_id` 唯一关联主表。入库事务验证类型对应、完整载荷和资源类型。撤回保留原消息类型，优先按 `revoke_status` 渲染并更新搜索索引。

---

## 六、消息 ID 与幂等

| 键 | 范围和用途 |
|---|---|
| `message_id` | 本地稳定 UUID，引用、内容和 UI 行身份沿用此 ID |
| `local_id` | 当前 `main.db` 的自增整数，供排序和搜索行映射使用 |
| `client_msg_id` | 账号库内唯一的发送 UUID，首次写入前分配，重试沿用 |
| `(conversation_id, server_msg_id)` | 已知时标识一条服务端消息 |
| `(conversation_id, seq)` | 已知时标识会话内一个正整数消息序号，范围查询使用同一唯一索引 |

协议约定每个已知 `seq` 对应会话内一条消息。对于本端生成的消息，同一条消息的 ACK、实时推送、历史批次应透传 `client_msg_id`，以便在 ACK 先到或推送先到的情况下合并到原本地行。

在 GRDB 的同一 `DatabaseQueue.write` 事务执行以下查找和写入。将三个键各自的命中行取并集。无服务端键的新发消息至少携带 `client_msg_id`，同步消息至少携带一个服务端键。

```sql
SELECT local_id, message_id, conversation_id, sender_id, direction, msg_type, client_msg_id, server_msg_id, seq
FROM message WHERE client_msg_id = :client_msg_id
UNION
SELECT local_id, message_id, conversation_id, sender_id, direction, msg_type, client_msg_id, server_msg_id, seq
FROM message WHERE conversation_id = :conversation_id AND server_msg_id = :server_msg_id
UNION
SELECT local_id, message_id, conversation_id, sender_id, direction, msg_type, client_msg_id, server_msg_id, seq
FROM message WHERE conversation_id = :conversation_id AND seq = :seq;
```

- 无命中时插入消息头和类型对应的内容，并初始化可见性与已读状态。
- 命中同一行时校验会话、发送者、方向、类型与已知标识，再补齐缺失的标识和确认时间。保留本地 ID、已有内容版本、撤回状态、本机删除状态和已读状态。
- 命中多行或已知标识冲突时回滚当前事件，登记修复任务。写事务串行执行查找和写入，唯一索引同时约束意外的重复插入。

首次插入时，序号与两个排序字段使用同一个绑定参数。插入后在同一事务按 `message_id` 读取 `local_id`。

```sql
INSERT INTO message (
    message_id, conversation_id, sender_id, client_msg_id, server_msg_id, seq,
    msg_type, direction, send_status, server_time, local_time, sort_bucket, sort_seq
)
VALUES (
    :message_id, :conversation_id, :sender_id, :client_msg_id, :server_msg_id, :seq,
    :msg_type, :direction, :send_status, :server_time, :local_time,
    CASE WHEN :seq IS NULL THEN 1 ELSE 0 END, coalesce(:seq, 0)
);
```

收到服务端确认且身份只命中原行时，使用下方更新。调用方先校验事件属于该会话，且至少携带一个服务端键。第二十一节的 `updateAndRead` 检查受影响行数，再用同一事务读回原行。标识冲突时回滚并登记修复事件。

```sql
UPDATE message
SET client_msg_id = coalesce(client_msg_id, :client_msg_id),
    server_msg_id = coalesce(server_msg_id, :server_msg_id),
    seq = coalesce(seq, :seq),
    sort_bucket = CASE WHEN coalesce(seq, :seq) IS NULL THEN 1 ELSE 0 END,
    sort_seq = coalesce(seq, :seq, 0),
    server_time = coalesce(server_time, :server_time),
    send_status = 2
WHERE message_id = :message_id AND conversation_id = :conversation_id
  AND (client_msg_id IS NULL OR :client_msg_id IS NULL OR client_msg_id = :client_msg_id)
  AND (server_msg_id IS NULL OR :server_msg_id IS NULL OR server_msg_id = :server_msg_id)
  AND (seq IS NULL OR :seq IS NULL OR seq = :seq);
```

---

## 七、消息排序设计

聊天页与会话摘要使用 `(sort_bucket, sort_seq, local_id)` 降序。待确认消息处于桶 1，`sort_seq = 0`，由 `local_id` 打破同值并按本地写入顺序排序。已确认消息处于桶 0，按服务端 `seq` 排序。`server_time` 和 `local_time` 用于展示和会话时间，始终与序号处于不同量纲。ACK 在同一条 `UPDATE` 中回填 `seq` 和排序字段，消息随索引进入已确认区间。

---

## 八、会话列表设计

会话列表不建议实时从消息表聚合。

推荐在 `conversation` 表中冗余：

- `last_message_id`
- `last_message_time`
- `last_message_digest`
- `unread_count`
- `sort_ts`

### 消息写入与会话投影

消息新增、确认、撤回、恢复或删除后，按第十六节的首页 SQL 取首条可见消息，更新 `last_message_id`、`last_message_time`、`last_message_digest` 和 `sort_ts`。时间取 `server_time ?? local_time`，无可见消息时清空摘要字段并回退到会话创建时间。入站且未读的消息进入未读数，撤回、删除或读状态变化按前后状态增减。重复事件没有变化时保持原计数。事务提交后通知 UI。

`conversation.is_pinned` 和 `conversation.is_muted` 是会话置顶和静音的权威字段。会话列表按 `is_pinned DESC, sort_ts DESC, conversation_id DESC` 查询，过滤 `is_hidden = 0`。

---

## 九、搜索设计

在 `search.db` 建立消息全文索引。FTS 行号使用 `main.db.message.local_id`，便于幂等更新和删除。

```sql
CREATE VIRTUAL TABLE fts_message USING fts5(
    message_id UNINDEXED,       -- 稳定本地消息 ID，供回主库校验
    conversation_id UNINDEXED,  -- 会话标识，可过滤搜索范围
    sender_name,                -- 归一化及分词后的发送者名称
    content,                    -- 归一化及分词后的可搜索内容
    tokenize = 'unicode61'
);
```

入库与查询使用相同的归一化和分词规则。把连续汉字逐字输出为词元，查询中的连续汉字以 FTS 短语绑定。例如将「今天下雨了」索引为 `今 天 下 雨 了`，查询「下雨」绑定短语 `"下 雨"`。其他文字交由 `unicode61` 分词。中文词元之间的空格只用于索引，详情和摘要从主库读取。

消息新增、编辑、撤回、删除或会改变索引内容的操作，在同一主库事务内登记或合并类型 6 的 `pending_job`。任务带稳定消息 ID 和本地行号，合并时更新任务内容并重新置为待执行。单账号使用一个串行索引消费者，在搜索库事务内按 `rowid` 先删旧行，再为当前可见且未撤回的消息插入当前内容。任务完成时只确认消费者领取的原任务版本，实际实现以每次登记生成并写入的新 `job_id` 作为版本比较条件。进程中断可重跑，从主库全量重建也使用同一行号。读取结果时回查主库，过滤已删除、已撤回或已不存在的行。

```swift
enum IMSearchSQL {
    // 已删除、已撤回或没有可搜索内容时传入 nil。
    static func replace(in queue: DatabaseQueue, rowID: Int64, messageID: String,
                        conversationID: String, sender: String?, content: String?) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM fts_message WHERE rowid = ?", arguments: [rowID])
            if let content {
                try db.execute(sql: """
                    INSERT INTO fts_message(rowid, message_id, conversation_id, sender_name, content)
                    VALUES (?, ?, ?, ?, ?)
                    """, arguments: [rowID, messageID, conversationID, sender, content])
            }
        }
    }

    static func matchingIDs(in queue: DatabaseQueue, pattern: String, conversationID: String) throws -> [String] {
        try queue.read { db in
            let match = try db.makeFTS5Pattern(rawPattern: pattern, forTable: "fts_message")
            return try String.fetchAll(db, sql: """
                SELECT message_id FROM fts_message
                WHERE fts_message MATCH ? AND conversation_id = ?
                ORDER BY rank, rowid
                """, arguments: [match, conversationID])
        }
    }
}
```

---

## 十、媒体文件存储设计

大文件不建议直接存入 SQLite BLOB。

推荐方式：

- 数据库存媒体元数据
- 文件实体落磁盘

### 推荐目录结构

```text
media/
  image/
    original/
    thumb/
  video/
    original/
    thumb/
  voice/
  file/
  avatar/
  emoji/
```

### 文件索引表 media_file_index

```sql
CREATE TABLE media_file_index (
    media_id             TEXT NOT NULL,                       -- 主库资源 ID
    path_kind            INTEGER NOT NULL CHECK (path_kind IN (1, 2)), -- 1 原文件，2 缩略图
    relative_path        TEXT NOT NULL,                       -- 相对于账号 media 目录的路径
    indexed_at           INTEGER NOT NULL,                    -- 该记录最近一次重建时间
    PRIMARY KEY (media_id, path_kind)
);

CREATE INDEX idx_media_file_path ON media_file_index(relative_path);
```

上传、下载和持久化资源元数据读取 `main.db.media_resource`。派生索引漏项或损坏时，从当前资源记录和文件存在性重建。

### 文件命名建议

- 使用 `md5`
- 使用 `media_id`
- 使用 URL 或路径 hash

这样方便去重和缓存命中。

---

## 十一、消息发送状态流转

## 1. 文本消息发送流程

```text
用户发送文本
  ↓
生成 client_msg_id
  ↓
本地插入 message，状态 send_status = 0（待发送）
  ↓
UI 立即显示
  ↓
请求服务端发送
  ↓
服务端返回 server_msg_id / seq / server_time
  ↓
原行回填确认字段，send_status = 2（已确认）
  ↓
更新会话摘要
```

---

## 2. 图片消息发送流程

```text
用户发送图片
  ↓
本地保存原图和缩略图
  ↓
插入 message + message_image
  ↓
媒体资源 upload_status = 1（上传中），消息 send_status = 0（待发送）
  ↓
上传图片到 CDN
  ↓
写入 remote_media_id / cdn_url，媒体资源 upload_status = 2
  ↓
更新 send_status = 1，发送消息体到服务端
  ↓
服务端 ack
  ↓
更新 server_msg_id / seq / send_status
```

媒体消息比文本消息多一步上传状态管理。

---

## 十二、撤回设计

撤回不要直接删除消息记录。

### 数据层处理

```text
message.revoke_status = 1
插入 message_revoke
更新 conversation.last_message_digest
```

### UI 层处理

渲染成系统提示：

- 你撤回了一条消息
- 对方撤回了一条消息
- 管理员撤回了一条成员消息

### 会话层处理

原位保留撤回提示。若撤回的是最新可见消息，保留其 ID 和排序位置，刷新摘要、未读数和搜索任务。撤回先于原消息到达时先保留待处理服务端事件，原消息落库后按幂等键应用。

---

## 十三、删除设计

需要区分三种删除。

### 1. 本地删除消息

只影响本机显示。

```sql
UPDATE message
SET is_deleted = 1
WHERE message_id = :message_id AND is_deleted = 0;
```

在同一事务使用第二十一节的 `updateAndRead` 获取变更行，再更新会话投影并登记 FTS 删除任务。更新影响 0 行时结束本次删除。同步回放保留本机隐藏标记。

---

### 2. 服务端撤回

由服务端广播撤回事件，多端同步。

处理方式：

- 更新消息撤回状态
- 插入撤回记录
- 更新会话摘要

---

### 3. 清空聊天记录

不建议一次性删除大量消息。

按会话分批设置 `is_deleted`。只有具备服务端删除边界或持久化本机隐藏记录时才执行物理清理，避免历史同步恢复已清空的消息。清理事务先移除或切换会话最新消息指针，并给搜索索引登记删除任务。清理反向引用、媒体资源和文件时，检查仍存活的内容、收藏和任务引用。

---

## 十四、同步设计

同步至少分三类。

### 1. 全量同步

适用于：

- 首次登录
- 换机
- 恢复数据

---

### 2. 增量同步

按数据流保存服务端不透明 `cursor`。消息流单独推进会话连续水位。仅当服务端接口明确定义边界及同毫秒去重规则时，才使用 `updated_at` 作为同步位点。

---

### 3. 修复同步

基于服务端承诺的连续性识别缺口，按 `(conversation_id, seq)` 查找和补拉。如果服务端对不可见消息保留序号，先确认这些间隔所代表的跳过规则。

例如：

```text
当前本地 seq: 100, 101, 102, 106
发现缺少 103, 104, 105
触发补拉 103 - 105
```

---

## 十五、加密与安全设计

推荐做法：

- 整库加密
- 密钥不硬编码
- 密钥与账号绑定
- 密钥存入 Keychain / Keystore
- 媒体文件做文件级保护
- 日志脱敏
- Crash 日志不打印 SQL 和消息明文
- 调试工具只在 Debug 环境开启

---

## 十六、性能设计

### 查询与索引

| 查询 | 对应索引 |
|---|---|
| 会话可见消息分页 | `idx_message_visible_page`，含可见性谓词和完整游标顺序 |
| 回放去重与补拉 | `client_msg_id` 自带唯一索引，另有 `idx_message_server_msg_id`、`idx_message_conversation_seq` |
| 可见会话列表 | `idx_conversation_user_sort`，置顶、时间和会话 ID 与查询顺序匹配 |
| 联系人及会话查找 | `idx_contact_user_wxid`、`idx_conversation_user_target` |
| 会话群成员、消息回执 | 联合唯一索引以查询键作为首列 |

索引创建语句集中在各自建表章节。查询按实际需要投影列，补拉和清理按会话处理。

### 分页策略

首页。

```sql
SELECT message_id, local_id, sort_bucket, sort_seq, msg_type, revoke_status, server_time, local_time
FROM message
WHERE conversation_id = :conversation_id AND is_deleted = 0
ORDER BY sort_bucket DESC, sort_seq DESC, local_id DESC
LIMIT :page_size;
```

后续页使用上一页末行的完整游标。

```sql
SELECT message_id, local_id, sort_bucket, sort_seq, msg_type, revoke_status, server_time, local_time
FROM message
WHERE conversation_id = :conversation_id AND is_deleted = 0
  AND (sort_bucket, sort_seq, local_id) < (:sort_bucket, :sort_seq, :local_id)
ORDER BY sort_bucket DESC, sort_seq DESC, local_id DESC
LIMIT :page_size;
```

`is_deleted = 0` 需要出现在两条语句中，以符合可见消息部分索引。已撤回消息保留为提示行。查询跨 ACK、删除或补拉取得新快照时，列表按 `message_id` 合并并刷新受影响区间，从仍可见的锚点重新生成游标。导出等要求固定结果的读取使用同一读事务。

### 写入策略

建议：

- 批量插入
- 小事务合并
- 异步搜索索引
- 异步媒体处理
- 会话摘要冗余写入
- UI 层增量刷新

---

## 十七、推荐库拆分方案

`main.db` 保存所有需要一起提交或检查外键的业务表。SQLite 外键的作用范围为单库，WAL 下对附加库的一次提交也只保证各文件内部原子性。需要独立存储的是可重建的 `search.db` 和 `file_index.db`，消费失败时从主库补偿。

---

## 十八、可扩展业务表

如果要更接近微信级产品，除了联系人、会话、消息、媒体、搜索这些核心表之外，还需要补充一批“增强体验”和“系统能力”相关表。

这些表不一定都属于聊天主链路，但会直接影响产品完整度，例如：收藏、表情、群公告、消息置顶、聊天背景、多端同步、隐私设置、迁移记录等。

---

### 18.1 扩展表总览

| 表名 | 用途 | 是否核心 |
|---|---|---|
| `favorite_item` | 收藏消息、图片、文件、链接、笔记等 | 重要 |
| `favorite_tag` | 收藏标签 | 可选 |
| `favorite_tag_relation` | 收藏与标签关系 | 可选 |
| `emoji_store` | 自定义表情、最近表情、收藏表情 | 重要 |
| `emoji_package` | 表情包信息 | 可选 |
| `session_tag` | 会话标签，例如朋友、客户、家人、工作 | 可选 |
| `conversation_tag_relation` | 会话和标签关系 | 可选 |
| `chat_background` | 聊天背景设置 | 可选 |
| `top_notice` | 群公告、置顶公告 | 重要 |
| `message_pin` | 消息置顶 | 重要 |
| `message_edit_history` | 消息编辑历史 | 可选 |
| `device_sync_state` | 多端同步状态 | 重要 |
| `privacy_setting` | 隐私设置 | 重要 |
| `notification_setting` | 消息通知设置 | 重要 |
| `blacklist` | 黑名单 | 重要 |
| `conversation_setting` | 单会话的归档、成员昵称及输入设置 | 重要 |
| `message_local_state` | 本地 UI 状态，例如播放状态、展开状态、翻译状态 | 可选 |
| `message_translate` | 消息翻译缓存 | 可选 |
| `migration_meta` | 数据库迁移元数据 | 重要 |
| `database_repair_log` | 数据库修复记录 | 可选 |

---

### 18.2 收藏表 favorite_item

微信类产品通常支持收藏：文本、图片、视频、语音、文件、聊天记录、链接、小程序卡片、位置、笔记等。

收藏不要直接复制一份完整消息，可以保存：

- 原消息 ID
- 收藏类型
- 收藏摘要
- 资源 ID
- 原始会话 ID
- 原发送者
- 收藏时间
- 扩展 JSON

```sql
CREATE TABLE favorite_item (
    favorite_id          TEXT NOT NULL PRIMARY KEY,           -- 收藏记录 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    source_type          INTEGER NOT NULL,                    -- 收藏内容类型，见下表
    source_id            TEXT,                                -- 协议侧来源 ID，可空，独立于本地 message_id
    conversation_id      TEXT,                                -- 会话 ID，单聊/群聊/系统会话的唯一标识
    message_id           TEXT,                                -- 原消息的稳定本地 ID，消息清理后可保留来源
    sender_id            TEXT,                                -- 发送者用户 ID
    title                TEXT,                                -- 标题
    digest               TEXT,                                -- 收藏摘要，用于列表展示
    cover_path           TEXT,                                -- 封面本地路径
    content_json         TEXT,                                -- 收藏内容 JSON
    is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)), -- 是否逻辑删除，0 否 1 是
    sort_time            INTEGER NOT NULL,                    -- 收藏排序时间，通常等于收藏时间或最近更新时间
    created_at           INTEGER NOT NULL,                    -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);

CREATE INDEX idx_favorite_user_sort ON favorite_item(user_id, sort_time DESC);
CREATE INDEX idx_favorite_message ON favorite_item(message_id);
```

`source_type` 建议：

| 值 | 含义 |
|---|---|
| 1 | 文本 |
| 2 | 图片 |
| 3 | 语音 |
| 4 | 视频 |
| 5 | 文件 |
| 6 | 链接 |
| 7 | 位置 |
| 8 | 名片 |
| 9 | 聊天记录合并转发 |
| 10 | 笔记 |
| 11 | 小程序/卡片 |

---

### 18.3 收藏标签 favorite_tag

如果收藏支持标签，可以加标签表和关系表。

```sql
CREATE TABLE favorite_tag (
    tag_id               TEXT NOT NULL PRIMARY KEY,           -- 标签 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    name                 TEXT NOT NULL,                       -- 名称
    color                TEXT,                                -- 颜色值
    sort_order           INTEGER DEFAULT 0,                   -- 排序值，越小越靠前
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    UNIQUE(user_id, name)
);

CREATE TABLE favorite_tag_relation (
    favorite_id          TEXT NOT NULL REFERENCES favorite_item(favorite_id) ON DELETE CASCADE, -- 收藏记录 ID
    tag_id               TEXT NOT NULL REFERENCES favorite_tag(tag_id) ON DELETE CASCADE, -- 标签 ID
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    PRIMARY KEY(favorite_id, tag_id)
);
```

---

### 18.4 表情表 emoji_store

表情系统一般分三类：

- 最近使用表情
- 收藏表情
- 表情包表情

```sql
CREATE TABLE emoji_store (
    emoji_id             TEXT NOT NULL PRIMARY KEY,           -- 表情 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    package_id           TEXT,                                -- 表情包 ID
    emoji_type           INTEGER NOT NULL,                    -- 表情类型枚举
    name                 TEXT,                                -- 名称
    md5                  TEXT,                                -- 文件 MD5，用于校验和去重
    local_path           TEXT,                                -- 本地文件路径
    thumb_path           TEXT,                                -- 缩略图本地路径
    cdn_url              TEXT,                                -- 媒体远程 CDN 地址
    width                INTEGER,                             -- 图片/视频宽度
    height               INTEGER,                             -- 图片/视频高度
    size_bytes           INTEGER,                             -- 文件大小，单位字节
    use_count            INTEGER DEFAULT 0,                   -- 使用次数
    last_used_at         INTEGER,                             -- 最近使用时间
    is_favorite          INTEGER NOT NULL DEFAULT 0 CHECK (is_favorite IN (0, 1)), -- 是否收藏，0 否 1 是
    is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)), -- 是否逻辑删除，0 否 1 是
    extra_json           TEXT,                                -- 扩展字段，存放暂未结构化的业务数据
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);

CREATE INDEX idx_emoji_user_recent ON emoji_store(user_id, last_used_at DESC);
CREATE INDEX idx_emoji_user_favorite ON emoji_store(user_id, is_favorite, created_at DESC);
```

`emoji_type` 建议：

| 值 | 含义 |
|---|---|
| 1 | 系统 emoji |
| 2 | 自定义图片表情 |
| 3 | GIF 表情 |
| 4 | 表情包表情 |
| 5 | 动态贴纸 |

---

### 18.5 表情包表 emoji_package

```sql
CREATE TABLE emoji_package (
    package_id           TEXT NOT NULL PRIMARY KEY,           -- 表情包 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    title                TEXT NOT NULL,                       -- 标题
    author               TEXT,                                -- 作者
    cover_url            TEXT,                                -- 封面远程地址
    local_cover_path     TEXT,                                -- 封面本地路径
    version              INTEGER DEFAULT 0,                   -- 版本号
    status               INTEGER DEFAULT 0,                   -- 表情包下载状态，见下表
    sort_order           INTEGER DEFAULT 0,                   -- 排序值，越小越靠前
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);
```

`status` 可以表示：

| 值 | 含义 |
|---|---|
| 0 | 未下载 |
| 1 | 下载中 |
| 2 | 已下载 |
| 3 | 失效 |

---

### 18.6 会话标签 session_tag

会话标签适合用于企业 IM、客户管理、私聊分类。

```sql
CREATE TABLE session_tag (
    tag_id               TEXT NOT NULL PRIMARY KEY,           -- 标签 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    name                 TEXT NOT NULL,                       -- 名称
    color                TEXT,                                -- 颜色值
    sort_order           INTEGER DEFAULT 0,                   -- 排序值，越小越靠前
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    UNIQUE(user_id, name)
);

CREATE TABLE conversation_tag_relation (
    conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 会话 ID，单聊/群聊/系统会话的唯一标识
    tag_id               TEXT NOT NULL REFERENCES session_tag(tag_id) ON DELETE CASCADE, -- 标签 ID
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    PRIMARY KEY(conversation_id, tag_id)
);
```

---

### 18.7 聊天背景表 chat_background

聊天背景有账号默认和指定会话两种范围。群聊也使用指定会话范围。

```sql
CREATE TABLE chat_background (
    id                   TEXT NOT NULL PRIMARY KEY,           -- 应用生成的稳定背景记录 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    scope_type           INTEGER NOT NULL,                    -- 1 账号默认，2 指定会话
    conversation_id      TEXT REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 指定会话 ID，全局范围为空
    background_type      INTEGER NOT NULL,                    -- 背景类型枚举
    local_path           TEXT,                                -- 本地文件路径
    remote_url           TEXT,                                -- 远程资源地址
    color_value          TEXT,                                -- 颜色值
    blur_enabled         INTEGER NOT NULL DEFAULT 0 CHECK (blur_enabled IN (0, 1)), -- 是否开启模糊效果，0 否 1 是
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    CHECK ((scope_type = 1 AND conversation_id IS NULL) OR (scope_type = 2 AND conversation_id IS NOT NULL))
);

CREATE UNIQUE INDEX idx_background_global ON chat_background(user_id) WHERE scope_type = 1;
CREATE UNIQUE INDEX idx_background_conversation ON chat_background(user_id, conversation_id) WHERE scope_type = 2;
```

`scope_type`：

| 值 | 含义 |
|---|---|
| 1 | 全局默认背景 |
| 2 | 指定会话背景，含群聊 |

`background_type`：

| 值 | 含义 |
|---|---|
| 1 | 纯色 |
| 2 | 本地图片 |
| 3 | 远程图片 |
| 4 | 系统内置背景 |

---

### 18.8 群公告表 top_notice

群公告建议独立存储，不要只塞在群信息 JSON 里。

```sql
CREATE TABLE top_notice (
    notice_id            TEXT NOT NULL PRIMARY KEY,           -- 公告 ID
    conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 会话 ID，单聊/群聊/系统会话的唯一标识
    operator_id          TEXT NOT NULL,                       -- 操作者用户 ID
    title                TEXT,                                -- 标题
    content              TEXT NOT NULL,                       -- 正文内容
    notice_type          INTEGER DEFAULT 1,                   -- 公告类型枚举
    is_pinned            INTEGER NOT NULL DEFAULT 1 CHECK (is_pinned IN (0, 1)), -- 是否置顶，0 否 1 是
    version              INTEGER DEFAULT 0,                   -- 版本号
    published_at         INTEGER,                             -- 发布时间
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);

CREATE INDEX idx_notice_conversation ON top_notice(conversation_id, published_at DESC);
```

`notice_type`：

| 值 | 含义 |
|---|---|
| 1 | 群公告 |
| 2 | 置顶公告 |
| 3 | 系统公告 |
| 4 | 活动公告 |

---

### 18.9 消息置顶表 message_pin

一个会话可以有多条置顶消息。取消后重新置顶时更新同一条记录并重置 `is_deleted`。

```sql
CREATE TABLE message_pin (
    pin_id               TEXT NOT NULL PRIMARY KEY,           -- 置顶记录 ID
    conversation_id      TEXT NOT NULL,                       -- 会话 ID，单聊/群聊/系统会话的唯一标识
    message_id           TEXT NOT NULL,                       -- 置顶消息的本地 ID
    operator_id          TEXT NOT NULL,                       -- 操作者用户 ID
    pin_text             TEXT,                                -- 置顶展示文案
    sort_order           INTEGER DEFAULT 0,                   -- 排序值，越小越靠前
    pinned_at            INTEGER NOT NULL,                    -- 置顶时间
    is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)), -- 是否逻辑删除，0 否 1 是
    extra_json           TEXT,                                -- 扩展字段，存放暂未结构化的业务数据
    FOREIGN KEY (conversation_id, message_id) REFERENCES message(conversation_id, message_id) ON DELETE CASCADE
);

CREATE INDEX idx_pin_conversation ON message_pin(conversation_id, is_deleted, sort_order, pinned_at DESC);
CREATE UNIQUE INDEX idx_pin_message ON message_pin(conversation_id, message_id);
```

---

### 18.10 消息编辑历史 message_edit_history

如果支持“已发送消息可编辑”，建议保留编辑历史。

```sql
CREATE TABLE message_edit_history (
    history_id           TEXT NOT NULL PRIMARY KEY,           -- 编辑历史 ID
    message_id           TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE, -- 消息 ID，本地全局唯一
    editor_id            TEXT NOT NULL,                       -- 编辑者用户 ID
    old_content_json     TEXT,                                -- 编辑前内容 JSON
    new_content_json     TEXT,                                -- 编辑后内容 JSON
    edit_version         INTEGER NOT NULL CHECK (edit_version > 0), -- 消息编辑版本号，从 1 起
    edited_at            INTEGER NOT NULL                     -- 编辑时间
);

CREATE UNIQUE INDEX idx_edit_history_message ON message_edit_history(message_id, edit_version DESC);
```

主表的 `edit_version` 和 `edited_at` 已在第四节定义。只有大于当前版本的编辑才改变当前消息内容及搜索投影，重复编辑事件沿用同一 `(message_id, edit_version)`。

---

### 18.11 多端同步状态 device_sync_state

手机、平板、电脑、网页端同时在线时，需要记录设备维度同步状态。

```sql
CREATE TABLE device_sync_state (
    device_id            TEXT NOT NULL PRIMARY KEY,           -- 设备 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    device_name          TEXT,                                -- 设备名称
    device_type          INTEGER,                             -- 设备类型枚举
    platform             TEXT,                                -- 平台名称
    last_online_at       INTEGER,                             -- 最近在线时间
    last_sync_cursor     TEXT,                                -- 服务端设备级不透明游标，与会话 seq 独立
    push_enabled         INTEGER NOT NULL DEFAULT 1 CHECK (push_enabled IN (0, 1)), -- 是否开启推送，0 否 1 是
    is_current_device    INTEGER NOT NULL DEFAULT 0 CHECK (is_current_device IN (0, 1)), -- 是否当前设备，0 否 1 是
    is_trusted           INTEGER NOT NULL DEFAULT 0 CHECK (is_trusted IN (0, 1)), -- 是否可信设备，0 否 1 是
    extra_json           TEXT,                                -- 扩展字段，存放暂未结构化的业务数据
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);

CREATE INDEX idx_device_user ON device_sync_state(user_id, last_online_at DESC);
```

`device_type`：

| 值 | 含义 |
|---|---|
| 1 | iPhone |
| 2 | Android |
| 3 | iPad |
| 4 | Mac |
| 5 | Windows |
| 6 | Web |
| 7 | HarmonyOS |

---

### 18.12 隐私设置 privacy_setting

隐私配置建议按 key-value 存，这样未来扩展更容易。

```sql
CREATE TABLE privacy_setting (
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    setting_key          TEXT NOT NULL,                       -- 设置项 key
    setting_value        TEXT,                                -- 设置项值
    value_type           INTEGER NOT NULL DEFAULT 1 CHECK (value_type IN (1, 2, 3)), -- 1 字符串，2 布尔文本 0/1，3 十进制数字
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    PRIMARY KEY(user_id, setting_key)
);
```

常见 `setting_key`：

| key | 说明 |
|---|---|
| `allow_add_by_phone` | 是否允许通过手机号添加 |
| `allow_add_by_wxid` | 是否允许通过微信号添加 |
| `allow_add_by_group` | 是否允许通过群聊添加 |
| `show_moments_to_stranger` | 是否允许陌生人查看朋友圈范围 |
| `read_receipt_enabled` | 是否开启已读回执 |
| `typing_indicator_enabled` | 是否显示“正在输入” |
| `profile_visible_scope` | 资料可见范围 |

---

### 18.13 通知设置 notification_setting

通知策略按账号和会话覆盖。总静音来自全局 `notification_setting.mute_enabled`，单会话静音来自 `conversation.is_muted`，任一生效即静音。预览、声音、震动和角标由指定会话值优先，缺省值继承账号。勿扰时段由同一行的一对本地时钟值表示，结束值早于开始值表示跨午夜。全局未设置时四个展示开关默认开启。

```sql
CREATE TABLE notification_setting (
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 所属账号
    scope_type           INTEGER NOT NULL,                    -- 1 账号默认，2 指定会话
    conversation_id      TEXT REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 全局范围为空
    mute_enabled         INTEGER CHECK (mute_enabled IN (0, 1)), -- 账号总静音，会话范围为空
    preview_enabled      INTEGER CHECK (preview_enabled IN (0, 1)), -- 是否预览，空值继承
    sound_enabled        INTEGER CHECK (sound_enabled IN (0, 1)), -- 是否启用声音，空值继承
    vibration_enabled    INTEGER CHECK (vibration_enabled IN (0, 1)), -- 是否震动，空值继承
    badge_enabled        INTEGER CHECK (badge_enabled IN (0, 1)), -- 是否显示角标，空值继承
    do_not_disturb_start TEXT,                                -- 勿扰起始本地时钟 HH:mm，成对为空表示继承或未设
    do_not_disturb_end   TEXT,                                -- 勿扰结束本地时钟 HH:mm
    updated_at           INTEGER,                             -- 更新时间
    CHECK ((scope_type = 1 AND conversation_id IS NULL AND mute_enabled IS NOT NULL)
        OR (scope_type = 2 AND conversation_id IS NOT NULL AND mute_enabled IS NULL)),
    CHECK ((do_not_disturb_start IS NULL) = (do_not_disturb_end IS NULL)),
    CHECK (do_not_disturb_start GLOB '[0-2][0-9]:[0-5][0-9]' AND substr(do_not_disturb_start, 1, 2) <= '23'),
    CHECK (do_not_disturb_end GLOB '[0-2][0-9]:[0-5][0-9]' AND substr(do_not_disturb_end, 1, 2) <= '23')
);

CREATE UNIQUE INDEX idx_notification_global ON notification_setting(user_id) WHERE scope_type = 1;
CREATE UNIQUE INDEX idx_notification_conversation ON notification_setting(user_id, conversation_id) WHERE scope_type = 2;
```

---

### 18.14 黑名单 blacklist

```sql
CREATE TABLE blacklist (
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    blocked_user_id      TEXT NOT NULL,                       -- 被拉黑用户 ID
    reason               TEXT,                                -- 原因说明
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    PRIMARY KEY(user_id, blocked_user_id)
);
```

拉黑状态以本表为准，通过有效的服务端用户 ID 查找。

---

### 18.15 单会话设置 conversation_setting

会话设置不建议全塞到 `conversation.extra_json`，常用字段可以独立出来。

```sql
CREATE TABLE conversation_setting (
    conversation_id      TEXT NOT NULL PRIMARY KEY REFERENCES conversation(conversation_id) ON DELETE CASCADE, -- 会话 ID，单聊/群聊/系统会话的唯一标识
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    is_archived          INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)), -- 是否归档，0 否 1 是
    show_member_name     INTEGER NOT NULL DEFAULT 0 CHECK (show_member_name IN (0, 1)), -- 群聊是否显示成员昵称，0 否 1 是
    save_to_contacts     INTEGER NOT NULL DEFAULT 0 CHECK (save_to_contacts IN (0, 1)), -- 是否保存到通讯录，0 否 1 是
    input_draft_enabled  INTEGER NOT NULL DEFAULT 1 CHECK (input_draft_enabled IN (0, 1)), -- 是否启用输入草稿，0 否 1 是
    typing_enabled       INTEGER NOT NULL DEFAULT 1 CHECK (typing_enabled IN (0, 1)), -- 是否显示正在输入，0 否 1 是
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);
```

置顶和静音直接写 `conversation`。聊天背景从 `chat_background` 按范围读取，先查指定会话，再查账号默认。

---

### 18.16 消息本地状态 message_local_state

本表仅保存当前设备的 UI 状态。

例如：

- 语音是否已播放
- 长文本是否已展开
- 图片是否查看过原图
- 翻译结果是否展开
- 某条消息的动画是否播放过

```sql
CREATE TABLE message_local_state (
    message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE, -- 消息 ID，本地全局唯一
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    voice_played         INTEGER NOT NULL DEFAULT 0 CHECK (voice_played IN (0, 1)), -- 语音是否已播放，0 否 1 是
    original_image_seen  INTEGER NOT NULL DEFAULT 0 CHECK (original_image_seen IN (0, 1)), -- 是否查看过原图，0 否 1 是
    text_expanded        INTEGER NOT NULL DEFAULT 0 CHECK (text_expanded IN (0, 1)), -- 长文本是否已展开，0 否 1 是
    translate_expanded   INTEGER NOT NULL DEFAULT 0 CHECK (translate_expanded IN (0, 1)), -- 翻译结果是否已展开，0 否 1 是
    effect_played        INTEGER NOT NULL DEFAULT 0 CHECK (effect_played IN (0, 1)), -- 特效是否已播放，0 否 1 是
    extra_json           TEXT,                                -- 扩展字段，存放暂未结构化的业务数据
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);
```

---

### 18.17 消息翻译缓存 message_translate

如果支持消息翻译，结果应该缓存，避免重复请求。

```sql
CREATE TABLE message_translate (
    message_id           TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE, -- 消息 ID，本地全局唯一
    source_lang          TEXT,                                -- 源语言
    target_lang          TEXT NOT NULL,                       -- 目标语言
    translated_text      TEXT NOT NULL,                       -- 翻译后的文本
    provider             TEXT,                                -- 服务提供方
    created_at           INTEGER,                             -- 创建时间，Unix 毫秒时间戳
    updated_at           INTEGER,                             -- 更新时间，Unix 毫秒时间戳
    PRIMARY KEY(message_id, target_lang)
);
```

---

### 18.18 数据库迁移元数据 migration_meta

版本迁移建议必须有独立表。

```sql
CREATE TABLE migration_meta (
    key                  TEXT NOT NULL PRIMARY KEY,           -- 元数据 key
    value                TEXT,                                -- 元数据值
    updated_at           INTEGER                        -- 更新时间，Unix 毫秒时间戳
);
```

常见 key：

| key | 说明 |
|---|---|
| `last_migration_id` | 最后执行的迁移 ID |
| `last_vacuum_at` | 最近一次压缩时间 |
| `last_integrity_check_at` | 最近一次完整性检查时间 |
| `fts_rebuild_version` | FTS 索引重建版本 |

---

### 18.19 数据库修复记录 database_repair_log

```sql
CREATE TABLE database_repair_log (
    repair_id            TEXT NOT NULL PRIMARY KEY,           -- 修复记录 ID
    user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE, -- 当前登录账号或所属用户 ID，用于账号隔离
    database_name        TEXT NOT NULL,                       -- 数据库名称
    repair_type          INTEGER NOT NULL,                    -- 修复类型枚举
    result               INTEGER NOT NULL CHECK (result IN (0, 1)), -- 修复结果，0 失败 1 成功
    detail               TEXT,                                -- 修复详情
    started_at           INTEGER,                             -- 开始时间
    finished_at          INTEGER                        -- 结束时间
);
```

`repair_type`：

| 值 | 含义 |
|---|---|
| 1 | 完整性检查 |
| 2 | 主库恢复 |
| 3 | 搜索索引重建 |
| 4 | 媒体索引重建 |
| 5 | VACUUM/压缩 |

---

### 18.20 设计建议

这些扩展表可以按重要程度分批实现：

#### 第一阶段必须有

- `conversation_setting`
- `notification_setting`
- `blacklist`
- `migration_meta`
- `device_sync_state`

#### 第二阶段增强体验

- `favorite_item`
- `emoji_store`
- `message_pin`
- `top_notice`
- `chat_background`

#### 第三阶段高级能力

- `favorite_tag`
- `session_tag`
- `message_edit_history`
- `message_translate`
- `database_repair_log`

实际项目里，建议优先保证：

1. 会话设置和会话列表读取快。
2. 收藏、表情、置顶消息不要污染消息主表。
3. 本地 UI 状态不要同步到服务端。
4. 可重建的数据，例如搜索索引、媒体索引、翻译缓存，可以和核心消息数据分库或分表管理。
5. 隐私、黑名单、通知设置要支持多端同步，但本地仍需要缓存一份。

---

## 十九、移动端 IM 数据库设计原则

总结成 8 条：

1. **账号隔离**
2. **会话冗余**
3. **消息头内容分离**
4. **媒体文件落盘，元数据进库**
5. **搜索单独建索引库**
6. **撤回/删除优先状态化，不直接物理删除**
7. **同步基于 cursor/seq**
8. **整库加密 + 安全密钥管理**

---

## 二十、iOS 与 GRDB 实现

### 连接与建库

使用 SwiftPM 的 `GRDB` 产品。应用连接需具备部分索引、行值比较、UPSERT、窗口函数和 FTS5。以应用连接的 `sqlite_version()` 确认实际引擎。整库加密需要链接支持加密的构建，并按该构建配置密钥。 [GRDB 安装与加密说明](https://github.com/groue/GRDB.swift/blob/v7.12.0/README.md)

使用默认 SwiftPM 构建的 GRDB v7.12.0 已在 iOS 17.4（SQLite 3.43.2）和 iOS 27.2（SQLite 3.54.0）模拟器通过建库、v1/v2 迁移、冲突回滚、去重、分页、Swift JSON 和 FTS5 验证。迁移 v2 时，实际引擎还需要能够读取旧文件的生成列和 JSON 约束。

仓库中的独立 XCTest 直接编译本文的 Swift 示例并执行本文的 SQL。明文模拟器和 SQLCipher 真机使用合成旧库。 [XCTest 运行步骤](../Experiments/DatabaseDesignValidation/README.md)

| 原用法 | v3 实现 |
|---|---|
| 生成列 | 普通排序列加跨列 `CHECK`，插入、确认和迁移一起写入 |
| `UPDATE … FROM` | 先查询会话投影，再按主键绑定参数更新 |
| `RETURNING` | 事务内更新，检查 `db.changesCount`，再按稳定消息 ID 查询 |
| SQL JSON 函数 | Swift 解析与编码 JSON，GRDB 绑定 JSON 文本 |

`IMSchema` 接收第四节与第十八节的主库 SQL、第九节的搜索库 SQL、第十节的文件索引库 SQL。数组元素可以是单条语句或同一 SQL 代码块。

```swift
import CoreFoundation
import Foundation
import GRDB

struct IMSchema {
    static let version = 3
    let main: [String]
    let search: [String]
    let files: [String]

    static func open(_ url: URL, readonly: Bool = false) throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        configuration.readonly = readonly
        return try DatabaseQueue(path: url.path, configuration: configuration)
    }

    static func execute(_ statements: [String], in db: Database) throws {
        for statement in statements { try db.execute(sql: statement) }
    }

    func createMain(in queue: DatabaseQueue, accountID: String) throws {
        try queue.write { db in
            try Self.execute(main, in: db)
            try db.execute(sql: "INSERT INTO user(user_id) VALUES (?)", arguments: [accountID])
            try db.execute(sql: "PRAGMA user_version = \(Self.version)")
        }
    }

    func createDerived(searchQueue: DatabaseQueue, fileQueue: DatabaseQueue) throws {
        try searchQueue.write { try Self.execute(search, in: $0) }
        try fileQueue.write { try Self.execute(files, in: $0) }
    }
}

struct IMStorageError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

enum IMPayloadJSON {
    static func parse(_ text: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
    }

    static func encode(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    static func validatedV1(_ text: String, messageType: Int) throws -> String {
        guard let object = try parse(text) as? [String: Any] else {
            throw IMStorageError("载荷必须是 JSON 对象")
        }
        func requireStrings(_ keys: [String]) throws {
            guard keys.allSatisfy({ object[$0] is String }) else {
                throw IMStorageError("消息载荷缺少必填文本字段")
            }
        }
        func coordinate(_ key: String, range: ClosedRange<Double>) throws {
            guard let number = object[key] as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(),
                  range.contains(number.doubleValue) else {
                throw IMStorageError("位置坐标超出范围")
            }
        }
        switch messageType {
        case 6: try requireStrings(["user_id"])
        case 7:
            try coordinate("latitude", range: -90...90)
            try coordinate("longitude", range: -180...180)
        case 8: try requireStrings(["code"])
        case 9: try requireStrings(["text"])
        case 10: try requireStrings(["emoji_id"])
        case 11: try requireStrings(["text", "quoted_digest"])
        case 12: try requireStrings(["card_type", "title"])
        case 13: try requireStrings(["call_id", "result"])
        default: throw IMStorageError("该消息类型使用独立内容表")
        }
        return text
    }
}
```

### SQLCipher 密钥与连接配置

使用 GRDB 的 SQLCipher 包配置，并让包含下列代码的应用目标也定义 Swift 编译条件 `SQLITE_HAS_CODEC`。用 Keychain 按账号和数据库角色保存随机生成的密钥材料。打开已有文件时按其密钥标识取值，密钥缺失时中止打开。发送任务、搜索索引及文件索引都可能含有敏感元数据，启用整库加密时三个库均使用加密连接。

`prepareDatabase` 对每个连接先执行 `usePassphrase`，如有已知兼容参数再设置对应模式，随后读取 `sqlite_master` 验证密钥。下面支持 SQLCipher 4 默认格式和已知使用 SQLCipher 3 默认参数的旧库。其他旧库需带入创建它的加密参数。连接日志和错误上报使用不含绑定参数的配置。 [GRDB 加密配置](https://github.com/groue/GRDB.swift/blob/v7.12.0/README.md#encryption) · [SQLCipher API](https://www.zetetic.net/sqlcipher/sqlcipher-api/)

在 iPhone 14（iOS 27.2.1）上，GRDB v7.12.0、SQLCipher 4.11.0 Community 与 SQLite 3.50.4 的组合通过了加密建库、Keychain 密钥读回、正确密钥重开、错误或缺失密钥拒绝、消息去重、分页和 FTS5 检查。加密迁移覆盖 SQLCipher 3 默认参数的 v1 库、含已提交 WAL 数据的 SQLCipher 4 v1 库，以及 SQLCipher 4 v2 库。旧库、导出快照和新主库使用独立测试密钥。

```swift
#if SQLITE_HAS_CODEC
enum IMCipher {
    enum Profile: Int {
        case sqlcipher3 = 3
        case sqlcipher4 = 4
    }

    static func open(_ url: URL, passphrase: Data, profile: Profile = .sqlcipher4,
                     readonly: Bool = false) throws -> DatabaseQueue {
        guard !passphrase.isEmpty else { throw IMStorageError("缺少数据库密钥") }
        var configuration = Configuration()
        configuration.readonly = readonly
        configuration.foreignKeysEnabled = true
        configuration.publicStatementArguments = false
        configuration.prepareDatabase { db in
            try db.usePassphrase(passphrase)
            try db.execute(sql: "PRAGMA cipher_compatibility = \(profile.rawValue)")
            _ = try Int.fetchOne(db, sql: "SELECT count(*) FROM sqlite_master")
        }
        return try DatabaseQueue(path: url.path, configuration: configuration)
    }

    static func snapshot(from source: DatabaseQueue, to url: URL, passphrase: Data) throws {
        guard !passphrase.isEmpty else { throw IMStorageError("缺少快照密钥") }
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw IMStorageError("快照路径已存在")
        }
        // 调用方暂停业务写入，source 已按原密钥和原参数打开。
        try source.writeWithoutTransaction { db in
            try db.execute(sql: "ATTACH DATABASE ? AS migration_snapshot KEY ?",
                           arguments: [url.path, passphrase])
            do {
                try db.execute(sql: "PRAGMA migration_snapshot.cipher_compatibility = 4")
                try db.inTransaction(.deferred) {
                    let schemaVersion = try Int.fetchOne(db, sql: "PRAGMA main.user_version") ?? 0
                    let applicationID = try Int.fetchOne(db, sql: "PRAGMA main.application_id") ?? 0
                    try db.execute(sql: "SELECT sqlcipher_export('migration_snapshot')")
                    try db.execute(sql: "PRAGMA migration_snapshot.user_version = \(schemaVersion)")
                    try db.execute(sql: "PRAGMA migration_snapshot.application_id = \(applicationID)")
                    return .commit
                }
            } catch {
                try? db.execute(sql: "DETACH DATABASE migration_snapshot")
                throw error
            }
            try db.execute(sql: "DETACH DATABASE migration_snapshot")
        }
        let snapshot = try open(url, passphrase: passphrase)
        defer { try? snapshot.close() }
        try snapshot.writeWithoutTransaction { db in
            guard try String.fetchOne(db, sql: "PRAGMA journal_mode = DELETE") == "delete" else {
                throw IMStorageError("无法关闭快照 WAL")
            }
        }
        try snapshot.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: url.path)
    }
}
#endif
```

---

## 二十一、消息写入与幂等事务

`DatabaseQueue.write` 将身份查找、写入和派生状态更新包在同一事务中。调用方把第六节和第十三节的 SQL 传给下方函数。已有消息先校验会话、发送者、方向和消息类型，再执行受保护的确认更新。新消息先写入消息头和内容，再按 `message_id` 读取本地行。发生唯一键冲突或写入失败时回滚。

```swift
enum IMMessageSQL {
    static func identity(
        in db: Database, sql: String, arguments: StatementArguments
    ) throws -> Row? {
        let matches = try Row.fetchAll(db, sql: sql, arguments: arguments)
        guard matches.count <= 1 else { throw IMStorageError("消息标识指向不同记录") }
        return matches.first
    }

    static func find(_ messageID: String, in db: Database) throws -> Row? {
        try Row.fetchOne(db, sql: "SELECT * FROM message WHERE message_id = ?", arguments: [messageID])
    }

    static func updateAndRead(
        _ messageID: String, in db: Database, sql: String,
        arguments: StatementArguments, requireMatch: Bool
    ) throws -> Row? {
        try db.execute(sql: sql, arguments: arguments)
        if db.changesCount == 1, let row = try find(messageID, in: db) {
            return row
        }
        if requireMatch { throw IMStorageError("消息确认未匹配原记录") }
        return nil
    }
}
```

同步写入按需更新内容、会话摘要、未读数、搜索任务和同步游标。业务层比较确认前后记录以识别重放。已经隐藏的消息再次删除时返回空值，直接结束该事件。事务提交后再刷新 UI。

---

## 二十二、使用 GRDB 从 v1 或 v2 迁移到 v3

### 执行边界

v1 是原文主库，接受 `user_version = 0` 或 1。`message.edited_at` 和可选扩展表可以缺省。v2 是曾使用生成列的主库，版本号为 2。迁移采用同账号目录内的独立快照和新库。执行期间暂停该账号写入。

1. 明文库使用 `IMMigration.snapshot`。加密库按原密钥和原参数打开，使用 `IMCipher.snapshot` 和 `sqlcipher_export` 创建 SQLCipher 4 加密快照，显式复制 `user_version` 和 `application_id`。快照包含 WAL 中已提交的数据，切换到 DELETE 日志模式后关闭并设为只读。快照和目标库使用独立路径。SQLite Backup API 对 SQLCipher 不同加密设置之间的复制有限制。 [Zetetic 关于加密备份的说明](https://discuss.zetetic.net/t/database-created-by-low-version-sqlcipher-sqlite3-backup-on-a-higher-version-sqlcipher-results-in-error-11/6933/2)
2. 使用目标主库自己的密钥打开加密目标连接，通过 `run` 的 `snapshotPassphrase` 绑定快照密钥。验证快照以只读方式附加，再以 `db.inTransaction(.deferred)` 建表和导入。错误的快照密钥会在导入前失败。身份重复、未知表、缺少的必需载荷、无效 JSON 或外键错误会回滚目标事务。
3. 提交后重新打开目标主库，检查版本及完整性。新建或重建搜索与文件索引后切换账号库入口。保留原库快照用于回退，媒体目录继续沿用原目录。

v1 保留稳定消息 ID 与已有行号，空行号在旧行号导入后再分配。媒体按消息建立资源记录，旧媒体 ID 留在 `legacy_media_id`。草稿优先独立草稿，静音合并旧字段，拉黑转入黑名单。缺少会话作用域的旧序号不推进新水位。旧业务任务保留可执行项并重绑资源，搜索任务由重建接管。旧扩展载荷由 Swift 编码成第 0 版 JSON。

v2 保留消息、内容、会话同步水位、媒体和业务任务。导入时重算排序键、摘要与未读数，原 payload 文本通过 Swift 语法校验后原样保存。保留旧表自增水位，避免迁移后重新分配已删除的历史行号。两种来源都重建派生索引。缺失载荷检查用 `NOT EXISTS`，兼顾较旧 SQLite 的查询计划行为。 [SQLite 3.38.2 修复说明](https://sqlite.org/releaselog/3_38_2.html)

### 迁移实现

```swift
#if SQLITE_HAS_CODEC
import SQLCipher
#else
import SQLite3
#endif

struct IMMigration {
    let schema: IMSchema

    // 仅用于明文源库和明文快照。
    static func snapshot(from source: DatabaseQueue, to url: URL) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw IMStorageError("快照路径已存在")
        }
        let destination = try IMSchema.open(url)
        defer { try? destination.close() }
        try source.backup(to: destination)
        try destination.writeWithoutTransaction { db in
            guard try String.fetchOne(db, sql: "PRAGMA journal_mode = DELETE") == "delete" else {
                throw IMStorageError("无法关闭快照 WAL")
            }
        }
        try destination.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: url.path)
    }

    func run(snapshot: URL, target: DatabaseQueue, legacyMedia: URL,
             snapshotPassphrase: Data? = nil) throws {
        // 路径指向上一步关闭并设为只读的独立快照。
        try target.writeWithoutTransaction { db in
            let existing = try Int.fetchOne(db, sql: """
                SELECT count(*) FROM main.sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
                """)
            guard existing == 0, try Int.fetchOne(db, sql: "PRAGMA main.user_version") == 0 else {
                throw IMStorageError("迁移目标必须是空库")
            }
            #if SQLITE_HAS_CODEC
            if let snapshotPassphrase {
                guard !snapshotPassphrase.isEmpty else { throw IMStorageError("缺少快照密钥") }
                try db.execute(sql: "ATTACH DATABASE ? AS legacy KEY ?",
                               arguments: [snapshot.path, snapshotPassphrase])
            } else {
                try db.execute(sql: "ATTACH DATABASE ? AS legacy KEY ''", arguments: [snapshot.path])
            }
            #else
            guard snapshotPassphrase == nil else { throw IMStorageError("当前构建缺少 SQLCipher") }
            try db.execute(sql: "ATTACH DATABASE ? AS legacy", arguments: [snapshot.path])
            #endif
            do {
                guard sqlite3_db_readonly(db.sqliteConnection, "legacy") == 1 else {
                    throw IMStorageError("旧库快照没有以只读方式附加")
                }
                try db.inTransaction(.deferred) {
                    try IMSchema.execute(schema.main, in: db)
                    try db.execute(sql: "PRAGMA defer_foreign_keys = ON")
                    let sourceVersion = try Int.fetchOne(db, sql: "PRAGMA legacy.user_version")
                    guard let sourceVersion, (0...2).contains(sourceVersion) else {
                        throw IMStorageError("无法识别旧库版本")
                    }
                    let importer = Importer(db: db, sourceVersion: sourceVersion)
                    try importer.copyRows(legacyMedia: legacyMedia)
                    try Self.refreshProjections(in: db)
                    let violations = try Row.fetchAll(db, sql: "PRAGMA main.foreign_key_check")
                    guard violations.isEmpty else { throw IMStorageError("迁移后发现无效外键") }
                    try db.execute(sql: """
                        INSERT INTO migration_meta(key, value) VALUES ('last_migration_id', ?)
                        """, arguments: ["v\(sourceVersion == 2 ? 2 : 1)-to-v3"])
                    try db.execute(sql: "PRAGMA main.user_version = \(IMSchema.version)")
                    return .commit
                }
            } catch {
                try? db.execute(sql: "DETACH DATABASE legacy")
                throw error
            }
            try db.execute(sql: "DETACH DATABASE legacy")
        }
    }

    static func refreshProjections(in db: Database, conversationID: String? = nil) throws {
        let filter = conversationID == nil ? "" : " AND conversation_id = :id"
        let baseFilter = conversationID == nil ? "" : " WHERE c.conversation_id = :id"
        let arguments: StatementArguments = conversationID.map { ["id": $0] } ?? []
        let rows = try Row.fetchAll(db, sql: """
            WITH ranked AS (
                SELECT conversation_id, message_id, msg_type, revoke_status,
                       coalesce(server_time, local_time) AS message_time,
                       row_number() OVER (
                           PARTITION BY conversation_id
                           ORDER BY sort_bucket DESC, sort_seq DESC, local_id DESC
                       ) AS position
                FROM message WHERE is_deleted = 0\(filter)
            ), unread AS (
                SELECT conversation_id, count(*) AS total FROM message
                WHERE direction = 2 AND read_status = 0 AND is_deleted = 0 AND revoke_status = 0\(filter)
                GROUP BY conversation_id
            )
            SELECT c.conversation_id, r.message_id, r.message_time,
                   CASE WHEN r.revoke_status = 1 THEN '[消息已撤回]'
                        WHEN r.msg_type = 1 THEN t.text
                        WHEN r.msg_type IS NOT NULL THEN '[消息]' END AS digest,
                   coalesce(r.message_time, c.created_at, c.sort_ts) AS sort_time,
                   coalesce(u.total, 0) AS unread
            FROM conversation AS c
            LEFT JOIN ranked AS r ON r.conversation_id = c.conversation_id AND r.position = 1
            LEFT JOIN message_text AS t ON t.message_id = r.message_id
            LEFT JOIN unread AS u ON u.conversation_id = c.conversation_id\(baseFilter)
            """, arguments: arguments)
        for row in rows {
            try db.execute(sql: """
                UPDATE conversation
                SET last_message_id = ?, last_message_time = ?, last_message_digest = ?,
                    sort_ts = ?, unread_count = ?
                WHERE conversation_id = ?
                """, arguments: [
                    row["message_id"] as String?, row["message_time"] as Int64?, row["digest"] as String?,
                    row["sort_time"] as Int64, row["unread"] as Int, row["conversation_id"] as String,
                ])
        }
    }

    private struct Importer {
        let db: Database
        let sourceVersion: Int

        private func tableNames(_ schema: String) throws -> Set<String> {
            Set(try String.fetchAll(db, sql: """
                SELECT name FROM \(schema).sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
                """))
        }

        private func columns(_ schema: String, _ table: String) throws -> [String] {
            try Row.fetchAll(db, sql: "PRAGMA \(schema).table_info(\(quote(table)))").map { $0["name"] }
        }

        private func quote(_ name: String) -> String {
            "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }

        private func copy(_ table: String, _ overrides: [String: String] = [:],
                          where suffix: String = "") throws {
            let source = Set(try columns("legacy", table))
            guard !source.isEmpty else { return }
            let target = try columns("main", table)
            let selected = target.filter { overrides[$0] != nil || source.contains($0) }
            let names = selected.map(quote).joined(separator: ", ")
            let values = selected.map { overrides[$0] ?? "s." + quote($0) }.joined(separator: ", ")
            try db.execute(sql: """
                INSERT INTO main.\(quote(table)) (\(names))
                SELECT \(values) FROM legacy.\(quote(table)) AS s \(suffix)
                """)
        }

        func copyRows(legacyMedia: URL) throws {
            let source = try tableNames("legacy")
            let target = try tableNames("main")
            let v2Tables: Set<String> = ["conversation_sync_state", "message_payload", "media_resource"]
            let allowed = sourceVersion == 2 ? target : target.subtracting(v2Tables)
            guard source.isSubset(of: allowed),
                  try Int.fetchOne(db, sql: "SELECT count(*) FROM legacy.user") == 1 else {
                throw IMStorageError("快照包含未知表或账号数量不正确")
            }

            let resetSummary = [
                "last_message_id": "NULL", "last_message_time": "NULL", "last_message_digest": "NULL",
                "unread_count": "0", "created_at": "coalesce(s.created_at, s.sort_ts)",
            ]
            let metadataFilter = "WHERE s.key NOT IN ('schema_version','last_migration_id','fts_rebuild_version')"
            try copy("user")
            if sourceVersion == 2 {
                guard ["message", "conversation", "message_payload"].allSatisfy(source.contains) else {
                    throw IMStorageError("v2 快照缺少主库表")
                }
                let payloads = try String.fetchCursor(db, sql: "SELECT payload_json FROM legacy.message_payload")
                while let payload = try payloads.next() { _ = try IMPayloadJSON.parse(payload) }
                try copy("conversation", resetSummary)
                try copy("message", sortKeys(sequence: "s.seq"))
                let handled: Set<String> = ["user", "conversation", "message", "pending_job", "migration_meta"]
                for table in source.subtracting(handled).sorted() { try copy(table) }
                try copy("pending_job", ["status": "0"], where: "WHERE s.status IN (0,1) AND s.job_type <> 6")
            } else {
                try importV1(source: source, resetSummary: resetSummary, legacyMedia: legacyMedia)
            }
            try restoreAutoincrement()
            try copy("migration_meta", where: metadataFilter)
        }

        private func restoreAutoincrement() throws {
            let hasSequence = try Int.fetchOne(db, sql: """
                SELECT 1 FROM legacy.sqlite_master WHERE name = 'sqlite_sequence' AND type = 'table'
                """) != nil
            guard hasSequence else { return }
            let counters = try Row.fetchAll(db, sql: """
                SELECT name, seq FROM legacy.sqlite_sequence
                WHERE name IN ('message', 'conversation_member', 'message_receipt', 'message_reaction')
                """)
            for row in counters {
                let table: String = row["name"]
                let sequence: Int64 = row["seq"]
                try db.execute(sql: "UPDATE main.sqlite_sequence SET seq = max(seq, ?) WHERE name = ?",
                               arguments: [sequence, table])
                if db.changesCount == 0 {
                    try db.execute(sql: "INSERT INTO main.sqlite_sequence(name, seq) VALUES (?, ?)",
                                   arguments: [table, sequence])
                }
            }
        }

        private func sortKeys(sequence: String) -> [String: String] {
            ["seq": sequence, "sort_bucket": "CASE WHEN \(sequence) IS NULL THEN 1 ELSE 0 END",
             "sort_seq": "coalesce(\(sequence), 0)"]
        }

        private func importV1(source: Set<String>, resetSummary: [String: String], legacyMedia: URL) throws {
            let flags = ["is_pinned", "is_muted", "is_hidden"]
            var conversations = resetSummary
            for flag in flags { conversations[flag] = "coalesce(s.\(flag), 0)" }
            try copy("conversation", conversations)
            try copy("contact", ["is_starred": "coalesce(s.is_starred, 0)", "is_deleted": "coalesce(s.is_deleted, 0)"])
            for table in ["conversation_member", "draft", "sync_checkpoint"] { try copy(table) }
            try db.execute(sql: """
                INSERT INTO draft(conversation_id, text, updated_at)
                SELECT c.conversation_id, c.draft_text, c.updated_at FROM legacy.conversation AS c
                WHERE c.draft_text IS NOT NULL AND c.draft_text <> ''
                  AND NOT EXISTS (SELECT 1 FROM main.draft AS d WHERE d.conversation_id = c.conversation_id)
                """)

            var messages = sortKeys(sequence: "nullif(s.seq, 0)")
            messages["send_status"] = "CASE WHEN s.direction = 2 OR s.seq > 0 THEN 2 ELSE s.send_status END"
            messages["server_msg_id"] = "nullif(s.server_msg_id, '')"
            messages["client_msg_id"] = "nullif(s.client_msg_id, '')"
            let oldColumns = Set(try columns("legacy", "message"))
            for key in ["delivery_status", "read_status", "revoke_status", "is_deleted", "edit_version"]
                where oldColumns.contains(key)
            {
                messages[key] = "coalesce(s.\(key), 0)"
            }
            try copy("message", messages, where: "WHERE s.local_id IS NOT NULL")
            try copy("message", messages, where: "WHERE s.local_id IS NULL ORDER BY s.local_time,s.message_id")
            try copy("message_receipt", ["recipient_id": "s.user_id"])
            try copy("message_reaction", ["actor_id": "s.user_id"])
            try copy("message_revoke")
            try importV1Payloads(mediaRoot: legacyMedia)
            try importV1Settings(source: source)
        }

        private func importV1Payloads(mediaRoot: URL) throws {
            let mediaRootPath = mediaRoot.standardizedFileURL.path
            let relativePath = DatabaseFunction("migration_media_path", argumentCount: 1, pure: true) { args in
                guard let path = String.fromDatabaseValue(args[0]), !path.isEmpty else { return nil }
                let relative: String
                if path.hasPrefix("/") {
                    let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
                    let prefix = mediaRootPath.hasSuffix("/") ? mediaRootPath : mediaRootPath + "/"
                    guard normalized.hasPrefix(prefix) else { throw IMStorageError("旧媒体路径超出账号目录") }
                    relative = String(normalized.dropFirst(prefix.count))
                } else {
                    relative = path
                }
                let parts = relative.split(separator: "/")
                guard !parts.isEmpty, !parts.contains(".."), !parts.contains(".") else {
                    throw IMStorageError("旧媒体路径无效")
                }
                return parts.joined(separator: "/")
            }
            db.add(function: relativePath)
            defer { db.remove(function: relativePath) }

            for (offset, source) in ["message_text", "message_image", "message_voice", "message_video", "message_file"].enumerated() {
                let kind = offset + 1
                let match = "p.content_id = h.content_id AND h.content_table = '\(source)'"
                let link = "FROM legacy.message AS h JOIN legacy.\(source) AS p ON \(match) WHERE h.msg_type = \(kind)"
                let missing = try String.fetchOne(db, sql: """
                    SELECT h.message_id FROM legacy.message AS h
                    WHERE h.msg_type = ? AND coalesce(h.is_deleted, 0) = 0 AND coalesce(h.revoke_status, 0) = 0
                      AND NOT EXISTS (SELECT 1 FROM legacy.\(source) AS p WHERE \(match))
                    LIMIT 1
                    """, arguments: [kind])
                if let missing { throw IMStorageError("可见消息缺少 \(source) 内容：\(missing)") }
                if kind == 1 {
                    try db.execute(sql: """
                        INSERT INTO message_text(message_id, text, mentions_json, at_all, rich_text_json)
                        SELECT h.message_id, p.text, p.mentions_json, coalesce(p.at_all, 0), p.rich_text_json \(link)
                        """)
                    continue
                }
                let available = Set(try columns("legacy", source))
                let extras = ["md5", "format", "width", "height", "duration_ms"].filter(available.contains)
                let thumbnail = available.contains("thumb_path") ? "migration_media_path(p.thumb_path)" : "NULL"
                let extraColumns = extras.map { ", " + $0 }.joined()
                let extraValues = extras.map { ", p." + $0 }.joined()
                try db.execute(sql: """
                    INSERT INTO media_resource(media_id, legacy_media_id, kind, local_path, thumb_path,
                                               cdn_url, size_bytes, upload_status, download_status\(extraColumns))
                    SELECT 'v1:' || h.message_id, nullif(p.media_id, ''), \(offset),
                           migration_media_path(p.local_path), \(thumbnail), p.cdn_url, p.size_bytes,
                           coalesce(p.upload_status, 0), coalesce(p.download_status, 0)\(extraValues) \(link)
                    """)
                let fields = ["transcript", "file_name", "file_ext"].filter(available.contains)
                let detailColumns = fields.map { ", " + $0 }.joined()
                let detailValues = fields.map { ", p." + $0 }.joined()
                try db.execute(sql: """
                    INSERT INTO \(source)(message_id, media_id\(detailColumns))
                    SELECT h.message_id, 'v1:' || h.message_id\(detailValues) \(link)
                    """)
            }

            let rows = try Row.fetchCursor(db, sql: """
                SELECT h.message_id, h.extra_json, h.content_id, h.content_table,
                       p.text, p.mentions_json, p.at_all, p.rich_text_json
                FROM legacy.message AS h
                LEFT JOIN legacy.message_text AS p ON h.content_table = 'message_text' AND h.content_id = p.content_id
                WHERE h.msg_type BETWEEN 6 AND 13
                """)
            while let row = try rows.next() {
                let legacyContent: String? = row["content_id"]
                let legacyTable: String? = row["content_table"]
                guard legacyContent == nil || legacyTable == "message_text" else {
                    throw IMStorageError("旧扩展载荷缺少来源映射")
                }
                var payload: [String: Any] = [:]
                for (key, column) in [
                    ("head_extra_json", "extra_json"), ("legacy_content_id", "content_id"),
                    ("legacy_content_table", "content_table"), ("text", "text"),
                    ("mentions_json", "mentions_json"), ("rich_text_json", "rich_text_json"),
                ] {
                    payload[key] = (row[column] as String?).map { $0 as Any } ?? NSNull()
                }
                payload["at_all"] = (row["at_all"] as Int?).map { $0 as Any } ?? NSNull()
                try db.execute(sql: """
                    INSERT INTO message_payload(message_id, schema_version, payload_json) VALUES (?, 0, ?)
                    """, arguments: [row["message_id"] as String, try IMPayloadJSON.encode(payload)])
            }
        }

        private func importV1Settings(source: Set<String>) throws {
            try reject("""
                SELECT 1 FROM legacy.pending_job AS j WHERE j.status IN (0, 1)
                  AND (j.job_type NOT BETWEEN 1 AND 7 OR (j.job_type = 1 AND NOT EXISTS (
                      SELECT 1 FROM main.message AS m WHERE m.message_id = j.ref_id
                  ))) LIMIT 1
                """, "旧重发任务无法映射")
            let mediaMatch = "(r.legacy_media_id = s.ref_id OR r.media_id = 'v1:' || s.ref_id)"
            try reject("""
                SELECT 1 FROM legacy.pending_job AS s WHERE s.status IN (0, 1) AND s.job_type BETWEEN 2 AND 5
                  AND (SELECT count(*) FROM main.media_resource AS r WHERE \(mediaMatch)) <> 1 LIMIT 1
                """, "旧媒体任务引用缺失或对应多个资源")
            try copy("pending_job", [
                "retry_count": "coalesce(s.retry_count, 0)", "status": "0",
                "ref_id": """
                    CASE WHEN s.job_type BETWEEN 2 AND 5
                         THEN (SELECT r.media_id FROM main.media_resource AS r WHERE \(mediaMatch))
                         ELSE s.ref_id END
                    """,
            ], where: "WHERE s.status IN (0, 1) AND s.job_type <> 6")

            let extensions = [
                "favorite_item", "favorite_tag", "favorite_tag_relation", "emoji_store", "emoji_package",
                "session_tag", "conversation_tag_relation", "top_notice", "message_pin", "message_edit_history",
                "device_sync_state", "privacy_setting", "blacklist", "conversation_setting",
                "message_local_state", "message_translate", "database_repair_log",
            ]
            let defaults: [String: [String: Int]] = [
                "favorite_item": ["is_deleted": 0],
                "emoji_store": ["is_favorite": 0, "is_deleted": 0],
                "top_notice": ["is_pinned": 1], "message_pin": ["is_deleted": 0],
                "device_sync_state": ["push_enabled": 1, "is_current_device": 0, "is_trusted": 0],
                "privacy_setting": ["value_type": 1],
                "conversation_setting": ["is_archived": 0, "show_member_name": 0, "save_to_contacts": 0,
                                         "input_draft_enabled": 1, "typing_enabled": 1],
                "message_local_state": ["voice_played": 0, "original_image_seen": 0, "text_expanded": 0,
                                        "translate_expanded": 0, "effect_played": 0],
            ]
            for table in extensions {
                let overrides = Dictionary(uniqueKeysWithValues: (defaults[table] ?? [:]).map { key, value in
                    (key, "coalesce(s.\(key), \(value))")
                })
                try copy(table, overrides)
            }
            if source.contains("message_edit_history") {
                try db.execute(sql: """
                    UPDATE message SET edited_at = (
                        SELECT h.edited_at FROM message_edit_history AS h
                        WHERE h.message_id = message.message_id AND h.edit_version = message.edit_version
                    )
                    WHERE edited_at IS NULL AND edit_version > 0
                    """)
            }

            try reject("SELECT 1 FROM legacy.contact WHERE is_blocked NOT IN (0,1) LIMIT 1", "旧拉黑标记无效")
            try db.execute(sql: """
                INSERT INTO blacklist(user_id, blocked_user_id, created_at, updated_at)
                SELECT user_id, wxid, created_at, updated_at FROM legacy.contact WHERE is_blocked = 1
                ON CONFLICT(user_id, blocked_user_id) DO NOTHING
                """)
            try copy("chat_background", [
                "scope_type": "CASE WHEN s.scope_type = 3 THEN 2 ELSE s.scope_type END",
                "blur_enabled": "coalesce(s.blur_enabled, 0)",
            ])
            if source.contains("conversation_setting") {
                try reject("""
                    SELECT 1 FROM legacy.conversation_setting AS s
                    WHERE s.background_id IS NOT NULL AND NOT EXISTS (
                        SELECT 1 FROM main.chat_background AS b WHERE b.id = s.background_id
                          AND b.user_id = s.user_id AND (b.scope_type = 1 OR b.conversation_id = s.conversation_id)
                          AND (b.scope_type = 2 OR NOT EXISTS (
                              SELECT 1 FROM main.chat_background AS other
                              WHERE other.user_id = s.user_id AND other.conversation_id = s.conversation_id
                          ))
                    ) LIMIT 1
                    """, "旧会话背景引用与范围冲突")
                try db.execute(sql: """
                    UPDATE conversation SET is_muted = 1 WHERE EXISTS (
                        SELECT 1 FROM legacy.conversation_setting AS s
                        WHERE s.conversation_id = conversation.conversation_id AND s.is_muted = 1
                    )
                    """)
            }
            try copy("notification_setting", [
                "scope_type": "CASE WHEN s.scope_type BETWEEN 2 AND 4 THEN 2 ELSE s.scope_type END",
                "mute_enabled": "CASE WHEN s.scope_type = 1 THEN coalesce(s.mute_enabled, 0) END",
            ])
            if source.contains("notification_setting") {
                try db.execute(sql: """
                    UPDATE conversation SET is_muted = 1 WHERE EXISTS (
                        SELECT 1 FROM legacy.notification_setting AS n
                        WHERE n.scope_type BETWEEN 2 AND 4
                          AND n.conversation_id = conversation.conversation_id AND n.mute_enabled = 1
                    )
                    """)
            }
        }

        private func reject(_ sql: String, _ message: String) throws {
            if try Int.fetchOne(db, sql: sql) != nil { throw IMStorageError(message) }
        }
    }
}
```

---

## 二十三、结论

如果讨论真实微信数据库：

- 微信使用 WCDB 是公开可确认的。
- WCDB 基于 SQLite 和 SQLCipher。
- 微信真实完整表结构没有官方公开。
- 网上大量表结构来自逆向或取证分析，不能当作官方设计文档。

如果是自研“微信级 IM 数据库”：

- 推荐使用账号隔离。
- 主库、搜索库、文件索引库分离。
- 消息采用“消息头表 + 内容分表”。
- 会话表冗余最后一条消息和未读数。
- 媒体文件落磁盘，数据库只存元数据。
- 撤回、删除、同步都应状态化设计。
- 大表分页使用游标，不要深 OFFSET。
- 加密、安全、迁移、修复能力要从一开始纳入设计。

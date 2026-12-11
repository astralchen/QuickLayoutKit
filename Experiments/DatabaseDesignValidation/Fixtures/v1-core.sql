-- Legacy v1 core table definitions. The fixture contains synthetic rows only.

CREATE TABLE user (
    user_id              TEXT PRIMARY KEY,
    wxid                 TEXT UNIQUE,
    nickname             TEXT,
    avatar_url           TEXT,
    gender               INTEGER,
    region               TEXT,
    signature            TEXT,
    remark               TEXT,
    mobile               TEXT,
    extra_json           TEXT,
    updated_at           INTEGER,
    created_at           INTEGER
);

CREATE TABLE contact (
    contact_id           TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    wxid                 TEXT NOT NULL,
    nickname             TEXT,
    remark               TEXT,
    avatar_url           TEXT,
    type                 INTEGER NOT NULL,
    is_starred           INTEGER DEFAULT 0,
    is_blocked           INTEGER DEFAULT 0,
    is_deleted           INTEGER DEFAULT 0,
    source               INTEGER,
    extra_json           TEXT,
    updated_at           INTEGER,
    created_at           INTEGER
);

CREATE INDEX idx_contact_user_wxid ON contact(user_id, wxid);
CREATE INDEX idx_contact_user_updated ON contact(user_id, updated_at);

CREATE TABLE conversation (
    conversation_id      TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    biz_type             INTEGER NOT NULL,
    target_id            TEXT NOT NULL,
    title                TEXT,
    avatar_url           TEXT,
    last_message_id      TEXT,
    last_message_time    INTEGER,
    last_message_digest  TEXT,
    unread_count         INTEGER DEFAULT 0,
    draft_text           TEXT,
    is_pinned            INTEGER DEFAULT 0,
    is_muted             INTEGER DEFAULT 0,
    is_hidden            INTEGER DEFAULT 0,
    sort_ts              INTEGER NOT NULL,
    extra_json           TEXT,
    updated_at           INTEGER,
    created_at           INTEGER
);

CREATE INDEX idx_conversation_user_sort ON conversation(user_id, is_pinned DESC, sort_ts DESC);
CREATE INDEX idx_conversation_user_target ON conversation(user_id, target_id);

CREATE TABLE conversation_member (
    id                   INTEGER PRIMARY KEY AUTOINCREMENT,
    conversation_id      TEXT NOT NULL,
    member_id            TEXT NOT NULL,
    display_name         TEXT,
    role                 INTEGER DEFAULT 0,
    join_time            INTEGER,
    extra_json           TEXT,
    UNIQUE(conversation_id, member_id)
);

CREATE INDEX idx_member_conversation ON conversation_member(conversation_id);

CREATE TABLE message (
    message_id           TEXT PRIMARY KEY,
    local_id             INTEGER UNIQUE,
    conversation_id      TEXT NOT NULL,
    sender_id            TEXT NOT NULL,
    client_msg_id        TEXT UNIQUE,
    server_msg_id        TEXT,
    seq                  INTEGER,
    msg_type             INTEGER NOT NULL,
    direction            INTEGER NOT NULL,
    send_status          INTEGER NOT NULL,
    delivery_status      INTEGER DEFAULT 0,
    read_status          INTEGER DEFAULT 0,
    revoke_status        INTEGER DEFAULT 0,
    is_deleted           INTEGER DEFAULT 0,
    quoted_message_id    TEXT,
    reply_to_message_id  TEXT,
    content_table        TEXT,
    content_id           TEXT,
    sort_seq             INTEGER NOT NULL,
    server_time          INTEGER,
    local_time           INTEGER NOT NULL,
    edit_version         INTEGER DEFAULT 0,
    extra_json           TEXT
);

CREATE INDEX idx_message_conversation_sort ON message(conversation_id, sort_seq DESC);
CREATE INDEX idx_message_conversation_server ON message(conversation_id, server_time DESC);
CREATE INDEX idx_message_client_msg_id ON message(client_msg_id);
CREATE INDEX idx_message_server_msg_id ON message(server_msg_id);

CREATE TABLE message_text (
    content_id           TEXT PRIMARY KEY,
    text                 TEXT NOT NULL,
    mentions_json        TEXT,
    at_all               INTEGER DEFAULT 0,
    rich_text_json       TEXT
);

CREATE TABLE message_image (
    content_id           TEXT PRIMARY KEY,
    media_id             TEXT,
    width                INTEGER,
    height               INTEGER,
    size_bytes           INTEGER,
    local_path           TEXT,
    thumb_path           TEXT,
    cdn_url              TEXT,
    md5                  TEXT,
    format               TEXT,
    upload_status        INTEGER DEFAULT 0,
    download_status      INTEGER DEFAULT 0
);

CREATE TABLE message_voice (
    content_id           TEXT PRIMARY KEY,
    media_id             TEXT,
    duration_ms          INTEGER,
    size_bytes           INTEGER,
    local_path           TEXT,
    cdn_url              TEXT,
    format               TEXT,
    transcript           TEXT,
    upload_status        INTEGER DEFAULT 0,
    download_status      INTEGER DEFAULT 0
);

CREATE TABLE message_video (
    content_id           TEXT PRIMARY KEY,
    media_id             TEXT,
    duration_ms          INTEGER,
    width                INTEGER,
    height               INTEGER,
    size_bytes           INTEGER,
    local_path           TEXT,
    thumb_path           TEXT,
    cdn_url              TEXT,
    md5                  TEXT,
    upload_status        INTEGER DEFAULT 0,
    download_status      INTEGER DEFAULT 0
);

CREATE TABLE message_file (
    content_id           TEXT PRIMARY KEY,
    media_id             TEXT,
    file_name            TEXT,
    file_ext             TEXT,
    size_bytes           INTEGER,
    local_path           TEXT,
    cdn_url              TEXT,
    md5                  TEXT,
    upload_status        INTEGER DEFAULT 0,
    download_status      INTEGER DEFAULT 0
);

CREATE TABLE message_receipt (
    id                   INTEGER PRIMARY KEY AUTOINCREMENT,
    message_id           TEXT NOT NULL,
    user_id              TEXT NOT NULL,
    receipt_type         INTEGER NOT NULL,
    receipt_time         INTEGER,
    UNIQUE(message_id, user_id, receipt_type)
);

CREATE INDEX idx_receipt_message ON message_receipt(message_id);

CREATE TABLE message_reaction (
    id                   INTEGER PRIMARY KEY AUTOINCREMENT,
    message_id           TEXT NOT NULL,
    user_id              TEXT NOT NULL,
    reaction             TEXT NOT NULL,
    created_at           INTEGER,
    UNIQUE(message_id, user_id, reaction)
);

CREATE TABLE message_revoke (
    message_id           TEXT PRIMARY KEY,
    operator_id          TEXT NOT NULL,
    revoke_time          INTEGER NOT NULL,
    reason               TEXT,
    replace_text         TEXT
);

CREATE TABLE draft (
    conversation_id      TEXT PRIMARY KEY,
    text                 TEXT,
    updated_at           INTEGER
);

CREATE TABLE sync_checkpoint (
    biz_key              TEXT PRIMARY KEY,
    cursor               TEXT,
    seq                  INTEGER,
    updated_at           INTEGER
);

CREATE TABLE pending_job (
    job_id               TEXT PRIMARY KEY,
    job_type             INTEGER NOT NULL,
    ref_id               TEXT,
    payload_json         TEXT,
    status               INTEGER NOT NULL,
    retry_count          INTEGER DEFAULT 0,
    next_retry_at        INTEGER,
    created_at           INTEGER,
    updated_at           INTEGER
);

CREATE INDEX idx_job_status_retry ON pending_job(status, next_retry_at);

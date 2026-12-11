-- Optional extension tables from the legacy v1 schema.

CREATE TABLE favorite_item (
    favorite_id          TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    source_type          INTEGER NOT NULL,
    source_id            TEXT,
    conversation_id      TEXT,
    message_id           TEXT,
    sender_id            TEXT,
    title                TEXT,
    digest               TEXT,
    cover_path           TEXT,
    content_json         TEXT,
    is_deleted           INTEGER DEFAULT 0,
    sort_time            INTEGER NOT NULL,
    created_at           INTEGER NOT NULL,
    updated_at           INTEGER
);

CREATE INDEX idx_favorite_user_sort ON favorite_item(user_id, sort_time DESC);
CREATE INDEX idx_favorite_message ON favorite_item(message_id);

CREATE TABLE favorite_tag (
    tag_id               TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    name                 TEXT NOT NULL,
    color                TEXT,
    sort_order           INTEGER DEFAULT 0,
    created_at           INTEGER,
    updated_at           INTEGER,
    UNIQUE(user_id, name)
);

CREATE TABLE favorite_tag_relation (
    favorite_id          TEXT NOT NULL,
    tag_id               TEXT NOT NULL,
    created_at           INTEGER,
    PRIMARY KEY(favorite_id, tag_id)
);

CREATE TABLE emoji_store (
    emoji_id             TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    package_id           TEXT,
    emoji_type           INTEGER NOT NULL,
    name                 TEXT,
    md5                  TEXT,
    local_path           TEXT,
    thumb_path           TEXT,
    cdn_url              TEXT,
    width                INTEGER,
    height               INTEGER,
    size_bytes           INTEGER,
    use_count            INTEGER DEFAULT 0,
    last_used_at         INTEGER,
    is_favorite          INTEGER DEFAULT 0,
    is_deleted           INTEGER DEFAULT 0,
    extra_json           TEXT,
    created_at           INTEGER,
    updated_at           INTEGER
);

CREATE INDEX idx_emoji_user_recent ON emoji_store(user_id, last_used_at DESC);
CREATE INDEX idx_emoji_user_favorite ON emoji_store(user_id, is_favorite, created_at DESC);

CREATE TABLE emoji_package (
    package_id           TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    title                TEXT NOT NULL,
    author               TEXT,
    cover_url            TEXT,
    local_cover_path     TEXT,
    version              INTEGER DEFAULT 0,
    status               INTEGER DEFAULT 0,
    sort_order           INTEGER DEFAULT 0,
    created_at           INTEGER,
    updated_at           INTEGER
);

CREATE TABLE session_tag (
    tag_id               TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    name                 TEXT NOT NULL,
    color                TEXT,
    sort_order           INTEGER DEFAULT 0,
    created_at           INTEGER,
    updated_at           INTEGER,
    UNIQUE(user_id, name)
);

CREATE TABLE conversation_tag_relation (
    conversation_id      TEXT NOT NULL,
    tag_id               TEXT NOT NULL,
    created_at           INTEGER,
    PRIMARY KEY(conversation_id, tag_id)
);

CREATE TABLE chat_background (
    id                   TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    scope_type           INTEGER NOT NULL,
    conversation_id      TEXT,
    background_type      INTEGER NOT NULL,
    local_path           TEXT,
    remote_url           TEXT,
    color_value          TEXT,
    blur_enabled         INTEGER DEFAULT 0,
    created_at           INTEGER,
    updated_at           INTEGER
);

CREATE INDEX idx_background_scope ON chat_background(user_id, scope_type, conversation_id);

CREATE TABLE top_notice (
    notice_id            TEXT PRIMARY KEY,
    conversation_id      TEXT NOT NULL,
    operator_id          TEXT NOT NULL,
    title                TEXT,
    content              TEXT NOT NULL,
    notice_type          INTEGER DEFAULT 1,
    is_pinned            INTEGER DEFAULT 1,
    version              INTEGER DEFAULT 0,
    published_at         INTEGER,
    created_at           INTEGER,
    updated_at           INTEGER
);

CREATE INDEX idx_notice_conversation ON top_notice(conversation_id, published_at DESC);

CREATE TABLE message_pin (
    pin_id               TEXT PRIMARY KEY,
    conversation_id      TEXT NOT NULL,
    message_id           TEXT NOT NULL,
    operator_id          TEXT NOT NULL,
    pin_text             TEXT,
    sort_order           INTEGER DEFAULT 0,
    pinned_at            INTEGER NOT NULL,
    is_deleted           INTEGER DEFAULT 0,
    extra_json           TEXT
);

CREATE INDEX idx_pin_conversation ON message_pin(conversation_id, is_deleted, sort_order, pinned_at DESC);
CREATE UNIQUE INDEX idx_pin_message ON message_pin(conversation_id, message_id);

CREATE TABLE message_edit_history (
    history_id           TEXT PRIMARY KEY,
    message_id           TEXT NOT NULL,
    editor_id            TEXT NOT NULL,
    old_content_json     TEXT,
    new_content_json     TEXT,
    edit_version         INTEGER NOT NULL,
    edited_at            INTEGER NOT NULL
);

CREATE INDEX idx_edit_history_message ON message_edit_history(message_id, edit_version DESC);

CREATE TABLE device_sync_state (
    device_id            TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    device_name          TEXT,
    device_type          INTEGER,
    platform             TEXT,
    last_online_at       INTEGER,
    last_sync_seq        INTEGER DEFAULT 0,
    last_sync_cursor     TEXT,
    push_enabled         INTEGER DEFAULT 1,
    is_current_device    INTEGER DEFAULT 0,
    is_trusted           INTEGER DEFAULT 0,
    extra_json           TEXT,
    created_at           INTEGER,
    updated_at           INTEGER
);

CREATE INDEX idx_device_user ON device_sync_state(user_id, last_online_at DESC);

CREATE TABLE privacy_setting (
    user_id              TEXT NOT NULL,
    setting_key          TEXT NOT NULL,
    setting_value        TEXT,
    value_type           INTEGER DEFAULT 1,
    updated_at           INTEGER,
    PRIMARY KEY(user_id, setting_key)
);

CREATE TABLE notification_setting (
    user_id              TEXT NOT NULL,
    scope_type           INTEGER NOT NULL,
    conversation_id      TEXT,
    mute_enabled         INTEGER DEFAULT 0,
    preview_enabled      INTEGER DEFAULT 1,
    sound_enabled        INTEGER DEFAULT 1,
    vibration_enabled    INTEGER DEFAULT 1,
    badge_enabled        INTEGER DEFAULT 1,
    do_not_disturb_start TEXT,
    do_not_disturb_end   TEXT,
    updated_at           INTEGER,
    PRIMARY KEY(user_id, scope_type, conversation_id)
);

CREATE TABLE blacklist (
    user_id              TEXT NOT NULL,
    blocked_user_id      TEXT NOT NULL,
    reason               TEXT,
    created_at           INTEGER,
    updated_at           INTEGER,
    PRIMARY KEY(user_id, blocked_user_id)
);

CREATE TABLE conversation_setting (
    conversation_id      TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    is_pinned            INTEGER DEFAULT 0,
    is_muted             INTEGER DEFAULT 0,
    is_archived          INTEGER DEFAULT 0,
    show_member_name     INTEGER DEFAULT 0,
    save_to_contacts     INTEGER DEFAULT 0,
    input_draft_enabled  INTEGER DEFAULT 1,
    typing_enabled       INTEGER DEFAULT 1,
    background_id        TEXT,
    updated_at           INTEGER
);

CREATE INDEX idx_conversation_setting_user ON conversation_setting(user_id, is_pinned, is_muted);

CREATE TABLE message_local_state (
    message_id           TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    voice_played         INTEGER DEFAULT 0,
    original_image_seen  INTEGER DEFAULT 0,
    text_expanded        INTEGER DEFAULT 0,
    translate_expanded   INTEGER DEFAULT 0,
    effect_played        INTEGER DEFAULT 0,
    extra_json           TEXT,
    updated_at           INTEGER
);

CREATE TABLE message_translate (
    message_id           TEXT NOT NULL,
    source_lang          TEXT,
    target_lang          TEXT NOT NULL,
    translated_text      TEXT NOT NULL,
    provider             TEXT,
    created_at           INTEGER,
    updated_at           INTEGER,
    PRIMARY KEY(message_id, target_lang)
);

CREATE TABLE migration_meta (
    key                  TEXT PRIMARY KEY,
    value                TEXT,
    updated_at           INTEGER
);

CREATE TABLE database_repair_log (
    repair_id            TEXT PRIMARY KEY,
    user_id              TEXT NOT NULL,
    database_name        TEXT NOT NULL,
    repair_type          INTEGER NOT NULL,
    result               INTEGER NOT NULL,
    detail               TEXT,
    started_at           INTEGER,
    finished_at          INTEGER
);

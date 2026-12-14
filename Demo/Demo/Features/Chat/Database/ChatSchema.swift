// 建表基线来自 Docs/mobile_wechat_database_design_field_comments.md，后续变更通过版本迁移完成。
enum ChatSchema {
    static let mainV3 = """
    CREATE TABLE user (
        user_id              TEXT NOT NULL PRIMARY KEY,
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
    CREATE UNIQUE INDEX idx_user_single_account ON user((1));
    CREATE TABLE contact (
        contact_id           TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        wxid                 TEXT NOT NULL,
        nickname             TEXT,
        remark               TEXT,
        avatar_url           TEXT,
        type                 INTEGER NOT NULL,
        is_starred           INTEGER NOT NULL DEFAULT 0 CHECK (is_starred IN (0, 1)),
        is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
        source               INTEGER,
        extra_json           TEXT,
        updated_at           INTEGER,
        created_at           INTEGER
    );
    CREATE UNIQUE INDEX idx_contact_user_wxid ON contact(user_id, wxid);
    CREATE INDEX idx_contact_user_updated ON contact(user_id, updated_at);
    CREATE TABLE conversation (
        conversation_id      TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        biz_type             INTEGER NOT NULL,
        target_id            TEXT NOT NULL,
        title                TEXT,
        avatar_url           TEXT,
        last_message_id      TEXT,
        last_message_time    INTEGER,
        last_message_digest  TEXT,
        unread_count         INTEGER NOT NULL DEFAULT 0 CHECK (unread_count >= 0),
        is_pinned            INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1)),
        is_muted             INTEGER NOT NULL DEFAULT 0 CHECK (is_muted IN (0, 1)),
        is_hidden            INTEGER NOT NULL DEFAULT 0 CHECK (is_hidden IN (0, 1)),
        sort_ts              INTEGER NOT NULL,
        extra_json           TEXT,
        updated_at           INTEGER,
        created_at           INTEGER,
        FOREIGN KEY (conversation_id, last_message_id)
            REFERENCES message(conversation_id, message_id) DEFERRABLE INITIALLY DEFERRED
    );
    CREATE INDEX idx_conversation_user_sort
        ON conversation(user_id, is_pinned DESC, sort_ts DESC, conversation_id DESC)
        WHERE is_hidden = 0;
    CREATE UNIQUE INDEX idx_conversation_user_target ON conversation(user_id, biz_type, target_id);
    CREATE TABLE conversation_member (
        id                   INTEGER PRIMARY KEY AUTOINCREMENT,
        conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        member_id            TEXT NOT NULL,
        display_name         TEXT,
        role                 INTEGER DEFAULT 0,
        join_time            INTEGER,
        extra_json           TEXT,
        UNIQUE(conversation_id, member_id)
    );
    CREATE TABLE message (
        local_id             INTEGER PRIMARY KEY AUTOINCREMENT,
        message_id           TEXT NOT NULL UNIQUE,
        conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        sender_id            TEXT NOT NULL,
        client_msg_id        TEXT UNIQUE CHECK (client_msg_id <> ''),
        server_msg_id        TEXT CHECK (server_msg_id <> ''),
        seq                  INTEGER CHECK (seq IS NULL OR (typeof(seq) = 'integer' AND seq > 0)),
        msg_type             INTEGER NOT NULL CHECK (msg_type BETWEEN 1 AND 13),
        direction            INTEGER NOT NULL CHECK (direction IN (1, 2)),
        send_status          INTEGER NOT NULL CHECK (send_status IN (0, 1, 2, 3)),
        delivery_status      INTEGER NOT NULL DEFAULT 0 CHECK (delivery_status IN (0, 1, 2)),
        read_status          INTEGER NOT NULL DEFAULT 0 CHECK (read_status IN (0, 1)),
        revoke_status        INTEGER NOT NULL DEFAULT 0 CHECK (revoke_status IN (0, 1)),
        is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
        quoted_message_id    TEXT,
        reply_to_message_id  TEXT,
        server_time          INTEGER,
        local_time           INTEGER NOT NULL,
        edit_version         INTEGER NOT NULL DEFAULT 0 CHECK (edit_version >= 0),
        edited_at            INTEGER,
        extra_json           TEXT,
        sort_bucket          INTEGER NOT NULL DEFAULT 1,
        sort_seq             INTEGER NOT NULL DEFAULT 0,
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
    CREATE TABLE message_text (
        message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE,
        text                 TEXT NOT NULL,
        mentions_json        TEXT,
        at_all               INTEGER NOT NULL DEFAULT 0 CHECK (at_all IN (0, 1)),
        rich_text_json       TEXT
    );
    CREATE TABLE message_image (
        message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE,
        media_id             TEXT NOT NULL REFERENCES media_resource(media_id)
    );
    CREATE INDEX idx_message_image_media ON message_image(media_id);
    CREATE TABLE message_voice (
        message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE,
        media_id             TEXT NOT NULL REFERENCES media_resource(media_id),
        transcript           TEXT
    );
    CREATE INDEX idx_message_voice_media ON message_voice(media_id);
    CREATE TABLE message_video (
        message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE,
        media_id             TEXT NOT NULL REFERENCES media_resource(media_id)
    );
    CREATE INDEX idx_message_video_media ON message_video(media_id);
    CREATE TABLE message_file (
        message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE,
        media_id             TEXT NOT NULL REFERENCES media_resource(media_id),
        file_name            TEXT,
        file_ext             TEXT
    );
    CREATE INDEX idx_message_file_media ON message_file(media_id);
    CREATE TABLE message_receipt (
        id                   INTEGER PRIMARY KEY AUTOINCREMENT,
        message_id           TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE,
        recipient_id         TEXT NOT NULL,
        receipt_type         INTEGER NOT NULL,
        receipt_time         INTEGER,
        UNIQUE(message_id, recipient_id, receipt_type)
    );
    CREATE TABLE message_reaction (
        id                   INTEGER PRIMARY KEY AUTOINCREMENT,
        message_id           TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE,
        actor_id             TEXT NOT NULL,
        reaction             TEXT NOT NULL,
        created_at           INTEGER,
        UNIQUE(message_id, actor_id, reaction)
    );
    CREATE TABLE message_revoke (
        message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE,
        operator_id          TEXT NOT NULL,
        revoke_time          INTEGER NOT NULL,
        reason               TEXT,
        replace_text         TEXT
    );
    CREATE TABLE draft (
        conversation_id      TEXT NOT NULL PRIMARY KEY REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        text                 TEXT,
        updated_at           INTEGER
    );
    CREATE TABLE sync_checkpoint (
        biz_key              TEXT NOT NULL PRIMARY KEY,
        cursor               TEXT,
        updated_at           INTEGER
    );
    CREATE TABLE conversation_sync_state (
        conversation_id      TEXT NOT NULL PRIMARY KEY REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        last_contiguous_seq  INTEGER NOT NULL DEFAULT 0 CHECK (last_contiguous_seq >= 0),
        updated_at           INTEGER
    );
    CREATE TABLE pending_job (
        job_id               TEXT NOT NULL PRIMARY KEY,
        job_type             INTEGER NOT NULL CHECK (job_type BETWEEN 1 AND 7),
        ref_id               TEXT CHECK (job_type = 7 OR ref_id IS NOT NULL),
        payload_json         TEXT,
        status               INTEGER NOT NULL DEFAULT 0 CHECK (status IN (0, 1, 2, 3)),
        retry_count          INTEGER NOT NULL DEFAULT 0 CHECK (retry_count >= 0),
        next_retry_at        INTEGER,
        created_at           INTEGER,
        updated_at           INTEGER
    );
    CREATE INDEX idx_job_status_retry ON pending_job(status, next_retry_at);
    CREATE UNIQUE INDEX idx_job_search_message ON pending_job(ref_id) WHERE job_type = 6;
    CREATE TABLE message_payload (
        message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE,
        schema_version       INTEGER NOT NULL CHECK (schema_version >= 0),
        payload_json         TEXT NOT NULL
    );
    CREATE TABLE media_resource (
        media_id             TEXT NOT NULL PRIMARY KEY,
        remote_media_id      TEXT,
        legacy_media_id      TEXT,
        kind                 INTEGER NOT NULL CHECK (kind IN (1, 2, 3, 4)),
        local_path           TEXT,
        thumb_path           TEXT,
        cdn_url              TEXT,
        md5                  TEXT,
        format               TEXT,
        width                INTEGER CHECK (width >= 0),
        height               INTEGER CHECK (height >= 0),
        duration_ms          INTEGER CHECK (duration_ms >= 0),
        size_bytes           INTEGER CHECK (size_bytes >= 0),
        upload_status        INTEGER NOT NULL DEFAULT 0 CHECK (upload_status IN (0, 1, 2, 3)),
        download_status      INTEGER NOT NULL DEFAULT 0 CHECK (download_status IN (0, 1, 2, 3))
    );
    CREATE TABLE favorite_item (
        favorite_id          TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        source_type          INTEGER NOT NULL,
        source_id            TEXT,
        conversation_id      TEXT,
        message_id           TEXT,
        sender_id            TEXT,
        title                TEXT,
        digest               TEXT,
        cover_path           TEXT,
        content_json         TEXT,
        is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
        sort_time            INTEGER NOT NULL,
        created_at           INTEGER NOT NULL,
        updated_at           INTEGER
    );
    CREATE INDEX idx_favorite_user_sort ON favorite_item(user_id, sort_time DESC);
    CREATE INDEX idx_favorite_message ON favorite_item(message_id);
    CREATE TABLE favorite_tag (
        tag_id               TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        name                 TEXT NOT NULL,
        color                TEXT,
        sort_order           INTEGER DEFAULT 0,
        created_at           INTEGER,
        updated_at           INTEGER,
        UNIQUE(user_id, name)
    );
    CREATE TABLE favorite_tag_relation (
        favorite_id          TEXT NOT NULL REFERENCES favorite_item(favorite_id) ON DELETE CASCADE,
        tag_id               TEXT NOT NULL REFERENCES favorite_tag(tag_id) ON DELETE CASCADE,
        created_at           INTEGER,
        PRIMARY KEY(favorite_id, tag_id)
    );
    CREATE TABLE emoji_store (
        emoji_id             TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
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
        is_favorite          INTEGER NOT NULL DEFAULT 0 CHECK (is_favorite IN (0, 1)),
        is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
        extra_json           TEXT,
        created_at           INTEGER,
        updated_at           INTEGER
    );
    CREATE INDEX idx_emoji_user_recent ON emoji_store(user_id, last_used_at DESC);
    CREATE INDEX idx_emoji_user_favorite ON emoji_store(user_id, is_favorite, created_at DESC);
    CREATE TABLE emoji_package (
        package_id           TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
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
        tag_id               TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        name                 TEXT NOT NULL,
        color                TEXT,
        sort_order           INTEGER DEFAULT 0,
        created_at           INTEGER,
        updated_at           INTEGER,
        UNIQUE(user_id, name)
    );
    CREATE TABLE conversation_tag_relation (
        conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        tag_id               TEXT NOT NULL REFERENCES session_tag(tag_id) ON DELETE CASCADE,
        created_at           INTEGER,
        PRIMARY KEY(conversation_id, tag_id)
    );
    CREATE TABLE chat_background (
        id                   TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        scope_type           INTEGER NOT NULL,
        conversation_id      TEXT REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        background_type      INTEGER NOT NULL,
        local_path           TEXT,
        remote_url           TEXT,
        color_value          TEXT,
        blur_enabled         INTEGER NOT NULL DEFAULT 0 CHECK (blur_enabled IN (0, 1)),
        created_at           INTEGER,
        updated_at           INTEGER,
        CHECK ((scope_type = 1 AND conversation_id IS NULL) OR (scope_type = 2 AND conversation_id IS NOT NULL))
    );
    CREATE UNIQUE INDEX idx_background_global ON chat_background(user_id) WHERE scope_type = 1;
    CREATE UNIQUE INDEX idx_background_conversation ON chat_background(user_id, conversation_id) WHERE scope_type = 2;
    CREATE TABLE top_notice (
        notice_id            TEXT NOT NULL PRIMARY KEY,
        conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        operator_id          TEXT NOT NULL,
        title                TEXT,
        content              TEXT NOT NULL,
        notice_type          INTEGER DEFAULT 1,
        is_pinned            INTEGER NOT NULL DEFAULT 1 CHECK (is_pinned IN (0, 1)),
        version              INTEGER DEFAULT 0,
        published_at         INTEGER,
        created_at           INTEGER,
        updated_at           INTEGER
    );
    CREATE INDEX idx_notice_conversation ON top_notice(conversation_id, published_at DESC);
    CREATE TABLE message_pin (
        pin_id               TEXT NOT NULL PRIMARY KEY,
        conversation_id      TEXT NOT NULL,
        message_id           TEXT NOT NULL,
        operator_id          TEXT NOT NULL,
        pin_text             TEXT,
        sort_order           INTEGER DEFAULT 0,
        pinned_at            INTEGER NOT NULL,
        is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
        extra_json           TEXT,
        FOREIGN KEY (conversation_id, message_id) REFERENCES message(conversation_id, message_id) ON DELETE CASCADE
    );
    CREATE INDEX idx_pin_conversation ON message_pin(conversation_id, is_deleted, sort_order, pinned_at DESC);
    CREATE UNIQUE INDEX idx_pin_message ON message_pin(conversation_id, message_id);
    CREATE TABLE message_edit_history (
        history_id           TEXT NOT NULL PRIMARY KEY,
        message_id           TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE,
        editor_id            TEXT NOT NULL,
        old_content_json     TEXT,
        new_content_json     TEXT,
        edit_version         INTEGER NOT NULL CHECK (edit_version > 0),
        edited_at            INTEGER NOT NULL
    );
    CREATE UNIQUE INDEX idx_edit_history_message ON message_edit_history(message_id, edit_version DESC);
    CREATE TABLE device_sync_state (
        device_id            TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        device_name          TEXT,
        device_type          INTEGER,
        platform             TEXT,
        last_online_at       INTEGER,
        last_sync_cursor     TEXT,
        push_enabled         INTEGER NOT NULL DEFAULT 1 CHECK (push_enabled IN (0, 1)),
        is_current_device    INTEGER NOT NULL DEFAULT 0 CHECK (is_current_device IN (0, 1)),
        is_trusted           INTEGER NOT NULL DEFAULT 0 CHECK (is_trusted IN (0, 1)),
        extra_json           TEXT,
        created_at           INTEGER,
        updated_at           INTEGER
    );
    CREATE INDEX idx_device_user ON device_sync_state(user_id, last_online_at DESC);
    CREATE TABLE privacy_setting (
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        setting_key          TEXT NOT NULL,
        setting_value        TEXT,
        value_type           INTEGER NOT NULL DEFAULT 1 CHECK (value_type IN (1, 2, 3)),
        updated_at           INTEGER,
        PRIMARY KEY(user_id, setting_key)
    );
    CREATE TABLE notification_setting (
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        scope_type           INTEGER NOT NULL,
        conversation_id      TEXT REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        mute_enabled         INTEGER CHECK (mute_enabled IN (0, 1)),
        preview_enabled      INTEGER CHECK (preview_enabled IN (0, 1)),
        sound_enabled        INTEGER CHECK (sound_enabled IN (0, 1)),
        vibration_enabled    INTEGER CHECK (vibration_enabled IN (0, 1)),
        badge_enabled        INTEGER CHECK (badge_enabled IN (0, 1)),
        do_not_disturb_start TEXT,
        do_not_disturb_end   TEXT,
        updated_at           INTEGER,
        CHECK ((scope_type = 1 AND conversation_id IS NULL AND mute_enabled IS NOT NULL)
            OR (scope_type = 2 AND conversation_id IS NOT NULL AND mute_enabled IS NULL)),
        CHECK ((do_not_disturb_start IS NULL) = (do_not_disturb_end IS NULL)),
        CHECK (do_not_disturb_start GLOB '[0-2][0-9]:[0-5][0-9]' AND substr(do_not_disturb_start, 1, 2) <= '23'),
        CHECK (do_not_disturb_end GLOB '[0-2][0-9]:[0-5][0-9]' AND substr(do_not_disturb_end, 1, 2) <= '23')
    );
    CREATE UNIQUE INDEX idx_notification_global ON notification_setting(user_id) WHERE scope_type = 1;
    CREATE UNIQUE INDEX idx_notification_conversation ON notification_setting(user_id, conversation_id) WHERE scope_type = 2;
    CREATE TABLE blacklist (
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        blocked_user_id      TEXT NOT NULL,
        reason               TEXT,
        created_at           INTEGER,
        updated_at           INTEGER,
        PRIMARY KEY(user_id, blocked_user_id)
    );
    CREATE TABLE conversation_setting (
        conversation_id      TEXT NOT NULL PRIMARY KEY REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        is_archived          INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        show_member_name     INTEGER NOT NULL DEFAULT 0 CHECK (show_member_name IN (0, 1)),
        save_to_contacts     INTEGER NOT NULL DEFAULT 0 CHECK (save_to_contacts IN (0, 1)),
        input_draft_enabled  INTEGER NOT NULL DEFAULT 1 CHECK (input_draft_enabled IN (0, 1)),
        typing_enabled       INTEGER NOT NULL DEFAULT 1 CHECK (typing_enabled IN (0, 1)),
        updated_at           INTEGER
    );
    CREATE TABLE message_local_state (
        message_id           TEXT NOT NULL PRIMARY KEY REFERENCES message(message_id) ON DELETE CASCADE,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        voice_played         INTEGER NOT NULL DEFAULT 0 CHECK (voice_played IN (0, 1)),
        original_image_seen  INTEGER NOT NULL DEFAULT 0 CHECK (original_image_seen IN (0, 1)),
        text_expanded        INTEGER NOT NULL DEFAULT 0 CHECK (text_expanded IN (0, 1)),
        translate_expanded   INTEGER NOT NULL DEFAULT 0 CHECK (translate_expanded IN (0, 1)),
        effect_played        INTEGER NOT NULL DEFAULT 0 CHECK (effect_played IN (0, 1)),
        extra_json           TEXT,
        updated_at           INTEGER
    );
    CREATE TABLE message_translate (
        message_id           TEXT NOT NULL REFERENCES message(message_id) ON DELETE CASCADE,
        source_lang          TEXT,
        target_lang          TEXT NOT NULL,
        translated_text      TEXT NOT NULL,
        provider             TEXT,
        created_at           INTEGER,
        updated_at           INTEGER,
        PRIMARY KEY(message_id, target_lang)
    );
    CREATE TABLE migration_meta (
        key                  TEXT NOT NULL PRIMARY KEY,
        value                TEXT,
        updated_at           INTEGER
    );
    CREATE TABLE database_repair_log (
        repair_id            TEXT NOT NULL PRIMARY KEY,
        user_id              TEXT NOT NULL REFERENCES user(user_id) ON DELETE CASCADE,
        database_name        TEXT NOT NULL,
        repair_type          INTEGER NOT NULL,
        result               INTEGER NOT NULL CHECK (result IN (0, 1)),
        detail               TEXT,
        started_at           INTEGER,
        finished_at          INTEGER
    );
    """
    static let messageV4 = """
    CREATE TABLE message_new (
        local_id             INTEGER PRIMARY KEY AUTOINCREMENT,
        message_id           TEXT NOT NULL UNIQUE,
        conversation_id      TEXT NOT NULL REFERENCES conversation(conversation_id) ON DELETE CASCADE,
        sender_id            TEXT NOT NULL,
        client_msg_id        TEXT UNIQUE CHECK (client_msg_id <> ''),
        server_msg_id        TEXT CHECK (server_msg_id <> ''),
        seq                  INTEGER CHECK (seq IS NULL OR (typeof(seq) = 'integer' AND seq > 0)),
        msg_type             INTEGER NOT NULL CHECK (msg_type BETWEEN 1 AND 14),
        direction            INTEGER NOT NULL CHECK (direction IN (1, 2)),
        send_status          INTEGER NOT NULL CHECK (send_status IN (0, 1, 2, 3)),
        delivery_status      INTEGER NOT NULL DEFAULT 0 CHECK (delivery_status IN (0, 1, 2)),
        read_status          INTEGER NOT NULL DEFAULT 0 CHECK (read_status IN (0, 1)),
        revoke_status        INTEGER NOT NULL DEFAULT 0 CHECK (revoke_status IN (0, 1)),
        is_deleted           INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
        quoted_message_id    TEXT,
        reply_to_message_id  TEXT,
        server_time          INTEGER,
        local_time           INTEGER NOT NULL,
        edit_version         INTEGER NOT NULL DEFAULT 0 CHECK (edit_version >= 0),
        edited_at            INTEGER,
        extra_json           TEXT,
        sort_bucket          INTEGER NOT NULL DEFAULT 1,
        sort_seq             INTEGER NOT NULL DEFAULT 0,
        CHECK (sort_bucket = CASE WHEN seq IS NULL THEN 1 ELSE 0 END),
        CHECK (sort_seq = coalesce(seq, 0)),
        UNIQUE (conversation_id, message_id)
    );
    """
    static let messageIndexes = """
    CREATE INDEX idx_message_visible_page ON message(conversation_id, sort_bucket DESC, sort_seq DESC, local_id DESC)
        WHERE is_deleted = 0;
    CREATE UNIQUE INDEX idx_message_server_msg_id ON message(conversation_id, server_msg_id)
        WHERE server_msg_id IS NOT NULL;
    CREATE UNIQUE INDEX idx_message_conversation_seq ON message(conversation_id, seq)
        WHERE seq IS NOT NULL;
    """
    static let search = """
    CREATE VIRTUAL TABLE fts_message USING fts5(
        message_id UNINDEXED,
        conversation_id UNINDEXED,
        sender_name,
        content,
        tokenize = 'unicode61'
    );
    """
    static let files = """
    CREATE TABLE media_file_index (
        media_id             TEXT NOT NULL,
        path_kind            INTEGER NOT NULL CHECK (path_kind IN (1, 2)),
        relative_path        TEXT NOT NULL,
        indexed_at           INTEGER NOT NULL,
        PRIMARY KEY (media_id, path_kind)
    );
    CREATE INDEX idx_media_file_path ON media_file_index(relative_path);
    """
}

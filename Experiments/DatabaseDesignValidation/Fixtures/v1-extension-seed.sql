-- Synthetic settings, edit history, receipts, reaction, favorite and pin.

INSERT INTO notification_setting(user_id,scope_type,conversation_id,mute_enabled) VALUES ('u',1,NULL,0),('u',3,'d',1);

INSERT INTO chat_background(id,user_id,scope_type,conversation_id,background_type) VALUES ('bg','u',3,'d',1);

INSERT INTO conversation_setting(conversation_id,user_id,is_muted,background_id) VALUES ('c','u',1,NULL),('d','u',0,'bg');

INSERT INTO device_sync_state(device_id,user_id,last_sync_seq,last_sync_cursor) VALUES ('device','u',22,'opaque-device');

INSERT INTO message_edit_history(history_id,message_id,edit_version,editor_id,edited_at) VALUES ('edit1','old-text',1,'peer',25);

INSERT INTO migration_meta(key,value) VALUES ('schema_version','1'),('last_vacuum_at','300');

INSERT INTO favorite_item(favorite_id,user_id,source_type,sort_time,created_at) VALUES ('fav','u',1,1,1);

INSERT INTO favorite_tag(tag_id,user_id,name) VALUES ('ft','u','Tag');

INSERT INTO favorite_tag_relation(favorite_id,tag_id) VALUES ('fav','ft');

INSERT INTO message_receipt(message_id,user_id,receipt_type) VALUES ('old-text','peer',1);

INSERT INTO message_reaction(message_id,user_id,reaction) VALUES ('old-text','peer','👍');

INSERT INTO message_pin(pin_id,conversation_id,message_id,operator_id,pinned_at) VALUES ('pin','c','old-text','peer',1);

-- Synthetic account, conversations, content, drafts, tasks and cursor.

INSERT INTO user(user_id) VALUES ('u');

INSERT INTO conversation(conversation_id,user_id,biz_type,target_id,sort_ts,created_at) VALUES ('c','u',1,'peer',1,1), ('d','u',2,'group',1,1);

UPDATE conversation SET draft_text='fallback', last_message_id='stale', unread_count=99, is_pinned=1 WHERE conversation_id='c';

UPDATE conversation SET draft_text='old draft' WHERE conversation_id='d';

INSERT INTO draft(conversation_id,text) VALUES ('d','real draft');

INSERT INTO contact(contact_id,user_id,wxid,type,is_blocked) VALUES ('ct','u','peer',1,1);

INSERT INTO sync_checkpoint(biz_key,cursor,seq) VALUES ('message','opaque',25);

INSERT INTO pending_job(job_id,job_type,status,ref_id) VALUES ('index1',6,0,'old-text'),('send1',1,0,'old-text'),('upload1',2,1,'remote-img'),('history1',4,2,'discarded');

INSERT INTO message_text(content_id,text,at_all) VALUES ('txt','今天下雨了',NULL);

INSERT INTO message_image(content_id,media_id,local_path,upload_status) VALUES ('img','remote-img','/old/media/image/a.jpg',2);

INSERT INTO message (message_id,local_id,conversation_id,sender_id,client_msg_id,server_msg_id,seq,msg_type,direction,
                             send_status,read_status,is_deleted,sort_seq,local_time,content_table,content_id,edit_version)
        VALUES ('old-text',99,'c','peer','','srv1',2,1,2,0,NULL,0,102,20,'message_text','txt',1),
               ('old-image',NULL,'c','peer',NULL,'srv2',3,2,2,2,0,1,101,10,'message_image','img',0),
               ('old-quote',NULL,'d','peer',NULL,NULL,0,11,2,2,0,0,200,30,'message_text','txt',0);

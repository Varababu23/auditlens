-- Undo M024. Client chats go back to 'internal'. Messages that came in or went out through WhatsApp or e-mail are removed
-- with their conversations (keep a backup if they matter).
BEGIN;
DROP TABLE communication_schema.reminder_log;
DROP TABLE communication_schema.access_log;
DROP TABLE communication_schema.channel_settings;
DELETE FROM communication_schema.message_attachments a USING communication_schema.messages m, communication_schema.conversations c
 WHERE a.message_id = m.message_id AND m.conversation_id = c.conversation_id AND c.channel IN ('whatsapp', 'email');
DELETE FROM communication_schema.messages m USING communication_schema.conversations c WHERE m.conversation_id = c.conversation_id AND c.channel IN ('whatsapp', 'email');
DELETE FROM communication_schema.conversation_participants p USING communication_schema.conversations c WHERE p.conversation_id = c.conversation_id AND c.channel IN ('whatsapp', 'email');
DELETE FROM communication_schema.conversations WHERE channel IN ('whatsapp', 'email');
ALTER TABLE communication_schema.messages DROP COLUMN direction, DROP COLUMN purpose, DROP COLUMN delivery_status, DROP COLUMN delivery_error,
  DROP COLUMN delivery_updated_at, DROP COLUMN document_request_id, DROP COLUMN external_address;
UPDATE communication_schema.messages SET source = 'internal' WHERE source = 'portal';
UPDATE communication_schema.conversations SET channel = 'internal' WHERE channel = 'portal';
DROP INDEX IF EXISTS communication_schema.uq_messages_external_ref, communication_schema.ix_messages_document_request, communication_schema.ix_messages_content_search,
           communication_schema.uq_conversations_client_channel, communication_schema.uq_conversations_unknown_sender;
ALTER TABLE communication_schema.conversation_participants DROP CONSTRAINT uq_conversation_participants;
DELETE FROM communication_schema.conversation_participants p USING communication_schema.conversations c
 WHERE p.conversation_id = c.conversation_id AND c.is_group;  -- groups cannot exist before M024
DELETE FROM communication_schema.message_attachments a USING communication_schema.messages m, communication_schema.conversations c
 WHERE a.message_id = m.message_id AND m.conversation_id = c.conversation_id AND c.is_group;
DELETE FROM communication_schema.messages m USING communication_schema.conversations c WHERE m.conversation_id = c.conversation_id AND c.is_group;
DELETE FROM communication_schema.conversations WHERE is_group;
CREATE OR REPLACE FUNCTION communication_schema.fn_participants_max_two() RETURNS trigger AS $$
BEGIN
  IF (SELECT count(*) FROM communication_schema.conversation_participants WHERE conversation_id = NEW.conversation_id) >= 2 THEN
    RAISE EXCEPTION 'conversation % already has two participants (group chats are not supported)', NEW.conversation_id;
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
ALTER TABLE communication_schema.conversations DROP COLUMN is_group, DROP COLUMN is_sensitive, DROP COLUMN status, DROP COLUMN external_address,
  DROP COLUMN assigned_to, DROP COLUMN audit_engagement_id, DROP COLUMN created_by;
COMMIT;

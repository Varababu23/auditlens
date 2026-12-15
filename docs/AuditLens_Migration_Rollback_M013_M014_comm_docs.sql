-- AuditLens — Rollback for M013/M014/M015. Run AFTER AuditLens_Migration_Rollback_M012_indexes.sql and BEFORE AuditLens_Migration_Rollback.sql.
-- Data stored in the dropped columns is lost.
BEGIN;
-- R015
DROP TABLE IF EXISTS document_schema.parquet_record_refs;
DROP TABLE IF EXISTS document_schema.parquet_files;
ALTER TABLE document_schema.document_versions DROP COLUMN IF EXISTS storage_uri;
ALTER TABLE document_schema.documents DROP COLUMN IF EXISTS storage_uri;
COMMIT;
BEGIN;
-- R014
DROP INDEX IF EXISTS document_schema.uq_documents_bucket_key;
ALTER TABLE document_schema.document_versions DROP CONSTRAINT IF EXISTS ck_docversions_bucket_when_provider, DROP CONSTRAINT IF EXISTS ck_docversions_storage_provider;
ALTER TABLE document_schema.document_versions DROP COLUMN IF EXISTS checksum_sha256, DROP COLUMN IF EXISTS storage_version_id, DROP COLUMN IF EXISTS storage_bucket, DROP COLUMN IF EXISTS storage_region, DROP COLUMN IF EXISTS storage_provider;
ALTER TABLE document_schema.documents DROP CONSTRAINT IF EXISTS ck_documents_bucket_when_provider, DROP CONSTRAINT IF EXISTS ck_documents_storage_provider;
ALTER TABLE document_schema.documents DROP COLUMN IF EXISTS checksum_sha256, DROP COLUMN IF EXISTS storage_version_id, DROP COLUMN IF EXISTS storage_bucket, DROP COLUMN IF EXISTS storage_region, DROP COLUMN IF EXISTS storage_provider;
COMMIT;
BEGIN;
-- R013
DROP INDEX IF EXISTS communication_schema.uq_attachment_message_document;
ALTER TABLE communication_schema.message_attachments DROP CONSTRAINT IF EXISTS ck_attachment_has_target;
ALTER TABLE communication_schema.message_attachments DROP CONSTRAINT IF EXISTS fk_attachments_doc_tenant, DROP CONSTRAINT IF EXISTS fk_attachments_msg_tenant;
ALTER TABLE communication_schema.messages DROP CONSTRAINT IF EXISTS fk_messages_conv_tenant;
ALTER TABLE communication_schema.conversation_participants DROP CONSTRAINT IF EXISTS fk_participants_user_tenant, DROP CONSTRAINT IF EXISTS fk_participants_conv_tenant;
ALTER TABLE core_schema.users DROP CONSTRAINT IF EXISTS uq_users_id_tenant;
ALTER TABLE document_schema.documents DROP CONSTRAINT IF EXISTS uq_documents_id_tenant;
ALTER TABLE communication_schema.messages DROP CONSTRAINT IF EXISTS uq_messages_id_tenant;
ALTER TABLE communication_schema.conversations DROP CONSTRAINT IF EXISTS uq_conversations_id_tenant;
ALTER TABLE communication_schema.message_attachments DROP COLUMN IF EXISTS tenant_id;
ALTER TABLE communication_schema.messages DROP COLUMN IF EXISTS tenant_id, DROP COLUMN IF EXISTS external_ref, DROP COLUMN IF EXISTS subject;
ALTER TABLE communication_schema.conversation_participants DROP COLUMN IF EXISTS tenant_id;
DROP TRIGGER IF EXISTS trg_participants_max_two ON communication_schema.conversation_participants;
DROP FUNCTION IF EXISTS communication_schema.fn_participants_max_two();
ALTER TABLE communication_schema.messages DROP CONSTRAINT IF EXISTS ck_messages_read_at_needs_read;
ALTER TABLE communication_schema.messages DROP COLUMN IF EXISTS read_at;
COMMIT;

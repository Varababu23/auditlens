-- =====================================================================
-- AuditLens — M013 (communication) and M014 (document storage)  — Part 2
-- Approved by user: D13 yes; D15 soft delete + checksum; unread per message (1-to-1 chats only, no groups, no pinning); participants are logged-in users.
-- GST / TDS / Audit items are deliberately excluded (deferred by user).
-- Requires M001–M011 first. Run each BEGIN..COMMIT as shown. Index file M012 must run after this file.
-- =====================================================================
CREATE OR REPLACE FUNCTION pg_temp.assert_none(q text, msg text) RETURNS void AS $$
DECLARE n bigint;
BEGIN
  EXECUTE 'SELECT count(*) FROM (' || q || ') s' INTO n;
  IF n > 0 THEN RAISE EXCEPTION 'PRE-CHECK FAILED: % (% offending rows/groups)', msg, n; END IF;
END $$ LANGUAGE plpgsql;

-- ---------------------------------------------------------------------
-- M013 Communication
-- ---------------------------------------------------------------------
BEGIN;
-- E-01 message attributes seen in the UI (email subject, external message id). sender_name dropped: all participants are logged-in users (D18).
ALTER TABLE communication_schema.messages
  ADD COLUMN IF NOT EXISTS subject      VARCHAR(500) NULL,
  ADD COLUMN IF NOT EXISTS external_ref VARCHAR(255) NULL;
-- Chats are strictly 1-to-1 (user decision: no group communication). No is_group column.
-- Unread indicator: a message is unread for its recipient while is_read = FALSE (sender is never the reader).
-- read_at records when the recipient opened it. UI badge = count(messages in the chat where sender_id <> me AND is_read = FALSE).
ALTER TABLE communication_schema.messages ADD COLUMN IF NOT EXISTS read_at TIMESTAMPTZ NULL;
ALTER TABLE communication_schema.messages ADD CONSTRAINT ck_messages_read_at_needs_read CHECK (read_at IS NULL OR is_read);

-- E-02 tenant columns, backfilled from the parent conversation
ALTER TABLE communication_schema.conversation_participants ADD COLUMN IF NOT EXISTS tenant_id UUID NULL;
ALTER TABLE communication_schema.messages                  ADD COLUMN IF NOT EXISTS tenant_id UUID NULL;
ALTER TABLE communication_schema.message_attachments       ADD COLUMN IF NOT EXISTS tenant_id UUID NULL;
UPDATE communication_schema.conversation_participants p SET tenant_id = c.tenant_id FROM communication_schema.conversations c WHERE c.conversation_id = p.conversation_id AND p.tenant_id IS NULL;
UPDATE communication_schema.messages m SET tenant_id = c.tenant_id FROM communication_schema.conversations c WHERE c.conversation_id = m.conversation_id AND m.tenant_id IS NULL;
UPDATE communication_schema.message_attachments a SET tenant_id = m.tenant_id FROM communication_schema.messages m WHERE m.message_id = a.message_id AND a.tenant_id IS NULL;
ALTER TABLE communication_schema.conversation_participants ALTER COLUMN tenant_id SET NOT NULL;
ALTER TABLE communication_schema.messages                  ALTER COLUMN tenant_id SET NOT NULL;
ALTER TABLE communication_schema.message_attachments       ALTER COLUMN tenant_id SET NOT NULL;

-- targets for composite FKs
ALTER TABLE communication_schema.conversations ADD CONSTRAINT uq_conversations_id_tenant UNIQUE (conversation_id, tenant_id);
ALTER TABLE communication_schema.messages      ADD CONSTRAINT uq_messages_id_tenant      UNIQUE (message_id, tenant_id);
ALTER TABLE document_schema.documents          ADD CONSTRAINT uq_documents_id_tenant     UNIQUE (document_id, tenant_id);
ALTER TABLE core_schema.users                  ADD CONSTRAINT uq_users_id_tenant         UNIQUE (user_id, tenant_id);

ALTER TABLE communication_schema.conversation_participants ADD CONSTRAINT fk_participants_conv_tenant FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations (conversation_id, tenant_id) NOT VALID;
ALTER TABLE communication_schema.conversation_participants ADD CONSTRAINT fk_participants_user_tenant FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users (user_id, tenant_id) NOT VALID;
ALTER TABLE communication_schema.messages ADD CONSTRAINT fk_messages_conv_tenant FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations (conversation_id, tenant_id) NOT VALID;
ALTER TABLE communication_schema.message_attachments ADD CONSTRAINT fk_attachments_msg_tenant FOREIGN KEY (message_id, tenant_id) REFERENCES communication_schema.messages (message_id, tenant_id) NOT VALID;
ALTER TABLE communication_schema.message_attachments ADD CONSTRAINT fk_attachments_doc_tenant FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id) NOT VALID;
ALTER TABLE communication_schema.conversation_participants VALIDATE CONSTRAINT fk_participants_conv_tenant;
ALTER TABLE communication_schema.conversation_participants VALIDATE CONSTRAINT fk_participants_user_tenant;
ALTER TABLE communication_schema.messages VALIDATE CONSTRAINT fk_messages_conv_tenant;
ALTER TABLE communication_schema.message_attachments VALIDATE CONSTRAINT fk_attachments_msg_tenant;
ALTER TABLE communication_schema.message_attachments VALIDATE CONSTRAINT fk_attachments_doc_tenant;

-- 1-to-1 guard: a conversation can have at most two participants
CREATE OR REPLACE FUNCTION communication_schema.fn_participants_max_two() RETURNS trigger AS $$
BEGIN
  IF (SELECT count(*) FROM communication_schema.conversation_participants WHERE conversation_id = NEW.conversation_id) >= 2 THEN
    RAISE EXCEPTION 'conversation % already has two participants (group chats are not supported)', NEW.conversation_id;
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_participants_max_two BEFORE INSERT ON communication_schema.conversation_participants
  FOR EACH ROW EXECUTE FUNCTION communication_schema.fn_participants_max_two();

-- E-04 attachment integrity
SELECT pg_temp.assert_none('SELECT 1 FROM communication_schema.message_attachments WHERE document_id IS NULL AND file_name IS NULL', 'attachments with neither document nor file name');
ALTER TABLE communication_schema.message_attachments ADD CONSTRAINT ck_attachment_has_target CHECK (document_id IS NOT NULL OR file_name IS NOT NULL);
SELECT pg_temp.assert_none('SELECT 1 FROM communication_schema.message_attachments WHERE document_id IS NOT NULL GROUP BY message_id, document_id HAVING count(*) > 1', 'same document attached twice to one message');
CREATE UNIQUE INDEX uq_attachment_message_document ON communication_schema.message_attachments (message_id, document_id) WHERE document_id IS NOT NULL;
COMMIT;

-- ---------------------------------------------------------------------
-- M014 Document storage metadata (S3 references; no credentials, no presigned URLs).
-- Object key = existing documents.file_path (D12: to be confirmed later by the user). Nullable, no backfill.
-- Soft delete (D15) already exists: is_deleted / deleted_at.
-- ---------------------------------------------------------------------
BEGIN;
ALTER TABLE document_schema.documents
  ADD COLUMN IF NOT EXISTS storage_provider   VARCHAR(10)  NULL,
  ADD COLUMN IF NOT EXISTS storage_region     VARCHAR(30)  NULL,
  ADD COLUMN IF NOT EXISTS storage_bucket     VARCHAR(63)  NULL,
  ADD COLUMN IF NOT EXISTS storage_version_id VARCHAR(255) NULL,
  ADD COLUMN IF NOT EXISTS checksum_sha256    CHAR(64)     NULL;
ALTER TABLE document_schema.documents
  ADD CONSTRAINT ck_documents_storage_provider CHECK (storage_provider IS NULL OR storage_provider IN ('s3')),
  ADD CONSTRAINT ck_documents_bucket_when_provider CHECK ((storage_provider IS NULL) = (storage_bucket IS NULL));
CREATE UNIQUE INDEX uq_documents_bucket_key ON document_schema.documents (storage_bucket, file_path) WHERE storage_bucket IS NOT NULL AND is_deleted = FALSE;

ALTER TABLE document_schema.document_versions
  ADD COLUMN IF NOT EXISTS storage_provider   VARCHAR(10)  NULL,
  ADD COLUMN IF NOT EXISTS storage_region     VARCHAR(30)  NULL,
  ADD COLUMN IF NOT EXISTS storage_bucket     VARCHAR(63)  NULL,
  ADD COLUMN IF NOT EXISTS storage_version_id VARCHAR(255) NULL,
  ADD COLUMN IF NOT EXISTS checksum_sha256    CHAR(64)     NULL;
ALTER TABLE document_schema.document_versions
  ADD CONSTRAINT ck_docversions_storage_provider CHECK (storage_provider IS NULL OR storage_provider IN ('s3')),
  ADD CONSTRAINT ck_docversions_bucket_when_provider CHECK ((storage_provider IS NULL) = (storage_bucket IS NULL));
COMMIT;

-- ---------------------------------------------------------------------
-- M015 Parquet file registry + record references + stable S3 URI columns
-- Parquet files live in S3; PostgreSQL stores only stable bucket/key references (never presigned URLs, never credentials).
-- ---------------------------------------------------------------------
BEGIN;
-- stable S3 URI (s3://bucket/key) derived from the stored columns; not a presigned URL
ALTER TABLE document_schema.documents
  ADD COLUMN IF NOT EXISTS storage_uri TEXT GENERATED ALWAYS AS (CASE WHEN storage_bucket IS NOT NULL THEN 's3://' || storage_bucket || '/' || file_path END) STORED;
ALTER TABLE document_schema.document_versions
  ADD COLUMN IF NOT EXISTS storage_uri TEXT GENERATED ALWAYS AS (CASE WHEN storage_bucket IS NOT NULL THEN 's3://' || storage_bucket || '/' || file_path END) STORED;

CREATE TABLE document_schema.parquet_files (
    parquet_file_id    UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id          UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    dataset_type       VARCHAR(30) NOT NULL CHECK (dataset_type IN ('communication','document_metadata','other')),
    conversation_id    UUID NULL,
    storage_provider   VARCHAR(10) NOT NULL DEFAULT 's3' CHECK (storage_provider IN ('s3')),
    storage_region     VARCHAR(30) NULL,
    storage_bucket     VARCHAR(63) NOT NULL,
    storage_key        TEXT NOT NULL,
    storage_version_id VARCHAR(255) NULL,
    storage_uri        TEXT GENERATED ALWAYS AS ('s3://' || storage_bucket || '/' || storage_key) STORED,
    file_name          VARCHAR(255) NOT NULL,
    file_size_bytes    BIGINT NULL,
    checksum_sha256    CHAR(64) NULL,
    schema_version     VARCHAR(20) NULL,
    record_count       INTEGER NULL,
    period_from        TIMESTAMPTZ NULL,
    period_to          TIMESTAMPTZ NULL,
    partition_info     JSONB NULL,
    storage_status     VARCHAR(15) NOT NULL DEFAULT 'available' CHECK (storage_status IN ('pending','available','failed','archived')),
    row_version        INTEGER NOT NULL DEFAULT 1,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by         UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted         BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at         TIMESTAMPTZ NULL,
    CONSTRAINT uq_parquet_files_id_tenant UNIQUE (parquet_file_id, tenant_id),
    CONSTRAINT fk_parquet_files_conv_tenant FOREIGN KEY (conversation_id, tenant_id)
        REFERENCES communication_schema.conversations (conversation_id, tenant_id),
    CONSTRAINT ck_parquet_period CHECK (period_from IS NULL OR period_to IS NULL OR period_from <= period_to)
);
CREATE UNIQUE INDEX uq_parquet_files_bucket_key ON document_schema.parquet_files (storage_bucket, storage_key) WHERE is_deleted = FALSE;

-- which Parquet file (and row) holds the details of a message and/or a document
CREATE TABLE document_schema.parquet_record_refs (
    ref_id          UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id       UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    parquet_file_id UUID NOT NULL,
    message_id      UUID NULL,
    document_id     UUID NULL,
    row_number      INTEGER NULL,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_parquet_ref_target CHECK (message_id IS NOT NULL OR document_id IS NOT NULL),
    CONSTRAINT fk_parquet_ref_file_tenant FOREIGN KEY (parquet_file_id, tenant_id) REFERENCES document_schema.parquet_files (parquet_file_id, tenant_id),
    CONSTRAINT fk_parquet_ref_msg_tenant  FOREIGN KEY (message_id, tenant_id)  REFERENCES communication_schema.messages (message_id, tenant_id),
    CONSTRAINT fk_parquet_ref_doc_tenant  FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id)
);
CREATE UNIQUE INDEX uq_parquet_ref ON document_schema.parquet_record_refs
    (parquet_file_id, COALESCE(message_id, '00000000-0000-0000-0000-000000000000'::uuid), COALESCE(document_id, '00000000-0000-0000-0000-000000000000'::uuid));
COMMIT;
-- end M013/M014/M015

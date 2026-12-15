-- =====================================================================
-- AuditLens — M012 performance indexes (D-03)
-- STATUS: PREPARED, NOT EXECUTED, NOT SYNTAX-VALIDATED.
-- MUST run OUTSIDE a transaction (CREATE INDEX CONCURRENTLY). Do NOT wrap in BEGIN/COMMIT.
-- psql: psql -v ON_ERROR_STOP=1 -f this_file.sql   (autocommit mode; default)
-- A failed CONCURRENTLY build leaves an INVALID index: check with
--   SELECT indexrelid::regclass FROM pg_index WHERE NOT indisvalid;  then DROP INDEX and retry.
-- Each index is tied to an observed frontend query pattern (see Plan D-03).
-- Requires M001–M011 (task_assignees, calendar_*, reconciliation_* and the *_filing_id tables must exist).
-- =====================================================================

-- Work Center / Dashboard
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tasks_tenant_status_due ON workflow_schema.tasks (tenant_id, status, due_date) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tasks_assigned_status   ON workflow_schema.tasks (assigned_to, status)        WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tasks_organization      ON workflow_schema.tasks (organization_id)            WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_task_assignees_user     ON workflow_schema.task_assignees (user_id)           WHERE removed_at IS NULL;

-- Alerts poll (every 60 s) and client activity timeline
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_notifications_user_read ON workflow_schema.notifications (user_id, is_read, created_at DESC) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_activity_entity         ON security_schema.activity_logs (entity_type, entity_id, created_at DESC);

-- Clients / Users
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_organizations_tenant_active ON core_schema.organizations (tenant_id, is_active) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_users_tenant_role           ON core_schema.users (tenant_id, role_id)           WHERE is_deleted = FALSE;

-- GST

-- TDS

-- Reconciliation

-- Audit

-- Notices
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_notices_status_due      ON notice_schema.notices (tenant_id, status, response_due_date) WHERE is_deleted = FALSE;

-- Communication / Documents
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_conv_participants_user  ON communication_schema.conversation_participants (user_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_conversations_org       ON communication_schema.conversations (tenant_id, organization_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_messages_conv_sent      ON communication_schema.messages (conversation_id, sent_at);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_documents_filters       ON document_schema.documents (tenant_id, organization_id, document_category, financial_year) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_doc_request_items_req   ON document_schema.document_request_items (request_id);

-- Calendar / Subscriptions / Sessions
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_calendar_owner_date     ON workflow_schema.calendar_events (owner_user_id, event_date) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_calendar_shares_user    ON workflow_schema.calendar_event_shares (user_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_subscriptions_status    ON billing_schema.subscriptions (tenant_id, subscription_status) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_user_sessions_user      ON core_schema.user_sessions (user_id) WHERE is_active;
-- Unread badge (1-to-1 chats) and Parquet lookups (added with M013/M015)
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_messages_unread        ON communication_schema.messages (conversation_id, sender_id) WHERE is_read = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_parquet_refs_message   ON document_schema.parquet_record_refs (message_id)  WHERE message_id IS NOT NULL;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_parquet_refs_document  ON document_schema.parquet_record_refs (document_id) WHERE document_id IS NOT NULL;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_parquet_refs_file      ON document_schema.parquet_record_refs (parquet_file_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_parquet_files_conv     ON document_schema.parquet_files (tenant_id, conversation_id, dataset_type) WHERE is_deleted = FALSE;
-- end M012

-- Communication attachments (added with M013)
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_attachments_message  ON communication_schema.message_attachments (message_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_attachments_document ON communication_schema.message_attachments (document_id) WHERE document_id IS NOT NULL;
-- Unread badge (1-to-1 chats) and Parquet lookups (added with M013/M015)
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_messages_unread        ON communication_schema.messages (conversation_id, sender_id) WHERE is_read = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_parquet_refs_message   ON document_schema.parquet_record_refs (message_id)  WHERE message_id IS NOT NULL;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_parquet_refs_document  ON document_schema.parquet_record_refs (document_id) WHERE document_id IS NOT NULL;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_parquet_refs_file      ON document_schema.parquet_record_refs (parquet_file_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_parquet_files_conv     ON document_schema.parquet_files (tenant_id, conversation_id, dataset_type) WHERE is_deleted = FALSE;
-- end M012

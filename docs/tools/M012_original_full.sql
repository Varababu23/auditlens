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
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_filings_reg_period   ON compliance_schema.gst_filings (gst_registration_id, financial_year, tax_period) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_filings_status_due  ON compliance_schema.gst_filings (tenant_id, filing_status, due_date)               WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_registrations_org   ON compliance_schema.gst_registrations (organization_id) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_b2b_filing          ON compliance_schema.gst_return_b2b_invoices (filing_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_b2cs_filing         ON compliance_schema.gst_return_b2cs_items (filing_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_hsn_filing          ON compliance_schema.gst_return_hsn_summary (filing_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_b2cl_filing         ON compliance_schema.gst_return_b2cl_invoices (filing_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_cdn_filing          ON compliance_schema.gst_return_credit_debit_notes (filing_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_exempt_filing       ON compliance_schema.gst_return_exempt_supplies (filing_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_docs_filing         ON compliance_schema.gst_return_documents_issued (filing_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_3b_filing           ON compliance_schema.gst_return_3b_entries (filing_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_annual_filing       ON compliance_schema.gst_return_annual_entries (filing_id);

-- TDS
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tds_returns_lookup      ON compliance_schema.tds_returns (organization_id, financial_year, quarter, form_type);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tds_challans_return     ON compliance_schema.tds_challans (tds_return_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tds_deductees_return    ON compliance_schema.tds_deductee_details (tds_return_id);

-- Reconciliation
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_recon_items_run     ON compliance_schema.gst_reconciliation_items (run_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tds_recon_items_run     ON compliance_schema.tds_reconciliation_items (run_id);

-- Audit
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_eng_selector      ON audit_schema.audit_engagements (tenant_id, organization_id, financial_year, audit_type) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_obs_eng_status    ON audit_schema.audit_observations (audit_engagement_id, status) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_wp_eng            ON audit_schema.audit_working_papers (audit_engagement_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_evidence_eng      ON audit_schema.audit_evidence (audit_engagement_id) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_risk_eng          ON audit_schema.audit_risk_assessments (audit_engagement_id);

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
-- end M012

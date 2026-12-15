-- =====================================================================
-- AuditLens — Rollback for M001–M011 (run in THIS order = reverse of forward). Rollback of M012 is a separate file.
-- STATUS: PREPARED, NOT EXECUTED, NOT SYNTAX-VALIDATED.
-- Run in one psql session with:  psql -v ON_ERROR_STOP=1 -f this_file.sql
-- DATA-LOSS WARNING: dropping columns/tables below deletes whatever the application stored in them after the forward migration.
-- Not fully reversible: (a) backfilled values (flags, hashes, plan_id, tds_configuration_id, task_assignees) are simply dropped with their
-- columns/tables; (b) constraint-tightening steps FAIL if rows now violate the old rule (pre-checks raise a clear error instead of
-- silently deleting data).
-- =====================================================================
CREATE OR REPLACE FUNCTION pg_temp.assert_none(q text, msg text) RETURNS void AS $$
DECLARE n bigint;
BEGIN
  EXECUTE 'SELECT count(*) FROM (' || q || ') s' INTO n;
  IF n > 0 THEN RAISE EXCEPTION 'ROLLBACK BLOCKED: % (% offending rows)', msg, n; END IF;
END $$ LANGUAGE plpgsql;
CREATE OR REPLACE FUNCTION pg_temp.drop_checks(tbl regclass, pattern text) RETURNS integer AS $$
DECLARE r record; k integer := 0;
BEGIN
  FOR r IN SELECT conname FROM pg_constraint WHERE conrelid = tbl AND contype = 'c' AND pg_get_constraintdef(oid) ~ pattern
  LOOP EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', tbl, r.conname); k := k + 1; END LOOP;
  RETURN k;
END $$ LANGUAGE plpgsql;

-- ---- R011 (undo M011) ----
BEGIN;
DROP INDEX IF EXISTS core_schema.uq_organizations_tenant_pan, core_schema.uq_organizations_tenant_cin, core_schema.uq_organizations_tenant_llpin,
  core_schema.uq_branches_tenant_code, core_schema.uq_branches_tenant_gstin,
  compliance_schema.uq_gst_registrations_tenant_gstin, compliance_schema.uq_tds_configurations_tenant_tan, compliance_schema.uq_vendors_tenant_code,
  core_schema.uq_engagements_tenant_code, workflow_schema.uq_tasks_tenant_code, document_schema.uq_documents_tenant_code,
  audit_schema.uq_audit_engagements_tenant_code, audit_schema.uq_custom_audit_clauses_tenant_code, audit_schema.uq_audit_observations_tenant_no,
  core_schema.uq_users_tenant_employee_code,
  workflow_schema.uq_notification_prefs, system_schema.uq_system_settings, communication_schema.uq_conv_participants,
  document_schema.uq_doc_versions, audit_schema.uq_audit_stages, audit_schema.uq_audit_clauses_no;
COMMIT;

-- ---- R010 (undo M010) ----
BEGIN;
ALTER TABLE audit_schema.audit_templates DROP CONSTRAINT IF EXISTS fk_audit_templates_updated_by;
ALTER TABLE audit_schema.audit_templates DROP CONSTRAINT IF EXISTS fk_audit_templates_created_by;
ALTER TABLE core_schema.onboarding_status DROP CONSTRAINT IF EXISTS fk_onboarding_status_owner;
ALTER TABLE billing_schema.subscriptions DROP COLUMN IF EXISTS plan_id;
DROP INDEX IF EXISTS core_schema.uq_user_sessions_refresh_hash;
ALTER TABLE core_schema.user_sessions DROP COLUMN IF EXISTS refresh_token_hash;
COMMIT;

-- ---- R009 (undo M009) ----
BEGIN;
ALTER TABLE compliance_schema.reconciliation_runs DROP CONSTRAINT IF EXISTS fk_recon_runs_org_tenant;
ALTER TABLE core_schema.organization_registrations DROP CONSTRAINT IF EXISTS fk_org_registrations_org_tenant;
ALTER TABLE core_schema.user_organizations DROP CONSTRAINT IF EXISTS fk_user_organizations_org_tenant;
ALTER TABLE audit_schema.audit_engagements DROP CONSTRAINT IF EXISTS fk_audit_engagements_org_tenant;
ALTER TABLE notice_schema.notices DROP CONSTRAINT IF EXISTS fk_notices_org_tenant;
ALTER TABLE document_schema.documents DROP CONSTRAINT IF EXISTS fk_documents_org_tenant;
ALTER TABLE workflow_schema.tasks DROP CONSTRAINT IF EXISTS fk_tasks_org_tenant;
ALTER TABLE compliance_schema.vendors DROP CONSTRAINT IF EXISTS fk_vendors_org_tenant;
ALTER TABLE compliance_schema.tds_returns DROP CONSTRAINT IF EXISTS fk_tds_returns_org_tenant;
ALTER TABLE compliance_schema.tds_configurations DROP CONSTRAINT IF EXISTS fk_tds_configurations_org_tenant;
ALTER TABLE compliance_schema.gst_registrations DROP CONSTRAINT IF EXISTS fk_gst_registrations_org_tenant;
ALTER TABLE core_schema.engagements DROP CONSTRAINT IF EXISTS fk_engagements_org_tenant;
ALTER TABLE core_schema.branches DROP CONSTRAINT IF EXISTS fk_branches_org_tenant;
ALTER TABLE core_schema.organizations DROP CONSTRAINT IF EXISTS uq_organizations_org_tenant;
ALTER TABLE core_schema.engagements DROP COLUMN IF EXISTS tenant_id;
ALTER TABLE core_schema.branches DROP COLUMN IF EXISTS tenant_id;
COMMIT;

-- ---- R008 (undo M008: restore ORIGINAL constraints; blocked if data now violates them) ----
BEGIN;
SELECT pg_temp.assert_none('SELECT 1 FROM communication_schema.messages WHERE source = ''portal''', 'messages with source=portal');
SELECT pg_temp.drop_checks('communication_schema.messages'::regclass, 'whatsapp');
ALTER TABLE communication_schema.messages ADD CONSTRAINT messages_source_check CHECK (source IN ('internal','whatsapp','email'));
SELECT pg_temp.assert_none('SELECT 1 FROM communication_schema.conversations WHERE channel = ''portal''', 'conversations with channel=portal');
SELECT pg_temp.drop_checks('communication_schema.conversations'::regclass, 'whatsapp');
ALTER TABLE communication_schema.conversations ADD CONSTRAINT conversations_channel_check CHECK (channel IN ('internal','whatsapp','email','sms'));

SELECT pg_temp.assert_none('SELECT 1 FROM audit_schema.audit_questionnaires WHERE question_type IN (''yes_no_na'',''tabular'')', 'questionnaires using yes_no_na/tabular');
SELECT pg_temp.drop_checks('audit_schema.audit_questionnaires'::regclass, 'yes_no');
ALTER TABLE audit_schema.audit_questionnaires ADD CONSTRAINT audit_questionnaires_question_type_check CHECK (question_type IN ('yes_no','text','multiple'));
SELECT pg_temp.assert_none('SELECT 1 FROM audit_schema.audit_observations WHERE clause_id IS NULL', 'observations without clause');
ALTER TABLE audit_schema.audit_observations ALTER COLUMN clause_id SET NOT NULL;

SELECT pg_temp.assert_none('SELECT 1 FROM compliance_schema.tds_returns WHERE status = ''in_review''', 'tds_returns in in_review');
SELECT pg_temp.drop_checks('compliance_schema.tds_returns'::regclass, 'draft');
ALTER TABLE compliance_schema.tds_returns ADD CONSTRAINT tds_returns_status_check CHECK (status IN ('draft','submitted','filed'));

SELECT pg_temp.assert_none('SELECT 1 FROM workflow_schema.tasks WHERE organization_id IS NULL', 'tasks without organization (internal tasks)');
ALTER TABLE workflow_schema.tasks ALTER COLUMN organization_id SET NOT NULL;

DROP INDEX IF EXISTS core_schema.uq_user_permissions_user_screen;
ALTER TABLE core_schema.user_permissions DROP COLUMN IF EXISTS can_create;

SELECT pg_temp.assert_none('SELECT 1 FROM core_schema.users WHERE mobile IS NULL', 'users without mobile');
ALTER TABLE core_schema.users ALTER COLUMN mobile SET NOT NULL;
COMMIT;

-- ---- R006 (undo M006) ----
BEGIN;
DROP TABLE IF EXISTS compliance_schema.tds_section_master;
DROP TABLE IF EXISTS compliance_schema.tds_reconciliation_items;
DROP TABLE IF EXISTS compliance_schema.gst_reconciliation_items;
DROP TABLE IF EXISTS compliance_schema.reconciliation_runs;
COMMIT;

-- ---- R005 (undo M005) ----
BEGIN;
DROP TABLE IF EXISTS compliance_schema.gst_return_annual_entries;
DROP TABLE IF EXISTS compliance_schema.gst_return_3b_entries;
DROP TABLE IF EXISTS compliance_schema.gst_return_documents_issued;
DROP TABLE IF EXISTS compliance_schema.gst_return_exempt_supplies;
DROP TABLE IF EXISTS compliance_schema.gst_return_credit_debit_notes;
DROP TABLE IF EXISTS compliance_schema.gst_return_b2cl_invoices;
COMMIT;

-- ---- R004 (undo M004) ----
BEGIN;
DROP TABLE IF EXISTS workflow_schema.task_assignees;   -- tasks.assigned_to is untouched, so the lead assignee is preserved
COMMIT;

-- ---- R003 (undo M003) ----
BEGIN;
DROP TABLE IF EXISTS workflow_schema.personal_items;
DROP TABLE IF EXISTS workflow_schema.checklist_assignees;
DROP TABLE IF EXISTS workflow_schema.checklist_items;
DROP TABLE IF EXISTS workflow_schema.checklist_sub_heads;
DROP TABLE IF EXISTS workflow_schema.checklists;
DROP TABLE IF EXISTS workflow_schema.calendar_event_shares;
DROP TABLE IF EXISTS workflow_schema.calendar_events;
DROP TABLE IF EXISTS workflow_schema.approval_requests;
COMMIT;

-- ---- R002 (undo M002) ----
BEGIN;
DROP TABLE IF EXISTS core_schema.organization_registrations;
DROP TABLE IF EXISTS core_schema.user_organizations;
COMMIT;

-- ---- R001 (undo M001) ----
BEGIN;
ALTER TABLE notice_schema.notices DROP COLUMN IF EXISTS notice_sub_type, DROP COLUMN IF EXISTS subject;
ALTER TABLE audit_schema.audit_observations DROP COLUMN IF EXISTS audit_area;
ALTER TABLE audit_schema.audit_risk_assessments DROP CONSTRAINT IF EXISTS ck_audit_risk_likelihood, DROP CONSTRAINT IF EXISTS ck_audit_risk_impact;
ALTER TABLE audit_schema.audit_risk_assessments DROP COLUMN IF EXISTS risk_score, DROP COLUMN IF EXISTS impact, DROP COLUMN IF EXISTS likelihood;
ALTER TABLE audit_schema.audit_engagements DROP COLUMN IF EXISTS materiality_trivial, DROP COLUMN IF EXISTS materiality_performance, DROP COLUMN IF EXISTS materiality_overall;
ALTER TABLE compliance_schema.tds_returns DROP COLUMN IF EXISTS tds_configuration_id;
ALTER TABLE compliance_schema.tds_challans DROP COLUMN IF EXISTS minor_head;
ALTER TABLE compliance_schema.gst_filings DROP CONSTRAINT IF EXISTS ck_gst_filings_preparation_mode;
ALTER TABLE compliance_schema.gst_filings DROP COLUMN IF EXISTS preparation_mode;
ALTER TABLE compliance_schema.gst_return_hsn_summary DROP COLUMN IF EXISTS rate, DROP COLUMN IF EXISTS total_value;
ALTER TABLE compliance_schema.gst_return_b2cs_items DROP COLUMN IF EXISTS cess, DROP COLUMN IF EXISTS supply_type;
ALTER TABLE compliance_schema.gst_return_b2b_invoices DROP COLUMN IF EXISTS rate, DROP COLUMN IF EXISTS place_of_supply, DROP COLUMN IF EXISTS invoice_value, DROP COLUMN IF EXISTS receiver_name;
ALTER TABLE document_schema.document_request_items DROP COLUMN IF EXISTS description;
ALTER TABLE core_schema.branches DROP COLUMN IF EXISTS pan_number;
ALTER TABLE core_schema.organizations DROP COLUMN IF EXISTS assigned_article_id, DROP COLUMN IF EXISTS audit_enabled, DROP COLUMN IF EXISTS tds_enabled,
  DROP COLUMN IF EXISTS gst_enabled, DROP COLUMN IF EXISTS paid_up_capital, DROP COLUMN IF EXISTS authorized_capital, DROP COLUMN IF EXISTS pan_holder_name;
ALTER TABLE core_schema.organization_contacts DROP COLUMN IF EXISTS designation;
ALTER TABLE workflow_schema.notifications DROP CONSTRAINT IF EXISTS ck_notifications_severity;
ALTER TABLE workflow_schema.notifications DROP COLUMN IF EXISTS severity;
ALTER TABLE core_schema.users DROP COLUMN IF EXISTS emergency_contact_mobile, DROP COLUMN IF EXISTS emergency_contact_name;
COMMIT;

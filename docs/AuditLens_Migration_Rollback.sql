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
  core_schema.uq_engagements_tenant_code, workflow_schema.uq_tasks_tenant_code, document_schema.uq_documents_tenant_code,
  core_schema.uq_users_tenant_employee_code,
  workflow_schema.uq_notification_prefs, system_schema.uq_system_settings, communication_schema.uq_conv_participants,
  document_schema.uq_doc_versions;
COMMIT;

-- ---- R010 (undo M010) ----
BEGIN;
ALTER TABLE core_schema.onboarding_status DROP CONSTRAINT IF EXISTS fk_onboarding_status_owner;
ALTER TABLE billing_schema.subscriptions DROP COLUMN IF EXISTS plan_id;
DROP INDEX IF EXISTS core_schema.uq_user_sessions_refresh_hash;
ALTER TABLE core_schema.user_sessions DROP COLUMN IF EXISTS refresh_token_hash;
COMMIT;

-- ---- R009 (undo M009) ----
BEGIN;
ALTER TABLE core_schema.organization_registrations DROP CONSTRAINT IF EXISTS fk_org_registrations_org_tenant;
ALTER TABLE core_schema.user_organizations DROP CONSTRAINT IF EXISTS fk_user_organizations_org_tenant;
ALTER TABLE notice_schema.notices DROP CONSTRAINT IF EXISTS fk_notices_org_tenant;
ALTER TABLE document_schema.documents DROP CONSTRAINT IF EXISTS fk_documents_org_tenant;
ALTER TABLE workflow_schema.tasks DROP CONSTRAINT IF EXISTS fk_tasks_org_tenant;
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



SELECT pg_temp.assert_none('SELECT 1 FROM workflow_schema.tasks WHERE organization_id IS NULL', 'tasks without organization (internal tasks)');
ALTER TABLE workflow_schema.tasks ALTER COLUMN organization_id SET NOT NULL;

DROP INDEX IF EXISTS core_schema.uq_user_permissions_user_screen;
ALTER TABLE core_schema.user_permissions DROP COLUMN IF EXISTS can_create;

SELECT pg_temp.assert_none('SELECT 1 FROM core_schema.users WHERE mobile IS NULL', 'users without mobile');
ALTER TABLE core_schema.users ALTER COLUMN mobile SET NOT NULL;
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
ALTER TABLE document_schema.document_request_items DROP COLUMN IF EXISTS description;
ALTER TABLE core_schema.branches DROP COLUMN IF EXISTS pan_number;
ALTER TABLE core_schema.organizations DROP COLUMN IF EXISTS assigned_article_id, DROP COLUMN IF EXISTS audit_enabled, DROP COLUMN IF EXISTS tds_enabled,
  DROP COLUMN IF EXISTS gst_enabled, DROP COLUMN IF EXISTS paid_up_capital, DROP COLUMN IF EXISTS authorized_capital, DROP COLUMN IF EXISTS pan_holder_name;
ALTER TABLE core_schema.organization_contacts DROP COLUMN IF EXISTS designation;
ALTER TABLE workflow_schema.notifications DROP CONSTRAINT IF EXISTS ck_notifications_severity;
ALTER TABLE workflow_schema.notifications DROP COLUMN IF EXISTS severity;
ALTER TABLE core_schema.users DROP COLUMN IF EXISTS emergency_contact_mobile, DROP COLUMN IF EXISTS emergency_contact_name;
COMMIT;

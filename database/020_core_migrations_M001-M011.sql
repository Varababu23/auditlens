-- =====================================================================
-- AuditLens — Forward migrations M001–M011  (PostgreSQL; baseline = "POSTRE SQL TABLES AUDIT.sql")
-- STATUS: PREPARED, NOT EXECUTED, NOT SYNTAX-VALIDATED against a live server.
-- Source of truth for each item: AuditLens_SQL_Modification_Plan.md (IDs in comments).
-- Run ONLY against an explicitly authorised TEST database first.
-- Each migration is its own transaction: a failed pre-check aborts that migration only.
-- Run in order. M012 (CONCURRENTLY indexes) is a separate file and must run outside a transaction.
-- NOT included (need separate approval): dropping old global UNIQUE constraints (D-01 step 2),
--   dropping user_sessions.refresh_token, RLS, seed data (roles, TDS section rates).
-- =====================================================================

-- ---------------------------------------------------------------------
-- helper used by pre-checks (session-scoped, vanishes at disconnect)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION pg_temp.assert_none(q text, msg text) RETURNS void AS $$
DECLARE n bigint;
BEGIN
  EXECUTE 'SELECT count(*) FROM (' || q || ') s' INTO n;
  IF n > 0 THEN RAISE EXCEPTION 'PRE-CHECK FAILED: % (% offending rows/groups)', msg, n; END IF;
END $$ LANGUAGE plpgsql;

-- helper: drop CHECK constraints on a table whose definition matches a pattern
CREATE OR REPLACE FUNCTION pg_temp.drop_checks(tbl regclass, pattern text) RETURNS integer AS $$
DECLARE r record; k integer := 0;
BEGIN
  FOR r IN SELECT conname FROM pg_constraint
           WHERE conrelid = tbl AND contype = 'c' AND pg_get_constraintdef(oid) ~ pattern
  LOOP
    EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', tbl, r.conname);
    k := k + 1;
  END LOOP;
  RETURN k;
END $$ LANGUAGE plpgsql;

-- =====================================================================
-- M001  Column additions on existing tables  (A-02, A-05, A-06, A-07, A-08, B-03, B-04, B-06, B-09a, B-10a, B-11)
-- =====================================================================
BEGIN;

-- A-02 users: emergency contact
ALTER TABLE core_schema.users
  ADD COLUMN IF NOT EXISTS emergency_contact_name   VARCHAR(255) NULL,
  ADD COLUMN IF NOT EXISTS emergency_contact_mobile VARCHAR(20)  NULL;

-- A-05 notifications: severity (Alert.severity)
ALTER TABLE workflow_schema.notifications
  ADD COLUMN IF NOT EXISTS severity VARCHAR(10) NOT NULL DEFAULT 'info';
ALTER TABLE workflow_schema.notifications
  ADD CONSTRAINT ck_notifications_severity CHECK (severity IN ('info','warning','danger'));

-- A-06 contact designation
ALTER TABLE core_schema.organization_contacts
  ADD COLUMN IF NOT EXISTS designation VARCHAR(100) NULL;

-- A-07 organizations: onboarding attributes + module flags + article assignee
ALTER TABLE core_schema.organizations
  ADD COLUMN IF NOT EXISTS pan_holder_name     VARCHAR(255)  NULL,
  ADD COLUMN IF NOT EXISTS authorized_capital  NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS paid_up_capital     NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS gst_enabled         BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS tds_enabled         BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS audit_enabled       BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS assigned_article_id UUID NULL REFERENCES core_schema.users(user_id);
-- backfill module flags from existing branch applicability (existing clients keep their modules)
UPDATE core_schema.organizations o SET
  gst_enabled   = EXISTS (SELECT 1 FROM core_schema.branches b WHERE b.organization_id = o.organization_id AND b.is_gst_applicable   AND NOT b.is_deleted),
  tds_enabled   = EXISTS (SELECT 1 FROM core_schema.branches b WHERE b.organization_id = o.organization_id AND b.is_tds_applicable   AND NOT b.is_deleted),
  audit_enabled = EXISTS (SELECT 1 FROM core_schema.branches b WHERE b.organization_id = o.organization_id AND b.is_audit_applicable AND NOT b.is_deleted);

-- A-08 branch PAN
ALTER TABLE core_schema.branches ADD COLUMN IF NOT EXISTS pan_number VARCHAR(10) NULL;

-- B-03 document request item description
ALTER TABLE document_schema.document_request_items ADD COLUMN IF NOT EXISTS description TEXT NULL;

-- B-11 notices
ALTER TABLE notice_schema.notices
  ADD COLUMN IF NOT EXISTS subject         VARCHAR(500) NULL,
  ADD COLUMN IF NOT EXISTS notice_sub_type VARCHAR(100) NULL;

COMMIT;

-- =====================================================================
-- M002  New tables for users/clients  (A-01, A-09)
-- =====================================================================
BEGIN;

-- A-01 client-role user <-> organization (D2 = many-to-many)
CREATE TABLE core_schema.user_organizations (
    user_organization_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id       UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    user_id         UUID NOT NULL REFERENCES core_schema.users(user_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    is_primary      BOOLEAN NOT NULL DEFAULT FALSE,
    row_version     INTEGER NOT NULL DEFAULT 1,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by      UUID NULL REFERENCES core_schema.users(user_id),
    updated_by      UUID NULL REFERENCES core_schema.users(user_id),
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted      BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at      TIMESTAMPTZ NULL
);
CREATE UNIQUE INDEX uq_user_organizations_active
    ON core_schema.user_organizations (user_id, organization_id) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_user_organizations_one_primary
    ON core_schema.user_organizations (user_id) WHERE is_primary AND is_deleted = FALSE;

-- A-09 generic registrations (D6)
CREATE TABLE core_schema.organization_registrations (
    registration_id     UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id           UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id     UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id           UUID NULL REFERENCES core_schema.branches(branch_id),
    registration_type   VARCHAR(50)  NOT NULL,
    registration_number VARCHAR(100) NULL,
    details             JSONB NULL,
    valid_from          DATE NULL,
    valid_to            DATE NULL,
    row_version         INTEGER NOT NULL DEFAULT 1,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by          UUID NULL REFERENCES core_schema.users(user_id),
    updated_by          UUID NULL REFERENCES core_schema.users(user_id),
    is_active           BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted          BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at          TIMESTAMPTZ NULL
);
CREATE UNIQUE INDEX uq_org_registrations_active
    ON core_schema.organization_registrations (organization_id, registration_type, COALESCE(registration_number, ''))
    WHERE is_deleted = FALSE;

COMMIT;

-- =====================================================================
-- M003  Workflow persistence  (B-01 approvals, B-13 calendar, B-14 checklists, B-15 personal items)
-- =====================================================================
BEGIN;

CREATE TABLE workflow_schema.approval_requests (
    approval_id    UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id      UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    approval_type  VARCHAR(40) NOT NULL,
    entity_type    VARCHAR(50) NULL,
    entity_id      UUID NULL,
    target_user_id UUID NULL REFERENCES core_schema.users(user_id),
    requested_by   UUID NOT NULL REFERENCES core_schema.users(user_id),
    payload        JSONB NOT NULL DEFAULT '{}',
    status         VARCHAR(15) NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending','approved','rejected','cancelled')),
    reject_reason  TEXT NULL,
    resolved_by    UUID NULL REFERENCES core_schema.users(user_id),
    resolved_at    TIMESTAMPTZ NULL,
    row_version    INTEGER NOT NULL DEFAULT 1,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE workflow_schema.calendar_events (
    event_id      UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id     UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    owner_user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    title         VARCHAR(255) NOT NULL,
    description   TEXT NULL,
    event_date    DATE NOT NULL,
    start_time    TIME NULL,
    end_time      TIME NULL,
    event_type    VARCHAR(30) NOT NULL,
    remind_minutes INTEGER NOT NULL DEFAULT 30,
    is_completed  BOOLEAN NOT NULL DEFAULT FALSE,
    row_version   INTEGER NOT NULL DEFAULT 1,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted    BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at    TIMESTAMPTZ NULL
);
CREATE TABLE workflow_schema.calendar_event_shares (
    share_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    event_id UUID NOT NULL REFERENCES workflow_schema.calendar_events(event_id),
    user_id  UUID NOT NULL REFERENCES core_schema.users(user_id),
    CONSTRAINT uq_calendar_event_shares UNIQUE (event_id, user_id)
);

CREATE TABLE workflow_schema.checklists (
    checklist_id    UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id       UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NULL REFERENCES core_schema.organizations(organization_id),
    task_id         UUID NULL REFERENCES workflow_schema.tasks(task_id),
    scope           VARCHAR(15) NOT NULL CHECK (scope IN ('custom','work_item')),
    title           VARCHAR(255) NOT NULL,
    row_version     INTEGER NOT NULL DEFAULT 1,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by      UUID NOT NULL REFERENCES core_schema.users(user_id),
    is_deleted      BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at      TIMESTAMPTZ NULL
);
CREATE TABLE workflow_schema.checklist_sub_heads (
    sub_head_id  UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    checklist_id UUID NOT NULL REFERENCES workflow_schema.checklists(checklist_id),
    title        VARCHAR(255) NOT NULL,
    sort_order   SMALLINT NOT NULL DEFAULT 0
);
CREATE TABLE workflow_schema.checklist_items (
    item_id     UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    sub_head_id UUID NOT NULL REFERENCES workflow_schema.checklist_sub_heads(sub_head_id),
    label       VARCHAR(500) NOT NULL,
    sort_order  SMALLINT NOT NULL DEFAULT 0,
    is_done     BOOLEAN NOT NULL DEFAULT FALSE,
    done_by     UUID NULL REFERENCES core_schema.users(user_id),
    done_at     TIMESTAMPTZ NULL
);
CREATE TABLE workflow_schema.checklist_assignees (
    checklist_id UUID NOT NULL REFERENCES workflow_schema.checklists(checklist_id),
    user_id      UUID NOT NULL REFERENCES core_schema.users(user_id),
    PRIMARY KEY (checklist_id, user_id)
);

CREATE TABLE workflow_schema.personal_items (
    personal_item_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id     UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    owner_user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    item_kind     VARCHAR(20) NOT NULL CHECK (item_kind IN ('task','reminder','meeting','communication','document','alert')),
    title         VARCHAR(255) NOT NULL,
    detail        TEXT NULL,
    item_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version   INTEGER NOT NULL DEFAULT 1,
    is_deleted    BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at    TIMESTAMPTZ NULL
);

COMMIT;

-- =====================================================================
-- M004  Task assignees  (B-02a)
-- =====================================================================
BEGIN;

CREATE TABLE workflow_schema.task_assignees (
    task_assignee_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    task_id     UUID NOT NULL REFERENCES workflow_schema.tasks(task_id),
    user_id     UUID NOT NULL REFERENCES core_schema.users(user_id),
    is_lead     BOOLEAN NOT NULL DEFAULT FALSE,
    assigned_by UUID NULL REFERENCES core_schema.users(user_id),
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    removed_at  TIMESTAMPTZ NULL
);
CREATE UNIQUE INDEX uq_task_assignees_active    ON workflow_schema.task_assignees (task_id, user_id) WHERE removed_at IS NULL;
CREATE UNIQUE INDEX uq_task_assignees_one_lead  ON workflow_schema.task_assignees (task_id) WHERE is_lead AND removed_at IS NULL;

-- backfill current single assignee as lead
INSERT INTO workflow_schema.task_assignees (task_id, user_id, is_lead, assigned_by, assigned_at)
SELECT task_id, assigned_to, TRUE, assigned_by, COALESCE(assigned_at, created_at)
  FROM workflow_schema.tasks
 WHERE assigned_to IS NOT NULL AND is_deleted = FALSE
ON CONFLICT DO NOTHING;

COMMIT;

-- (deferred: see AuditLens_Migration_Deferred_GST_TDS_Audit.sql)

-- (deferred: see AuditLens_Migration_Deferred_GST_TDS_Audit.sql)

-- =====================================================================
-- M007  (reserved: no standalone DDL — audit/notice/channel items are in M001 and M008)
-- =====================================================================

-- =====================================================================
-- M008  Approved constraint loosening / widening  (A-03, A-04, B-02b, B-09b, B-10b, B-12)   *** non-additive ***
-- =====================================================================
BEGIN;

-- A-03 optional phone (users.mobile). UNIQUE is kept; NULLs allowed.
ALTER TABLE core_schema.users ALTER COLUMN mobile DROP NOT NULL;

-- A-04 permission matrix: can_create + unique (user, screen)
ALTER TABLE core_schema.user_permissions ADD COLUMN IF NOT EXISTS can_create BOOLEAN NOT NULL DEFAULT FALSE;
SELECT pg_temp.assert_none(
  'SELECT user_id, screen FROM core_schema.user_permissions WHERE is_deleted = FALSE GROUP BY 1,2 HAVING count(*) > 1',
  'duplicate (user_id, screen) in core_schema.user_permissions — remediate before re-running');
CREATE UNIQUE INDEX uq_user_permissions_user_screen
    ON core_schema.user_permissions (user_id, screen) WHERE is_deleted = FALSE;

-- B-02b internal ("Others") tasks without a client
ALTER TABLE workflow_schema.tasks ALTER COLUMN organization_id DROP NOT NULL;

-- B-12 communication vocabulary: add 'portal' (keep 'sms')
SELECT pg_temp.drop_checks('communication_schema.conversations'::regclass, 'whatsapp');
ALTER TABLE communication_schema.conversations
  ADD CONSTRAINT conversations_channel_check CHECK (channel IN ('internal','whatsapp','email','sms','portal'));
SELECT pg_temp.drop_checks('communication_schema.messages'::regclass, 'whatsapp');
ALTER TABLE communication_schema.messages
  ADD CONSTRAINT messages_source_check CHECK (source IN ('internal','whatsapp','email','portal'));

COMMIT;

-- =====================================================================
-- M009  Tenant ownership + composite FKs  (C-01, C-02)  — D1 option (a): clients are tenant-owned
-- =====================================================================
BEGIN;

ALTER TABLE core_schema.branches    ADD COLUMN IF NOT EXISTS tenant_id UUID NULL REFERENCES core_schema.tenants(tenant_id);
ALTER TABLE core_schema.engagements ADD COLUMN IF NOT EXISTS tenant_id UUID NULL REFERENCES core_schema.tenants(tenant_id);
UPDATE core_schema.branches b    SET tenant_id = o.tenant_id FROM core_schema.organizations o WHERE o.organization_id = b.organization_id AND b.tenant_id IS NULL;
UPDATE core_schema.engagements e SET tenant_id = o.tenant_id FROM core_schema.organizations o WHERE o.organization_id = e.organization_id AND e.tenant_id IS NULL;
SELECT pg_temp.assert_none('SELECT 1 FROM core_schema.branches WHERE tenant_id IS NULL',    'branches with NULL tenant_id after backfill');
SELECT pg_temp.assert_none('SELECT 1 FROM core_schema.engagements WHERE tenant_id IS NULL', 'engagements with NULL tenant_id after backfill');
ALTER TABLE core_schema.branches    ALTER COLUMN tenant_id SET NOT NULL;
ALTER TABLE core_schema.engagements ALTER COLUMN tenant_id SET NOT NULL;

ALTER TABLE core_schema.organizations ADD CONSTRAINT uq_organizations_org_tenant UNIQUE (organization_id, tenant_id);

-- composite FKs: add NOT VALID, then VALIDATE (any cross-tenant row aborts the migration)
ALTER TABLE core_schema.branches ADD CONSTRAINT fk_branches_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE core_schema.engagements ADD CONSTRAINT fk_engagements_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE workflow_schema.tasks ADD CONSTRAINT fk_tasks_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE document_schema.documents ADD CONSTRAINT fk_documents_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE notice_schema.notices ADD CONSTRAINT fk_notices_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE core_schema.user_organizations ADD CONSTRAINT fk_user_organizations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE core_schema.organization_registrations ADD CONSTRAINT fk_org_registrations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;

ALTER TABLE core_schema.branches VALIDATE CONSTRAINT fk_branches_org_tenant;
ALTER TABLE core_schema.engagements VALIDATE CONSTRAINT fk_engagements_org_tenant;
ALTER TABLE workflow_schema.tasks VALIDATE CONSTRAINT fk_tasks_org_tenant;
ALTER TABLE document_schema.documents VALIDATE CONSTRAINT fk_documents_org_tenant;
ALTER TABLE notice_schema.notices VALIDATE CONSTRAINT fk_notices_org_tenant;
ALTER TABLE core_schema.user_organizations VALIDATE CONSTRAINT fk_user_organizations_org_tenant;
ALTER TABLE core_schema.organization_registrations VALIDATE CONSTRAINT fk_org_registrations_org_tenant;

COMMIT;

-- =====================================================================
-- M010  Security / relationships  (C-03 additive part, C-04, C-05)
-- =====================================================================
BEGIN;

-- C-03 refresh-token hash (raw token column is kept until backend switches; dropping it needs separate approval)
ALTER TABLE core_schema.user_sessions ADD COLUMN IF NOT EXISTS refresh_token_hash CHAR(64) NULL;
UPDATE core_schema.user_sessions SET refresh_token_hash = encode(digest(refresh_token, 'sha256'), 'hex') WHERE refresh_token_hash IS NULL;
CREATE UNIQUE INDEX uq_user_sessions_refresh_hash ON core_schema.user_sessions (refresh_token_hash) WHERE refresh_token_hash IS NOT NULL;

-- C-04 subscription -> plan
ALTER TABLE billing_schema.subscriptions ADD COLUMN IF NOT EXISTS plan_id UUID NULL REFERENCES billing_schema.subscription_plans(plan_id);
UPDATE billing_schema.subscriptions s SET plan_id = p.plan_id
  FROM billing_schema.subscription_plans p WHERE p.name = s.plan_name AND s.plan_id IS NULL;

-- C-05 missing FKs (NOT VALID then VALIDATE)
ALTER TABLE core_schema.onboarding_status ADD CONSTRAINT fk_onboarding_status_owner FOREIGN KEY (onboarding_owner) REFERENCES core_schema.users(user_id) NOT VALID;
ALTER TABLE core_schema.onboarding_status VALIDATE CONSTRAINT fk_onboarding_status_owner;

COMMIT;

-- =====================================================================
-- M011  Uniqueness  (D-01 step 1: ADD tenant-scoped uniques alongside the old global ones; D-02 natural keys)
-- Old global constraints are NOT dropped here.
-- =====================================================================
BEGIN;

CREATE UNIQUE INDEX uq_organizations_tenant_pan  ON core_schema.organizations (tenant_id, pan_number)  WHERE pan_number  IS NOT NULL AND is_deleted = FALSE;
CREATE UNIQUE INDEX uq_organizations_tenant_cin  ON core_schema.organizations (tenant_id, cin_number)  WHERE cin_number  IS NOT NULL AND is_deleted = FALSE;
CREATE UNIQUE INDEX uq_organizations_tenant_llpin ON core_schema.organizations (tenant_id, llpin)      WHERE llpin       IS NOT NULL AND is_deleted = FALSE;
CREATE UNIQUE INDEX uq_branches_tenant_code      ON core_schema.branches (tenant_id, branch_code)      WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_branches_tenant_gstin     ON core_schema.branches (tenant_id, gstin)            WHERE gstin IS NOT NULL AND is_deleted = FALSE;
CREATE UNIQUE INDEX uq_engagements_tenant_code   ON core_schema.engagements (tenant_id, engagement_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_tasks_tenant_code         ON workflow_schema.tasks (tenant_id, task_code)       WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_documents_tenant_code     ON document_schema.documents (tenant_id, document_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_users_tenant_employee_code ON core_schema.users (tenant_id, employee_code) WHERE employee_code IS NOT NULL AND is_deleted = FALSE;

-- D-02 natural keys (each guarded by a duplicate pre-check)
SELECT pg_temp.assert_none('SELECT 1 FROM workflow_schema.notification_preferences GROUP BY user_id, event_type, channel HAVING count(*) > 1', 'duplicate notification_preferences');
CREATE UNIQUE INDEX uq_notification_prefs ON workflow_schema.notification_preferences (user_id, event_type, channel);
SELECT pg_temp.assert_none('SELECT 1 FROM system_schema.system_settings GROUP BY scope, tenant_id, key HAVING count(*) > 1', 'duplicate system_settings');
CREATE UNIQUE INDEX uq_system_settings ON system_schema.system_settings (scope, COALESCE(tenant_id, '00000000-0000-0000-0000-000000000000'::uuid), key);
SELECT pg_temp.assert_none('SELECT 1 FROM communication_schema.conversation_participants GROUP BY conversation_id, user_id HAVING count(*) > 1', 'duplicate conversation_participants');
CREATE UNIQUE INDEX uq_conv_participants ON communication_schema.conversation_participants (conversation_id, user_id);
SELECT pg_temp.assert_none('SELECT 1 FROM document_schema.document_versions GROUP BY document_id, version_number HAVING count(*) > 1', 'duplicate document_versions');
CREATE UNIQUE INDEX uq_doc_versions ON document_schema.document_versions (document_id, version_number);

COMMIT;
-- end of forward migrations M001–M011

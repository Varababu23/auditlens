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

-- B-04 GST sheet columns present in the UI but missing in tables
ALTER TABLE compliance_schema.gst_return_b2b_invoices
  ADD COLUMN IF NOT EXISTS receiver_name   VARCHAR(255)  NULL,
  ADD COLUMN IF NOT EXISTS invoice_value   NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS place_of_supply VARCHAR(2)    NULL,
  ADD COLUMN IF NOT EXISTS rate            NUMERIC(5,2)  NULL;
ALTER TABLE compliance_schema.gst_return_b2cs_items
  ADD COLUMN IF NOT EXISTS supply_type VARCHAR(10)   NULL,
  ADD COLUMN IF NOT EXISTS cess        NUMERIC(18,2) NULL DEFAULT 0;
ALTER TABLE compliance_schema.gst_return_hsn_summary
  ADD COLUMN IF NOT EXISTS total_value NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS rate        NUMERIC(5,2)  NULL;

-- B-06 GST preparation mode
ALTER TABLE compliance_schema.gst_filings ADD COLUMN IF NOT EXISTS preparation_mode VARCHAR(10) NULL;
ALTER TABLE compliance_schema.gst_filings
  ADD CONSTRAINT ck_gst_filings_preparation_mode CHECK (preparation_mode IN ('nil','online','import'));

-- B-09a TDS: minor head + configuration link (+ backfill by TAN)
ALTER TABLE compliance_schema.tds_challans ADD COLUMN IF NOT EXISTS minor_head VARCHAR(3) NULL;
ALTER TABLE compliance_schema.tds_returns
  ADD COLUMN IF NOT EXISTS tds_configuration_id UUID NULL REFERENCES compliance_schema.tds_configurations(tds_configuration_id);
UPDATE compliance_schema.tds_returns r SET tds_configuration_id = c.tds_configuration_id
  FROM compliance_schema.tds_configurations c
 WHERE r.tds_configuration_id IS NULL AND c.tan_number = r.tan
   AND c.organization_id = r.organization_id AND c.is_deleted = FALSE;

-- B-10a audit
ALTER TABLE audit_schema.audit_engagements
  ADD COLUMN IF NOT EXISTS materiality_overall     NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS materiality_performance NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS materiality_trivial     NUMERIC(18,2) NULL;
ALTER TABLE audit_schema.audit_risk_assessments
  ADD COLUMN IF NOT EXISTS likelihood SMALLINT NULL,
  ADD COLUMN IF NOT EXISTS impact     SMALLINT NULL,
  ADD COLUMN IF NOT EXISTS risk_score NUMERIC(5,2) NULL;
ALTER TABLE audit_schema.audit_risk_assessments
  ADD CONSTRAINT ck_audit_risk_likelihood CHECK (likelihood BETWEEN 1 AND 5),
  ADD CONSTRAINT ck_audit_risk_impact     CHECK (impact     BETWEEN 1 AND 5);
ALTER TABLE audit_schema.audit_observations ADD COLUMN IF NOT EXISTS audit_area VARCHAR(100) NULL;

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

-- =====================================================================
-- M005  GST structures  (B-05)
-- =====================================================================
BEGIN;

CREATE TABLE compliance_schema.gst_return_b2cl_invoices (
    b2cl_id       UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id     UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    invoice_no    VARCHAR(50) NOT NULL,
    invoice_date  DATE NOT NULL,
    invoice_value NUMERIC(18,2) NOT NULL,
    place_of_supply VARCHAR(2) NOT NULL,
    rate          NUMERIC(5,2) NOT NULL,
    taxable_value NUMERIC(18,2) NOT NULL,
    igst          NUMERIC(18,2) NULL DEFAULT 0,
    cess          NUMERIC(18,2) NULL DEFAULT 0
);
CREATE TABLE compliance_schema.gst_return_credit_debit_notes (
    note_line_id  UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id     UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    is_registered BOOLEAN NOT NULL,
    buyer_gstin   VARCHAR(15) NULL,
    receiver_name VARCHAR(255) NULL,
    ur_type       VARCHAR(30) NULL,
    note_no       VARCHAR(50) NOT NULL,
    note_date     DATE NOT NULL,
    note_type     VARCHAR(10) NOT NULL CHECK (note_type IN ('credit','debit')),
    note_value    NUMERIC(18,2) NULL,
    place_of_supply VARCHAR(2) NULL,
    rate          NUMERIC(5,2) NULL,
    taxable_value NUMERIC(18,2) NOT NULL,
    igst          NUMERIC(18,2) NULL DEFAULT 0,
    cgst          NUMERIC(18,2) NULL DEFAULT 0,
    sgst          NUMERIC(18,2) NULL DEFAULT 0,
    cess          NUMERIC(18,2) NULL DEFAULT 0
);
CREATE TABLE compliance_schema.gst_return_exempt_supplies (
    exempt_id   UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id   UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    description VARCHAR(255) NOT NULL,
    nature      VARCHAR(50) NULL,
    inter_state_value NUMERIC(18,2) NULL DEFAULT 0,
    intra_state_value NUMERIC(18,2) NULL DEFAULT 0
);
CREATE TABLE compliance_schema.gst_return_documents_issued (
    doc_issued_id      UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id          UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    nature_of_document VARCHAR(255) NOT NULL,
    sr_no_from         VARCHAR(50) NULL,
    sr_no_to           VARCHAR(50) NULL,
    total_issued       INTEGER NOT NULL DEFAULT 0,
    cancelled          INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE compliance_schema.gst_return_3b_entries (
    entry_id      UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id     UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    section_code  VARCHAR(10) NOT NULL CHECK (section_code IN ('3.1','4','5','6.1')),
    line_label    VARCHAR(255) NOT NULL,
    line_order    SMALLINT NOT NULL DEFAULT 0,
    taxable_value NUMERIC(18,2) NULL,
    igst NUMERIC(18,2) NULL, cgst NUMERIC(18,2) NULL, sgst NUMERIC(18,2) NULL, cess NUMERIC(18,2) NULL,
    inter_state_value NUMERIC(18,2) NULL, intra_state_value NUMERIC(18,2) NULL,
    tax_payable NUMERIC(18,2) NULL, itc_paid NUMERIC(18,2) NULL, cash_paid NUMERIC(18,2) NULL,
    additional_cash_required NUMERIC(18,2) NULL
);
CREATE TABLE compliance_schema.gst_return_annual_entries (
    annual_entry_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id       UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    particulars     VARCHAR(255) NOT NULL,
    line_order      SMALLINT NOT NULL DEFAULT 0,
    books_value     NUMERIC(18,2) NULL,
    returns_value   NUMERIC(18,2) NULL
);

COMMIT;

-- =====================================================================
-- M006  Reconciliation + TDS section master  (B-07, B-08)
-- =====================================================================
BEGIN;

CREATE TABLE compliance_schema.reconciliation_runs (
    run_id          UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id       UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id       UUID NULL REFERENCES core_schema.branches(branch_id),
    module          VARCHAR(5) NOT NULL CHECK (module IN ('gst','tds')),
    recon_type      VARCHAR(50) NOT NULL,
    financial_year  VARCHAR(20) NULL,
    period_from     VARCHAR(20) NULL,
    period_to       VARCHAR(20) NULL,
    source_document_id_a UUID NULL REFERENCES document_schema.documents(document_id),
    source_document_id_b UUID NULL REFERENCES document_schema.documents(document_id),
    status          VARCHAR(20) NOT NULL DEFAULT 'draft',
    row_version     INTEGER NOT NULL DEFAULT 1,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by      UUID NULL REFERENCES core_schema.users(user_id),
    updated_by      UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted      BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at      TIMESTAMPTZ NULL
);
CREATE TABLE compliance_schema.gst_reconciliation_items (
    item_id       UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    run_id        UUID NOT NULL REFERENCES compliance_schema.reconciliation_runs(run_id),
    invoice_no    VARCHAR(50) NULL,
    invoice_date  DATE NULL,
    gstin         VARCHAR(15) NULL,
    party_name    VARCHAR(255) NULL,
    books_amount  NUMERIC(18,2) NULL,
    portal_amount NUMERIC(18,2) NULL,
    difference    NUMERIC(18,2) GENERATED ALWAYS AS (COALESCE(books_amount,0) - COALESCE(portal_amount,0)) STORED,
    match_status  VARCHAR(20) NOT NULL CHECK (match_status IN ('matched','partial','mismatched','missing','duplicate')),
    remarks       TEXT NULL,
    row_version   INTEGER NOT NULL DEFAULT 1
);
CREATE TABLE compliance_schema.tds_reconciliation_items (
    item_id      UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    run_id       UUID NOT NULL REFERENCES compliance_schema.reconciliation_runs(run_id),
    voucher_no   VARCHAR(100) NULL,
    voucher_date DATE NULL,
    pan          VARCHAR(10) NULL,
    party_name   VARCHAR(255) NULL,
    amount_paid  NUMERIC(18,2) NULL,
    tds_books    NUMERIC(18,2) NULL,
    tds_challan  NUMERIC(18,2) NULL,
    tds_ais      NUMERIC(18,2) NULL,
    match_status VARCHAR(20) NOT NULL CHECK (match_status IN ('matched','partial','mismatched','missing','duplicate')),
    remarks      TEXT NULL,
    row_version  INTEGER NOT NULL DEFAULT 1
);

-- structure only; NO seed rows (authoritative statutory rates must come from you — Q-TDS)
CREATE TABLE compliance_schema.tds_section_master (
    section_id       UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    form_type        VARCHAR(5) NOT NULL CHECK (form_type IN ('24Q','26Q','27Q','27EQ')),
    section_code     VARCHAR(20) NOT NULL,
    description      VARCHAR(255) NULL,
    default_rate     NUMERIC(5,2) NOT NULL,
    threshold_amount NUMERIC(18,2) NULL,
    effective_from   DATE NOT NULL DEFAULT DATE '1900-01-01',
    effective_to     DATE NULL,
    is_active        BOOLEAN NOT NULL DEFAULT TRUE,
    row_version      INTEGER NOT NULL DEFAULT 1,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_tds_section_master UNIQUE (form_type, section_code, effective_from)
);

COMMIT;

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

-- B-09b tds_returns.status: add in_review (superset of the old check)
SELECT pg_temp.drop_checks('compliance_schema.tds_returns'::regclass, 'draft');
ALTER TABLE compliance_schema.tds_returns
  ADD CONSTRAINT tds_returns_status_check CHECK (status IN ('draft','in_review','submitted','filed'));

-- B-10b audit: observations without a clause; wider question types
ALTER TABLE audit_schema.audit_observations ALTER COLUMN clause_id DROP NOT NULL;
SELECT pg_temp.drop_checks('audit_schema.audit_questionnaires'::regclass, 'yes_no');
ALTER TABLE audit_schema.audit_questionnaires
  ADD CONSTRAINT audit_questionnaires_question_type_check
  CHECK (question_type IN ('yes_no','yes_no_na','text','multiple','tabular'));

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
ALTER TABLE compliance_schema.gst_registrations ADD CONSTRAINT fk_gst_registrations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.tds_configurations ADD CONSTRAINT fk_tds_configurations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.tds_returns ADD CONSTRAINT fk_tds_returns_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.vendors ADD CONSTRAINT fk_vendors_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE workflow_schema.tasks ADD CONSTRAINT fk_tasks_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE document_schema.documents ADD CONSTRAINT fk_documents_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE notice_schema.notices ADD CONSTRAINT fk_notices_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE audit_schema.audit_engagements ADD CONSTRAINT fk_audit_engagements_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE core_schema.user_organizations ADD CONSTRAINT fk_user_organizations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE core_schema.organization_registrations ADD CONSTRAINT fk_org_registrations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.reconciliation_runs ADD CONSTRAINT fk_recon_runs_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;

ALTER TABLE core_schema.branches VALIDATE CONSTRAINT fk_branches_org_tenant;
ALTER TABLE core_schema.engagements VALIDATE CONSTRAINT fk_engagements_org_tenant;
ALTER TABLE compliance_schema.gst_registrations VALIDATE CONSTRAINT fk_gst_registrations_org_tenant;
ALTER TABLE compliance_schema.tds_configurations VALIDATE CONSTRAINT fk_tds_configurations_org_tenant;
ALTER TABLE compliance_schema.tds_returns VALIDATE CONSTRAINT fk_tds_returns_org_tenant;
ALTER TABLE compliance_schema.vendors VALIDATE CONSTRAINT fk_vendors_org_tenant;
ALTER TABLE workflow_schema.tasks VALIDATE CONSTRAINT fk_tasks_org_tenant;
ALTER TABLE document_schema.documents VALIDATE CONSTRAINT fk_documents_org_tenant;
ALTER TABLE notice_schema.notices VALIDATE CONSTRAINT fk_notices_org_tenant;
ALTER TABLE audit_schema.audit_engagements VALIDATE CONSTRAINT fk_audit_engagements_org_tenant;
ALTER TABLE core_schema.user_organizations VALIDATE CONSTRAINT fk_user_organizations_org_tenant;
ALTER TABLE core_schema.organization_registrations VALIDATE CONSTRAINT fk_org_registrations_org_tenant;
ALTER TABLE compliance_schema.reconciliation_runs VALIDATE CONSTRAINT fk_recon_runs_org_tenant;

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
ALTER TABLE audit_schema.audit_templates ADD CONSTRAINT fk_audit_templates_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id) NOT VALID;
ALTER TABLE audit_schema.audit_templates ADD CONSTRAINT fk_audit_templates_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id) NOT VALID;
ALTER TABLE core_schema.onboarding_status VALIDATE CONSTRAINT fk_onboarding_status_owner;
ALTER TABLE audit_schema.audit_templates VALIDATE CONSTRAINT fk_audit_templates_created_by;
ALTER TABLE audit_schema.audit_templates VALIDATE CONSTRAINT fk_audit_templates_updated_by;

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
CREATE UNIQUE INDEX uq_gst_registrations_tenant_gstin ON compliance_schema.gst_registrations (tenant_id, gstin_number) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_tds_configurations_tenant_tan  ON compliance_schema.tds_configurations (tenant_id, tan_number)  WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_vendors_tenant_code       ON compliance_schema.vendors (tenant_id, vendor_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_engagements_tenant_code   ON core_schema.engagements (tenant_id, engagement_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_tasks_tenant_code         ON workflow_schema.tasks (tenant_id, task_code)       WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_documents_tenant_code     ON document_schema.documents (tenant_id, document_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_audit_engagements_tenant_code ON audit_schema.audit_engagements (tenant_id, audit_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_custom_audit_clauses_tenant_code ON audit_schema.custom_audit_clauses (tenant_id, clause_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_audit_observations_tenant_no ON audit_schema.audit_observations (tenant_id, observation_number) WHERE is_deleted = FALSE;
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
SELECT pg_temp.assert_none('SELECT 1 FROM audit_schema.audit_stages GROUP BY audit_engagement_id, stage_name HAVING count(*) > 1', 'duplicate audit_stages');
CREATE UNIQUE INDEX uq_audit_stages ON audit_schema.audit_stages (audit_engagement_id, stage_name);
SELECT pg_temp.assert_none('SELECT 1 FROM audit_schema.audit_clauses WHERE is_deleted = FALSE GROUP BY audit_engagement_id, clause_number HAVING count(*) > 1', 'duplicate audit_clauses');
CREATE UNIQUE INDEX uq_audit_clauses_no ON audit_schema.audit_clauses (audit_engagement_id, clause_number) WHERE is_deleted = FALSE;

COMMIT;
-- end of forward migrations M001–M011

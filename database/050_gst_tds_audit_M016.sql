-- =====================================================================
-- M016  GST / TDS / AUDIT structures (tables only, no data)
-- Run after 040. Part 1 is one transaction; part 2 uses CREATE INDEX CONCURRENTLY
-- and must run outside a transaction (plain psql -f does this).
-- TDS rates are NOT seeded: tds_section_master stays empty until rates are supplied.
-- =====================================================================
BEGIN;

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

-- pre-checks: stop before changing anything if duplicates would block the unique indexes below
SELECT pg_temp.assert_none('SELECT 1 FROM audit_schema.audit_stages GROUP BY audit_engagement_id, stage_name HAVING count(*) > 1', 'duplicate audit_stages');
SELECT pg_temp.assert_none('SELECT 1 FROM audit_schema.audit_clauses WHERE is_deleted = FALSE GROUP BY audit_engagement_id, clause_number HAVING count(*) > 1', 'duplicate audit_clauses');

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

-- =====================================================================
-- M005  GST structures  (B-05)
-- =====================================================================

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

-- =====================================================================
-- M006  Reconciliation + TDS section master  (B-07, B-08)
-- =====================================================================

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

ALTER TABLE compliance_schema.gst_registrations ADD CONSTRAINT fk_gst_registrations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.tds_configurations ADD CONSTRAINT fk_tds_configurations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.tds_returns ADD CONSTRAINT fk_tds_returns_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.vendors ADD CONSTRAINT fk_vendors_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE audit_schema.audit_engagements ADD CONSTRAINT fk_audit_engagements_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.reconciliation_runs ADD CONSTRAINT fk_recon_runs_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE compliance_schema.gst_registrations VALIDATE CONSTRAINT fk_gst_registrations_org_tenant;
ALTER TABLE compliance_schema.tds_configurations VALIDATE CONSTRAINT fk_tds_configurations_org_tenant;
ALTER TABLE compliance_schema.tds_returns VALIDATE CONSTRAINT fk_tds_returns_org_tenant;
ALTER TABLE compliance_schema.vendors VALIDATE CONSTRAINT fk_vendors_org_tenant;
ALTER TABLE audit_schema.audit_engagements VALIDATE CONSTRAINT fk_audit_engagements_org_tenant;
ALTER TABLE compliance_schema.reconciliation_runs VALIDATE CONSTRAINT fk_recon_runs_org_tenant;

ALTER TABLE audit_schema.audit_templates ADD CONSTRAINT fk_audit_templates_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id) NOT VALID;
ALTER TABLE audit_schema.audit_templates ADD CONSTRAINT fk_audit_templates_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id) NOT VALID;
ALTER TABLE audit_schema.audit_templates VALIDATE CONSTRAINT fk_audit_templates_created_by;
ALTER TABLE audit_schema.audit_templates VALIDATE CONSTRAINT fk_audit_templates_updated_by;

CREATE UNIQUE INDEX uq_gst_registrations_tenant_gstin ON compliance_schema.gst_registrations (tenant_id, gstin_number) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_tds_configurations_tenant_tan  ON compliance_schema.tds_configurations (tenant_id, tan_number)  WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_vendors_tenant_code       ON compliance_schema.vendors (tenant_id, vendor_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_audit_engagements_tenant_code ON audit_schema.audit_engagements (tenant_id, audit_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_custom_audit_clauses_tenant_code ON audit_schema.custom_audit_clauses (tenant_id, clause_code) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_audit_observations_tenant_no ON audit_schema.audit_observations (tenant_id, observation_number) WHERE is_deleted = FALSE;
CREATE UNIQUE INDEX uq_audit_stages ON audit_schema.audit_stages (audit_engagement_id, stage_name);
CREATE UNIQUE INDEX uq_audit_clauses_no ON audit_schema.audit_clauses (audit_engagement_id, clause_number) WHERE is_deleted = FALSE;

COMMIT;

-- part 2: indexes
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
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tds_returns_lookup      ON compliance_schema.tds_returns (organization_id, financial_year, quarter, form_type);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tds_challans_return     ON compliance_schema.tds_challans (tds_return_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tds_deductees_return    ON compliance_schema.tds_deductee_details (tds_return_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_gst_recon_items_run     ON compliance_schema.gst_reconciliation_items (run_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_tds_recon_items_run     ON compliance_schema.tds_reconciliation_items (run_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_eng_selector      ON audit_schema.audit_engagements (tenant_id, organization_id, financial_year, audit_type) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_obs_eng_status    ON audit_schema.audit_observations (audit_engagement_id, status) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_wp_eng            ON audit_schema.audit_working_papers (audit_engagement_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_evidence_eng      ON audit_schema.audit_evidence (audit_engagement_id) WHERE is_deleted = FALSE;
CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_audit_risk_eng          ON audit_schema.audit_risk_assessments (audit_engagement_id);

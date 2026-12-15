# AuditLens — SQL Modification Plan (PLANNING ONLY — nothing executed)

Status: **DRAFT FOR YOUR APPROVAL.** No SQL has been run, no database was connected to, and no migration *files* have been generated. The SQL below is the exact text I intend to put into the migrations after you approve. It has **not been syntax-checked against PostgreSQL** (a test-database run is Stage 11, which needs your explicit authorisation — see "Verification plan").

Baseline (verified by static parse, see `AuditLens_Database_Inventory.md`): 77 tables, 1,277 columns, 10 schemas, 0 indexes/triggers/views/functions/sequences beyond PK/UNIQUE.
Conventions followed: UUID PK `gen_random_uuid()`, `<entity>_id`, `row_version INTEGER NOT NULL DEFAULT 1`, `created_at/updated_at TIMESTAMPTZ NOT NULL DEFAULT now()`, soft delete `is_deleted/deleted_at`, `tenant_id` on tenant-owned tables, schema placement by domain.

**Gating:** every item that depends on a decision in `AuditLens_Decision_Register.md` says so. Items marked ⛔ are *not additive* (they loosen/replace an existing constraint) and need your explicit approval individually.

Legend per item: **Frontend evidence** (file → property) · **Existing-data impact** · **Rollback** · **Validation**. Where the database holds no rows, impact is "none"; I have no production data, so every impact statement is conditional on pre-checks that must be run on the real target.

---
## Execution order (dependency-aware)

| Migration | Contents | Depends on |
|---|---|---|
| M001 | A-02…A-08 (column additions on existing tables) | — |
| M002 | A-01 `user_organizations`, A-09 `organization_registrations` | M001 |
| M003 | B-01 approvals, B-13 calendar, B-14 checklists, B-15 personal items | M001 |
| M004 | B-02 task assignees, B-03 request-item description | — |
| M005 | B-04, B-05, B-06 GST structures | — |
| M006 | B-07 reconciliation, B-08 TDS section master, B-09 TDS return links | M005 (documents FK only) |
| M007 | B-10 audit, B-11 notices, B-12 channel vocabulary | — |
| M008 | A-03, A-04, B-02b ⛔ constraint changes (loosening) | M001–M007 |
| M009 | C-01, C-02 tenant ownership + composite FKs (**only after D1 approved**) | M001, M002 |
| M010 | C-03 refresh-token hash, C-04 plan link, C-05 missing FKs | — |
| M011 | D-01 per-tenant uniqueness (**only after D1 + duplicate remediation**) | M009 |
| M012 | D-02 natural-key uniques, D-03 indexes (`CREATE INDEX CONCURRENTLY` — **cannot run inside a transaction**) | all |

Each of M001–M010 runs in one transaction. M011/M012 contain `CREATE INDEX CONCURRENTLY` and run statement-by-statement outside a transaction.

---
# PRIORITY A — existing API-driven functionality (auth, users, clients, alerts, dashboard) and onboarding

### A-01 Client-role user ↔ client link ⟶ D2
- **Existing:** `core_schema.users` has no link to `organizations`. **Frontend:** `shared/types/index.ts` `User.client_id`; `layouts/AppShell.tsx` restricts `client` role to `/clients/{client_id}`; design doc roles "Client Admin / Client User".
- **Proposed**
```sql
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
```
- **Impact:** none (new). **Rollback:** `DROP TABLE core_schema.user_organizations;`. **Validation:** insert a client user and verify two organisations can be linked; FE `client_id` = the `is_primary` row.

### A-02 Emergency contact on users
- **Evidence:** `UsersPage.tsx` `createSchema.emergency_name`, `emergency_phone` (sent, not in `User` type).
```sql
ALTER TABLE core_schema.users
  ADD COLUMN IF NOT EXISTS emergency_contact_name   VARCHAR(255) NULL,
  ADD COLUMN IF NOT EXISTS emergency_contact_mobile VARCHAR(20)  NULL;
```
- **Impact:** none (nullable). **Rollback:** `ALTER TABLE core_schema.users DROP COLUMN emergency_contact_name, DROP COLUMN emergency_contact_mobile;` (data loss only for these two columns).

### A-03 ⛔ Optional phone on users ⟶ D8 (executed in M008)
- **Evidence:** `UsersPage.tsx` `createSchema.phone: z.string().optional()`; `ProfileSettingsModal.tsx` `phone`. DB `users.mobile VARCHAR(20) NOT NULL UNIQUE`, so a user created without a phone cannot be inserted.
```sql
ALTER TABLE core_schema.users ALTER COLUMN mobile DROP NOT NULL;   -- UNIQUE stays; PostgreSQL allows multiple NULLs
```
- **Impact:** loosening only; no existing row changes. **Rollback:** `ALTER ... SET NOT NULL` (fails if NULL mobiles exist — backfill first). **Needs your decision:** if business rules require a mobile (e.g. OTP/MFA), the alternative is to make the FE field required (a frontend change, which I am not proposing).

### A-04 Permission matrix completeness
- **Evidence:** `PermissionOverride` (`shared/types`) has `can_create`; `UsersPage.tsx` matrix shows Create. DB lacks it and lacks `(user_id, screen)` uniqueness (PUT replaces the whole list).
```sql
ALTER TABLE core_schema.user_permissions
  ADD COLUMN IF NOT EXISTS can_create BOOLEAN NOT NULL DEFAULT FALSE;
-- run duplicate check first (see Validation)
CREATE UNIQUE INDEX uq_user_permissions_user_screen
    ON core_schema.user_permissions (user_id, screen) WHERE is_deleted = FALSE;
```
- **Validation (pre):** `SELECT user_id, screen, count(*) FROM core_schema.user_permissions WHERE is_deleted = FALSE GROUP BY 1,2 HAVING count(*) > 1;` must return 0 rows; otherwise remediate by keeping the latest `updated_at` and soft-deleting the rest (script generated after you see the actual duplicates).
- **Rollback:** `DROP INDEX core_schema.uq_user_permissions_user_screen; ALTER TABLE core_schema.user_permissions DROP COLUMN can_create;`

### A-05 Alert severity
- **Evidence:** `Alert.severity: 'info' | 'warning' | 'danger'` (`shared/types`), rendered by TopBar/Dashboard. `workflow_schema.notifications` has no severity.
```sql
ALTER TABLE workflow_schema.notifications
  ADD COLUMN IF NOT EXISTS severity VARCHAR(10) NOT NULL DEFAULT 'info'
      CHECK (severity IN ('info','warning','danger'));
```
- **Rollback:** `ALTER TABLE workflow_schema.notifications DROP COLUMN severity;`

### A-06 Contact designation
- **Evidence:** `ClientOnboardPage.tsx` `pc_designation`, `sc_designation`, `ContactPerson.designation`. `organization_contacts` has no designation.
```sql
ALTER TABLE core_schema.organization_contacts
  ADD COLUMN IF NOT EXISTS designation VARCHAR(100) NULL;
```
- **Rollback:** drop column.

### A-07 Organization attributes collected by onboarding but not storable ⟶ DX1, DX2, D9
- **Evidence (all in `ClientOnboardPage.tsx`):** `panHolderName` (required, step 1); `authorizedCapital`, `paidUpCapital` (step 4); `settingsProfile.gstEnabled/tdsEnabled/auditEnabled` and `Client.gst_enabled/tds_enabled/audit_enabled` (API type); `settingsProfile.assignedArticleId` / `Client.assigned_article_id`.
```sql
ALTER TABLE core_schema.organizations
  ADD COLUMN IF NOT EXISTS pan_holder_name     VARCHAR(255) NULL,
  ADD COLUMN IF NOT EXISTS authorized_capital  NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS paid_up_capital     NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS gst_enabled         BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS tds_enabled         BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS audit_enabled       BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS assigned_article_id UUID NULL REFERENCES core_schema.users(user_id);
```
- **Existing-data impact:** the three booleans default FALSE for existing rows; **backfill (optional)** from branches: `UPDATE core_schema.organizations o SET gst_enabled = EXISTS (SELECT 1 FROM core_schema.branches b WHERE b.organization_id = o.organization_id AND b.is_gst_applicable AND NOT b.is_deleted);` (same for tds/audit) — run only if you want existing clients to inherit branch flags.
- **Rollback:** drop the seven columns.

### A-08 Branch PAN
- **Evidence:** `ClientOnboardPage.tsx` `branches[].panNumber` (required + regex per branch).
```sql
ALTER TABLE core_schema.branches ADD COLUMN IF NOT EXISTS pan_number VARCHAR(10) NULL;
```
- **Rollback:** drop column.

### A-09 Generic organization registrations ⟶ D6
- **Evidence:** onboarding step 4–6 fields for 17 registration types and `firmRegNumber`, `partnershipDeedDate`, `trustRegNumber`, `trustRegDate`, `societyRegNumber`, `msmeNumber`, `iecNumber`, `epfNumber`, `esiNumber`, `ptNumber`, `fssaiNumber`, `seNumber`, `otherReg*`, plus uncontrolled Factory/Trade/RERA/SEBI/12A/80G/NGO inputs. Typed columns exist only for PAN/CIN/LLPIN/GSTIN/TAN. (Credentials stay in `portal_credentials`.)
```sql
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
```
- `registration_type` values = the FE ids (`MSME, IEC, EPF, ESI, PT, FSSAI, SE, FL, TL, RERA, SEBI, 12A, 80G, NGO, OTH`) plus `FIRM_REG, TRUST, SOCIETY`; no CHECK (FE list is hard-coded and may grow).
- **Rollback:** `DROP TABLE core_schema.organization_registrations;`

---
# PRIORITY B — structures required by implemented workflows

### B-01 Approval requests ⟶ D5
- **Evidence:** `shared/hooks/useApprovalStore.ts` (types `user_create`, `role_change`, `permission_change`, `permission_mod`; statuses; seeded `ar1`), `UsersPage.tsx` approvals tab + reject reason; design doc "Approval Engine for GST/TDS/Audit/Document verification".
```sql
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
```
- `approval_type` has **no CHECK** so GST/TDS/audit approvals can be added later without DDL. FE `status` strings in the store are `'Pending'` etc. (capitalised) — translation is a backend concern.
- **Rollback:** `DROP TABLE workflow_schema.approval_requests;`

### B-02 Multiple assignees, free-text company ⟶ DX3
- **Evidence:** `WorkCenterPage.tsx` `assignees[]`, `lead_assignee`, `assigned_to`; `clientId==='others'` + `otherCompanyName`. `tasks.assigned_to` is single; `tasks.organization_id` is NOT NULL.
```sql
CREATE TABLE workflow_schema.task_assignees (
    task_assignee_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    task_id     UUID NOT NULL REFERENCES workflow_schema.tasks(task_id),
    user_id     UUID NOT NULL REFERENCES core_schema.users(user_id),
    is_lead     BOOLEAN NOT NULL DEFAULT FALSE,
    assigned_by UUID NULL REFERENCES core_schema.users(user_id),
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    removed_at  TIMESTAMPTZ NULL
);
CREATE UNIQUE INDEX uq_task_assignees_active ON workflow_schema.task_assignees (task_id, user_id) WHERE removed_at IS NULL;
CREATE UNIQUE INDEX uq_task_assignees_one_lead ON workflow_schema.task_assignees (task_id) WHERE is_lead AND removed_at IS NULL;
-- backfill existing single assignees as lead
INSERT INTO workflow_schema.task_assignees (task_id, user_id, is_lead, assigned_by, assigned_at)
SELECT task_id, assigned_to, TRUE, assigned_by, COALESCE(assigned_at, created_at)
FROM workflow_schema.tasks WHERE assigned_to IS NOT NULL AND is_deleted = FALSE
ON CONFLICT DO NOTHING;
```
- `tasks.assigned_to` stays = lead assignee (API contract `assigned_to_id` unchanged). Assignment history is **not** a new table: use `security_schema.activity_logs` (`entity_type='task'`, `action='update'`, old/new values).
- **⛔ B-02b (in M008):** `ALTER TABLE workflow_schema.tasks ALTER COLUMN organization_id DROP NOT NULL;` — lets "Others" (internal/non-client) tasks exist; company text goes to `workflow_data.company_name`. Needs your approval (loosening). Rollback requires that no NULL rows exist: `ALTER ... SET NOT NULL` after backfilling or deleting internal rows.
- **Rollback (table):** `DROP TABLE workflow_schema.task_assignees;`

### B-03 Document request item description
- **Evidence:** `DocumentRequest.description` (`shared/types`); `document_request_items` lacks it.
```sql
ALTER TABLE document_schema.document_request_items ADD COLUMN IF NOT EXISTS description TEXT NULL;
```

### B-04 GST sheet columns that exist in the UI but not in existing tables ⟶ D4
- **Evidence:** `GSTPage.tsx` `GSTR1_SHEETS` column lists (b2b, b2cs, hsn).
```sql
ALTER TABLE compliance_schema.gst_return_b2b_invoices
  ADD COLUMN IF NOT EXISTS receiver_name    VARCHAR(255) NULL,
  ADD COLUMN IF NOT EXISTS invoice_value    NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS place_of_supply  VARCHAR(2)   NULL,
  ADD COLUMN IF NOT EXISTS rate             NUMERIC(5,2) NULL;
ALTER TABLE compliance_schema.gst_return_b2cs_items
  ADD COLUMN IF NOT EXISTS supply_type VARCHAR(10) NULL,
  ADD COLUMN IF NOT EXISTS cess NUMERIC(18,2) NULL DEFAULT 0;
ALTER TABLE compliance_schema.gst_return_hsn_summary
  ADD COLUMN IF NOT EXISTS total_value NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS rate        NUMERIC(5,2)  NULL;
```
- **Rollback:** drop the added columns.

### B-05 New GST sheet tables (typed, hybrid per D4)
- **Evidence:** `GSTPage.tsx` sheet definitions `b2cl`, `cdnr`, `cdnur`, `exemp`, `docs`, GSTR-3B `3.1/4/5/6.1`, annual `summary`. All carry `filing_id → gst_filings` like the existing sheet tables.
```sql
CREATE TABLE compliance_schema.gst_return_b2cl_invoices (
    b2cl_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    invoice_no VARCHAR(50) NOT NULL, invoice_date DATE NOT NULL,
    invoice_value NUMERIC(18,2) NOT NULL, place_of_supply VARCHAR(2) NOT NULL,
    rate NUMERIC(5,2) NOT NULL, taxable_value NUMERIC(18,2) NOT NULL,
    igst NUMERIC(18,2) NULL DEFAULT 0, cess NUMERIC(18,2) NULL DEFAULT 0
);
CREATE TABLE compliance_schema.gst_return_credit_debit_notes (
    note_line_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    is_registered BOOLEAN NOT NULL,                 -- TRUE = CDNR, FALSE = CDNUR
    buyer_gstin VARCHAR(15) NULL, receiver_name VARCHAR(255) NULL, ur_type VARCHAR(30) NULL,
    note_no VARCHAR(50) NOT NULL, note_date DATE NOT NULL,
    note_type VARCHAR(10) NOT NULL CHECK (note_type IN ('credit','debit')),
    note_value NUMERIC(18,2) NULL, place_of_supply VARCHAR(2) NULL, rate NUMERIC(5,2) NULL,
    taxable_value NUMERIC(18,2) NOT NULL,
    igst NUMERIC(18,2) NULL DEFAULT 0, cgst NUMERIC(18,2) NULL DEFAULT 0, sgst NUMERIC(18,2) NULL DEFAULT 0, cess NUMERIC(18,2) NULL DEFAULT 0
);
CREATE TABLE compliance_schema.gst_return_exempt_supplies (
    exempt_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    description VARCHAR(255) NOT NULL, nature VARCHAR(50) NULL,
    inter_state_value NUMERIC(18,2) NULL DEFAULT 0, intra_state_value NUMERIC(18,2) NULL DEFAULT 0
);
CREATE TABLE compliance_schema.gst_return_documents_issued (
    doc_issued_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    nature_of_document VARCHAR(255) NOT NULL, sr_no_from VARCHAR(50) NULL, sr_no_to VARCHAR(50) NULL,
    total_issued INTEGER NOT NULL DEFAULT 0, cancelled INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE compliance_schema.gst_return_3b_entries (
    entry_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    section_code VARCHAR(10) NOT NULL CHECK (section_code IN ('3.1','4','5','6.1')),
    line_label VARCHAR(255) NOT NULL, line_order SMALLINT NOT NULL DEFAULT 0,
    taxable_value NUMERIC(18,2) NULL, igst NUMERIC(18,2) NULL, cgst NUMERIC(18,2) NULL, sgst NUMERIC(18,2) NULL, cess NUMERIC(18,2) NULL,
    inter_state_value NUMERIC(18,2) NULL, intra_state_value NUMERIC(18,2) NULL,
    tax_payable NUMERIC(18,2) NULL, itc_paid NUMERIC(18,2) NULL, cash_paid NUMERIC(18,2) NULL, additional_cash_required NUMERIC(18,2) NULL
);
CREATE TABLE compliance_schema.gst_return_annual_entries (
    annual_entry_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    particulars VARCHAR(255) NOT NULL, line_order SMALLINT NOT NULL DEFAULT 0,
    books_value NUMERIC(18,2) NULL, returns_value NUMERIC(18,2) NULL     -- "Difference" is derived
);
```
- Design note: 3B uses one section-coded table because the four sections are fixed small grids with different column sets; unused columns are NULL (documented in the mapping CSV). If you prefer one table per section I can split it. **Alternative (rejected unless you prefer it):** one `gst_return_sheets(filing_id, sheet_code, payload JSONB)` table — fewer tables but no typed sums for the Overview/Reconciliation.
- **Rollback:** `DROP TABLE` the six tables (new, no dependents).

### B-06 Preparation mode
```sql
ALTER TABLE compliance_schema.gst_filings
  ADD COLUMN IF NOT EXISTS preparation_mode VARCHAR(10) NULL CHECK (preparation_mode IN ('nil','online','import'));
```
- **Evidence:** `GSTPage.tsx` `prepMode` (`none|nil|online|import`; `none` = not chosen = NULL).

### B-07 Reconciliation ⟶ D7
- **Evidence:** GST `ReconRow{inv,date,gstin,party,books,portal,diff,status}`, six `RECON_TYPES`; TDS `ReconRow{voucher,date,pan,party,paid,tdsBooks,tdsChallan,ais,status}`; design doc reconciliation types.
```sql
CREATE TABLE compliance_schema.reconciliation_runs (
    run_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    module VARCHAR(5) NOT NULL CHECK (module IN ('gst','tds')),
    recon_type VARCHAR(50) NOT NULL,
    financial_year VARCHAR(20) NULL, period_from VARCHAR(20) NULL, period_to VARCHAR(20) NULL,
    source_document_id_a UUID NULL REFERENCES document_schema.documents(document_id),
    source_document_id_b UUID NULL REFERENCES document_schema.documents(document_id),
    status VARCHAR(20) NOT NULL DEFAULT 'draft',
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(), updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by UUID NULL REFERENCES core_schema.users(user_id), updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE, deleted_at TIMESTAMPTZ NULL
);
CREATE TABLE compliance_schema.gst_reconciliation_items (
    item_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    run_id UUID NOT NULL REFERENCES compliance_schema.reconciliation_runs(run_id),
    invoice_no VARCHAR(50) NULL, invoice_date DATE NULL, gstin VARCHAR(15) NULL, party_name VARCHAR(255) NULL,
    books_amount NUMERIC(18,2) NULL, portal_amount NUMERIC(18,2) NULL,
    difference NUMERIC(18,2) GENERATED ALWAYS AS (COALESCE(books_amount,0) - COALESCE(portal_amount,0)) STORED,
    match_status VARCHAR(20) NOT NULL CHECK (match_status IN ('matched','partial','mismatched','missing','duplicate')),
    remarks TEXT NULL, row_version INTEGER NOT NULL DEFAULT 1
);
CREATE TABLE compliance_schema.tds_reconciliation_items (
    item_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    run_id UUID NOT NULL REFERENCES compliance_schema.reconciliation_runs(run_id),
    voucher_no VARCHAR(100) NULL, voucher_date DATE NULL, pan VARCHAR(10) NULL, party_name VARCHAR(255) NULL,
    amount_paid NUMERIC(18,2) NULL, tds_books NUMERIC(18,2) NULL, tds_challan NUMERIC(18,2) NULL, tds_ais NUMERIC(18,2) NULL,
    match_status VARCHAR(20) NOT NULL CHECK (match_status IN ('matched','partial','mismatched','missing','duplicate')),
    remarks TEXT NULL, row_version INTEGER NOT NULL DEFAULT 1
);
```
- Status vocabulary comes from the design doc (Matched/Partially/Mismatched/Missing/Duplicate); FE uses `matched|partial|mismatched`. The ≤500 auto-match tolerance stays an application rule (not persisted) — see D7.
- **Rollback:** drop the three tables (dependent first).

### B-08 TDS section master
- **Evidence:** `TDSPage.tsx` section/rate tables (194C 2%, 194J 10%, 194I 10%, 194H ≈2%, 195/196C 10%, 206C(1) 1%, 206C(1H) 0.1%); `compliance_master.gst_rate` is GST-only.
```sql
CREATE TABLE compliance_schema.tds_section_master (
    section_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    form_type VARCHAR(5) NOT NULL CHECK (form_type IN ('24Q','26Q','27Q','27EQ')),
    section_code VARCHAR(20) NOT NULL, description VARCHAR(255) NULL,
    default_rate NUMERIC(5,2) NOT NULL, threshold_amount NUMERIC(18,2) NULL,
    effective_from DATE NOT NULL DEFAULT DATE '1900-01-01', effective_to DATE NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(), updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_tds_section_master UNIQUE (form_type, section_code, effective_from)
);
```
- **Seed data are NOT included** — rates are statutory and "~2%" for 194H in the FE is not a precise value; you must supply the authoritative rate list (open question Q-TDS).

### B-09 TDS return links
- **Evidence:** `FilingStatus` includes `in_review` (`shared/types`); `buildFormData()` minor head; `tds_returns.tan` is a bare string.
```sql
ALTER TABLE compliance_schema.tds_challans ADD COLUMN IF NOT EXISTS minor_head VARCHAR(3) NULL;
ALTER TABLE compliance_schema.tds_returns
  ADD COLUMN IF NOT EXISTS tds_configuration_id UUID NULL REFERENCES compliance_schema.tds_configurations(tds_configuration_id);
-- backfill by TAN where unambiguous
UPDATE compliance_schema.tds_returns r SET tds_configuration_id = c.tds_configuration_id
FROM compliance_schema.tds_configurations c
WHERE r.tds_configuration_id IS NULL AND c.tan_number = r.tan AND c.organization_id = r.organization_id AND c.is_deleted = FALSE;
```
- **⛔ B-09b (M008):** widen the status check (superset — no existing row can violate it)
```sql
ALTER TABLE compliance_schema.tds_returns DROP CONSTRAINT tds_returns_status_check;   -- name verified via catalog first
ALTER TABLE compliance_schema.tds_returns ADD CONSTRAINT tds_returns_status_check
  CHECK (status IN ('draft','in_review','submitted','filed'));
```
- **Rollback:** restore the 3-value check (fails if `in_review` rows exist — remediate first).
- **TAN length (10 vs 20):** *no change proposed.* Source: FE TAN regex = exactly 10 chars; DB 20 is merely wider; narrowing is destructive, widening `tds_returns.tan` is unnecessary.

### B-10 Audit structures
- **Evidence:** `AuditPage.tsx` risk table (likelihood/impact/score), materiality text, `customType: 'yes_no_na'|'text'|'tabular'`, observations carrying only `area`.
```sql
ALTER TABLE audit_schema.audit_engagements
  ADD COLUMN IF NOT EXISTS materiality_overall     NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS materiality_performance NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS materiality_trivial     NUMERIC(18,2) NULL;
ALTER TABLE audit_schema.audit_risk_assessments
  ADD COLUMN IF NOT EXISTS likelihood SMALLINT NULL CHECK (likelihood BETWEEN 1 AND 5),
  ADD COLUMN IF NOT EXISTS impact     SMALLINT NULL CHECK (impact BETWEEN 1 AND 5),
  ADD COLUMN IF NOT EXISTS risk_score NUMERIC(5,2) NULL;
ALTER TABLE audit_schema.audit_observations ADD COLUMN IF NOT EXISTS audit_area VARCHAR(100) NULL;
```
- Materiality: **blocked on business rule** (is it entered or computed from revenue per the 0.5%/75%/5% text?). Columns are proposed as nullable storage only; the FE has no input for them today (flag Q-AUD).
- **⛔ B-10b (M008):** `audit_observations.clause_id DROP NOT NULL` (observations in the FE are not tied to a clause) and widen the questionnaire type check:
```sql
ALTER TABLE audit_schema.audit_observations ALTER COLUMN clause_id DROP NOT NULL;
ALTER TABLE audit_schema.audit_questionnaires DROP CONSTRAINT audit_questionnaires_question_type_check;
ALTER TABLE audit_schema.audit_questionnaires ADD CONSTRAINT audit_questionnaires_question_type_check
  CHECK (question_type IN ('yes_no','yes_no_na','text','multiple','tabular'));
```

### B-11 Notices
- **Evidence:** `NoticesPage.tsx`/`MOCK_NOTICES`: `subject`, `sub_type`; `priority` = same domain as `severity`; `status` values `assigned|response_preparation|overdue|closed` ≈ workflow stage.
```sql
ALTER TABLE notice_schema.notices
  ADD COLUMN IF NOT EXISTS subject VARCHAR(500) NULL,
  ADD COLUMN IF NOT EXISTS notice_sub_type VARCHAR(100) NULL;
```
- **Correction to the preliminary report:** no `priority` column (it would duplicate `severity`). **Status:** keep `status` CHECK; FE status → `workflow_stage` (+ derived `overdue`). No DDL.

### B-12 Communication vocabulary ⟶ D8 (⛔ widening, in M008)
- **Evidence:** `ChannelType = internal|whatsapp|email|portal` (`mock/data.ts`), onboarding `CommMode` includes `portal`.
```sql
ALTER TABLE communication_schema.conversations DROP CONSTRAINT conversations_channel_check;
ALTER TABLE communication_schema.conversations ADD CONSTRAINT conversations_channel_check
  CHECK (channel IN ('internal','whatsapp','email','sms','portal'));
ALTER TABLE communication_schema.messages DROP CONSTRAINT messages_source_check;
ALTER TABLE communication_schema.messages ADD CONSTRAINT messages_source_check
  CHECK (source IN ('internal','whatsapp','email','portal'));
```
- `sms` is kept (existing allowed value; not removing).

### B-13 Calendar ⟶ D3
- **Evidence:** `useCalendarStore.ts` `CalendarEvent{title,description,date,startTime,endTime,type,remindMinutes,ownerId,sharedWith[],completed}`; `visibleEvents()` privacy rule.
```sql
CREATE TABLE workflow_schema.calendar_events (
    event_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    owner_user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    title VARCHAR(255) NOT NULL, description TEXT NULL,
    event_date DATE NOT NULL, start_time TIME NULL, end_time TIME NULL,
    event_type VARCHAR(30) NOT NULL, remind_minutes INTEGER NOT NULL DEFAULT 30,
    is_completed BOOLEAN NOT NULL DEFAULT FALSE,
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(), updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE, deleted_at TIMESTAMPTZ NULL
);
CREATE TABLE workflow_schema.calendar_event_shares (
    share_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    event_id UUID NOT NULL REFERENCES workflow_schema.calendar_events(event_id),
    user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    CONSTRAINT uq_calendar_event_shares UNIQUE (event_id, user_id)
);
```
- `event_type` has no CHECK (FE list `REMINDER_TYPES` is hard-coded). **Rollback:** drop both.

### B-14 Checklists ⟶ D3
- **Evidence:** `useCustomChecklists.ts` (`title → subHeads[] → items[{label,done}]`, `assignees[]`, creator), work-item checklists tied to tasks. Default packs (14) stay static (D3).
```sql
CREATE TABLE workflow_schema.checklists (
    checklist_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NULL REFERENCES core_schema.organizations(organization_id),
    task_id UUID NULL REFERENCES workflow_schema.tasks(task_id),
    scope VARCHAR(15) NOT NULL CHECK (scope IN ('custom','work_item')),
    title VARCHAR(255) NOT NULL,
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(), updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE, deleted_at TIMESTAMPTZ NULL
);
CREATE TABLE workflow_schema.checklist_sub_heads (
    sub_head_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    checklist_id UUID NOT NULL REFERENCES workflow_schema.checklists(checklist_id),
    title VARCHAR(255) NOT NULL, sort_order SMALLINT NOT NULL DEFAULT 0
);
CREATE TABLE workflow_schema.checklist_items (
    item_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    sub_head_id UUID NOT NULL REFERENCES workflow_schema.checklist_sub_heads(sub_head_id),
    label VARCHAR(500) NOT NULL, sort_order SMALLINT NOT NULL DEFAULT 0,
    is_done BOOLEAN NOT NULL DEFAULT FALSE, done_by UUID NULL REFERENCES core_schema.users(user_id), done_at TIMESTAMPTZ NULL
);
CREATE TABLE workflow_schema.checklist_assignees (
    checklist_id UUID NOT NULL REFERENCES workflow_schema.checklists(checklist_id),
    user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    PRIMARY KEY (checklist_id, user_id)
);
```

### B-15 Personal items ⟶ D3 (recommend persist; small)
```sql
CREATE TABLE workflow_schema.personal_items (
    personal_item_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    owner_user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    item_kind VARCHAR(20) NOT NULL CHECK (item_kind IN ('task','reminder','meeting','communication','document','alert')),
    title VARCHAR(255) NOT NULL, detail TEXT NULL,
    item_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE, deleted_at TIMESTAMPTZ NULL
);
```
**Not proposed (justified):** outbox table (transient hand-off; replaced by direct conversation/message creation), default checklist packs (static content), appearance preferences (device-local), onboarding draft (temporary UI state), `is_group`/`unread_count`/dashboard stats (derived).

---
# PRIORITY C — integrity, relationships, security

### C-01 / C-02 Tenant ownership + cross-tenant protection ⟶ **D1 must be approved first**
Evidence: 29 tables have no `tenant_id` (list in the inventory). `branches`, `engagements` are children of `organizations` only.
```sql
-- C-01: denormalised tenant on tables that need per-tenant codes / composite FKs
ALTER TABLE core_schema.branches    ADD COLUMN IF NOT EXISTS tenant_id UUID NULL REFERENCES core_schema.tenants(tenant_id);
ALTER TABLE core_schema.engagements ADD COLUMN IF NOT EXISTS tenant_id UUID NULL REFERENCES core_schema.tenants(tenant_id);
UPDATE core_schema.branches b    SET tenant_id = o.tenant_id FROM core_schema.organizations o WHERE o.organization_id = b.organization_id AND b.tenant_id IS NULL;
UPDATE core_schema.engagements e SET tenant_id = o.tenant_id FROM core_schema.organizations o WHERE o.organization_id = e.organization_id AND e.tenant_id IS NULL;
-- after verifying zero NULLs:
ALTER TABLE core_schema.branches    ALTER COLUMN tenant_id SET NOT NULL;
ALTER TABLE core_schema.engagements ALTER COLUMN tenant_id SET NOT NULL;

-- C-02: composite FKs (NOT VALID first so existing rows are validated separately)
ALTER TABLE core_schema.organizations ADD CONSTRAINT uq_organizations_org_tenant UNIQUE (organization_id, tenant_id);
ALTER TABLE core_schema.branches ADD CONSTRAINT fk_branches_org_tenant
  FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id) NOT VALID;
ALTER TABLE core_schema.branches VALIDATE CONSTRAINT fk_branches_org_tenant;
-- same pattern: engagements, gst_registrations, tds_configurations, vendors, tasks, documents, notices, audit_engagements, user_organizations
```
- **Shared-client safety:** if you tell me clients can be shared across CA-firm tenants (Q-D1), C-01/C-02 are **dropped from the plan** because they would make that impossible.
- **Rollback:** drop the FKs/unique/columns. **Validation:** `SELECT count(*) FROM core_schema.branches b JOIN core_schema.organizations o USING (organization_id) WHERE b.tenant_id <> o.tenant_id;` must be 0.
- **RLS:** *not* proposed for implementation — it is a separate architectural decision (Decision Register D1b). I cannot confirm that application-level tenant filtering exists (backend not provided).

### C-03 Refresh-token hashing (⟶ backend dependency)
- Evidence: `core_schema.user_sessions.refresh_token TEXT NOT NULL UNIQUE`; FE uses `POST /auth/refresh` (`shared/api/client.ts`).
```sql
ALTER TABLE core_schema.user_sessions ADD COLUMN IF NOT EXISTS refresh_token_hash CHAR(64) NULL;   -- SHA-256 hex
CREATE UNIQUE INDEX uq_user_sessions_refresh_hash ON core_schema.user_sessions (refresh_token_hash) WHERE refresh_token_hash IS NOT NULL;
-- backfill (pgcrypto is already installed):
UPDATE core_schema.user_sessions SET refresh_token_hash = encode(digest(refresh_token, 'sha256'), 'hex') WHERE refresh_token_hash IS NULL;
```
- **Later, separate approval (⛔):** make `refresh_token` nullable then drop it once the backend stores/reads only the hash. Rotation (`revoked_at` already exists) is a backend behaviour. Raw tokens must never be logged. I do not claim the backend currently rotates tokens.

### C-04 Subscription ↔ plan link
```sql
ALTER TABLE billing_schema.subscriptions ADD COLUMN IF NOT EXISTS plan_id UUID NULL REFERENCES billing_schema.subscription_plans(plan_id);
UPDATE billing_schema.subscriptions s SET plan_id = p.plan_id FROM billing_schema.subscription_plans p WHERE p.name = s.plan_name AND s.plan_id IS NULL;
```
- Evidence is thin (Settings shows `firm.plan` only; design doc mentions plan names/units). Low priority; additive.

### C-05 Missing FKs
```sql
ALTER TABLE core_schema.onboarding_status ADD CONSTRAINT fk_onboarding_status_owner FOREIGN KEY (onboarding_owner) REFERENCES core_schema.users(user_id) NOT VALID;
ALTER TABLE audit_schema.audit_templates ADD CONSTRAINT fk_audit_templates_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id) NOT VALID;
ALTER TABLE audit_schema.audit_templates ADD CONSTRAINT fk_audit_templates_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id) NOT VALID;
-- then VALIDATE CONSTRAINT each after the orphan check
```
- Orphan check: `SELECT count(*) FROM core_schema.onboarding_status s LEFT JOIN core_schema.users u ON u.user_id = s.onboarding_owner WHERE s.onboarding_owner IS NOT NULL AND u.user_id IS NULL;`

### C-06 Items deliberately not changed (with reason)
- `users.password_hash`, `portal_credentials.encrypted_password`: types already correct; encryption/key management is backend.
- `organizations.aadhaar_number` (sensitive): masking/encryption policy needed (Q-SEC) — no DDL until decided.
- Cascade behaviour: all FKs default to `NO ACTION`; combined with soft deletes this is consistent. No `ON DELETE CASCADE` proposed (avoids silent data loss).
- Format CHECKs (PAN/TAN/pincode regex): FE already validates; adding DB checks over unknown data risks failing migrations — deferred, optional with `NOT VALID`.

---
# PRIORITY D — uniqueness and indexes

### D-01 Per-tenant uniqueness ⟶ **D1 approval + duplicate remediation**
Evidence: all UNIQUEs are global (inventory §constraints). Plan = *add* tenant-scoped partial unique indexes, run both in parallel, then (separate approval) drop the global constraints.
| Table | New unique (partial `WHERE is_deleted = FALSE`) | Old global constraint (dropped only after approval) |
|---|---|---|
| organizations | (tenant_id, pan_number), (tenant_id, cin_number), (tenant_id, llpin) | uq_organizations_pan_number / cin_number / llpin |
| branches | (tenant_id, branch_code), (tenant_id, gstin) | uq_branches_branch_code / gstin |
| gst_registrations | (tenant_id, gstin_number) | uq_gst_registrations_gstin_number |
| tds_configurations | (tenant_id, tan_number) | uq_tds_configurations_tan_number |
| vendors / engagements / tasks / documents / audit_engagements / custom_audit_clauses / audit_observations | (tenant_id, <code column>) | uq_<table>_<code> |
| users | (tenant_id, employee_code) | uq_users_employee_code |
| **kept global** | `users.email` (login payload has no tenant, `LoginPage.tsx`), `users.mobile`, `tenants.*`, `user_sessions.refresh_token`, `hsn_sac_master.code` | — |

Pre-check pattern (example): `SELECT tenant_id, pan_number, count(*) FROM core_schema.organizations WHERE pan_number IS NOT NULL AND is_deleted = FALSE GROUP BY 1,2 HAVING count(*) > 1;` — non-empty result blocks the step; remediation options (merge/soft-delete/renumber) are chosen by you per row.
Existing DB duplicates across tenants cannot exist today (global unique), so **adding the tenant-scoped indexes cannot fail on current data**; only the later drop of the global constraints changes behaviour.

### D-02 Natural-key uniques (additive; pre-check each for duplicates)
```sql
CREATE UNIQUE INDEX uq_notification_prefs ON workflow_schema.notification_preferences (user_id, event_type, channel);
CREATE UNIQUE INDEX uq_system_settings ON system_schema.system_settings (scope, COALESCE(tenant_id, '00000000-0000-0000-0000-000000000000'::uuid), key);
CREATE UNIQUE INDEX uq_conv_participants ON communication_schema.conversation_participants (conversation_id, user_id);
CREATE UNIQUE INDEX uq_doc_versions ON document_schema.document_versions (document_id, version_number);
CREATE UNIQUE INDEX uq_audit_stages ON audit_schema.audit_stages (audit_engagement_id, stage_name);
CREATE UNIQUE INDEX uq_audit_clauses_no ON audit_schema.audit_clauses (audit_engagement_id, clause_number) WHERE is_deleted = FALSE;
```

### D-03 Index set — each tied to an observed query pattern
(All `CREATE INDEX CONCURRENTLY IF NOT EXISTS`; outside a transaction.)
| Index | Table | Frontend/query justification |
|---|---|---|
| (tenant_id, status, due_date) | workflow_schema.tasks | WorkCenter filters by status & due range; Dashboard overdue/upcoming (`DashboardPage.tsx`, `WorkCenterPage.tsx`) |
| (assigned_to, status) | tasks | "My tasks"/assignee filter, personal card |
| (organization_id) | tasks | company filter / client detail |
| (user_id) | task_assignees | assignee filter after B-02 |
| (user_id, is_read, created_at DESC) | notifications | 60-second alert poll `AppShell.tsx` |
| (entity_type, entity_id, created_at DESC) | security_schema.activity_logs | `GET /clients/{id}/activity` |
| (tenant_id, is_active) | organizations | Clients list active/inactive filter |
| (tenant_id, role_id) | users | Users page lists/filters by role |
| (gst_registration_id, financial_year, tax_period) | gst_filings | GST Returns flow (Client→GSTIN→FY→Month→Type) |
| (tenant_id, filing_status, due_date) | gst_filings | Overview/pending counts |
| (organization_id) | gst_registrations | Client → GSTIN dropdown |
| (organization_id, financial_year, quarter, form_type) | tds_returns | TDS Returns flow (Client→Quarter→Form) |
| (tds_return_id) | tds_challans, tds_deductee_details | return detail load |
| (filing_id) | each gst_return_* table | sheet load (one query per sheet) |
| (run_id) | gst/tds_reconciliation_items | recon load |
| (tenant_id, organization_id, financial_year, audit_type) | audit_engagements | Audit engagement selector + FY |
| (audit_engagement_id, status) | audit_observations | observation filters |
| (audit_engagement_id) | audit_working_papers, audit_evidence, audit_risk_assessments | stage tabs |
| (tenant_id, status, response_due_date) | notice_schema.notices | notice register/overdue |
| (user_id) | conversation_participants | "my conversations" |
| (tenant_id, organization_id) | conversations | client communication filter (`?client=`) |
| (tenant_id, organization_id, document_category, financial_year) | document_schema.documents | Documents filters (client/category/FY) |
| (request_id) | document_request_items | task document checklist |
| (owner_user_id, event_date) / (user_id) | calendar_events / calendar_event_shares | month view by owner/shared |
| (tenant_id, subscription_status) | subscriptions | Settings subscription card |
| (user_id) WHERE is_active | user_sessions | Active Sessions UI (placeholder today) |

Explicitly **not** indexed now: every remaining FK column (no FE query evidence; revisit with backend query logs), free-text search columns (search is client-side today), JSONB columns.

---
## Verification plan (Stage 11–12, only after your approval *and* a named test database)
Environment observation: PostgreSQL 18 client/server binaries exist under `/Library/PostgreSQL/18/bin` on this Mac. **I have not started or connected to any server.** To proceed I need you to authorise creating a throw-away database (e.g. `auditlens_phase2_test`) on a server you name.
1. Create empty DB → run `POSTRE SQL TABLES AUDIT.sql` → compare catalog to the inventory (77 tables, 1,277 columns).
2. Query `pg_constraint` for the auto-generated CHECK names used in B-09b/B-10b/B-12.
3. Run M001→M012; inspect schema; run integrity checks (orphans, NULLs, duplicates).
4. Representative inserts/updates per module; FK/CHECK negative tests; cross-tenant insert must fail (C-02); uniqueness behaviour (D-01).
5. Run rollbacks in reverse order; re-apply forward; confirm identical catalog.
6. Record exact commands and outputs in `AuditLens_Migration_Verification.md`. Backend/CRUD regression cannot be performed (backend not provided).

## Open items that block finalising this plan
See `AuditLens_Decision_Register.md` — items needing your business input: D1 (ownership model), D2, D3, D4, D8 (phone), D9, D10, DX2, DX3, Q-TDS, Q-AUD, Q-SEC.



---
# PART 2 (ADDENDUM) — Communication, Document Storage & Integrity  ·  PROPOSED, NOT APPROVED, NOT EXECUTED
Depends on M001–M011 already approved/verified. New migrations: **M013** (communication), **M014** (document storage). Evidence and caveats: `AuditLens_Communication_Storage_Architecture.md`, `AuditLens_Document_Storage_Architecture.md`, `AuditLens_AWS_Parquet_PostgreSQL_Mapping.md`. The frontend has **no** S3/Parquet/upload code, so F-items and E-02 are *architecture-driven* (your brief), marked ◆.

## M013 — Communication (Priority B/C)
| ID | Pri | Existing | Proposed | FE / API reference | Impact / compat | Validation |
|---|---|---|---|---|---|---|
| E-01 | B | `messages` lacks fields | add `subject VARCHAR(500)`, `external_ref VARCHAR(255)`, `sender_name VARCHAR(255)` (all NULL) | `MessageExt.subject/external_ref/sender_name` | additive | columns exist |
| E-06 | B | no group flag | `conversations.is_group BOOLEAN NOT NULL DEFAULT FALSE` | `Thread.is_group`, `createThread{is_group}` | additive; existing rows = FALSE | |
| E-03 ◆ | B | `messages.is_read` single flag | `conversation_participants.last_read_at TIMESTAMPTZ NULL` | `ThreadExt.unread_count` (per user) — **needs D17** | additive | |
| E-02 ◆ | C | no `tenant_id` on messages/participants/attachments | add + backfill + composite FKs | your §11.5 | backfill from `conversations.tenant_id`; VALIDATE aborts on cross-tenant rows | see below |
| E-04 | C | attachment may have neither document nor name | CHECK + partial unique `(message_id, document_id)` + indexes | `attachments[{name,size}]` | pre-check for violating rows | |
| E-05 | – | `file_url` | **no change**; never store presigned URLs | — | — | — |

```sql
-- M013 (one transaction)
BEGIN;
ALTER TABLE communication_schema.messages
  ADD COLUMN IF NOT EXISTS subject      VARCHAR(500) NULL,
  ADD COLUMN IF NOT EXISTS external_ref VARCHAR(255) NULL,
  ADD COLUMN IF NOT EXISTS sender_name  VARCHAR(255) NULL;
ALTER TABLE communication_schema.conversations ADD COLUMN IF NOT EXISTS is_group BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE communication_schema.conversation_participants ADD COLUMN IF NOT EXISTS last_read_at TIMESTAMPTZ NULL;   -- E-03 (D17)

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

-- E-04
SELECT pg_temp.assert_none('SELECT 1 FROM communication_schema.message_attachments WHERE document_id IS NULL AND file_name IS NULL', 'attachments with neither document nor file name');
ALTER TABLE communication_schema.message_attachments ADD CONSTRAINT ck_attachment_has_target CHECK (document_id IS NOT NULL OR file_name IS NOT NULL);
SELECT pg_temp.assert_none('SELECT 1 FROM communication_schema.message_attachments WHERE document_id IS NOT NULL GROUP BY message_id, document_id HAVING count(*) > 1', 'same document attached twice to one message');
CREATE UNIQUE INDEX uq_attachment_message_document ON communication_schema.message_attachments (message_id, document_id) WHERE document_id IS NOT NULL;
COMMIT;
-- indexes (run outside a transaction, with M012-style CONCURRENTLY):
-- CREATE INDEX CONCURRENTLY ix_attachments_message  ON communication_schema.message_attachments (message_id);
-- CREATE INDEX CONCURRENTLY ix_attachments_document ON communication_schema.message_attachments (document_id) WHERE document_id IS NOT NULL;
```
Pre-requisite: `pg_temp.assert_none` helper (defined at the top of the forward file) must exist in the session. Rollback: drop the added constraints/indexes, then the added columns (`tenant_id`, `last_read_at`, `is_group`, `subject`, `external_ref`, `sender_name`) — data in them is lost.
Caution: existing single-column FKs stay (redundant but harmless).

## M014 — Document storage (Priority B/C, ◆ architecture-driven)
| ID | Proposed | Notes |
|---|---|---|
| F-01 ◆ | `documents`: `storage_provider VARCHAR(10)`, `storage_region VARCHAR(30)`, `storage_bucket VARCHAR(63)`, `storage_version_id VARCHAR(255)`, `checksum_sha256 CHAR(64)`; CHECKs; partial unique `(storage_bucket, file_path)` | object key = existing `file_path` (**D12**); nullable, no backfill |
| F-02 ◆ | same five columns on `document_versions` | one S3 object per version |
| F-03 | `gst_filings.import_document_id`, `tds_returns.fvu_document_id` (nullable FK → documents) | FE import/FVU files per filing |
```sql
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
ALTER TABLE compliance_schema.gst_filings ADD COLUMN IF NOT EXISTS import_document_id UUID NULL REFERENCES document_schema.documents(document_id);
ALTER TABLE compliance_schema.tds_returns ADD COLUMN IF NOT EXISTS fvu_document_id    UUID NULL REFERENCES document_schema.documents(document_id);
COMMIT;
```
Rollback: drop the constraints/indexes, then the columns (data lost). No presigned URL or credential is stored anywhere.

## NOT proposed (explicit)
Parquet metadata table (no evidence; conditional draft only), generic `document_links`, message reply/edit/delete columns, MongoDB anything, RLS, message-body migration between stores.

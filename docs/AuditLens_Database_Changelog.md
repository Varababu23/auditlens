# AuditLens — Database Changelog & Modification Tracker

> **Purpose:** Chronological daily log (with date, time, author/source, affected schemas/tables, and rollback/re-seed notes) of every structural, migration, and data-lifecycle change to the AuditLens PostgreSQL database.
>
> **Rule:** Add a new dated section at the top whenever any DDL change, migration, seed change, bulk cleanup, or data fix is applied or prepared.

---

## Entry Template (Copy for New Daily Updates)

```markdown
## YYYY-MM-DD — HH:MM IST | <Short Title>
- **Type:** Schema / Migration / Data Cleanup / Seed / Hotfix
- **Environment:** Local / Staging / Production (`<host>:<port>/<db>`)
- **Summary:** What changed and why.
- **Affected Schemas / Tables:** List schemas/tables affected.
- **Scripts / Files:** Links to SQL/Python scripts run.
- **Verification & Backup:** Backup file name, row counts before/after, FK/integrity check result.
- **Rollback / Re-apply Notes:** How to undo or re-seed if needed.
```

---

## 2026-12-18 — 01:00 IST | Custom All-in-One Mock Seed Script (`PLATFORM` + `ACER` + `HP`)
- **Type:** Seed (Development / QA)
- **Summary:** Created a single self-contained mock seed script with 1 Platform Owner (`Thrinethra`), 2 CA firms (`Acer Private Ltd` / `ACER` and `HP Private Ltd` / `HP`), and an exact 1 Super Admin -> 3 Admins -> 2 Articles/Admin (6 Articles) -> 3 Clients/Article (18 Clients + 18 Client Logins) hierarchy per firm.
- **Totals Seeded:**
  - `3` tenants (`PLATFORM`, `ACER`, `HP`), `4` financial years (`2025-26`, `2026-27` per firm), `2` `Enterprise` subscriptions (`100` PAN capacity, `100` user seats, `18` `used_units` each), `4` communication `channel_settings`, `2` `platform_schema.firm_infrastructure` rows (auto-created by trigger).
  - `57` total users: `1` Platform Owner (`pla_001`), `2` Super Admins (`sup_001..002`), `6` Admins (`adm_001..006`), `12` Articles (`art_001..012`), `36` Client Logins (`cli_001..036`).
  - `36` fully onboarded clients (`organizations`, `branches`, `organization_addresses`, `organization_contacts`, `organization_registrations` [PAN/GST/TAN], `onboarding_status`, `billing_schema.pan_ledger`, `compliance_schema.gst_registrations`, `compliance_schema.tds_configurations`, `core_schema.user_organizations`).
- **Safety Fix Applied:** Replaced blind `setval(..., 1, false)` with per-table sequence alignment so pre-existing rows in `core_schema.roles` and `billing_schema.subscription_plans` never collide with `next_id()`.
- **Scripts / Files Added:**
  - [database/seed/AuditLens_Custom_Seed.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/seed/AuditLens_Custom_Seed.sql)
- **Default Dev Passwords:** `super@123` (`platform_owner`, `super_admin`), `admin@123` (`admin`), `article@123` (`article`), `client@123` (`client`).
- **Rollback / Re-apply Notes:** Run [database/by_schema/14_cleanup_mock_data.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/14_cleanup_mock_data.sql) (set `_keep_tenant_codes := '{}'`) to wipe cleanly before re-running.

---

## 2026-12-18 — 00:14 IST | Schema-Wise Database Reorganization & Changelog Setup
- **Type:** Schema Organization & Documentation
- **Summary:** Reorganized the full database DDL (`AuditLens_Create_All.sql`, 11 schemas, 111 tables, 1,247 DDL blocks) into clean schema-wise ordered files under `database/by_schema/`, and created this daily changelog tracker.
- **Why:** Replace fragmented historical migration numbering (`010_baseline_tables.sql`, `060_file_storage_M017.sql`, etc.) with a predictable schema-by-schema layout (`00_extensions_and_schemas.sql` → `01_core_schema.sql` … `11_platform_schema.sql` → `12_cross_schema_constraints_and_triggers.sql`) while keeping existing migration files untouched for backward compatibility.
- **Cross-Schema Dependency Design:**
  - `01_core_schema.sql` runs first after `00_extensions_and_schemas.sql` because all other schemas reference `core_schema.next_id()` in primary-key defaults.
  - Intra-schema foreign keys and intra-schema triggers remain inside each `01..11` file.
  - Cross-schema foreign keys (275 FKs) and the cross-schema trigger `trg_firm_infrastructure_default` (`core_schema.tenants` → `platform_schema.fn_firm_infrastructure_default()`) live in `12_cross_schema_constraints_and_triggers.sql` to resolve mutual cross-schema cycles (`core_schema` ↔ `document_schema` ↔ `communication_schema` ↔ `workflow_schema` ↔ `audit_schema`).
- **Scripts / Files Added:**
  - [database/by_schema/README.md](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/README.md)
  - `database/by_schema/00_extensions_and_schemas.sql` through `12_cross_schema_constraints_and_triggers.sql`
  - [database/by_schema/13_check_mock_data.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/13_check_mock_data.sql)
  - [database/by_schema/14_cleanup_mock_data.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/14_cleanup_mock_data.sql)
  - [docs/AuditLens_Database_Changelog.md](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/docs/AuditLens_Database_Changelog.md)
- **Verification:** Verified all 1,247 DDL blocks from `database/full/AuditLens_Create_All.sql` are preserved 1:1 across `00`–`12`.

---

## 2026-12-17 — 18:37–19:02 IST | Full Mock Data Audit, Detection & Cleanup Scripts
- **Type:** Data Cleanup, Verification & Audit
- **Environment:** `Audit_lens` PostgreSQL (`192.168.29.49:5433`, reviewed via repository + user pgAdmin execution)
- **Summary:** Audited all 111 tables and mock-data generators (`database/seed/AuditLens_Sample_Data.sql`, `backend/scripts/add_sample_firms.py`, `POST /api/v1/auth/seed-demo`). Prepared read-only mock detection and safe FK-ordered cleanup scripts.
- **Mock Data Lifecycle Actions Documented:**
  1. **Backup before cleanup:**
     ```powershell
     pg_dump -h 192.168.29.49 -p 5433 -U postgres -d Audit_lens -Fc -f auditlens_pre_cleanup.dump
     ```
  2. **Detect mock / seed / placeholder data (pgAdmin & `psql` safe):**
     Run [13_check_mock_data.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/13_check_mock_data.sql) — single `SELECT` query using `query_to_xml` (avoids `SQL state: 25006` in `BEGIN READ ONLY` and `25P02` in pgAdmin) scanning all 111 tables for `DEMO`, `LOTUS`, `BANYAN`, `T3`, `*.demo`, `*.example`, `*.test`, `DOC-SAMPLE-*`, `SAMPLE-ARN-*`, `SAMPLE-ACK-*`, `SAMPLE/*`, `NEFT-SAMPLE-*`, `Sample Bank`, `Sample browser`, `192.0.2.10`, and `gAAAAA-sample*`.
  3. **Delete entire mock data (FK topological order):**
     Run [14_cleanup_mock_data.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/14_cleanup_mock_data.sql) (defaults `_keep_tenant_codes := ARRAY['PLATFORM']`, `_keep_plans := true` so `core_schema.roles`, `PLATFORM` owner, and `subscription_plans` remain functional).
  4. **Full reset including `PLATFORM` / `subscription_plans` / `roles` (when emptying to 0 rows across all 111 tables):**
     Observed remaining rows on `Audit_lens` after firm cleanup:
     - `billing_schema.subscription_plans` (2), `core_schema.roles` (5), `core_schema.tenants` (1 — `PLATFORM`), `core_schema.users` (1 — `platform_owner`), `core_schema.user_sessions` (8), `security_schema.activity_logs` (3).
     - Order to wipe those cleanly: clear `reports_to`/`created_by`/`updated_by` on `users`, `tenants`, `roles` → `DELETE` `activity_logs` → `user_sessions` → `users` → `tenants` → `subscription_plans` → (optional) `roles`.
     - **Important:** Re-create roles (`super_admin`, `admin`, `article`, `client`, `platform_owner`), run `backend/scripts/platform_owner.py`, and add active plans before creating firms/users; set `ENV=production` in `backend/.env` to disable `/api/v1/auth/seed-demo`.
  5. **Re-adding mock/sample data (Dev / QA environments only):**
     - **Baseline sample firm (`DEMO`, 615+ connected rows across 111 tables):**
       Run `database/seed/AuditLens_Sample_Data.sql` on an empty database (`psql "<DATABASE_URL>" -v ON_ERROR_STOP=1 -f database/seed/AuditLens_Sample_Data.sql`).
     - **Generate sample S3 files & Parquet chat archives for `DEMO`:**
       `cd backend && .venv/bin/python scripts/store_sample_files.py`
     - **Add 2 extra sample firms (`LOTUS`, `BANYAN` with S3 files):**
       `cd backend && .venv/bin/python scripts/add_sample_firms.py --go` (credentials saved to `backend/.env.sample_firms`).
     - **Minimal dev login seeding (4 `DEMO` users when `core_schema.users` is empty and `ENV=development`):**
       `POST /api/v1/auth/seed-demo` (`app/modules/auth/service.py`).
- **Known Database / Codebase Gaps Logged:**
  - `backend/scripts/setup_database.py` still checks 10 schemas / 100 tables instead of 11 schemas / 111 tables.
  - No baseline migration populates `core_schema.roles` or `billing_schema.subscription_plans` independently of `AuditLens_Sample_Data.sql`.
  - `compliance_schema.gst_reconciliation_items` has edit/auto-match APIs while `tds_reconciliation_items` is read-only.
  - `compliance_schema.gst_filings` summary totals are not auto-rolled up on row edits; `GSTR-7` is missing from `BY_TYPE` in `backend/app/modules/compliance/gst.py`.

---

## Historical Migration Log (Baseline through 2026-12-15)

| Date & Time | Migration / Milestone | Summary of Database Changes | Source File |
|---|---|---|---|
| **2026-12-08 16:37 IST** | Baseline + M001–M015 | Initial 10 schemas (`core`..`system`), baseline tables, core fixes (`M001–M011`), performance indexes (`M012`), communication & document storage (`M013–M015`). | `000_schemas.sql` – `040_indexes_M012_run_outside_transaction.sql` |
| **2026-12-10 11:41 IST** | M016–M020 | Added GST/TDS/Audit compliance structures (`M016`), S3 file storage columns & partial uniques (`M017`), tenant/client/audit cross-link integrity FKs & lookup indexes (`M018`), `users.reports_to` for article→CA hierarchy (`M019`), and sequential UUID counter IDs `00000000-0000-0000-0000-000000000001…` via `core_schema.next_id()` (`M020`). | `050_gst_tds_audit_M016.sql` – `090_simple_ids_M020.sql` |
| **2026-12-12 01:14 IST** | M021–M026 + Full DDL | Audit questionnaire notes (`M021`); role-based `employee_code` trigger `give_role_id` (`M022`); `core_schema.financial_years` & S3 folder keys (`M023`); internal/external communication channels, delivery tracking & access log (`M024`); SaaS control plane `platform_schema`, `pan_ledger`, `subscription_history`, `payments`, `user_invitations`, tenant lifecycle trigger (`M025`); MFA table `core_schema.user_mfa` (`M026`). Consolidated into `AuditLens_Create_All.sql` (11 schemas, 111 tables). | `100_checklist_notes_M021.sql` – `150_mfa_M026.sql`, `full/AuditLens_Create_All.sql` |
| **2026-12-14 18:14 IST** | Seed & S3 Alignment | Updated `database/seed/AuditLens_Sample_Data.sql` for all 111 tables + `add_sample_firms.py` / `store_sample_files.py`. | `seed/AuditLens_Sample_Data.sql` |
| **2026-12-15 11:24 IST** | Repository Snapshot | Consolidated repository initial commit with docs, backend, frontend, and migrations `M001–M026`. | `README.md`, `AuditLens_Database_Documentation_2026-12-12.md` |

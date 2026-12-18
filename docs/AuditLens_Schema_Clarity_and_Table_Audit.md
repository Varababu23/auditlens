# AuditLens — Schema Clarity & Table Relevance Audit

> **Database Totals (from `database/by_schema/`):** **11 schemas**, **111 tables**  
> **Backend Code Usage Scan (`backend/app/`):** **83** tables actively referenced in backend modules; **28** tables have `0` references in `backend/app/` (verified against `01_core_schema.sql`–`11_platform_schema.sql`).

---

## 1. Schema-by-Schema Overview

| Order | File | Schema | Tables | Active in App | App Refs = 0 | Core Responsibility |
|---|---|---|---:|---:|---:|---|
| 1 | [01_core_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/01_core_schema.sql) | `core_schema` | 19 | 16 | 3 | Multi-tenant foundation: firms (`tenants`), financial years, RBAC (`roles`, `users`, `user_permissions`, `user_sessions`, `user_mfa`, `user_invitations`), client companies (`organizations`, `branches`, addresses, contacts, registrations, onboarding, `engagements`, `user_organizations`) + `next_id()` sequence generator. |
| 2 | [02_workflow_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/02_workflow_schema.sql) | `workflow_schema` | 18 | 17 | 1 | Operations & tasks: `tasks`, assignees, status history, extensions, reminders, `checklists` / sub-heads / items / assignees, `calendar_events` / shares, `comments`, `queries`, `approval_requests`, `pending_actions`, `notifications`, `personal_items`. |
| 3 | [03_audit_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/03_audit_schema.sql) | `audit_schema` | 14 | 10 | 4 | Statutory/tax/internal audit lifecycle: `audit_engagements`, `audit_stages`, `audit_risk_assessments`, `audit_clauses`, `audit_questionnaires`, `audit_questionnaire_responses`, `audit_working_papers`, `audit_evidence`, `audit_observations`, `audit_sign_offs`. |
| 4 | [04_compliance_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/04_compliance_schema.sql) | `compliance_schema` | 27 | 19 | 8 | GST & TDS compliance: `gst_registrations`, `gst_filings` + return line tables (`b2b`, `b2cl`, `b2cs`, `cdnr`, `cdnur`, `exemp`, `hsn`, `docs`, `3b`, `annual`), `tds_configurations`, `tds_returns`, `tds_challans`, `tds_deductee_details`, `reconciliation_runs` + GST/TDS reconciliation items, `portal_credentials`. |
| 5 | [05_document_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/05_document_schema.sql) | `document_schema` | 8 | 6 | 2 | S3 file metadata & Parquet tracking: `documents`, `document_versions`, `document_requests`, `document_request_items`, `parquet_files`, `parquet_record_refs`. |
| 6 | [06_communication_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/06_communication_schema.sql) | `communication_schema` | 7 | 7 | 0 | Internal & client messaging: `conversations`, `conversation_participants`, `messages`, `message_attachments`, `channel_settings` (WhatsApp/Email), `reminder_log`, `access_log`. *(100% of tables used)* |
| 7 | [07_notice_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/07_notice_schema.sql) | `notice_schema` | 3 | 1 | 2 | Tax/regulatory notices: `notices` (active) plus sub-tables `notice_responses` and `notice_workflow_history`. |
| 8 | [08_billing_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/08_billing_schema.sql) | `billing_schema` | 6 | 6 | 0 | SaaS plans & PAN metering: `subscription_plans`, `subscriptions`, `subscription_history`, `subscription_invoices`, `payments`, `pan_ledger`. *(100% of tables used)* |
| 9 | [09_security_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/09_security_schema.sql) | `security_schema` | 2 | 1 | 1 | Audit trail: `activity_logs` (active) and `audit_logs` (unused). |
| 10 | [10_system_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/10_system_schema.sql) | `system_schema` | 5 | 0 | 5 | Deferred platform/system automation scaffolding: `email_templates`, `report_templates`, `report_instances`, `scheduled_jobs`, `system_settings`. |
| 11 | [11_platform_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/11_platform_schema.sql) | `platform_schema` | 2 | 0 | 2 | Control-plane infrastructure metadata (M025): `firm_infrastructure` (auto-populated by DB trigger `trg_firm_infrastructure_default` on firm insert) and `infrastructure_checks`. |

---

## 2. Are Any Tables Irrelevant? (Audit of All `28` Unreferenced Tables)

Tables with `0` references in `backend/app/` fall into **3 clear categories**:

### Category A — Directly Superseded / Redundant Today (`3` tables)
These overlap with newer mechanisms already live in the codebase and are **not needed by current application code**:
1. **`document_schema.document_folders`**
   - *Why redundant:* Replaced by code-generated S3 keys in [keys.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/keys.py) (`AuditLens/{Firm}/{FY|common}/{role|clients}/{Owner}/documents/{module}/`) backed by `storage_folder` columns on `tenants`, `users`, and `organizations`, plus [create_folders.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/scripts/create_folders.py).
2. **`security_schema.audit_logs`**
   - *Why redundant:* Duplicates `security_schema.activity_logs`, which is the single active audit trail written by `app/core/audit.py`.
3. **`audit_schema.audit_clause_responses`**
   - *Why currently redundant:* Audit clause tracking currently updates `audit_schema.audit_clauses` (`app=2`) directly; no endpoint reads or writes `audit_clause_responses`.

*(Note: `document_schema.document_folders` and `security_schema.audit_logs` are safe candidates to ignore or deprecate in a future cleanup migration if you want a leaner schema, though keeping DDL unchanged preserves 100% compatibility with existing migrations and `AuditLens_Sample_Data.sql`.)*

---

### Category B — Populated by DB Trigger or Scripts, Not Yet Wired in API (`4` tables)
Not irrelevant — they support DB automation, seed data, or background worker design:
- **`platform_schema.firm_infrastructure`** — Automatically populated by `trg_firm_infrastructure_default` whenever a tenant (`<> 'PLATFORM'`) is created (M025 control-plane hosting table for managed vs BYO-AWS/DB firms).
- **`core_schema.organization_bank_accounts`** — Seeded in sample data; client bank details UI/API is not wired yet.
- **`compliance_schema.vendors`** — Seeded in sample data; TDS vendor master UI/API is not wired yet.
- **`document_schema.file_processing_jobs`** — Referenced by storage maintenance/seed scripts; background file-scan worker queue is not yet wired into `backend/app/`.

---

### Category C — Deferred / Future-Module Scaffolding (`21` tables)
Created in baseline/M025 migrations for upcoming screens, master lookups, and reporting/automation, with **no backend endpoints yet**:
- **`core_schema` (2):** `client_notes`, `key_management_persons` (client KYC/directors UI not built yet)
- **`workflow_schema` (1):** `notification_preferences` (user notification toggles UI not built yet)
- **`audit_schema` (3):** `audit_templates`, `custom_audit_clauses`, `organization_clause_configurations` (custom audit template/clause library not built yet)
- **`compliance_schema` (7):** `compliance_master`, `gst_challans`, `gst_tds_challans`, `hsn_sac_master`, `organization_filing_configurations`, `tds_section_master`, `tds_transactions` (statutory masters & challan/transaction detail modules deferred)
- **`notice_schema` (2):** `notice_responses`, `notice_workflow_history` (`notice_schema.notices` handles notices today; normalized response/history sub-tables are not wired yet)
- **`system_schema` (5):** `email_templates`, `report_templates`, `report_instances`, `scheduled_jobs`, `system_settings` (entire schema is reserved for future reporting/cron/template configuration screens)
- **`platform_schema` (1):** `infrastructure_checks` (logs BYO-DB / BYO-AWS connection checks once control-plane UI/endpoints are added)

---

## 3. Summary Recommendation
1. **Keep the database structure intact for now** — `83` of `111` tables are active today, `25` represent intentional scaffolding/control-plane/seed structures, and only **`3` tables (`document_schema.document_folders`, `security_schema.audit_logs`, `audit_schema.audit_clause_responses`)** are genuinely superseded by active replacements (`keys.py` S3 folders, `activity_logs`, `audit_clauses`).
2. **Do not drop any table without a planned migration** because cross-schema foreign keys in [12_cross_schema_constraints_and_triggers.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/12_cross_schema_constraints_and_triggers.sql) reference several of these tables (`report_instances.document_id`, `notice_responses.document_id`, etc.).

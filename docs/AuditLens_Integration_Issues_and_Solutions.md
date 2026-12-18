# AuditLens — Full-Stack Integration Issues, Root Causes & Solutions

> **Scope:** Full-stack audit of connections across **Frontend (`frontend/src`) ↔ Backend (`backend/app`) ↔ PostgreSQL (`database/by_schema`) ↔ AWS S3 (`app/core/storage`)**  
> **Date:** `2026-12-18`  
> **Total Issues Identified:** **`9`** *(**Issue #6 is resolved** as of `2026-12-18 17:15 IST`; Issues #1–#5 and #7–#9 remain documented remediation items.)*

---

## Executive Summary Matrix

| # | Issue | Connection Affected | Impact / Severity | Target Files / Tables |
|---:|---|---|---|---|
| 1 | `GSTPage.tsx` has no S3 upload/download wiring | Frontend ↔ Backend ↔ S3 | **High** (module files blocked in UI) | `GSTPage.tsx`, `compliance.ts`, `compliance/router.py`, `gst.py` |
| 2 | `TDSPage.tsx` has no S3 upload/download integration | Frontend ↔ Backend ↔ S3 | **High** (module files blocked in UI) | `TDSPage.tsx`, `compliance.ts`, `compliance/router.py`, `tds.py` |
| 3 | Compliance, Onboarding, Logo & Notice `*_document_id` / `logo_path` FK columns never written | Backend ↔ PostgreSQL | **High** (files exist in S3/`documents`, unlinked from filings/registrations) | `compliance_schema.*`, `core_schema.*`, `notice_schema.*` |
| 4 | `DocumentsPage.tsx` Templates & Checklists load static `frontend/public/` assets instead of S3 | Frontend ↔ Backend ↔ S3 | **Medium** (firm library updates in S3 are ignored by UI) | `DocumentsPage.tsx`, `docTemplates.generated.ts`, `upload_templates.py` |
| 5 | `ImportClientsDialog.tsx` does not archive bulk CSV imports to S3 | Frontend ↔ S3 ↔ `documents` | **Medium** (audit trail & `onboarding/bulk_import` policy unused) | `ImportClientsDialog.tsx`, `policies.py` |
| 6 | **RESOLVED (`2026-12-18`):** Automated background scheduler for Parquet chat export & S3 retention/cleanup | Backend ↔ S3 ↔ PostgreSQL | **Medium** *(now automated in `jobs.py` + `main.py`)* | `main.py`, `core/storage/jobs.py`, `s3.py`, `config.py` |
| 7 | `WorkCenterPage.tsx` lacks direct file upload inside the task drawer | Frontend ↔ Backend ↔ S3 | **Low–Medium** (extra navigation step to `/documents`) | `WorkCenterPage.tsx`, `documents.ts` |
| 8 | `platform_schema` (BYO-DB / BYO-AWS) & `system_schema` are not wired into backend/UI | Frontend ↔ Backend ↔ DB | **Low / Roadmap** (control-plane & settings tables unused in runtime) | `platform_schema.*`, `system_schema.*`, `PlatformPage.tsx` |
| 9 | Unused/redundant DB tables (`28`/`111`) + `check_storage.py` `PLATFORM` false-positive | Backend Scripts ↔ PostgreSQL | **Low** (`Problems: 1` false alarm + `3` superseded tables) | `check_storage.py`, `document_folders`, `audit_logs`, `audit_clause_responses` |

---

## Issue 1 — `GSTPage.tsx` Has No S3 Upload / Download Integration

### Where Found
- [GSTPage.tsx](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/frontend/src/features/gst/GSTPage.tsx#L568-L684)
- Policy defined in [policies.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/policies.py#L45-L47) (`gst/import`, `gst/reconciliation`, `gst/acknowledgement`)

### Why the Issue Exists
During S3 rollout (documented in [AuditLens_S3_Storage_Plan.md](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/docs/AuditLens_S3_Storage_Plan.md#L244)), **Step 6 (connecting GST & TDS screens to S3)** was deferred after connecting Documents, Client Detail, Audit, Onboarding, and Communication. `GSTPage.tsx` currently contains placeholder toast messages:
- Line `568`: `Reading figures from an Excel file is not built yet.`
- Line `684`: `Comparing two newly uploaded Excel files is not built yet.`

### Connection Broken
- **Frontend → Backend → AWS S3:** `GSTPage.tsx` does not import or call `documentsApi.upload()` or `documentsApi.download()`.
- **Backend → PostgreSQL:** `compliance/gst.py` and `compliance/router.py` have no endpoints/handlers to parse uploaded GST Excel/CSV sheets into return tables (`gst_return_b2b_invoices`, etc.), run file-to-file GST reconciliation, or attach a `document_id` to `gst_filings`.

### Recommended Solution
1. **Frontend (`GSTPage.tsx` & `compliance.ts`):**
   - Replace the placeholder upload/import/compare handlers with file inputs calling `documentsApi.upload(file, { client_id, module: 'gst', category: 'import' | 'reconciliation' | 'acknowledgement', financial_year })`.
   - When marking a GST return as `filed`, allow attaching the acknowledgement PDF/scan (`gst/acknowledgement`) and expose a **Download** button via `documentsApi.download(docId)`.
2. **Backend (`compliance/router.py` & `gst.py`):**
   - Add an optional `acknowledgement_document_id` / `import_document_id` field (validated via `documents.service.attachable()`) when saving/updating a filing or importing Excel data.
   - Add reconciliation run creation endpoint (`POST /compliance/reconciliations`) accepting `source_document_id_a` and `source_document_id_b` and parsing/comparing the two S3 files via `s3.fetch()`.

---

## Issue 2 — `TDSPage.tsx` Has No S3 Upload / Download Integration

### Where Found
- [TDSPage.tsx](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/frontend/src/features/tds/TDSPage.tsx#L437)
- Policy defined in [policies.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/policies.py#L48-L50) (`tds/fvu`, `tds/reconciliation`, `tds/acknowledgement`)

### Why the Issue Exists
Like GST, TDS file integration was left for Step 6 of the S3 plan. `TDSPage.tsx` reads/edits challans, deductee rows, and existing reconciliation runs in PostgreSQL, but has no file upload/download UI wired to S3 (`Comparing newly uploaded files is not built yet.`).

### Connection Broken
- **Frontend → Backend → AWS S3:** `TDSPage.tsx` never calls `documentsApi`. Users cannot upload `.fvu`/`.txt` files (`tds/fvu`), Form 26AS/AIS/books Excel sheets (`tds/reconciliation`), or acknowledgement PDFs (`tds/acknowledgement`) from the TDS screen.
- **Backend → PostgreSQL:** `compliance/tds.py` has no step binding `fvu_document_id` or `acknowledgement_document_id` on `compliance_schema.tds_returns`.

### Recommended Solution
1. **Frontend (`TDSPage.tsx` & `compliance.ts`):**
   - Add upload controls on TDS Return detail for **FVU file** (`module: 'tds', category: 'fvu'`, accepts `.txt,.fvu`) and **Acknowledgement** (`module: 'tds', category: 'acknowledgement'`, accepts `.pdf,.png,.jpg,.jpeg`), plus download buttons (`documentsApi.download`).
   - On the TDS Reconciliation tab, add two file pickers (`tds/reconciliation`) and trigger a new reconciliation run.
2. **Backend (`compliance/router.py` & `tds.py`):**
   - Accept optional `fvu_document_id` / `acknowledgement_document_id` on `PATCH /compliance/tds-returns/{rid}` (validated with `documents.service.attachable()`), and return linked document metadata in `GET /compliance/tds-returns/{rid}`.

---

## Issue 3 — Compliance, Onboarding, Logo & Notice `*_document_id` / `logo_path` DB Columns Are Never Written

### Where Found
Cross-schema foreign keys in [12_cross_schema_constraints_and_triggers.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/12_cross_schema_constraints_and_triggers.sql#L609-L1405) vs. `backend/app/modules/` (`0` references found):
- `compliance_schema.gst_filings.acknowledgement_document_id` & `import_document_id`
- `compliance_schema.gst_registrations.certificate_document_id`
- `compliance_schema.tds_returns.acknowledgement_document_id` & `fvu_document_id`
- `compliance_schema.tds_configurations.certificate_document_id`
- `compliance_schema.reconciliation_runs.source_document_id_a` & `source_document_id_b`
- `core_schema.organization_registrations.document_id`
- `core_schema.tenants.logo_path`
- `notice_schema.notice_responses.document_id`
- `audit_schema.audit_evidence.document_id` (UI currently uses `audit_working_papers.document_id` & `document_request_items.document_id`)

### Why the Issue Exists
Migration M017 added these linking columns and cross-schema tenant-matching FKs so domain rows could point directly to their `document_schema.documents` record, while only `audit_working_papers`, `document_request_items`, and `message_attachments` were wired in backend Python code so far. Meanwhile, `ClientOnboardPage.tsx` uploads registration certificates into `documents`, and `PhotoPicker` uploads client logos into `documents`, without writing the returned `doc.id` back into the domain registration/tenant tables.

### Connection Broken
- **Backend ↔ PostgreSQL:** Files exist in AWS S3 and `document_schema.documents`, **but domain tables hold `NULL`** in their `*_document_id` / `logo_path` columns — so querying a `gst_filing`, `tds_return`, `gst_registration`, or `organization_registration` row alone doesn't reveal its certificate or acknowledgement file.

### Recommended Solution
1. **Onboarding certificates (`clients/service.py` + `ClientOnboardPage.tsx`):**
   - Add an endpoint (e.g., `PATCH /clients/{id}/registrations/{reg_id}/document` or `PUT /clients/{id}/registrations/certificate`) that validates `document_id` via `documents.service.attachable()` and updates `core_schema.organization_registrations.document_id` plus `compliance_schema.gst_registrations.certificate_document_id` or `tds_configurations.certificate_document_id`.
2. **GST / TDS / Notices (`compliance/` & `workcenter/`):**
   - Wire `acknowledgement_document_id`, `import_document_id`, `fvu_document_id`, `source_document_id_a/b`, and `notice_responses.document_id` when files are attached or replies are submitted.
3. **Firm Logos (`core_schema.tenants.logo_path`):**
   - Either add a `firm`-scoped `profile/image` upload option updating `tenants.logo_path` (with S3 key check) or standardize on `documents` lookup and clearly mark `tenants.logo_path` as reserved.

---

## Issue 4 — `DocumentsPage.tsx` Templates & Checklists Read Static `frontend/public/` Assets Instead of S3

### Where Found
- [DocumentsPage.tsx](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/frontend/src/features/documents/DocumentsPage.tsx#L27-L99)
- [docTemplates.generated.ts](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/frontend/src/shared/library/docTemplates.generated.ts)
- [upload_templates.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/scripts/upload_templates.py)

### Why the Issue Exists
Before S3 storage was introduced, templates and checklists were bundled into `frontend/public/templates/` and `frontend/public/checklists/`. Later, `upload_templates.py` and `policies.py` (`templates/document`, `checklists/master`) were built to store firm-wide libraries in S3 (`FY_YYYY_YYYY/super_admin/{SA}/firm_documents/{templates,checklists}/`), **but `DocumentsPage.tsx` was not switched over** to query `documentsApi.list({ module: 'templates' })` / `'checklists'`.

### Connection Broken
- **Frontend → `frontend/public/` (static) instead of Backend → PostgreSQL → AWS S3:**
  - Any template or checklist uploaded to S3 (`upload_templates.py` or via API) does **not** show up in the Templates/Checklists UI tabs, and per-firm customized templates in S3 are ignored.

### Recommended Solution
1. Keep `frontend/public/` only as fallback seed source for `upload_templates.py` (or initial firm onboarding).
2. Update `DocumentsPage.tsx` (Templates & Checklists tabs) to fetch `documentsApi.list({ module: 'templates' })` and `documentsApi.list({ module: 'checklists' })`, render previews/downloads using `documentsApi.download(doc.id)` / `documentsApi.link(doc.id)`, and allow `super_admin`/`admin` to upload/replace firm templates via `documentsApi.upload(..., { owner_scope: 'firm', module: 'templates', category: 'document' })`.

---

## Issue 5 — `ImportClientsDialog.tsx` Does Not Archive Bulk CSV Imports to S3

### Where Found
- [ImportClientsDialog.tsx](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/frontend/src/features/clients/ImportClientsDialog.tsx#L64-L85)
- Policy defined in [policies.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/policies.py#L43) (`("onboarding", "bulk_import")`)

### Why the Issue Exists
`ImportClientsDialog.tsx` parses the `.csv` file locally in the browser with `readCsv(await file.text())` and loops `clientsApi.create(...)` for each valid line. Even though `policies.py` explicitly reserves `("onboarding", "bulk_import")` (`firm_documents/client_import/`), the UI never calls `documentsApi.upload` before or after the import loop.

### Connection Broken
- **Frontend → S3 (`onboarding/bulk_import`):** Uploaded CSV files used to bulk-create clients leave no original CSV copy in `AuditLens/{Firm}/common/super_admin/{SA}/firm_documents/client_import/` or `document_schema.documents`.

### Recommended Solution
- In `ImportClientsDialog.tsx`'s `run()` function, before looping `clientsApi.create(...)`, call:
  `documentsApi.upload(selectedFile, { owner_scope: 'firm', module: 'onboarding', category: 'bulk_import' })`
  (only when `.csv` is selected by an `admin`/`super_admin`). That keeps the exact row-by-row validation UX while recording the uploaded CSV in S3 and `document_schema.documents`.

---

## Issue 6 — No Automatic Background Worker for Parquet Chat Export & S3 Retention/Cleanup *(Resolved `2026-12-18`)*

### Resolution Applied (`2026-12-18 — 17:15 IST`)
Implemented [jobs.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/jobs.py) (`run_parquet_export`, `fail_abandoned_uploads`, `purge_expired_documents`, `scheduler_loop`), strict `s3.delete()` in [s3.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/s3.py), settings in [config.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/config.py) & [.env.example](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/.env.example), FastAPI `lifespan` integration in [main.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/main.py), and unit tests in [test_storage_jobs.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/tests/test_storage_jobs.py) (`4 passed` with `--noconftest`).

### Where Found
- [main.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/main.py#L29-L34)
- `backend/app/core/storage/` (contains only `keys.py`, `policies.py`, `s3.py`; `jobs.py` does not exist yet)
- CLI scripts: [export_messages.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/scripts/export_messages.py), [check_storage.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/scripts/check_storage.py)

### Why the Issue Exists
In [AuditLens_S3_Storage_Plan.md](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/docs/AuditLens_S3_Storage_Plan.md#L219-L245), Step 7 (`backend/app/core/storage/jobs.py` — automated cleanup of expired `_incoming/` abandoned uploads, retention-based S3 purge setting `purged_at`, and periodic DB↔S3 reconciliation/Parquet export) was deferred as a later step.

### Connection Broken
- **Backend Runtime ↔ AWS S3 / `parquet_files`:**
  - `communication_schema.messages` are not automatically exported to S3 `.parquet` files unless an operator runs `scripts/export_messages.py --go`.
  - Abandoned uploads left in `pending`/`scanning` for >24 hours are never automatically marked `failed`, and soft-deleted documents are never purged after retention automatically.

### Recommended Solution
1. Add scheduled jobs (or OS cron / Windows Task Scheduler / APScheduler / Celery beat) calling:
   - Daily `export_messages.py --go` to flush closed/older chat messages to S3 Parquet + `document_schema.parquet_files`.
   - Daily cleanup job (`jobs.py`) to mark stale `pending`/`scanning` versions (>24h) as `failed`, purge expired soft-deleted S3 keys and set `purged_at`, and log results.
   - Weekly `check_storage.py` alert to `security_schema.activity_logs` or platform logs.

---

## Issue 7 — `WorkCenterPage.tsx` Lacks Direct File Upload Inside the Task Drawer

### Where Found
- [WorkCenterPage.tsx](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/frontend/src/features/workcenter/WorkCenterPage.tsx#L853-L872)

### Why the Issue Exists
When WorkCenter replaced older workspace/task/notice views, the task drawer's `Documents` tab was wired to display `full.documents` (pending/received items) and render an `"Open Documents"` navigation button (`/documents`), rather than embedding `UploadDialog` or direct `documentsApi.upload` inside the drawer.

### Connection Broken
- **Frontend (`WorkCenterPage.tsx`) ↔ Backend (`documents` / `document_requests`):** Users viewing a task's required documents must leave WorkCenter and navigate to `/documents` or `/clients/{id}` to upload a file, leaving `("tasks", "requested")` upload capability unused from WorkCenter itself.

### Recommended Solution
- Embed a file upload button / `requestsApi.attach(...)` flow right inside the `tab === 'documents'` section of the `WorkCenterPage.tsx` drawer calling `documentsApi.upload(file, { client_id: full.client_id, module: 'tasks', category: 'requested' })` and refreshing the task detail query.

---

## Issue 8 — `platform_schema` (BYO-DB / BYO-AWS) & `system_schema` Are Not Wired Into Runtime

### Where Found
- Database schemas: [10_system_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/10_system_schema.sql), [11_platform_schema.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/by_schema/11_platform_schema.sql)
- Backend config/DB: [db.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/db.py), [s3.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/s3.py), [PlatformPage.tsx](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/frontend/src/features/platform/PlatformPage.tsx)

### Why the Issue Exists
Migration M025 added `platform_schema.{firm_infrastructure, infrastructure_checks}` as **database-only groundwork** (explicitly documented in [AuditLens_Control_Plane_M025_2026-12-12.md](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/docs/AuditLens_Control_Plane_M025_2026-12-12.md#L3) as *"Database layer only. No backend, frontend, API or AWS change"*). Similarly, `system_schema` (`email_templates`, `report_templates`, `report_instances`, `scheduled_jobs`, `system_settings`) was created as baseline future-module scaffolding.

### Connection Broken
- **PostgreSQL ↔ Backend / Frontend:** `backend/app/` has **`0`** references to all `5` `system_schema` tables and both `platform_schema` tables. Multi-bucket / multi-region / BYO-DB routing cannot be configured from `PlatformPage.tsx`, and reports/templates/cron tables in `system_schema` are dormant.

### Recommended Solution
- **Short term (Managed Single-Bucket / Single-DB):** No change required — keep `platform_schema.firm_infrastructure` populated automatically by `trg_firm_infrastructure_default` as an accurate inventory (`db_mode='managed'`, `aws_mode='managed'`).
- **When BYO-AWS / BYO-DB or System Config is needed:**
  - Add Platform Owner endpoints to read/update `firm_infrastructure` and run `infrastructure_checks` (STS `AssumeRole` + `s3:HeadBucket` / test DB ping).
  - Route `s3._client()` / `s3.location()` dynamically by tenant when `aws_mode = 'firm'`.
  - Wire `system_schema.email_templates` and `system_schema.system_settings` when customizable email templates / firm settings UI screens are added.

---

## Issue 9 — Unused / Redundant DB Tables (`28`/`111`) & `check_storage.py` `PLATFORM` False-Positive

### Where Found
- Full schema audit: [AuditLens_Schema_Clarity_and_Table_Audit.md](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/docs/AuditLens_Schema_Clarity_and_Table_Audit.md)
- Script check: [check_storage.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/scripts/check_storage.py#L25)

### Why the Issue Exists
1. Over multiple iterations (baseline M001 → S3 M017 → control plane M025), **`3` tables were superseded** by cleaner designs (`document_schema.document_folders` replaced by [keys.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/keys.py); `security_schema.audit_logs` replaced by `security_schema.activity_logs`; `audit_schema.audit_clause_responses` unused because `audit_clauses` is updated directly), while `25` other tables remain unimplemented future/seed scaffolding.
2. In `check_storage.py` line `25`, the SQL query `"firms without exactly one current year"` checks every row in `core_schema.tenants` without excluding `PLATFORM` (`tenant_code = 'PLATFORM'`), which intentionally has `0` financial years — causing `check_storage.py` to always print `Problems: 1.` even when S3 and DB are 100% healthy.

### Connection Broken / Impact
- **Operations Diagnostics:** `check_storage.py` exits with code `1` (`Problems: 1.`) on a healthy database, which can break automated health checks or confuse operators.
- **Schema Clarity:** Developers inspecting PostgreSQL see `document_folders` and `audit_logs` alongside active `documents` and `activity_logs`.

### Recommended Solution
1. **Fix `check_storage.py` (1-line SQL filter):**
   Update line `25` of [check_storage.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/scripts/check_storage.py#L25) to exclude `PLATFORM` and deleted tenants:
   ```sql
   SELECT count(*) AS n
   FROM core_schema.tenants t
   WHERE t.tenant_code <> 'PLATFORM'
     AND NOT t.is_deleted
     AND 1 <> (SELECT count(*) FROM core_schema.financial_years y WHERE y.tenant_id = t.tenant_id AND y.is_current)
   ```
2. **Table Lifecycle Cleanup (only via planned future migration):**
   Keep all `111` tables intact for now to preserve FK compatibility with existing migrations/seeds, and mark `document_schema.document_folders`, `security_schema.audit_logs`, and `audit_schema.audit_clause_responses` for deprecation once confirmed no external reporting depends on them.

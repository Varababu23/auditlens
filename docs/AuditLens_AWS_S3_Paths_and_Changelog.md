# AuditLens — AWS S3 Paths Documentation & Update Log

> **Bucket:** `s3://auditlens2` (`AWS_REGION=ap-south-1`)  
> **Root Prefix:** `AuditLens/`  
> **IAM User (Backend):** `arn:aws:iam::687581695028:user/Thrinetra` (`s3:ListBucket` scoped to `AuditLens/*`, `s3:DeleteObject` scoped to `AuditLens/_incoming/*`)  
> **Code Sources:** [keys.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/keys.py), [policies.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/policies.py), [s3.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/s3.py), [archive.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/modules/communication/archive.py), [create_folders.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/scripts/create_folders.py)

---

## 1. Chronological AWS S3 Update Log (Date & Time)

### `2026-12-18 — 17:15 IST` | Automated Parquet Export & S3 Maintenance Scheduler Implemented (Issue #6 Resolved)
- **Action:** Added automated storage background jobs in [jobs.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/jobs.py) (`run_parquet_export`, `fail_abandoned_uploads`, `purge_expired_documents`, `scheduler_loop`), strict `s3.delete()` in [s3.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/storage/s3.py), config flags in [config.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/core/config.py) & [.env.example](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/.env.example), and wired `scheduler_loop` into FastAPI's `lifespan` in [main.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/app/main.py).
- **Behavior:** Five seconds after the backend starts (`uvicorn app.main:app`), pending chat messages export automatically to `.parquet` in S3 every `PARQUET_EXPORT_INTERVAL_SECONDS` (`300s` default) and abandoned-upload/retention cleanup runs every `STORAGE_CLEANUP_INTERVAL_SECONDS` (`3600s` default).
- **Verification:** `4` mocked unit tests in [test_storage_jobs.py](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/backend/tests/test_storage_jobs.py) passed (`--noconftest`).

### `2026-12-18 — 16:22 IST` | Admin Document Version Replacement Verified
- **Action:** Replaced document `00000000-0000-0000-0000-000000000004` (`sridhar@acer.demo`) via `service.start_version` → S3 presigned POST → `service.complete_upload`.
- **Result:** Version `2` stored at:
  `AuditLens/Acer_Private_Ltd_2/FY_2026_2027/admins/Sridhar_Rao_2/documents/general/protecting_our_environment_001.pdf`
- **Validation Confirmed:** Attempted `.mp4` replacement (`traffic.mp4`) is intentionally blocked by `policies.py` (allowed extensions: `csv`, `docx`, `jpeg`, `jpg`, `pdf`, `png`, `xls`, `xlsx`, `txt`, `fvu`).

### `2026-12-18 — 16:13 IST` | First Backend Admin Staff Upload Verified
- **Action:** Uploaded `admin_sample.pdf` under Admin login `sridhar@acer.demo` (`owner_scope="staff"`, `module="staff"`, `category="document"`, `document_type="general"`, `financial_year="2026-27"`).
- **Result:** Assigned `document_id = 00000000-0000-0000-0000-000000000004` and stored at:
  `AuditLens/Acer_Private_Ltd_2/FY_2026_2027/admins/Sridhar_Rao_2/documents/general/admin_sample_001.pdf`

### `2026-12-18 — 15:46–15:51 IST` | Financial Year Partition Check (`PLATFORM` vs `ACER` & `HP`)
- **Verified in PostgreSQL (`core_schema.financial_years`):**
  - `PLATFORM` (`tenant_id = 1`): `0` years (intended — Platform Owner is not a CA firm and has no S3 folder or financial years).
  - `ACER` (`tenant_id = 2`): `2` years (`2025-26`, `2026-27` with `is_current = true`) → `FY_2025_2026/` and `FY_2026_2027/`.
  - `HP` (`tenant_id = 3`): `2` years (`2025-26`, `2026-27` with `is_current = true`) → `FY_2025_2026/` and `FY_2026_2027/`.
- **Note:** `check_storage.py` prints `Problems: 1` (`1 firms without exactly one current year`) solely because its SQL query does not filter out `tenant_code = 'PLATFORM'`.

### `2026-12-18 — 15:37 IST` | Byte-for-Byte Content Check (`check_storage.py --contents`)
- **Action:** Downloaded and verified SHA-256 checksums of all `3` existing UI uploads against `document_schema.document_versions`:
  1. `AuditLens/Acer_Private_Ltd_2/FY_2026_2027/clients/ACER_Client_02_2/documents/gst/roots_001.pdf` (`4,258,150` bytes)
  2. `AuditLens/Acer_Private_Ltd_2/FY_2026_2027/clients/ACER_Client_09_9/communication/documents/teacher_01_001.jpg` (`9,169` bytes)
  3. `AuditLens/Acer_Private_Ltd_2/common/clients/ACER_Client_09_9/profile_images/teacher_01_001.jpg` (`9,169` bytes)
- **Result:** `Files in the database: 3 (0 still with an old path). Files in S3 under AuditLens/: 3. Contents compared: yes.` (`0` file mismatches, `0` orphaned S3 objects).

### `2026-12-18 — 15:30 IST` | Cleaned Old S3 Mock Folders & Provisioned `ACER` + `HP` Hierarchy
- **Removed Old Sample Firm Prefixes from `s3://auditlens2/AuditLens/`:**
  - `AuditLens/AuditLens_Demo_CA_Firm_1/`
  - `AuditLens/Lotus_Associates_2/`
  - `AuditLens/Banyan_Associates_3/`
  *(Total `172` unlinked mock objects removed.)*
- **Provisioned New Folders via `.\.venv\Scripts\python.exe scripts\create_folders.py --go`:**
  - Populated `storage_folder` columns in `core_schema.tenants`, `core_schema.users`, and `core_schema.organizations` from [AuditLens_Custom_Seed.sql](file:///e:/OFFICE_PROJECTS/Audit_Lens_Latest/auditlens/database/seed/AuditLens_Custom_Seed.sql).
  - Created empty `/` folder markers across `common/`, `FY_2025_2026/`, and `FY_2026_2027/` for both `Acer_Private_Ltd_2/` (`ACER`) and `HP_Private_Ltd_3/` (`HP`). (Prefixes that already held the 3 real UI uploads above were skipped automatically so existing files remain visible without duplicate `/` markers.)

### `2026-12-18 — 15:21 IST` | S3 Connection, Security & IAM Diagnostics (`check_s3.py` & `check_storage.py`)
- **Action:** Ran `scripts\check_s3.py` and `scripts\check_storage.py`.
- **Result:**
  - `check_s3.py`: `Upload OK`, `Download OK`, `Size limit OK`, `Private OK`, `Browser access OK`, `Clean-up OK`.
  - Confirmed IAM policy behavior: listing `''` (bucket root) returns `AccessDenied`, while listing `'AuditLens/'` succeeds because `s3:ListBucket` requires `s3:prefix = AuditLens/*`.

---

## 2. S3 Path Structure & Naming Specification

### 2.1 Top-Level Layout
```text
s3://auditlens2/AuditLens/
├── _incoming/{40_hex_hmac}              # Temporary upload staging (10-min presigned POST; deleted on complete_upload)
├── Acer_Private_Ltd_2/                  # Tenant 2 (ACER)
│   ├── common/
│   ├── FY_2025_2026/
│   └── FY_2026_2027/
└── HP_Private_Ltd_3/                    # Tenant 3 (HP)
    ├── common/
    ├── FY_2025_2026/
    └── FY_2026_2027/
```

### 2.2 Folder Slug Rule (`storage_folder`)
Computed once by `keys._folder()` using `clean(name, 60)_{numeric_pk_suffix}` and persisted in PostgreSQL:
- **Tenant (`core_schema.tenants.storage_folder`):** Uses `company_name` → `Acer_Private_Ltd_2`, `HP_Private_Ltd_3`
- **Staff User (`core_schema.users.storage_folder`):** Uses `full_name` → e.g. `Srivaraprasad_1`, `Sridhar_Rao_2`
- **Client Org (`core_schema.organizations.storage_folder`):** Uses `COALESCE(NULLIF(trade_name, ''), legal_name)` → e.g. `ACER_Client_01_1` .. `HP_Client_18_36`
- **File Name (`document_key`):** `{folder}/{clean_stem_max80_lower}_{001}.{ext}`

### 2.3 Ownership Rules
- **Firm Library (`owner_scope="firm"`):** Stored under `super_admin/{SuperAdminFolder}/firm_documents/{templates|checklists|client_import}/`.
- **Client Files (`owner_scope="client"`):** Stored **once** under `clients/{ClientFolder}/...` regardless of whether a Super Admin, Admin, Article, or Client login uploads them. Client login accounts (`user_id = 22..57`) never get separate user folders.
- **Staff Personal Files (`owner_scope="staff"`):** Stored under `{super_admin|admins|articles}/{StaffFolder}/...`.
- **Platform Owner (`PLATFORM`, `tenant_id = 1`, `user_id = 21`):** Has **no** S3 paths or uploads.

---

## 3. Exact Paths for All Seeded Users (`ACER` & `HP`)

### 3.1 `Acer Private Ltd` (`ACER`, `tenant_id = 2`) → `AuditLens/Acer_Private_Ltd_2/`
| Role | `user_id` | Email | S3 Owner Folder |
|---|---:|---|---|
| `super_admin` | `1` | `srivaraprasad@acer.demo` | `super_admin/Srivaraprasad_1/` *(also owns `firm_documents/{templates,checklists,client_import}/`)* |
| `admin` | `2` | `sridhar@acer.demo` | `admins/Sridhar_Rao_2/` |
| `admin` | `4` | `admin2@acer.demo` | `admins/Karthik_Menon_4/` |
| `admin` | `5` | `admin3@acer.demo` | `admins/Deepak_Joshi_5/` |
| `article` | `3` | `sagar@acer.demo` | `articles/Sagar_Kumar_3/` |
| `article` | `6` | `article2@acer.demo` | `articles/Nikhil_Verma_6/` |
| `article` | `7` | `article3@acer.demo` | `articles/Divya_Iyer_7/` |
| `article` | `8` | `article4@acer.demo` | `articles/Kiran_Hegde_8/` |
| `article` | `9` | `article5@acer.demo` | `articles/Sneha_Patel_9/` |
| `article` | `10` | `article6@acer.demo` | `articles/Arun_Das_10/` |
| `client` (`18`) | `22..39` | `client01@acer.demo` .. `client18@acer.demo` | `clients/ACER_Client_01_1/` .. `clients/ACER_Client_18_18/` |

### 3.2 `HP Private Ltd` (`HP`, `tenant_id = 3`) → `AuditLens/HP_Private_Ltd_3/`
| Role | `user_id` | Email | S3 Owner Folder |
|---|---:|---|---|
| `super_admin` | `11` | `superadmin@hp.demo` | `super_admin/Harishankar_Nair_11/` *(also owns `firm_documents/{templates,checklists,client_import}/`)* |
| `admin` | `12` | `admin1@hp.demo` | `admins/Raghavendra_Kulkarni_12/` |
| `admin` | `13` | `admin2@hp.demo` | `admins/Mahesh_Deshmukh_13/` |
| `admin` | `14` | `admin3@hp.demo` | `admins/Kavitha_Sundaram_14/` |
| `article` | `15` | `article1@hp.demo` | `articles/Rohan_Malhotra_15/` |
| `article` | `16` | `article2@hp.demo` | `articles/Aishwarya_Kapoor_16/` |
| `article` | `17` | `article3@hp.demo` | `articles/Siddharth_Jain_17/` |
| `article` | `18` | `article4@hp.demo` | `articles/Bhavana_Shetty_18/` |
| `article` | `19` | `article5@hp.demo` | `articles/Gaurav_Tiwari_19/` |
| `article` | `20` | `article6@hp.demo` | `articles/Nandini_Chatterjee_20/` |
| `client` (`18`) | `40..57` | `client01@hp.demo` .. `client18@hp.demo` | `clients/HP_Client_01_19/` .. `clients/HP_Client_18_36/` |

---

## 4. Upload Policy → Subfolder & Database Mapping

| Module | Category | Allowed Extensions & Max Size | Year Mode | S3 Path Pattern (under `AuditLens/{Firm}/`) |
|---|---|---|---|---|
| `onboarding` | `certificate` | `pdf, png, jpg, jpeg` (25 MB) | `common` | `common/clients/{Client}/documents/registration/{file}` |
| `onboarding` | `bulk_import` | `csv, xlsx` (50 MB) | `common` | `common/super_admin/{SA}/firm_documents/client_import/{file}` |
| `templates` | `document` | `pdf, docx` (25 MB) | current FY | `FY_YYYY_YYYY/super_admin/{SA}/firm_documents/templates/{file}` |
| `checklists` | `master` | `pdf, xlsx` (25 MB) | current FY | `FY_YYYY_YYYY/super_admin/{SA}/firm_documents/checklists/{file}` |
| `gst` | `import`, `reconciliation` | `xlsx, xls, csv` (50 MB) | given FY or `common` | `{FY\|common}/clients/{Client}/documents/gst/{file}` |
| `gst` | `acknowledgement` | `pdf, png, jpg, jpeg` (25 MB) | given FY or `common` | `{FY\|common}/clients/{Client}/documents/gst/{file}` |
| `tds` | `fvu` | `txt, fvu` (10 MB) | given FY or `common` | `{FY\|common}/clients/{Client}/documents/tds/{file}` |
| `tds` | `reconciliation` | `xlsx, xls, csv` (50 MB) | given FY or `common` | `{FY\|common}/clients/{Client}/documents/tds/{file}` |
| `tds` | `acknowledgement` | `pdf, png, jpg, jpeg` (25 MB) | given FY or `common` | `{FY\|common}/clients/{Client}/documents/tds/{file}` |
| `audit` | `requested`, `evidence`, `working_paper` | `pdf, png, jpg, jpeg, xlsx, xls, csv, docx` (50 MB) | current (`requested`) / given | `{FY\|common}/clients/{Client}/documents/audit/{file}` |
| `notices` | `response` | `pdf, png, jpg, jpeg, docx` (25 MB) | given FY or `common` | `{FY\|common}/clients/{Client}/documents/notices/{file}` |
| `tasks` | `requested` | Office set (50 MB) | current FY | `FY_YYYY_YYYY/clients/{Client}/documents/{type_or_general}/{file}` |
| `general` | `document` | Office set (50 MB) | given FY or `common` | `{FY\|common}/clients/{Client}/documents/{type_or_general}/{file}` |
| `staff` | `document` | Office set (25 MB) | given FY or `common` | `{FY\|common}/{role}/{Staff}/documents/{type_or_general}/{file}` |
| `communication` | `attachment` | Office set (25 MB) | current FY | `FY_YYYY_YYYY/{clients/{Client} \| {role}/{Staff}}/communication/documents/{file}` |
| `communication` | Parquet archive | `.parquet` (batch export) | current FY | `FY_YYYY_YYYY/{clients/{Client} \| {role}/{Staff}}/communication/parquet/messages/part-{000001}.parquet` |
| `profile` | `image` | `png, jpg, jpeg` (2 MB) | `common` | `common/{clients/{Client} \| {role}/{Staff}}/profile_images/{file}` |

### PostgreSQL Metadata Tables Updated on Upload
- `document_schema.documents` — canonical metadata (`document_id`, `module`, `document_category`, `financial_year`, `file_path`, `checksum_sha256`, `storage_bucket`, `upload_status`, `uploaded_by`)
- `document_schema.document_versions` — per-version S3 key, checksum, and S3 version ID
- `security_schema.activity_logs` — audit event (`create` / `update` / `delete`)
- Module link columns (when attached to filings/audits/notices/chats): `compliance_schema.{gst_filings, gst_registrations, tds_returns, tds_configurations, reconciliation_runs}`, `audit_schema.{audit_evidence, audit_working_papers}`, `document_schema.document_request_items`, `notice_schema.notice_responses`, `communication_schema.message_attachments`.

---

## 5. Standard Operations Commands (PowerShell, from `backend/`)

```powershell
# 1. Verify AWS S3 bucket access, CORS & presigned upload/download
.\.venv\Scripts\python.exe scripts\check_s3.py

# 2. Dry-run & create missing S3 folder markers from PostgreSQL tenants/users/clients
.\.venv\Scripts\python.exe scripts\create_folders.py
.\.venv\Scripts\python.exe scripts\create_folders.py --go

# 3. Verify database vs S3 consistency (metadata + SHA-256 content verification)
.\.venv\Scripts\python.exe scripts\check_storage.py --contents

# 4. List all S3 objects/folders under AuditLens/
.\.venv\Scripts\python.exe -c "from app.core.storage import s3; print('\n'.join(f'{k} ({sz})' for k, sz in s3.files('AuditLens/')))"
```

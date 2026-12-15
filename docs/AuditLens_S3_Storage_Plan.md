# AuditLens: S3 storage plan

**Status: approved. Step 1 (backend storage service) is built** and tested against a local S3 stand-in, not yet against real AWS. The database scripts are done (section 8). Connected screens: Documents page, client file requests and chat attachments. Not started: bucket settings (step 2) and the GST, TDS, Audit, Notices, Work Center and onboarding uploads.

Bucket: `auditlens2`. Region: `ap-south-1` (Mumbai). (Until 11 December 2026: `auditlens1` in `us-east-1`, another AWS account.)

## 1. Folder structure (firm, financial year, role, person)

```
auditlens2/
└─ AuditLens/
   ├─ _incoming/{secret}                                  unchecked uploads, for minutes only
   └─ AuditLens_Demo_CA_Firm_1/
      ├─ FY_2026_2027/
      │  ├─ super_admin/Arjun_Mehta_1/
      │  │  ├─ firm_documents/templates/01_tax_audit_engagement_letter_001.pdf
      │  │  ├─ firm_documents/checklists/…_001.xlsx
      │  │  └─ communication/documents/ · communication/parquet/messages/
      │  ├─ admins/Priya_Sharma_2/        documents/ · communication/…
      │  ├─ articles/Rohan_Verma_6/       documents/ · communication/…
      │  └─ clients/Sunrise_Textiles_1/
      │     ├─ documents/{gst|tds|audit|notices|registration|financials|legal|general}/
      │     └─ communication/documents/ · communication/parquet/messages/part-000003.parquet
      └─ common/
         ├─ {super_admin|admins|articles|clients}/{name}_{id}/profile_images/
         ├─ clients/Sunrise_Textiles_1/documents/registration/…_001.pdf     valid for every year
         └─ super_admin/Arjun_Mehta_1/firm_documents/client_import/…
```

### Rules
- **Names:** letters, numbers and `_` only. Folder: `{Name}_{number}`; the number is the permanent id. File: the original name in small letters and a number, for example `form_16_001.pdf`. The original name stays in the database.
- **Numbers** count per folder, file name and file type. They come from the database, under a lock, and are never given twice. S3 is told never to write over an existing file.
- **A replacement** gets the next number in the same folder; the database knows it as version 2, 3 and so on.
- **A folder name is made once** and saved in `storage_folder`. A new name never makes a second folder. After a change of role, new files go to the folder of the new role.
- **One copy only.** A client's papers and chats lie with the client, whoever uploads them. A file in a chat between staff lies with the sender, the chat archive with the person who started the chat. The firm's own files lie with the super admin.
- **Financial year:** the chosen year. Templates, checklists, chat files and requested documents use the firm's current year from `core_schema.financial_years`. A file without a year goes to `common/`.
- **Closed year:** reading works; adding, replacing, verifying and deleting are refused.
- Access is decided by the database, never by the path.
- **Names of clients and staff are visible in the paths**, so also in AWS logs. Never put a PAN, Aadhaar or phone number in a name.

### Once a year, before 1 April (from `backend/`)
1. `.venv/bin/python scripts/financial_year.py add 2027-28`. The upload screen offers the new year from 1 April; until it is added, the server refuses it.
2. On 1 April: `.venv/bin/python scripts/financial_year.py current 2027-28`.
3. When a year's work is finished: `.venv/bin/python scripts/financial_year.py close 2025-26` (`reopen` undoes it).

Nothing is copied. Last year's templates stay usable. With more than one firm, add the firm code to each of these commands, for example `--firm DEMO`, and run them once per firm.

### Folders without files
S3 shows a folder only when something is in it. `.venv/bin/python scripts/create_folders.py --go` makes the folders of all users and clients visible for every financial year of the firm and `common/`. Run it again after adding people or a financial year. The application works without it. A client login has no own folder: its files lie with the client.

### Once a month
1. `.venv/bin/python scripts/export_messages.py --go` saves new chat messages as Parquet files. PostgreSQL keeps all messages. Read or unread is not in the files.
2. `.venv/bin/python scripts/check_storage.py` compares the database with S3 and changes nothing (`--contents` also compares the contents).

## 2. Every upload in the frontend

There are **29 upload points**, and **none of them sends a file today**. They show a message and discard the file.

| # | Screen | Where (`frontend/src/features/`) | Today | File types in the UI |
|---|---|---|---|---|
| 1–17 | Client onboarding: 17 registration certificates | `clients/ClientOnboardPage.tsx` (picker at 513; slots 1440–1717) | Picker, then a message | Any |
| 18 | Client → Documents → File requests | `clients/ClientDetailPage.tsx:182` | Keeps the name only | Any |
| 19 | Client bulk import | `clients/ClientsPage.tsx:139` | Message only, no picker | CSV |
| 20 | GST return import | `gst/GSTPage.tsx:775` | Simulated | xlsx, xls, csv |
| 21 | GST reconciliation: books | `gst/GSTPage.tsx:1075` | Simulated | xlsx, xls, csv |
| 22 | GST reconciliation: return | `gst/GSTPage.tsx:1092` | Simulated | xlsx, xls, csv |
| 23 | TDS FVU file | `tds/TDSPage.tsx:638` | Simulated | txt, fvu |
| 24 | TDS reconciliation: books | `tds/TDSPage.tsx:760` | Simulated | xlsx, xls, csv |
| 25 | Documents → Upload | `documents/DocumentsPage.tsx:179` | Message only | – |
| 26 | Work Center → item documents | `workcenter/WorkCenterPage.tsx:1074` | Message only | – |
| 27 | Audit → requested documents | `audit/AuditPage.tsx:502` | Message only | – |
| 28 | Audit → Attach evidence | `audit/AuditPage.tsx:720` | Message only | – |
| 29 | Chat → Attach file | `communication/CommunicationPage.tsx:600` | Message only | – |

The "Upload Document" shortcuts in `layouts/TopBar.tsx` (32, 39, 43) only open the Documents page.

**Downloads the UI offers:** TDS acknowledgement (`TDSPage.tsx:696`), TDS report (`:854`), audit report (`AuditPage.tsx:2024`), reports page (`ReportsPage.tsx:44`). Client CSV templates are created in the browser and need no storage.

**Not present in the UI:** profile photo, firm logo and notice uploads. The structure already has room for them (`staff/{user_id}/profile/`, `firm/branding/`, `clients/{id}/notices/`).

## 3. Current S3 setup

| Item | Finding |
|---|---|
| Bucket settings (public access, encryption, versioning, CORS, lifecycle, IAM) | **Not checked.** The key shared in chat was not used. To be reviewed once new credentials are set up. |
| Database | Already stores bucket, region, key, version and checksum. |
| Backend | New service in `app/core/storage/`. The four problems below are fixed. |

**Problems found in the earlier backend code (all fixed in step 1):**
1. **Access gap.** `POST /documents` accepts any S3 key from any logged-in user, and `register_document` and `upload_url` check only that the client belongs to the firm. A client user could register another client's file key and then download it. The server must create every key itself and check the client link.
2. **Wrong address.** Links are built for the global S3 address instead of the bucket's own region.
3. **Setting names.** The code read `AWS_S3_BUCKET`; it now reads `AWS_STORAGE_BUCKET_NAME`, as in your settings.
4. **No size or type limits** on upload links.

## 4. Module mapping

Every upload uses the same endpoints (section 7). The module and category decide the checks and the folder.

| Module / category | Screens (#) | Database link | Folder (after `prod/tenants/{t}/`) | Who can access |
|---|---|---|---|---|
| onboarding / certificate | 1–17 | `organization_registrations.document_id`; GSTIN → `gst_registrations.certificate_document_id`; TAN → `tds_configurations.certificate_document_id` | `clients/{c}/onboarding/certificate/` | Firm staff; that client (view) |
| onboarding / bulk_import | 19 | `documents` | `firm/client_import/` | Super admin, admin |
| tasks / requested | 18, 26 | `document_request_items.document_id` | `clients/{c}/tasks/requested/` | Firm staff; that client (upload, view) |
| gst / import | 20 | `gst_filings.import_document_id` | `clients/{c}/gst/import/` | Firm staff |
| gst / reconciliation | 21, 22 | `reconciliation_runs.source_document_id_a`, `_b` | `clients/{c}/gst/reconciliation/` | Firm staff |
| gst / acknowledgement | – | `gst_filings.acknowledgement_document_id` | `clients/{c}/gst/acknowledgement/` | Firm staff; that client (view) |
| tds / fvu | 23 | `tds_returns.fvu_document_id` | `clients/{c}/tds/fvu/` | Firm staff |
| tds / reconciliation | 24 | `reconciliation_runs.source_document_id_a`, `_b` | `clients/{c}/tds/reconciliation/` | Firm staff |
| tds / acknowledgement | download | `tds_returns.acknowledgement_document_id` | `clients/{c}/tds/acknowledgement/` | Firm staff; that client (view) |
| audit / requested | 27 | `document_requests.audit_engagement_id` + `document_request_items.document_id` | `clients/{c}/audit/requested/` | Firm staff; that client (upload, view) |
| audit / evidence | 28 | `audit_evidence.document_id` | `clients/{c}/audit/evidence/` | Firm staff only |
| audit / working_paper | – | `audit_working_papers.document_id` | `clients/{c}/audit/working_paper/` | Firm staff only |
| notices / response | – | `notice_responses.document_id` | `clients/{c}/notices/response/` | Firm staff; that client (view) |
| communication / attachment | 29 | `message_attachments.document_id` | `clients/{c}/communication/attachment/`, or `staff/{u}/communication/` between two staff members | The two people in the chat |
| general / document | 25 | `documents` | `clients/{c}/general/document/` | Firm staff; that client (view) |
| reports / generated | downloads | `report_instances.document_id` | `clients/{c}/reports/generated/` or `firm/reports/` | Whoever could run the report |
| staff / document | – | `documents.owner_user_id` | `staff/{u}/document/` | That person, super admin |
| parquet | – | `parquet_files`, `parquet_record_refs` | `prod/parquet/{dataset}/tenant_id={t}/…` | Backend only |

**Retention (please confirm with your CA):** suggested 8 years after the financial year for GST, TDS, audit, notice and certificate files; 2 years for import and reconciliation working files; while employed plus 3 years for staff files. These are suggestions, not legal advice. `documents.retention_until` already holds the date.

## 5. Example keys

See section 1. The folder column of the table in section 4 shows a layout that is no longer used.

## 6. One shared storage service

```
backend/app/core/storage/
  keys.py       builds every key; no other code may write a path
  policies.py   allowed types, size limit and allowed roles per module/category
  s3.py         the only file that talks to AWS: link, check, copy, delete
backend/app/modules/documents/   upload, complete, download, replace, delete
```

Other modules call `documents.service` and then save the returned `document_id` on their own record. They never talk to S3.

**Suggested limits:** PDF and images 25 MB; spreadsheets and CSV 50 MB; FVU and text 10 MB. Programs, scripts and macro files (`.xlsm`) are blocked everywhere.

## 7. Upload and download flow

**Upload**
1. The screen calls `POST /documents/uploads` with client, module, category, file name, type and size. The backend checks permission and limits, saves a `pending` row, and returns a 10-minute upload link.
2. The browser sends the file straight to S3, into `incoming/`. The link enforces the size limit. AWS keys never reach the browser.
3. The screen calls `POST /documents/{id}/complete`. The backend checks the real size, checks the file's contents match its type, records the checksum, and sets `scanning`.
4. If everything passes, it saves exactly the bytes it checked to the permanent folder, removes the incoming copy, and sets `available`. Otherwise `rejected`, with the reason.

**Download:** `GET /documents/{id}/download-url` checks permission and that the file is `available`, then returns a 5-minute link. Links are never stored.

**Why `incoming/` is separate:** unchecked files never sit next to real ones, and abandoned uploads are removed by one S3 rule without any code.

## 7a. Firm library (templates and checklists)

| What | Path in the bucket | Who may change it | Who may see it |
|---|---|---|---|
| Templates (PDF, Word) | `{prod or dev}/tenants/{firm}/firm/templates/{category}/{document_id}/v{n}.{ext}` | Admins | All staff |
| Checklist workbook | `{prod or dev}/tenants/{firm}/firm/checklists/{document_id}/v{n}.xlsx` | Admins | All staff |

`backend/scripts/upload_templates.py` uploads both through the normal checked upload. Unchanged files are skipped; a changed file becomes a new version. A template shared with a client is copied into that client's own folder, so the record of what was sent never changes.

## 8. Database changes (done, migration M017)

Your database was close, but had real gaps. Fixed in `database/060_file_storage_M017.sql` and `database/full/AuditLens_Create_All.sql`:

| Gap | Fix |
|---|---|
| Every document had to belong to a client, so articles' and firm files could not be saved | `owner_scope` (client, staff, firm) and `owner_user_id` |
| No way to tell a finished upload from a failed one | `upload_status`, `upload_error`, `purged_at` |
| No module on a document | `module` |
| A deleted file's key could be registered again | Keys are now unique forever |
| A web link could be saved instead of a key | Rejected by the database |
| No link from certificates, GST imports, FVU files, acknowledgements, audit requests and reports to their file | New link columns; a link to another firm's file is rejected |
| Audit evidence had to repeat the file path | Now points to the document |
| A deleted user's email or mobile, or a deleted client's PAN, GSTIN or similar could never be used again | Uniqueness now ignores deleted records |
| A director could be recorded for only one company in the whole system | DIN is now unique per client |

No new tables: the total stayed at **100** (M023 later added `financial_years`: 101). Parquet tables needed only the key check. There is no separate mock-data script to update.

## 9. Security

- **Replace the AWS key** that was shared in chat, then check CloudTrail for any use you don't recognise.
- **Access policy:** allow only `s3:PutObject`, `s3:GetObject` and `s3:DeleteObject` on the folders shown below (deleting only in `_incoming/`), plus `s3:ListBucket` limited to `AuditLens/*`. On an AWS server, use an IAM role instead of keys. Use a separate key for `dev/`.
- **Bucket:** Block Public Access on, ACLs disabled, HTTPS-only policy. Encryption with S3-managed keys is enough to start; KMS adds an audit trail at extra cost.
- **CORS:** allow `POST` and `GET` only from the app's own address (and `http://localhost:5173` for dev). Exact text below.
- **Virus scanning:** recommended before clients upload directly. Options are GuardDuty Malware Protection for S3 (check it is offered in your region) or ClamAV on the server.
- **Firm and client separation** is enforced by the backend and database. Folder names alone are not protection.

### Settings to paste in the AWS console

**CORS** (bucket → Permissions → Cross-origin resource sharing). Add your live address when you have one:

```json
[{"AllowedOrigins": ["http://localhost:5173"], "AllowedMethods": ["POST", "GET"], "AllowedHeaders": ["*"], "MaxAgeSeconds": 3000}]
```

**Permission policy** for the development key (IAM → user → Add permissions → JSON). For the live app, use its own bucket and a separate user or role:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {"Effect": "Allow", "Action": ["s3:GetObject", "s3:PutObject"], "Resource": "arn:aws:s3:::auditlens2/AuditLens/*"},
    {"Effect": "Allow", "Action": "s3:DeleteObject", "Resource": "arn:aws:s3:::auditlens2/AuditLens/_incoming/*"},
    {"Effect": "Allow", "Action": "s3:ListBucket", "Resource": "arn:aws:s3:::auditlens2", "Condition": {"StringLike": {"s3:prefix": "AuditLens/*"}}}
  ]
}
```

**Lifecycle rules** (bucket → Management), for the folder `AuditLens/_incoming/`: delete files after 1 day.

Then check everything from `backend/` with `.venv/bin/python scripts/check_s3.py`.

## 10. Replace, delete and clean up

| Case | What happens |
|---|---|
| Replace | New `v{n}` plus a `document_versions` row. Old versions stay available to staff. |
| Delete | Hidden at once (soft delete). The file stays until its retention date. |
| Permanent removal | A scheduled job deletes the S3 file after retention, sets `purged_at`, and keeps the row as history. |
| Upload abandoned | S3 removes `incoming/` files after 2 days; a job marks the row `failed`. |
| Failure while saving | The step can be repeated safely because the final key is fixed in advance. |
| Same file uploaded twice | The checksum shows a warning; it isn't blocked. |
| Files and database out of step | A weekly job compares both and reports differences. It never deletes by itself. |

**Versioning:** turn on as protection against accidental deletion, and remove old hidden versions after 30 days.

## 11. Cost and growth

- Keep one bucket; S3 has no practical limit on file count.
- Files go directly between browser and S3, so they don't load the API server.
- Move files to cheaper storage after about a year with a lifecycle rule (Intelligent-Tiering or Standard-IA).
- Combine Parquet into files of about 100 MB or more; many tiny files are slow and cost more to query.
- The main running cost is usually downloads to the internet, not storage.

## 12. Order of work after approval

| Step | What | Files |
|---|---|---|
| 1 (done) | Shared storage service; fix the four backend problems | `backend/app/core/{config.py,storage/*}`, `backend/app/modules/documents/*`, `backend/.env.example` |
| 2 | Bucket settings (you apply, or approve each one) | AWS only |
| 3 | File requests, Documents page, chat attachments | `ClientDetailPage.tsx`, `DocumentsPage.tsx`, `CommunicationPage.tsx`, new `shared/api/documents.ts`, `tasks/*` |
| 4 | Onboarding certificates | `ClientOnboardPage.tsx`, `clients/*` |
| 5 | Work Center and audit uploads | `WorkCenterPage.tsx`, `AuditPage.tsx` |
| 6 | GST and TDS files, with those modules | `GSTPage.tsx`, `TDSPage.tsx` |
| 7 | Clean-up jobs, virus scanning, Parquet | `backend/app/core/storage/jobs.py` |

## 13. Tests

Automatic, against a local S3 stand-in: upload and download; another client's or firm's file refused; wrong type, oversized and disguised files refused; same filename twice gives two files; replacing keeps the old version; abandoned upload cleaned up; repeated `complete` is harmless; database and S3 agree. **Result: 50 backend tests pass**, and the three connected screens were checked in a browser against the stand-in. Not covered: the clean-up job (step 7), and S3's own enforcement of the link size limit, which the stand-in does not do; `check_s3.py` tests that on the real bucket.

## 14. Risks and open questions

**Assumptions:** one firm for now (the structure already supports more); staff can see all clients, as the app does today.

**Risks:** bucket settings are unverified; the backend runs on Python 3.9, which the AWS library no longer supports, so upgrade to 3.11 or later before launch; S3 has not been tested at all yet.

**To decide:**
1. ~~Approve the folder structure in section 1.~~ Approved.
2. Is `auditlens2` for production only, or will development use it too? Answer: development only. Production gets its own bucket with the same structure.
3. Retention periods (section 4).
4. Virus scanning from the first release, or later?
5. Parquet: answered, see section 1 (`scripts/export_messages.py`).

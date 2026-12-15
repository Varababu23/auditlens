# AuditLens — Document Metadata & AWS S3 Storage Architecture

**Status: PROPOSAL ONLY, nothing executed.** The frontend contains **no S3/AWS/bucket/object-key/presigned-URL code**. Every storage-column proposal below is **architecture-driven (your brief), not frontend-evidenced**, and needs approval. The backend is unavailable, so the current meaning of `documents.file_path` is **unverified**.

## 1. Frontend upload workflows (all inspected)
| Place | Evidence | What happens today |
|---|---|---|
| Client onboarding doc slot | `ClientOnboardPage.tsx:513` `<input type=file onChange={()=>toast…}>` | toast only; file discarded |
| Client detail "File requests" | `ClientDetailPage.tsx onFile` | keeps `{name, at}` in local state; toast says "demo — not stored" |
| GST import / books / return files | `GSTPage.tsx:714,955,961` (`.xlsx,.xls,.csv`) | `setTimeout` simulated; only the name is toasted; not parsed |
| TDS FVU / recon files | `TDSPage.tsx:476,638,760` (`.txt,.fvu`; `.xlsx,.xls,.csv`) | simulated; keeps `uploadedFile` name |
| Documents share/outbox | `useCommOutbox`, `DocumentsPage` | attachments are `{name,size:string,url?}` |
| Task request upload | `tasksApi` `PATCH /tasks/{t}/documents/{d}/upload` (no body) | marks received; **no file is sent** |
**Conclusion:** the FE never transmits file bytes. There is no multipart/FormData for files. So the file-upload API contract is **undefined** and cannot be verified; I can only design the metadata the database should hold.

## 2. Existing structures (verified)
`documents` already has: `document_id, tenant_id, organization_id (NOT NULL), branch_id, document_code, document_name, document_type, document_category, financial_year, document_source, file_name, original_file_name, file_path TEXT NOT NULL, file_extension, mime_type, file_size_bytes, uploaded_by, uploaded_at, retention_until, document_status, ocr_*, ai_*, extracted_data JSONB, tags JSONB, is_locked, is_deleted, deleted_at…`
`document_versions` (own `file_path`), `document_folders`, `file_processing_jobs`.
Already referencing `documents`: `message_attachments`, `audit_evidence`, `audit_working_papers`, `notice_responses`, `document_request_items`. (`audit_evidence` additionally has its own `file_path`.) `client_notes` already has `storage_provider`, `storage_container`, `storage_file_path` — **a naming precedent**.

Metadata you listed vs existing columns: ID ✅ · tenant ✅ · uploader ✅ · original filename ✅ · stored filename (`file_name`) ✅ · extension ✅ · MIME ✅ · size ✅ · **provider ❌ · region ❌ · bucket ❌ · object key (≈`file_path`, to confirm) · version id ❌ · checksum ❌** · upload status (`document_status` exists; its vocabulary is undefined) · timestamps ✅ · deleted ✅.

## 3. Proposed changes (additive) — SQL in the Plan addendum (F-01…F-04)
| ID | Change | Note |
|---|---|---|
| F-01 | `documents`: add `storage_provider VARCHAR(10)`, `storage_region VARCHAR(30)`, `storage_bucket VARCHAR(63)`, `storage_version_id VARCHAR(255)`, `checksum_sha256 CHAR(64)`; CHECK `storage_provider IN ('s3')` or NULL; unique `(storage_bucket, file_path)` where bucket present | **Object key = existing `file_path`** (reuse, do not add `storage_key`); nullable, no backfill because existing values are unknown. Bucket max 63 chars (S3 rule). **D12: confirm `file_path` holds an object key, not a local path or URL.** |
| F-02 | `document_versions`: same five columns | each version is a separate S3 object (`file_path` already exists) |
| F-03 | `gst_filings.import_document_id`, `tds_returns.fvu_document_id` (nullable FK → `documents`) | FE has import/FVU files per filing; today no link. Reconciliation source files are already covered by `reconciliation_runs.source_document_id_a/b` (M006). |
| F-04 | `document_schema.documents.organization_id` stays NOT NULL | Note: personal/internal documents without a client would not fit; the FE has none persisted (outbox items always have a client). **No change.** |
**Not proposed:** a generic `document_links(entity_type, entity_id)` table — existing nullable FKs already cover chat, audit evidence, working papers, notices and request items; adding one would duplicate relationships ("avoid unnecessary structures"). Revisit only if you need one document attached to many business records of the same kind.
**Document reuse across modules:** a document may be referenced by many rows (message attachments, request items, evidence) via FKs — no physical duplicate. Re-sharing in chat = a new `message_attachments` row, not a new document.

## 4. AWS rules the database design assumes (no credentials stored)
Private bucket; encryption at rest (SSE) and bucket versioning are infrastructure settings, recorded only as `storage_version_id`. Presigned URLs are generated on demand and **never persisted** (`message_attachments.file_url` must not hold them). Tenant isolation: key prefix `tenant_id/organization_id/…` is a convention for the backend; the database enforces tenant consistency through `documents.tenant_id` + composite FKs (E-02). Retention: existing `retention_until`. Orphan cleanup: `file_processing_jobs`/`document_status` can track, but a dedicated job table is **not** proposed without a backend.
`storage_used_gb` on `organizations` has no maintenance mechanism (derivable from `SUM(file_size_bytes)`).

## 5. Open decisions
D12 (what `file_path` contains; S3 only or also local), D13 (approve architecture-driven columns), D15 (retention/deletion policy, orphan cleanup, whether to store `checksum_sha256`), the undefined `document_status` / `document_source` vocabularies (received vs sent has no column).

# AuditLens — AWS / Parquet / PostgreSQL Mapping

**Status: UNRESOLVED BY EVIDENCE. I cannot describe an "existing Parquet implementation" because none was supplied.**

## 1. What I searched
Case-insensitive search of the entire frontend `src` (`.ts`, `.tsx`, `.json`, `.md`, env files) for: `parquet`, `s3`, `aws`, `bucket`, `presign`, `objectkey`/`object_key`, `amazonaws`, `checksum`, `mime`, `FormData`, `multipart`. Results: **zero Parquet references, zero AWS/S3/bucket/presigned references, zero multipart uploads.** The only `s3`-like hits were unrelated names (`ps3` mock id, `items3ca` audit form state). In the database DDL, no column or comment mentions Parquet or S3; `client_notes` has generic `storage_provider/storage_container/storage_file_path`, and `documents.file_path` exists.
Not available to me: backend code, infrastructure config, any Parquet file or its schema, the Postman collection (it belongs to a different project).

## 2. Consequences
| Brief asks | Answer |
|---|---|
| Which data is in Parquet? | **Unverified — no evidence.** |
| Are chat messages in Parquet? | **Unverified.** The FE and DDL treat messages as relational rows (`messages`). Do not assume. |
| Do Parquet records contain chat/communication/document/sender IDs? | Unverified. |
| How are Parquet files retrieved/displayed? | The FE never reads Parquet; it consumes JSON from `/communications/...`. If Parquet is used, it is behind the backend. |
| Parquet metadata table | **Not created.** Creating columns "blindly" is forbidden by your brief. |

## 3. What can be said safely
- A Parquet file in S3 is physically just a file: it can already be described in `documents` (`file_extension='parquet'`, `mime_type='application/vnd.apache.parquet'`, `file_size_bytes`, plus F-01 storage columns). No extra table is needed for *registering the file*.
- A separate dataset table is justified **only** if Parquet files need properties that `documents` lacks: schema version, record count, partition keys, or per-chat/per-message coverage. Conditional draft (**not in the plan, not to be run**):
```sql
-- CONDITIONAL on D14 evidence: storage_datasets(dataset_id, tenant_id, document_id UNIQUE FK, dataset_kind, schema_version, record_count,
--   partition_info JSONB, conversation_id NULL FK, first_sent_at, last_sent_at, storage_status)
```
- PostgreSQL stays authoritative for IDs, relations and metadata; S3 holds bytes (your fixed architecture).

## 4. Recommended architecture (see Communication doc §6)
Option **A**: live messages and relationships in PostgreSQL; attachments in S3 referenced via `documents`. Option **C** (Parquet archive) only if you confirm a real archive/analytics workload; Option **B** (Parquet-backed live chat) is not recommended (no updates/read-state/transactions). **No migration between stores is proposed.**

## 4b. What I need from you to close this (D14)
1. Does any Parquet file exist or get produced today? Where (bucket/prefix) and by which process?
2. Its columns (a sample file or schema), and whether it contains chat messages, document lists, or analytics extracts.
3. How it is read by the application (which service/endpoint).
Until then, "Parquet references properly represented" is **unmet / unverifiable**, not silently assumed.

---
## UPDATE 2026-12-10 — tables now created (M015), on your instruction
You confirmed Parquet files are stored on AWS (bucket details later) and asked for tables that store the Parquet references and map message/document details to them. Parquet's internal columns are still unknown, so only generic, schema-independent metadata is stored.
| Table | Purpose | Key columns |
|---|---|---|
| `document_schema.parquet_files` | one row per Parquet object in S3 | `tenant_id`, `dataset_type` (communication / document_metadata / other), optional `conversation_id`, `storage_bucket`, `storage_key`, generated `storage_uri` (`s3://bucket/key`), `storage_version_id`, `file_name`, `file_size_bytes`, `checksum_sha256`, `schema_version`, `record_count`, `period_from/to`, `partition_info` JSONB, `storage_status` (pending/available/failed/archived), soft delete |
| `document_schema.parquet_record_refs` | which Parquet file (and row) holds a given message and/or document | `parquet_file_id`, `message_id`, `document_id` (at least one), `row_number`, tenant-aware composite FKs to files, messages, documents |
Rules enforced: unique `(bucket, key)` per file; one reference per file/message/document combination; cross-tenant references rejected; no presigned URLs or credentials anywhere. `documents` and `document_versions` also get a generated `storage_uri`. When you send the bucket and a sample file, `schema_version`, `partition_info` and `dataset_type` values can be tightened.

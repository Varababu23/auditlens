# AuditLens — Migration Verification

## Status: M001–M012 EXECUTED on a throwaway local PostgreSQL 18.4 cluster (results below). Not run on any other database. Part 2 (M013/M014) and backend behaviour are NOT verified.

### What HAS been checked (static, no database involved)
A Python script (`scratchpad/chk.py`, regex-based, run against `db_parsed.json` = the parsed baseline DDL) confirmed for `Forward.sql`, `Forward_M012_indexes.sql` and `Rollback.sql`:
- every `schema.table` referenced exists in the baseline or is created by the forward script;
- every `REFERENCES table(col)` target exists;
- every column used in `CREATE INDEX` (including partial-index predicates) exists;
- every `ALTER COLUMN` target exists;
- every table getting a composite `(organization_id, tenant_id)` FK has both columns;
- the text of the existing CHECK constraints that `drop_checks()` matches (`draft`, `yes_no`, `whatsapp`) is present in the baseline.
Spot-checked columns used in UPDATE/backfill statements (branch applicability flags, task assignee columns, TAN, plan name, etc.) all exist.

**Limits of this check:** it is a name-existence check, not a SQL parser. Syntax errors, type errors, lock behaviour, and runtime failures are **unverified**.

### What is NOT verified
Syntax on a real server · that the baseline script itself loads cleanly · forward idempotence · rollback correctness · data backfills · pre-check behaviour on dirty data · index build behaviour · FE/backend behaviour against the new schema (no backend supplied).

### Known caveats to watch during the first real run
1. `ADD CONSTRAINT` statements are not `IF NOT EXISTS`; re-running a migration after partial success will fail. Each migration is a transaction, so a failed one leaves no partial state; a successful one must not be re-run.
2. M001 `ADD CONSTRAINT ... CHECK` for `notifications.severity` etc. is in the same transaction as the column.
3. M009 will abort (by design) if any existing row violates tenant consistency.
4. M010 uses `digest()` (pgcrypto, already installed by the schema-creation script).
5. M012 uses `CONCURRENTLY`: run in autocommit, check for INVALID indexes afterwards.
6. Rollback of M008 aborts if data already uses the new values; this is intentional.
7. `tds_section_master` is created empty; the TDS rates need your authoritative list.

### Procedure (to run once you name a throwaway database/server)
All steps use a NEW empty database, e.g. `auditlens_verify`. Never production.
```bash
createdb auditlens_verify
psql -v ON_ERROR_STOP=1 -d auditlens_verify -f "/Users/spicarts/Downloads/Schemas_Creation.sql"
psql -v ON_ERROR_STOP=1 -d auditlens_verify -f "/Users/spicarts/Downloads/POSTRE SQL TABLES AUDIT.sql"
```
1. Baseline: count tables/columns (expect 77 / 1,277) and compare with `AuditLens_Database_Inventory.md`.
2. Insert a small synthetic fixture (two tenants, orgs, branches, tasks, user_permissions, sessions) to exercise backfills and pre-checks.
3. Forward: `psql -v ON_ERROR_STOP=1 -d auditlens_verify -f AuditLens_Migration_Forward.sql`, then M012 file.
4. Catalog checks: expected new tables (21) and columns exist; `SELECT * FROM pg_index WHERE NOT indisvalid` is empty; `SELECT conname FROM pg_constraint WHERE NOT convalidated` is empty.
5. Integrity checks: orphan FK queries, backfill counts (`task_assignees` = tasks with an assignee; `gst_enabled` consistent with branches), duplicate checks for each new unique index.
6. Negative tests: cross-tenant branch insert is rejected; duplicate `(user_id, screen)` rejected; `tds_returns.status='in_review'` accepted.
7. Rollback: run `AuditLens_Migration_Rollback.sql`; re-dump catalog and diff against step 1 (expect identical, aside from dropped-data caveats).
8. Re-apply forward after rollback to confirm repeatability.
9. Record every command and its real output in this file under "Results" (none exist yet).

## Results (actually run, 2026-12-09)
**Environment.** The server already running on port 5432 requires a password, so it was NOT used. A private temporary cluster was created with `initdb` in the scratchpad (PostgreSQL 18.4, port 55432, unix socket only), database `auditlens_verify`. That cluster has since been stopped and deleted.

| Step | Result |
|---|---|
| Load `Schemas_Creation.sql` + `POSTRE SQL TABLES AUDIT.sql` (ON_ERROR_STOP) | OK; 77 tables, 1,277 columns |
| Synthetic fixture (`tools/fixture.sql`) | loaded |
| `AuditLens_Migration_Forward.sql` | OK, 10 transactions committed, 0 errors |
| `AuditLens_Migration_Forward_M012_indexes.sql` | OK, 40 indexes, 0 invalid |
| Catalog after forward | 98 tables (77+21); 0 invalid indexes; 0 unvalidated constraints |
| Backfills | task_assignees 1 (lead); org flags t/f/t; branch tenant_id filled; refresh_token_hash filled |
| Negative tests | cross-tenant branch rejected; duplicate (user_id,screen) rejected; duplicate active task assignee rejected |
| Positive tests | `in_review` / `portal` CHECKs widened; user with NULL mobile inserted |
| Rollback #1 | Blocked by design at R008 (my own NULL-mobile test row); after deleting it: OK |
| Column catalog after rollback vs baseline | identical (1,277 columns) |
| Re-apply forward + M012, then rollback M012 + main | OK; catalog identical again; 0 `ix_` indexes left |

Defect found: M012 had no rollback file; `AuditLens_Migration_Rollback_M012_indexes.sql` added.

**Not verified.** Tiny fixture only; dirty-data pre-checks (other than the mobile guard); tenant-scoped unique indexes not exercised separately (old global UNIQUE fire first); no backend, so FE→API→DB unverified.

**Note on this file's history.** The original scratchpad copy was lost to a routine cleanup and rebuilt from the session transcript; text is equivalent.

---
## Second run (2026-12-10) — core migrations after GST/TDS/Audit were deferred, plus Part 2 (M013/M014)
Fresh temporary PostgreSQL 18.4 cluster (port 55433, socket only; stopped and deleted afterwards). Files: `AuditLens_Migration_Forward.sql` (core), `..._M013_M014_comm_docs.sql`, `..._M012_indexes.sql` (core + 2 attachment indexes = 20 indexes).
| Step | Result |
|---|---|
| Baseline + extended fixture (adds a document, conversation, message, participant, attachment) | loaded; 1,277 columns |
| Forward core, M013/M014, M012 | all rc=0, no errors |
| After forward | 88 tables (77 + 11 core new); 0 invalid indexes; 0 unvalidated constraints; tenant_id backfilled on messages / participants / attachments |
| Negative tests | cross-tenant attachment rejected (`fk_attachments_msg_tenant`); same document twice in one message rejected; attachment with neither document nor file name rejected; duplicate participant rejected; `storage_provider='s3'` without bucket rejected |
| Positive test | provider+bucket+region+checksum update accepted |
| Rollback chain (M012 → M013/14 → main) | all rc=0; column catalog identical to a separately built baseline (1,277 rows); 0 leftover `ix_` indexes, 0 tenant FKs |
| Re-apply all three forward files | rc=0 |
Not verified: dirty-data pre-check failures for M013 (the assert helpers exist but were not triggered), large data volumes, backend behaviour, the deferred GST/TDS/Audit file (not run).

---
## Third run (2026-12-10) — revised chat (1-to-1, per-message unread) + Parquet tables (M015)
Fresh temporary cluster (port 55434, deleted afterwards). Results: all forward files rc=0; 90 tables; 0 invalid indexes.
- Unread badge query returned 1 for the recipient; after marking read, 0.
- Third participant in a chat rejected by trigger; `read_at` on an unread message rejected.
- `storage_uri` generated correctly for documents (`s3://bkt/k/a.pdf`) and Parquet files (`s3://pq-bkt/chat/c01/2026-12.parquet`).
- Duplicate bucket/key rejected; duplicate file/message/document reference rejected; reference with neither message nor document rejected; cross-tenant reference rejected.
- One SQL join traced user → chat → message → attachment → document (S3 URI) → Parquet file (S3 URI).
- Rollback chain (M012 → M013/14/15 → main) rc=0; column catalog identical to a separately built baseline; trigger removed; re-apply rc=0.
Not verified: backend/Parquet writer behaviour, real Parquet content, large volumes.

# AuditLens Database — Schema-Wise Ordered Scripts

This directory organizes the complete AuditLens PostgreSQL database (equivalent to `database/full/AuditLens_Create_All.sql`, baseline + migrations `M001–M026`, 11 schemas, 111 tables) into **schema-wise files** in strict execution order.

> **Do not mix** these files with the legacy incremental migration files (`database/000_*.sql .. 150_*.sql`) or `database/full/AuditLens_Create_All.sql` on the same database — choose one installation method.

## Execution Order (Run `00` through `12` on an empty database)

| Order | File | Purpose |
|---|---|---|
| `00` | `00_extensions_and_schemas.sql` | `pgcrypto` extension and all 11 schemas (`core_schema` … `platform_schema`) |
| `01` | `01_core_schema.sql` | `core_schema` functions (`next_id`, `give_role_id`, `fn_tenant_status_sync`), 19 tables, sequences, defaults, constraints, indexes, intra-schema FKs & triggers *(must run before `02–11` because every table uses `core_schema.next_id()`)* |
| `02` | `02_workflow_schema.sql` | `workflow_schema` (17 tables: tasks, checklists, calendar, notifications, approvals, comments, queries) |
| `03` | `03_audit_schema.sql` | `audit_schema` (14 tables: audit engagements, stages, clauses, observations, evidence, working papers, questionnaires, sign-offs) |
| `04` | `04_compliance_schema.sql` | `compliance_schema` (27 tables: GST registrations/filings/sheets, TDS configs/returns/challans/deductees, reconciliations, vendors, tax masters, portal credentials) |
| `05` | `05_document_schema.sql` | `document_schema` (8 tables: documents, versions, folders, document requests/items, file processing jobs, Parquet archive index) |
| `06` | `06_communication_schema.sql` | `communication_schema` (function `fn_participants_max_two`, 7 tables: conversations, participants, messages, attachments, channel settings, reminder/access logs, trigger) |
| `07` | `07_notice_schema.sql` | `notice_schema` (3 tables: notices, responses, workflow history) |
| `08` | `08_billing_schema.sql` | `billing_schema` (6 tables: subscription plans, subscriptions, history, invoices, payments, PAN ledger) |
| `09` | `09_security_schema.sql` | `security_schema` (2 tables: activity logs, audit logs) |
| `10` | `10_system_schema.sql` | `system_schema` (5 tables: system settings, email templates, report templates/instances, scheduled jobs) |
| `11` | `11_platform_schema.sql` | `platform_schema` (function `fn_firm_infrastructure_default`, 2 tables: firm infrastructure, infrastructure checks) |
| `12` | `12_cross_schema_constraints_and_triggers.sql` | All cross-schema foreign keys (275 FKs) + cross-schema trigger `trg_firm_infrastructure_default` |

## Maintenance & Verification Scripts

| Order | File | Purpose |
|---|---|---|
| `13` | `13_check_mock_data.sql` | Read-only single-`SELECT` inspection script (pgAdmin & `psql` safe) that scans all 111 tables for mock, seed, dummy, or placeholder records |
| `14` | `14_cleanup_mock_data.sql` | Transactional mock/test data cleanup script in topological FK order (preserves schema structure, `core_schema.roles`, and allowlisted tenants) |

## Re-loading Mock / Sample Data (Development Only)

To load sample data into an empty schema:
```bash
psql "<DATABASE_URL>" -v ON_ERROR_STOP=1 -f database/seed/AuditLens_Sample_Data.sql
```
*(Optional)* Add 2 additional sample firms (`LOTUS`, `BANYAN`) and sample S3 files:
```bash
cd backend
.venv/bin/python scripts/store_sample_files.py
.venv/bin/python scripts/add_sample_firms.py --go
```

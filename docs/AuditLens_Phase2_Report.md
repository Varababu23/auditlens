# AuditLens — Phase 2: DB Analysis, Frontend↔DB Mapping, Gap Analysis, SQL Modification Plan

**Status: PLAN ONLY. No SQL was executed, no database was connected to, no file was modified.** Everything in Part 4 is a *proposal for your review*.

Inputs: `POSTRE SQL TABLES AUDIT.sql` (1,676 lines, read in full) and `Schemas_Creation.sql` (16 lines, read in full). Frontend facts come from the Phase 1 report.
`Schemas_Creation.sql` is identical to the bootstrap block of the big file (same 10 schemas) plus the `pgcrypto` extension line. I did not open `Create_All_Tables.sql` (the file name the header comment refers to) — I only used the two files you attached.

Evidence tags: **[DB]** read from the SQL · **[FE]** from Phase 1 frontend analysis · **[I]** my inference (needs your confirmation) · **[U]** cannot be determined from the two inputs.

Important limit: the **backend/API layer is not provided**. A mapping "frontend field → column" therefore assumes a backend that translates between them. Where I write "maps to", it is a *candidate*, not a fact.

---

## Part 1 — Database Structure Analysis

### 1.1 Inventory [DB]
10 schemas, **77 tables**, 1 extension (`pgcrypto`, for `gen_random_uuid()`).

| Schema | Tables |
|---|---|
| core_schema (14) | tenants, roles, users, organizations, user_sessions, user_permissions, branches, engagements, client_notes, key_management_persons, onboarding_status, organization_addresses, organization_bank_accounts, organization_contacts |
| compliance_schema (17) | compliance_master, hsn_sac_master, gst_registrations, organization_filing_configurations, portal_credentials, tds_configurations, vendors, gst_filings, gst_challans, gst_return_b2b_invoices, gst_return_b2cs_items, gst_return_hsn_summary, gst_tds_challans, tds_returns, tds_challans, tds_deductee_details, tds_transactions |
| audit_schema (14) | audit_templates, audit_engagements, custom_audit_clauses, organization_clause_configurations, audit_clauses, audit_stages, audit_questionnaires, audit_risk_assessments, audit_clause_responses, audit_observations, audit_evidence, audit_questionnaire_responses, audit_sign_offs, audit_working_papers |
| document_schema (6) | documents, document_versions, file_processing_jobs, document_folders, document_requests, document_request_items |
| workflow_schema (9) | tasks, notifications, notification_preferences, comments, pending_actions, queries, task_extension_requests, task_reminders, task_status_history |
| notice_schema (3) | notices, notice_responses, notice_workflow_history |
| communication_schema (4) | conversations, messages, conversation_participants, message_attachments |
| security_schema (2) | audit_logs, activity_logs |
| billing_schema (3) | subscription_plans, subscriptions, subscription_invoices |
| system_schema (5) | email_templates, report_templates, report_instances, scheduled_jobs, system_settings |

### 1.2 Conventions observed [DB]
- UUID primary keys (`gen_random_uuid()`), named `<entity>_id`.
- Two table "generations": **[V001]** tables carry the full audit set (`created_at/updated_at/row_version/created_by/updated_by/is_deleted/deleted_at/is_active`); **[V002]** tables are leaner — many child tables have only `row_version` + timestamps, and the smallest have none (e.g. `audit_questionnaires`, `gst_return_*`, `tds_challans`, `task_reminders`, `queries`).
- Soft delete (`is_deleted`, `deleted_at`) on most parent tables; none on most child tables.
- Optimistic concurrency via `row_version` (no trigger maintains it).
- Enums are `VARCHAR` — free text on V001 tables, `CHECK (… IN …)` on V002 tables.
- Multi-tenancy: `tenant_id` on most parent tables; absent on `branches`, `engagements`, `key_management_persons`, `onboarding_status`, `organization_addresses`, all `audit_*` except `audit_engagements/clauses/…responses/observations/evidence/custom/config`, and most child tables.
- JSONB used for flexible data: `roles.permissions`, `organizations.compliance_configuration`, `organizations.communication_preferences`, `tasks.workflow_data`, `gst_registrations.return_types`, `tds_configurations.rule_configuration`, `audit_templates.clause_structure`, `organization_clause_configurations.*`.
- Secrets: `encrypted_gst_password`, `portal_credentials.encrypted_password` (+ `encryption_key_reference`).

### 1.3 Relationships declared in the DDL [DB]
Only relationships that appear as `REFERENCES` are listed.
- `tenants` → users, organizations, subscriptions, sessions, permissions, notifications, tasks, documents, etc.
- `organizations` → branches, addresses, contacts, bank accounts, KMPs, onboarding_status, engagements, gst_registrations, filing configs, portal_credentials, tds_configurations, vendors, tasks, notices, documents, conversations.
- `branches` → engagements, gst_registrations (NOT NULL), tds_configurations (NOT NULL), vendors (NOT NULL), tds_returns (NOT NULL), audit_engagements (NOT NULL).
- `engagements` → `audit_engagements` (NOT NULL). 
- `gst_registrations` → `gst_filings` → (challans, b2b invoices, b2cs items, hsn summary, gst_tds_challans).
- `tds_returns` → `tds_challans`, `tds_deductee_details` (also → challan optional). `tds_transactions` → vendors, tds_configurations.
- `audit_engagements` → clauses, stages, questionnaires, risk assessments, responses, observations, evidence, sign-offs, working papers, tasks (optional).
- `audit_templates` → `organization_clause_configurations`.
- `tasks` → document_requests, pending_actions, queries, extension requests, reminders, status history, conversations.
- `documents` → versions, processing jobs, request items, evidence, working papers, notice responses, message attachments.
- `users` is referenced by `created_by/updated_by` and many assignee/reviewer columns. Self-references: `users.created_by/updated_by`, `document_folders.parent_folder_id`, `comments.parent_comment_id`. 
- Deferred FKs (`DO $$ … ADD CONSTRAINT`) for `tenants`, `roles`, `compliance_master`, `hsn_sac_master` `created_by/updated_by` → users.
- Creation order is consistent with dependencies (I checked each forward reference: documents precedes audit_evidence/working_papers; tasks precedes document_requests; etc.).

### 1.4 Structural observations / risks in the DDL [DB]
1. **No indexes** other than PKs and UNIQUE constraints (`CREATE INDEX` count = 0). No views, triggers, functions, or RLS. FK columns (`tenant_id`, `organization_id`, `filing_id`, …) are unindexed.
2. **Global uniqueness vs multi-tenancy**: UNIQUE constraints are global, not per tenant — `organizations.pan_number/cin_number/llpin`, `branches.gstin/branch_code`, `gst_registrations.gstin_number`, `tds_configurations.tan_number`, `users.email/mobile/employee_code`, `engagements.engagement_code`, `vendors.vendor_code`, `tasks.task_code`, `documents.document_code`, `audit_engagements.audit_code`, `custom_audit_clauses.clause_code`, `audit_observations.observation_number`. Two different CA firms (tenants) serving the same client PAN, or both using code `T-0001`, would collide. [I] whether this is intended depends on your tenancy model.
3. **Missing natural-key uniqueness**: `user_permissions(user_id, screen)`, `notification_preferences(user_id, event_type, channel)`, `system_settings(scope, tenant_id, key)`, `conversation_participants(conversation_id, user_id)`, `document_versions(document_id, version_number)`, `audit_stages(audit_engagement_id, stage_name)`, `audit_clauses(audit_engagement_id, clause_number)`.
4. **Type inconsistencies**: TAN is `VARCHAR(10)` in `tds_returns.tan` but `VARCHAR(20)` in `tds_configurations.tan_number`; `tds_returns` has no FK to `tds_configurations`. `tds_challans.challan_no VARCHAR(5)` vs `gst_challans.challan_no VARCHAR(50)`.
5. **Dangling UUID columns without FK**: `onboarding_status.onboarding_owner`, `audit_templates.created_by/updated_by`, `workflow_schema.notifications.reference_id` (polymorphic, expected), `comments.entity_id` and `activity_logs.entity_id` (polymorphic, expected).
6. **Plan duplication**: `tenants.subscription_plan/max_users/storage_limit_gb`, `subscriptions.plan_name/max_users/storage_limit_gb`, and `subscription_plans` are not linked by FK; `subscriptions.plan_name` is free text.
7. **`user_sessions.refresh_token TEXT UNIQUE`** implies the raw token is stored. [I] A hash would be safer; this is a design decision for you.
8. `user_permissions` has `can_view/can_edit/can_delete` and **no `can_create`**.
9. `audit_observations.clause_id` is **NOT NULL**; observations cannot exist without a clause.
10. `users.mobile` is **NOT NULL UNIQUE**; `users.password_hash` NOT NULL.
11. `tds_returns.status` CHECK allows only `draft | submitted | filed`.
12. `conversations.channel` CHECK: `internal | whatsapp | email | sms`; `messages.source` CHECK: `internal | whatsapp | email`.
13. Syntax/semantic validation by actually running the script was **not performed** (no database used).

---

## Part 2 — Frontend → DB Mapping (candidates)

Legend: ✅ clear candidate · ⚠️ partial / needs decision · ❌ no storage in the schema.

### 2.1 Auth, users, roles, permissions
| Frontend [FE] | Candidate in DB | Status |
|---|---|---|
| `User.id` (declared `number`) | `users.user_id` (UUID) | ⚠️ type mismatch (FE numeric) |
| `firm_id` | `users.tenant_id` | ✅ |
| `email`, `full_name`, `is_active`, `created_at` | same-named columns | ✅ |
| `phone` (optional in UI) | `users.mobile` NOT NULL UNIQUE | ⚠️ optionality |
| `role` (`super_admin/admin/article/client`) | `users.role_id` → `roles.role_code` | ⚠️ role codes must be seeded; `roles` has no tenant_id |
| `last_active` | `users.last_login_at` (approx.) | ⚠️ |
| password (min 8) | `users.password_hash` | ✅ |
| `permissions[]` (screen, can_view/create/edit/delete) | `user_permissions` (view/edit/delete) | ⚠️ no `can_create` |
| `client_id` (client-role user bound to a client) | none | ❌ no user↔organization link |
| `emergency_name`, `emergency_phone` | none | ❌ |
| Approval requests (user_create, role_change, permission_change, permission_mod; reject reason) — localStorage | none | ❌ |
| `/auth/login` `/me` `/logout` `/refresh` | `users`, `user_sessions` (refresh token, expiry, revoked_at) | ✅ |
| Active Sessions tab (placeholder) | `user_sessions` | ✅ |
| Seed demo `/auth/seed-demo` | needs seed rows for roles/tenant/users | ⚠️ data, not schema |

### 2.2 Clients / organizations / onboarding
| Frontend | Candidate | Status |
|---|---|---|
| `Client.legal_name`, `trade_name` | `organizations.legal_name`, `trade_name` | ✅ |
| `pan` | `organizations.pan_number` | ✅ |
| `contact_name/email/phone` | `organizations.primary_contact_*` (+ `organization_contacts`) | ✅ |
| `address`, `state`, pincode, city | `organization_addresses` | ✅ |
| `gstin` (single) | `gst_registrations.gstin_number` (via branch) / `branches.gstin` | ⚠️ client has many GSTINs in onboarding; each needs a branch (NOT NULL) |
| `assigned_admin_id`, `assigned_article_id` | `relationship_manager_id` / `assigned_auditor_id` / `escalation_manager_id` | ⚠️ semantic mapping to confirm |
| `gst_enabled/tds_enabled/audit_enabled` | `branches.is_*_applicable` or `organizations.compliance_configuration` | ⚠️ per-branch vs per-org |
| `is_active` | `organizations.is_active` | ✅ |
| Org type, individual vs non-individual names | `organization_type`; individuals: `first/last` split not stored | ⚠️ |
| Designation per org type, DIN | `key_management_persons` | ✅ |
| TAN (+ TRACES creds) | `tds_configurations.tan_number`; `portal_credentials` | ✅ |
| GST entry: gstin, state, regType, frequency, username, password | `gst_registrations` (type, frequency, `gst_username`, `encrypted_gst_password`); state from GSTIN/branch `state_code` | ✅ |
| 17 registration types (Factory/Trade licence, RERA, SEBI, 12A, 80G, NGO, EPF, ESI, …) | only PAN/CIN/LLPIN/GSTIN/TAN have columns | ❌ no general "registrations" table |
| Branch details (branch PAN required) | `branches` (no PAN column) | ⚠️ |
| Settings profile: notifications, comm modes, whatsapp/email/portal, language | `organizations.communication_preferences` JSONB | ⚠️ JSON shape undefined |
| Module doc templates (gst/tds/audit) | none (static FE constants) | ❌ |
| Onboarding draft (localStorage) | `onboarding_status` (stage, completion %, flags) | ⚠️ it tracks status, not draft payload |
| `gstr1Due/gstr3bDue/gstr9Due` (unused) | none | — |
| `GET /clients/{id}/activity` | `security_schema.activity_logs` | ✅ |
| Client communication notes | `client_notes` (metadata of a stored conversation file) | ⚠️ |

### 2.3 GST
| Frontend | Candidate | Status |
|---|---|---|
| Return (type GSTR-1/1A/3B/9/9C, FY, month) | `gst_filings` (`return_type`, `financial_year`, `tax_period`, `due_date`, `filing_status`) | ✅ |
| Status draft/submitted/filed | `filing_status` VARCHAR(30) | ✅ |
| Ack no | `acknowledgement_number` | ✅ |
| Overview totals | aggregates over `gst_filings` (`output_tax`, `input_tax_credit`, `net_tax_liability`, `late_fee`, `interest_amount`) | ✅ (derived) |
| GSTR-1 B2B | `gst_return_b2b_invoices` | ✅ |
| GSTR-1 B2CS | `gst_return_b2cs_items` | ✅ |
| GSTR-1 HSN | `gst_return_hsn_summary` | ✅ |
| GSTR-1 B2CL, CDNR, CDNUR, Exemp, Docs issued | none (B2B has `invoice_type` incl. credit/debit notes, but CDNR/CDNUR/B2CL are separate sheets) | ❌ |
| GSTR-3B sections 3.1 / 4 / 5 / 6.1 | none (only aggregate columns on `gst_filings`) | ❌ |
| GSTR-9/9C annual summary | none | ❌ |
| Prep mode (Nil/Online/Import) | none | ❌ |
| Import file (.xlsx/.csv) | `documents` + `file_processing_jobs` | ⚠️ |
| Reconciliation (6 types, From/To month, rows inv/books/portal/diff/status, auto-match tolerance) | none | ❌ |
| Portal credentials (GST) | `gst_registrations.gst_username/encrypted_gst_password`; `portal_credentials` | ✅ |
| Return due-date rules (GSTR-1 11th etc.) | none (computed in FE) | ⚠️ master data? |
| e-invoicing, LUT, reviewer/approver (orphan FilingConfig) | `gst_registrations.e_invoicing_applicable/lut_applicable`; `organization_filing_configurations.default_reviewer/approver_user_id` | ✅ |
| GST challans / GSTR-7 TDS challans | `gst_challans`, `gst_tds_challans` | DB ahead of UI (not used in FE) |

### 2.4 TDS
| Frontend | Candidate | Status |
|---|---|---|
| Return: form 24Q/26Q/27Q/27EQ, quarter, FY, status, ack | `tds_returns` | ✅ |
| Status `in_review` (FE `FilingStatus`) | CHECK allows only draft/submitted/filed | ⚠️ |
| Challan: BSR, date, serial, minor head, amount | `tds_challans` (BSR, date, challan_no, deposit_amount, tds_amount, interest, late_fee, mode) | ⚠️ minor head, serial semantic |
| Deductee rows / section / rate | `tds_deductee_details` | ✅ |
| Section-rate table (194C 2%, 194J 10%, …) | none (`compliance_master.gst_rate` is GST-only) | ❌ |
| Deductor category, period dates | derived in FE | — |
| TAN + TRACES credentials | `tds_configurations.tan_number`; `portal_credentials` | ✅ |
| FVU upload | `documents` | ⚠️ |
| Reconciliation books vs challan vs AIS/26AS | none | ❌ |
| Vendor-wise transactions (`tds_transactions`) | not present in FE | DB ahead of UI |
| Overview `total_tds` | SUM over deductee/challan columns | ✅ (derived; choice of source needed) |

### 2.5 Audit
| Frontend | Candidate | Status |
|---|---|---|
| Engagements (8 audit types) | `audit_engagements` (+ `core_schema.engagements`) | ✅ (two-table relationship to confirm) |
| Stages (Statutory 8, Tax 2) | `audit_stages` (`status` incl. `na`) | ✅ |
| CARO clauses / Form 3CD clauses / checklist sections & items | `audit_templates.clause_structure`, `audit_clauses`, `audit_clause_responses`, `organization_clause_configurations` | ✅ |
| `addCustomItem` (custom checklist item) | `custom_audit_clauses` | ✅ |
| Working papers | `audit_working_papers` | ✅ |
| Observations (open/mgmt_pending/under_review/resolved) | `audit_observations` | ⚠️ `clause_id` NOT NULL |
| Documents / evidence | `audit_evidence`, `documents` | ✅ |
| Risks (score, likelihood, impact) | `audit_risk_assessments` (inherent/control/detection/overall) | ⚠️ different model |
| Materiality (0.5% / 75% / 5%) | none | ❌ (text only in FE) |
| Tax forms 3CA/3CB/3CD/3CE | templates (`audit_type`) | ⚠️ |
| Sign-off | `audit_sign_offs` | ✅ |
| Health/progress % | `completion_percentage` (stored) vs FE computed | ⚠️ |
| Questionnaires | `audit_questionnaires` + responses | DB ahead of UI |

### 2.6 Work Center, tasks, notices
| Frontend | Candidate | Status |
|---|---|---|
| WorkItem (title, type, priority critical/high/medium/low, assignee, due, status todo/in_progress/in_review/done) | `workflow_schema.tasks` | ✅ |
| Module-specific fields (gstin, return_period, ack_no, quarter, form_type, notice_no, authority, severity, audit_type, self_review/senior_review) | `tasks.workflow_data` JSONB | ⚠️ JSON shape undefined |
| `task_code` | NOT NULL UNIQUE, FE doesn't supply | ⚠️ backend-generated |
| Pending actions (in_review, extension_request, doc_request, query) | `pending_actions`, `task_extension_requests`, `queries`, `document_requests` | ✅ |
| Comments | `comments` | ✅ |
| Status history | `task_status_history` | ✅ |
| Reminder flags (d2/d1/h12/h2) | `task_reminders` rows (absolute `remind_at`) | ⚠️ preference vs instance |
| Orphan Tasks page: numeric priority 1/2/3 | `tasks.priority` VARCHAR | ⚠️ value domain |
| Document requests / received flags | `document_requests`, `document_request_items` | ✅ |
| Notices (type gst/income_tax, sub_type, received/due, priority, status, 6-step workflow) | `notices`, `notice_responses`, `notice_workflow_history` | ⚠️ no `sub_type`, no `priority` (only `severity`); status CHECK `open/in_progress/responded/closed` vs FE STATUS_MAP |
| Alerts (list, read, read-all, 60 s poll) | `workflow_schema.notifications` (`is_read`, `read_at`) | ⚠️ alert severity/shape to verify |
| Dashboard `stats`, `upcoming_deadlines` | aggregates over tasks/filings | ✅ (derived) |

### 2.7 Communication, documents, settings, reports
| Frontend | Candidate | Status |
|---|---|---|
| Threads/messages | `conversations`, `messages`, `conversation_participants`, `message_attachments` | ✅ |
| Channel `portal` | CHECK excludes `portal` (allows `sms`) | ⚠️ |
| `unread_count` | derived from `messages.is_read` | ✅ |
| Outbox (queued shares) — localStorage | none | ❌ |
| Documents received/sent, share, status | `documents` (`document_source`, `document_status`) | ⚠️ direction not explicit |
| Document versions | `document_versions` | DB ahead of UI |
| Document template library (28 files) | none (static assets) | ❌ |
| Checklists (default 14 packs, custom, work-item) | none | ❌ |
| Calendar events (private/shared, type, remind minutes, completed) | none | ❌ |
| Personal space items | none | ❌ |
| Appearance (theme, font, palette) | none (localStorage) | ❌ |
| Firm/subscription (plan, renewal, PAN usage, storage, seats) | `tenants`, `subscriptions` (`max_organizations`, `used_units`, `renewal_date`, `storage_limit_gb`) | ✅ (PAN usage ≈ used_units [I]; storage *used* is not stored at tenant level) |
| Billing history | `subscription_invoices` | ✅ |
| Firm reminder settings ("GST 5 days", "TDS 7 days", "expiry 30 days") | `system_settings` (scope firm, key/value JSONB) | ⚠️ keys undefined |
| Reports (firm/client) | `report_templates`, `report_instances` | ⚠️ FE static |
| Notification preferences (modal) | `notification_preferences` | ✅ |

### 2.8 Identifier and naming observations
- FE ids are typed `number` in `shared/types` and API signatures (`filingsApi.update(id: number …)`) while DB keys are UUID. FE also uses string ids (`w1`, `c1`) locally. **A contract decision is required** (UUID strings on the API).
- FE uses `firm_id`, `pan`, `gstin`, `phone`, `deadline`; DB uses `tenant_id`, `pan_number`, `gstin_number`/`gstin`, `mobile`, `due_date`. The backend must translate.

---

## Part 3 — Gap Analysis

### 3.1 FE needs something the DB cannot store (❌)
1. User ↔ client link for `client`-role users (`User.client_id`).
2. Approval workflow (user create / role change / permission change) incl. reject reason.
3. `user_permissions.can_create`.
4. Emergency contact (name, phone) on users.
5. General client registrations (17 types) and their details.
6. GST: B2CL, CDNR, CDNUR, Exemp, Docs issued; GSTR-3B sections; GSTR-9/9C summaries; GSTR-2B; return prep mode; reconciliation (runs + rows + decisions).
7. TDS: section/rate master; reconciliation (books vs challan vs AIS/26AS).
8. Audit: materiality, likelihood/impact/score risk model.
9. Calendar events; personal-space items; checklists (default/custom/work-item); communication outbox.
10. Reminder preference flags (2 days/1 day/12 h/2 h) as settings.
11. Firm-level appearance/preferences (currently per-browser localStorage).

### 3.2 Partially supported (⚠️) — need a decision, not necessarily DDL
Phone optionality; role seeding; admin/article ↔ relationship/auditor columns; module flags (org vs branch); per-GSTIN branch requirement; status vocab mismatches (`in_review` in TDS; notice statuses; observation clause NOT NULL); channel `portal`; JSONB shapes (`workflow_data`, `communication_preferences`, `compliance_configuration`, firm settings keys); ids UUID vs number; audit type canonical names (free text).

### 3.3 DB has structures the FE does not use yet (informational)
`gst_challans`, `gst_tds_challans`, `tds_transactions`, `vendors`, `hsn_sac_master`, `compliance_master`, `audit_questionnaires*`, `document_versions`, `document_folders`, `file_processing_jobs`, `organization_bank_accounts`, `client_notes`, `scheduled_jobs`, `email_templates`, `subscription_plans`, `activity_logs`/`audit_logs` (except client activity), `report_*`.

### 3.4 DB-internal issues (independent of the FE)
Items 1–12 of §1.4 (no indexes, global uniqueness vs multi-tenancy, missing natural-key uniques, TAN length mismatch, unlinked plan tables, raw refresh token, etc.).

---

## Part 4 — SQL Modification Plan (FOR REVIEW — NOT EXECUTED)

Principles: additive only (no drops, no type changes of existing columns, no data rewrites); every change is `IF NOT EXISTS`-style safe; follows existing conventions (UUID PK, `row_version`, V001 audit columns, schema placement). **Decision items (D#) need your answer before I finalise the DDL.** I have not written a migration file — only this plan, so nothing can be run by accident. After you approve, I can generate numbered scripts and a rollback script.

### Decisions needed from you
- **D1 Tenancy of uniques**: keep global uniqueness, or make PAN/GSTIN/TAN/codes unique **per tenant** (drop + re-add as composite)? (Changing constraints is not purely additive.)
- **D2 Client-user link**: add `organization_id` to `users`, or a join table `user_organizations` (a client user may see several entities)?
- **D3 Approvals**: one generic `core_schema.approval_requests` table (payload JSONB) as the FE store does — OK?
- **D4 Registrations**: one generic `organization_registrations` table (type + number + JSONB details) vs. typed tables?
- **D5 Persist or keep local**: calendar events, personal space, checklists, outbox, appearance — which should move server-side now?
- **D6 GST sheets**: add dedicated tables for B2CL/CDNR/CDNUR/Exemp/Docs/3B sections/annual, or store per-sheet payload as JSONB rows (`gst_return_sheets`)?
- **D7 Reconciliation**: confirm run + row tables and which of the six types to support first.
- **D8 Status vocabularies**: extend CHECKs (`tds_returns.status` + `in_review`; conversations `portal`) or normalise the frontend?
- **D9 Admin/Article mapping** to `relationship_manager_id` / `assigned_auditor_id`.
- **D10 Id contract**: FE moves to UUID strings (frontend change, outside DB).

### Priority A — blocks features the FE already calls through the API layer (auth/users/clients/alerts/dashboard)
```sql
-- A1 (D2) link client-role users to a client entity
ALTER TABLE core_schema.users
  ADD COLUMN IF NOT EXISTS organization_id UUID NULL REFERENCES core_schema.organizations(organization_id);

-- A2 users: emergency contact (FE sends emergency_name / emergency_phone)
ALTER TABLE core_schema.users
  ADD COLUMN IF NOT EXISTS emergency_contact_name  VARCHAR(255) NULL,
  ADD COLUMN IF NOT EXISTS emergency_contact_mobile VARCHAR(20)  NULL;

-- A3 permissions: FE matrix has Create
ALTER TABLE core_schema.user_permissions
  ADD COLUMN IF NOT EXISTS can_create BOOLEAN NOT NULL DEFAULT FALSE;
CREATE UNIQUE INDEX IF NOT EXISTS uq_user_permissions_user_screen
  ON core_schema.user_permissions (user_id, screen) WHERE is_deleted = FALSE;

-- A4 (D3) approval queue (replaces localStorage 'auditlens-approvals')
CREATE TABLE IF NOT EXISTS core_schema.approval_requests (
  approval_id   UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  tenant_id     UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
  approval_type VARCHAR(30) NOT NULL
                CHECK (approval_type IN ('user_create','role_change','permission_change','permission_mod')),
  target_user_id UUID NULL REFERENCES core_schema.users(user_id),
  requested_by  UUID NOT NULL REFERENCES core_schema.users(user_id),
  payload       JSONB NOT NULL,
  status        VARCHAR(15) NOT NULL DEFAULT 'pending'
                CHECK (status IN ('pending','approved','rejected')),
  reject_reason TEXT NULL,
  resolved_by   UUID NULL REFERENCES core_schema.users(user_id),
  resolved_at   TIMESTAMPTZ NULL,
  row_version   INTEGER NOT NULL DEFAULT 1,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- A5 (D4) registrations captured in onboarding step 5/6
CREATE TABLE IF NOT EXISTS core_schema.organization_registrations (
  registration_id   UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  tenant_id         UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
  organization_id   UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
  branch_id         UUID NULL REFERENCES core_schema.branches(branch_id),
  registration_type VARCHAR(50) NOT NULL,
  registration_number VARCHAR(100) NULL,
  details           JSONB NULL,
  valid_from        DATE NULL,
  valid_to          DATE NULL,
  row_version       INTEGER NOT NULL DEFAULT 1,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_by        UUID NULL REFERENCES core_schema.users(user_id),
  updated_by        UUID NULL REFERENCES core_schema.users(user_id),
  is_active         BOOLEAN NOT NULL DEFAULT TRUE,
  is_deleted        BOOLEAN NOT NULL DEFAULT FALSE,
  deleted_at        TIMESTAMPTZ NULL
);

-- A6 branches: onboarding requires branch PAN
ALTER TABLE core_schema.branches ADD COLUMN IF NOT EXISTS pan_number VARCHAR(10) NULL;
```

### Priority B — module data the pages display (currently mock)
```sql
-- B1 TDS status vocabulary (D8) — replace CHECK to include in_review
ALTER TABLE compliance_schema.tds_returns DROP CONSTRAINT IF EXISTS tds_returns_status_check;
ALTER TABLE compliance_schema.tds_returns
  ADD CONSTRAINT tds_returns_status_check
  CHECK (status IN ('draft','in_review','submitted','filed'));

-- B2 TDS section rate master (FE hard-codes 194C 2%, 194J 10%, 206C(1H) 0.1% …)
CREATE TABLE IF NOT EXISTS compliance_schema.tds_section_master (
  section_id     UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  form_type      VARCHAR(5)  NOT NULL CHECK (form_type IN ('24Q','26Q','27Q','27EQ')),
  section_code   VARCHAR(20) NOT NULL,
  description    VARCHAR(255) NULL,
  default_rate   NUMERIC(5,2) NOT NULL,
  threshold_amount NUMERIC(18,2) NULL,
  effective_from DATE NULL,
  effective_to   DATE NULL,
  is_active      BOOLEAN NOT NULL DEFAULT TRUE,
  row_version    INTEGER NOT NULL DEFAULT 1,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_tds_section_master UNIQUE (form_type, section_code, effective_from)
);

-- B3 (D6) generic per-sheet payload for GST return sheets that have no table yet
--    (B2CL, CDNR, CDNUR, EXEMP, DOCS, 3B 3.1/4/5/6.1, annual summary)
CREATE TABLE IF NOT EXISTS compliance_schema.gst_return_sheets (
  sheet_id    UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  filing_id   UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
  sheet_code  VARCHAR(30) NOT NULL,
  payload     JSONB NOT NULL,
  row_version INTEGER NOT NULL DEFAULT 1,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_gst_return_sheets UNIQUE (filing_id, sheet_code)
);
ALTER TABLE compliance_schema.gst_filings
  ADD COLUMN IF NOT EXISTS preparation_mode VARCHAR(10) NULL
      CHECK (preparation_mode IN ('nil','online','import'));

-- B4 (D7) reconciliation (GST and TDS share the structure)
CREATE TABLE IF NOT EXISTS compliance_schema.reconciliation_runs (
  run_id          UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  tenant_id       UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
  organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
  branch_id       UUID NULL REFERENCES core_schema.branches(branch_id),
  module          VARCHAR(10) NOT NULL CHECK (module IN ('gst','tds')),
  recon_type      VARCHAR(50) NOT NULL,
  period_from     VARCHAR(20) NULL,
  period_to       VARCHAR(20) NULL,
  source_document_id_a UUID NULL REFERENCES document_schema.documents(document_id),
  source_document_id_b UUID NULL REFERENCES document_schema.documents(document_id),
  status          VARCHAR(20) NOT NULL DEFAULT 'draft',
  row_version     INTEGER NOT NULL DEFAULT 1,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_by      UUID NULL REFERENCES core_schema.users(user_id)
);
CREATE TABLE IF NOT EXISTS compliance_schema.reconciliation_items (
  item_id      UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  run_id       UUID NOT NULL REFERENCES compliance_schema.reconciliation_runs(run_id),
  reference    VARCHAR(100) NULL,
  invoice_amount NUMERIC(18,2) NULL,
  books_amount   NUMERIC(18,2) NULL,
  portal_amount  NUMERIC(18,2) NULL,
  difference     NUMERIC(18,2) NULL,
  match_status   VARCHAR(20) NOT NULL,
  remarks        TEXT NULL,
  row_version    INTEGER NOT NULL DEFAULT 1
);

-- B5 audit: materiality and likelihood/impact risk model
ALTER TABLE audit_schema.audit_engagements
  ADD COLUMN IF NOT EXISTS materiality_overall NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS materiality_performance NUMERIC(18,2) NULL,
  ADD COLUMN IF NOT EXISTS materiality_trivial NUMERIC(18,2) NULL;
ALTER TABLE audit_schema.audit_risk_assessments
  ADD COLUMN IF NOT EXISTS likelihood SMALLINT NULL CHECK (likelihood BETWEEN 1 AND 5),
  ADD COLUMN IF NOT EXISTS impact SMALLINT NULL CHECK (impact BETWEEN 1 AND 5),
  ADD COLUMN IF NOT EXISTS risk_score NUMERIC(5,2) NULL;

-- B6 notices: sub-type and priority used by the UI
ALTER TABLE notice_schema.notices
  ADD COLUMN IF NOT EXISTS notice_sub_type VARCHAR(100) NULL,
  ADD COLUMN IF NOT EXISTS priority VARCHAR(10) NULL;

-- B7 communication: portal channel (D8)
ALTER TABLE communication_schema.conversations DROP CONSTRAINT IF EXISTS conversations_channel_check;
ALTER TABLE communication_schema.conversations
  ADD CONSTRAINT conversations_channel_check
  CHECK (channel IN ('internal','whatsapp','email','sms','portal'));
ALTER TABLE communication_schema.messages DROP CONSTRAINT IF EXISTS messages_source_check;
ALTER TABLE communication_schema.messages
  ADD CONSTRAINT messages_source_check
  CHECK (source IN ('internal','whatsapp','email','portal'));
```
Note for B1/B7: the auto-generated constraint names above are the PostgreSQL defaults; I'd confirm them with a catalog query on the target DB before running (read-only query, needs your approval).

### Priority C — optional persistence of local-only features (D5)
Calendar (`workflow_schema.calendar_events`), personal items (`workflow_schema.personal_items`), checklists (`document_schema.checklist_packs`, `checklist_items`), communication outbox (`communication_schema.outbox`), reminder preferences (`workflow_schema.reminder_preferences` with d2/d1/h12/h2 flags) and user appearance (`core_schema.user_preferences`). I have not drafted DDL for these because D5 decides whether they should exist at all.

### Priority D — DB hygiene (independent of the FE)
```sql
-- D-a missing natural-key uniques
CREATE UNIQUE INDEX IF NOT EXISTS uq_notification_prefs ON workflow_schema.notification_preferences (user_id, event_type, channel);
CREATE UNIQUE INDEX IF NOT EXISTS uq_system_settings ON system_schema.system_settings (scope, COALESCE(tenant_id,'00000000-0000-0000-0000-000000000000'::uuid), key);
CREATE UNIQUE INDEX IF NOT EXISTS uq_conv_participants ON communication_schema.conversation_participants (conversation_id, user_id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_doc_versions ON document_schema.document_versions (document_id, version_number);
CREATE UNIQUE INDEX IF NOT EXISTS uq_audit_stages ON audit_schema.audit_stages (audit_engagement_id, stage_name);
CREATE UNIQUE INDEX IF NOT EXISTS uq_audit_clauses_no ON audit_schema.audit_clauses (audit_engagement_id, clause_number);

-- D-b FK / filter indexes (examples; full list generated after approval)
CREATE INDEX IF NOT EXISTS ix_users_tenant ON core_schema.users (tenant_id);
CREATE INDEX IF NOT EXISTS ix_orgs_tenant ON core_schema.organizations (tenant_id);
CREATE INDEX IF NOT EXISTS ix_tasks_tenant_status_due ON workflow_schema.tasks (tenant_id, status, due_date);
CREATE INDEX IF NOT EXISTS ix_tasks_assigned ON workflow_schema.tasks (assigned_to);
CREATE INDEX IF NOT EXISTS ix_gst_filings_reg_period ON compliance_schema.gst_filings (gst_registration_id, financial_year, tax_period);
CREATE INDEX IF NOT EXISTS ix_notifications_user_read ON workflow_schema.notifications (user_id, is_read);
CREATE INDEX IF NOT EXISTS ix_messages_conv ON communication_schema.messages (conversation_id, sent_at);
CREATE INDEX IF NOT EXISTS ix_activity_entity ON security_schema.activity_logs (entity_type, entity_id, created_at);
```
Not planned without your say-so (non-additive or policy choices): per-tenant unique rewrite (D1), hashing `refresh_token`, aligning `tan` lengths, adding FK `tds_returns → tds_configurations`, adding `tenant_id` to tenant-less child tables, updated_at/row_version triggers.

### Execution protocol (once you approve)
1. Confirm D1–D10 answers (or "use your recommendation").
2. I generate `V003__*.sql` scripts + rollback scripts in a separate folder (not `src`).
3. Nothing is run by me; you run them, or explicitly authorise a target database/connection first.

## Verification performed
| Check | Result |
|---|---|
| Both SQL files read completely | ✅ |
| Table/schema counts (grep) | 77 tables / 10 schemas ✅ |
| Index/trigger/view/function search | none present ✅ |
| FK creation-order review | consistent ✅ |
| SQL executed / syntax-validated against a live PostgreSQL | **not done** (no connection, per your rule) |
| Proposed DDL validated | **not done** — drafts only |

## Confirmation
No SQL was executed, no DB schema changed, no source file modified, no dependency added.

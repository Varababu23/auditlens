# AuditLens database documentation

_12 Dec 2026. Every table, column, type, key and rule below is read from the database catalogue (PostgreSQL), built from `database/full/AuditLens_Create_All.sql` of the test copy (migrations M001–M026). Row counts are exact counts on the live database, read only. M026 (`core_schema.user_mfa`, two-step login) is built and tested but **not live yet**._

## 1. Overview

| Item | Count |
|---|---|
| Schemas | 11 |
| Tables | 111 |
| Columns | 1,780 |
| Foreign keys (links between tables) | 445 |
| Unique rules | 49 |
| Check rules | 124 |
| Extra indexes | 168 |
| Triggers | 4 |
| Id counters (sequences) | 109 |
| Live rows (all tables) | 1,973 |

**Database:** PostgreSQL `Audit_lens` (live). Every firm's data is in the same tables and is separated by `tenant_id` (a firm = a tenant). The hidden firm `PLATFORM` holds only the Superior Super Admin.

**Ids:** every primary key is a `uuid` of the form `00000000-0000-0000-0000-000000000012`, made by `core_schema.next_id('<schema>.<table>_number')` from a per-table counter. The API shows only the number (`12`). Two tables have a composite key.

**Common columns** (most tables): `created_at`, `updated_at` (timestamptz), `created_by`, `updated_by` (user ids), `row_version` (integer, +1 per change), `is_deleted` + `deleted_at` (soft delete: rows are hidden, never removed), `is_active`.

| Schema | What it holds | Tables | Live rows |
|---|---|---|---|
| `audit_schema` | Audits, clauses and templates | 14 | 62 |
| `billing_schema` | Plans, subscriptions, PAN ledger, invoices, payments, subscription history | 6 | 16 |
| `communication_schema` | Conversations, messages, attachments, channels (WhatsApp, e-mail) | 7 | 134 |
| `compliance_schema` | GST registrations and returns, TDS configuration and returns, portal logins, filings | 27 | 125 |
| `core_schema` | Firms, users, roles, permissions, sessions, clients (organizations), branches, contacts, financial years | 19 | 215 |
| `document_schema` | Documents, versions (S3 bucket + key), document requests, Parquet copies of spreadsheets, processing jobs | 8 | 403 |
| `notice_schema` | Tax notices and their responses | 3 | 11 |
| `platform_schema` | Each firm's infrastructure choice and its checks (for firm-owned database / AWS, later step A7) | 2 | 3 |
| `security_schema` | Activity log (who did what, before / after) | 2 | 870 |
| `system_schema` | Settings, templates, reports, scheduled jobs (mostly reserved) | 5 | 10 |
| `workflow_schema` | Work Center items (tasks), assignees, comments, queries, reminders, extension requests, approval requests, calendar, checklists, notifications | 18 | 124 |

## 2. The flow: where each field of each screen is stored

Each table is: screen label → field sent by the web app → database column → type. Types come from the catalogue.

### 2.1 Superior Super Admin › Platform › Add firm
API: `POST /platform/firms`

| Screen field | API field | Stored in (schema.table.column) | Type |
|---|---|---|---|
| Firm code * | `code` | `core_schema.tenants.tenant_code` — capital letters and digits, unique | character varying(50) NOT NULL |
| Firm name * | `name` | `core_schema.tenants.company_name` | character varying(255) NOT NULL |
| Firm e-mail * | `email` | `core_schema.tenants.company_email` — unique, saved in lower case | character varying(255) NOT NULL |
| Firm mobile * | `mobile` | `core_schema.tenants.company_mobile` | character varying(20) NOT NULL |
| GSTIN | `gstin` | `core_schema.tenants.gstin` — unique when given | character varying(15) |
| PAN | `pan` | `core_schema.tenants.pan_number` — the firm's own PAN; never counted in its PAN limit | character varying(10) |
| Plan | `plan` | `core_schema.tenants.subscription_plan` | character varying(50) NOT NULL |
|  |  | `billing_schema.subscriptions.plan_type` | character varying(50) NOT NULL |
|  |  | `billing_schema.subscriptions.plan_id` | uuid |
|  |  | `billing_schema.subscriptions.billing_frequency` — a code from billing_schema.subscription_plans; the period follows the plan's billing cycle | character varying(30) NOT NULL |
| Amount paid (₹) | `amount` | `billing_schema.subscriptions.amount_paid` — empty = the plan's price | numeric(18,2) |
| Most people | `max_users` | `core_schema.tenants.max_users` | integer NOT NULL |
|  |  | `billing_schema.subscriptions.max_users` — empty = the plan's value; both kept equal | integer NOT NULL |
| PAN limit (clients) | `max_clients` | `billing_schema.subscriptions.max_organizations` — empty = the plan's value | integer NOT NULL |
| Storage (GB) | `storage_limit_gb` | `core_schema.tenants.storage_limit_gb` | integer NOT NULL |
|  |  | `billing_schema.subscriptions.storage_limit_gb` — empty = the plan's value | integer NOT NULL |
| Super Admin full name * | `admin_name` | `core_schema.users.full_name` | character varying(255) NOT NULL |
|  |  | `core_schema.users.first_name` | character varying(100) NOT NULL |
|  |  | `core_schema.users.last_name` — split at the first space | character varying(100) |
| Super Admin e-mail * | `admin_email` | `core_schema.users.email` — sign-in name, unique | character varying(255) NOT NULL |
| Super Admin mobile | `admin_mobile` | `core_schema.users.mobile` | character varying(20) |
| (no password typed) | — | `core_schema.users.password_hash` | text NOT NULL |
|  |  | `core_schema.user_invitations.token_hash` — an unusable password, plus a one-time activation link (hash only, 72 h) | character(64) NOT NULL |

Also written in the same transaction: `core_schema.financial_years` (current and previous year), `billing_schema.subscriptions` (one current row), `billing_schema.subscription_history` ('created'), `platform_schema.firm_infrastructure` (by trigger `trg_firm_infrastructure_default`), `security_schema.activity_logs`.

### 2.2 Platform › Edit firm
API: `PATCH /platform/firms/{id}`

| Screen field | API field | Stored in (schema.table.column) | Type |
|---|---|---|---|
| Firm status | `status` | `core_schema.tenants.status` | character varying(30) NOT NULL |
|  |  | `core_schema.tenants.is_active` — active / suspended / archived; trigger `trg_tenant_status_sync` keeps is_active in step; suspended or archived signs everybody out | boolean NOT NULL |
| Display name | `display_name` | `core_schema.tenants.display_name` | character varying(255) |
| Firm type | `firm_type` | `core_schema.tenants.firm_type` — proprietorship / partnership / llp / company / other | character varying(20) |
| Registration no. | `registration_no` | `core_schema.tenants.registration_no` | character varying(50) |
| ICAI FRN | `icai_frn` | `core_schema.tenants.icai_frn` | character varying(20) |
| TAN | `tan` | `core_schema.tenants.tan` — unique | character varying(10) |
| Website | `website` | `core_schema.tenants.website` | character varying(255) |
| Address line 1 / 2 | `address_line1 / address_line2` | `core_schema.tenants.address_line1` | character varying(255) |
|  |  | `core_schema.tenants.address_line2` | character varying(255) |
| City / District / State / Country | `city / district / state / country` | `core_schema.tenants.city` | character varying(100) |
|  |  | `core_schema.tenants.district` | character varying(100) |
|  |  | `core_schema.tenants.state` | character varying(100) |
|  |  | `core_schema.tenants.country` | character varying(100) NOT NULL |
| PIN code | `pin_code` | `core_schema.tenants.pin_code` — 6 digits | character varying(10) |
| Time zone | `timezone` | `core_schema.tenants.timezone` | character varying(50) NOT NULL |
| Financial year starts in | `fy_start_month` | `core_schema.tenants.fy_start_month` — 1–12 | smallint NOT NULL |
| Billing contact / e-mail / mobile / address | `billing_*` | `core_schema.tenants.billing_contact_name` | character varying(255) |
|  |  | `core_schema.tenants.billing_email` | character varying(255) |
|  |  | `core_schema.tenants.billing_mobile` | character varying(20) |
|  |  | `core_schema.tenants.billing_address` | text |

Every change is logged in `security_schema.activity_logs` with the old and new values.

### 2.3 Platform › Billing › Subscription change
API: `PATCH /platform/subscriptions/{id}`

| Screen field | API field | Stored in (schema.table.column) | Type |
|---|---|---|---|
| Plan | `plan` | `billing_schema.subscriptions.plan_type` | character varying(50) NOT NULL |
|  |  | `core_schema.tenants.subscription_plan` | character varying(50) NOT NULL |
| State | `status` | `billing_schema.subscriptions.subscription_status` — trial / active / grace / expired / suspended / cancelled | character varying(30) NOT NULL |
| Valid to | `expiry_date` | `billing_schema.subscriptions.expiry_date` | date NOT NULL |
| Most people | `max_users` | `billing_schema.subscriptions.max_users` | integer NOT NULL |
|  |  | `core_schema.tenants.max_users` | integer NOT NULL |
| PAN limit | `max_clients` | `billing_schema.subscriptions.max_organizations` — lower than the PANs in use is allowed with a warning; new clients are then refused | integer NOT NULL |
| Extra PANs | `extra_pan_capacity` | `billing_schema.subscriptions.extra_pan_capacity` | integer NOT NULL |
| Amount paid | `amount_paid` | `billing_schema.subscriptions.amount_paid` | numeric(18,2) |

Each change adds a row to `billing_schema.subscription_history` (plan_changed / capacity_changed / …).

### 2.4 First sign-in, activation link and two-step login
API: `/auth/link/*`, `/auth/login*`, `/auth/mfa*`

| Screen field | API field | Stored in (schema.table.column) | Type |
|---|---|---|---|
| New password (twice) | `new_password` | `core_schema.users.password_hash` | text NOT NULL |
|  |  | `core_schema.users.password_changed_at` | timestamp with time zone |
|  |  | `core_schema.users.email_verified` — bcrypt hash; the link is marked used | boolean NOT NULL |
| (the link) | `token` | `core_schema.user_invitations.token_hash` | character(64) NOT NULL |
|  |  | `core_schema.user_invitations.used_at` — only the SHA-256 of the token is stored | timestamp with time zone |
| Setup key (shown once) | — | `core_schema.user_mfa.secret_encrypted` — Fernet-encrypted with PORTAL_SECRET_KEY; NOT LIVE YET | text NOT NULL |
| 6-digit code | `code` | `core_schema.user_mfa.last_step` | bigint |
|  |  | `core_schema.user_mfa.enabled_at` | timestamp with time zone |
|  |  | `core_schema.users.mfa_enabled` — a code cannot be used twice; NOT LIVE YET | boolean NOT NULL |
| Recovery codes (shown once) | — | `core_schema.user_mfa.recovery_hashes` — SHA-256 of each code, 10 codes; NOT LIVE YET | text[] NOT NULL |
| (session) | — | `core_schema.user_sessions.login_at` | timestamp with time zone NOT NULL |
|  |  | `core_schema.users.last_login_at` | timestamp with time zone |
|  |  | `core_schema.users.failed_login_attempts` | integer NOT NULL |
|  |  | `core_schema.users.account_locked_until` — 5 wrong passwords or codes lock the login for 15 minutes | timestamp with time zone |

### 2.5 Firm Super Admin › User Management › Add Team Member
API: `POST /users`

| Screen field | API field | Stored in (schema.table.column) | Type |
|---|---|---|---|
| Full Name * | `full_name` | `core_schema.users.full_name` | character varying(255) NOT NULL |
|  |  | `core_schema.users.first_name` | character varying(100) NOT NULL |
|  |  | `core_schema.users.last_name` | character varying(100) |
| Email * | `email` | `core_schema.users.email` — unique | character varying(255) NOT NULL |
| Password | `password` | `core_schema.users.password_hash` — optional: empty = one-time activation link (core_schema.user_invitations) | text NOT NULL |
| Phone | `phone` | `core_schema.users.mobile` | character varying(20) |
| Role | `role` | `core_schema.users.role_id` — points to core_schema.roles (role_code admin / article / super_admin / client) | uuid NOT NULL |
| Works under (CA) | `reports_to` | `core_schema.users.reports_to` — for Articles | uuid |
| Emergency contact name / phone | `emergency_name / emergency_phone` | `core_schema.users.emergency_contact_name` | character varying(255) |
|  |  | `core_schema.users.emergency_contact_mobile` | character varying(20) |
| (client login only) client | `client_id` | `core_schema.user_organizations.organization_id` | uuid NOT NULL |
| Module access ticks | `permissions[]` | `core_schema.user_permissions.screen` | character varying(100) NOT NULL |
|  |  | `core_schema.user_permissions.can_view` | boolean NOT NULL |
|  |  | `core_schema.user_permissions.can_create` | boolean NOT NULL |
|  |  | `core_schema.user_permissions.can_edit` | boolean NOT NULL |
|  |  | `core_schema.user_permissions.can_delete` — one row per screen; only the 10 real screens are accepted | boolean NOT NULL |

The people limit (`core_schema.tenants.max_users`) counts switched-on people only. An Admin (not Super Admin) sends the same form as a request: a `workflow_schema.approval_requests` row; the user is created only when the Super Admin approves.

### 2.6 User Management › Permissions
API: `PUT /users/{id}/permissions`

| Screen field | API field | Stored in (schema.table.column) | Type |
|---|---|---|---|
| Screen ticks: View / Create / Edit / Delete | `screen, can_view, can_create, can_edit, can_delete` | `core_schema.user_permissions.screen` | character varying(100) NOT NULL |
|  |  | `core_schema.user_permissions.can_view` | boolean NOT NULL |
|  |  | `core_schema.user_permissions.can_create` | boolean NOT NULL |
|  |  | `core_schema.user_permissions.can_edit` | boolean NOT NULL |
|  |  | `core_schema.user_permissions.can_delete` — unique per (user_id, screen) among rows not deleted | boolean NOT NULL |

Screens: dashboard, workspace (Work Center), gst, tds, audit, clients, documents, communication, users, subscription (Settings › firm part). With no row for a screen, the role default applies. The server checks the view tick for Documents, Communication and Work Center actions, and the create / edit / delete ticks for Clients and Documents.

### 2.7 Clients › Onboard client (first card)
API: `POST /clients`

| Screen field | API field | Stored in (schema.table.column) | Type |
|---|---|---|---|
| PAN * | `pan` | `core_schema.organizations.pan_number` | character varying(10) |
|  |  | `billing_schema.pan_ledger.pan` — required; takes one place of the PAN limit (one row per firm and PAN) | character(10) NOT NULL |
| Legal name * | `legal_name` | `core_schema.organizations.legal_name` | character varying(255) NOT NULL |
| Trade name | `trade_name` | `core_schema.organizations.trade_name` | character varying(255) |
|  |  | `core_schema.organizations.display_name` — display name = trade name or legal name | character varying(255) NOT NULL |
| Contact name / e-mail / phone * | `contact_name / contact_email / contact_phone` | `core_schema.organization_contacts.name` | character varying(255) NOT NULL |
|  |  | `core_schema.organization_contacts.email` | character varying(255) |
|  |  | `core_schema.organization_contacts.phone` | character varying(20) |
|  |  | `core_schema.organizations.primary_contact_name` | character varying(255) NOT NULL |
|  |  | `core_schema.organizations.primary_contact_email` | character varying(255) NOT NULL |
|  |  | `core_schema.organizations.primary_contact_mobile` | character varying(20) NOT NULL |
| Address / State | `address / state` | `core_schema.organization_addresses.address_line_1` | text NOT NULL |
|  |  | `core_schema.organization_addresses.state` | character varying(100) NOT NULL |
| Admin (CA) / Article | `assigned_admin_id / assigned_article_id` | `core_schema.organizations.relationship_manager_id` | uuid |
|  |  | `core_schema.organizations.assigned_article_id` | uuid |
| GST / TDS / Audit switches | `gst_enabled / tds_enabled / audit_enabled` | `core_schema.organizations.gst_enabled` | boolean NOT NULL |
|  |  | `core_schema.organizations.tds_enabled` | boolean NOT NULL |
|  |  | `core_schema.organizations.audit_enabled` | boolean NOT NULL |
| GSTIN cards | `details.gst[]` | `compliance_schema.gst_registrations.gstin_number` | character varying(15) NOT NULL |
|  |  | `core_schema.branches.gstin` — one branch per state code | character varying(15) |
| TAN / other registrations | `details.registrations[]` | `compliance_schema.tds_configurations.tan_number` | character varying(20) NOT NULL |
|  |  | `core_schema.organization_registrations.registration_number` | character varying(100) |
| Portal user name / password | `details.*.username / password` | `compliance_schema.portal_credentials.encrypted_password` — Fernet-encrypted | text NOT NULL |

Also: `core_schema.onboarding_status`, `core_schema.branches` (head office), activity log. Switching a client off frees its PAN place (`pan_ledger.status = 'released'`).

### 2.8 Other screens: which tables they read and write

Built from the code: the tables named in the SQL of the backend modules each screen calls (W = writes, R = reads only).

| Screen | API modules | Tables |
|---|---|---|
| Dashboard | dashboard, planner, workcenter, alerts | `core_schema.users` W, `notice_schema.notices` W, `workflow_schema.approval_requests` W, `workflow_schema.calendar_event_shares` W, `workflow_schema.calendar_events` W, `workflow_schema.checklist_assignees` W, `workflow_schema.checklist_items` W, `workflow_schema.checklist_sub_heads` W, `workflow_schema.checklists` W, `workflow_schema.comments` W, `workflow_schema.notifications` W, `workflow_schema.pending_actions` W, `workflow_schema.personal_items` W, `workflow_schema.queries` W, `workflow_schema.task_assignees` W, `workflow_schema.task_extension_requests` W, `workflow_schema.task_reminders` W, `workflow_schema.task_status_history` W, `workflow_schema.tasks` W, `audit_schema.audit_engagements` R, `compliance_schema.gst_filings` R, `compliance_schema.gst_registrations` R, `compliance_schema.tds_configurations` R, `compliance_schema.tds_returns` R, `core_schema.organizations` R, `core_schema.roles` R, `core_schema.user_organizations` R, `document_schema.document_request_items` R, `document_schema.document_requests` R |
| Work Center | workcenter | `notice_schema.notices` W, `workflow_schema.comments` W, `workflow_schema.pending_actions` W, `workflow_schema.queries` W, `workflow_schema.task_assignees` W, `workflow_schema.task_extension_requests` W, `workflow_schema.task_reminders` W, `workflow_schema.task_status_history` W, `workflow_schema.tasks` W, `audit_schema.audit_engagements` R, `compliance_schema.gst_registrations` R, `compliance_schema.tds_configurations` R, `core_schema.organizations` R, `core_schema.roles` R, `core_schema.users` R, `document_schema.document_request_items` R, `document_schema.document_requests` R |
| Clients (list, onboarding, detail) | clients, tasks | `compliance_schema.gst_registrations` W, `compliance_schema.portal_credentials` W, `compliance_schema.tds_configurations` W, `core_schema.branches` W, `core_schema.onboarding_status` W, `core_schema.organization_addresses` W, `core_schema.organization_contacts` W, `core_schema.organization_registrations` W, `core_schema.organizations` W, `document_schema.document_request_items` W, `document_schema.document_requests` W, `workflow_schema.task_assignees` W, `workflow_schema.task_status_history` W, `workflow_schema.tasks` W, `core_schema.roles` R, `core_schema.user_organizations` R, `core_schema.users` R, `security_schema.activity_logs` R |
| Documents | documents, document_requests | `document_schema.document_request_items` W, `document_schema.document_requests` W, `document_schema.document_versions` W, `document_schema.documents` W, `communication_schema.conversation_participants` R, `communication_schema.message_attachments` R, `communication_schema.messages` R, `core_schema.organizations` R, `core_schema.roles` R, `core_schema.user_organizations` R, `core_schema.users` R |
| Communication | communication | `communication_schema.access_log` W, `communication_schema.channel_settings` W, `communication_schema.conversation_participants` W, `communication_schema.conversations` W, `communication_schema.message_attachments` W, `communication_schema.messages` W, `communication_schema.reminder_log` W, `document_schema.parquet_files` W, `document_schema.parquet_record_refs` W, `audit_schema.audit_engagements` R, `core_schema.financial_years` R, `core_schema.organization_contacts` R, `core_schema.organizations` R, `core_schema.roles` R, `core_schema.user_organizations` R, `core_schema.users` R, `document_schema.document_request_items` R, `document_schema.document_requests` R, `document_schema.document_versions` R, `document_schema.documents` R |
| User Management | users, planner | `core_schema.user_organizations` W, `core_schema.user_permissions` W, `core_schema.user_sessions` W, `core_schema.users` W, `workflow_schema.approval_requests` W, `workflow_schema.calendar_event_shares` W, `workflow_schema.calendar_events` W, `workflow_schema.checklist_assignees` W, `workflow_schema.checklist_items` W, `workflow_schema.checklist_sub_heads` W, `workflow_schema.checklists` W, `workflow_schema.personal_items` W, `core_schema.organizations` R, `core_schema.roles` R, `core_schema.tenants` R, `workflow_schema.task_assignees` R, `workflow_schema.tasks` R |
| GST / TDS / Audit (not changed) | compliance | `audit_schema.audit_clauses` W, `audit_schema.audit_engagements` W, `audit_schema.audit_observations` W, `audit_schema.audit_questionnaire_responses` W, `audit_schema.audit_questionnaires` W, `audit_schema.audit_risk_assessments` W, `audit_schema.audit_sign_offs` W, `audit_schema.audit_stages` W, `audit_schema.audit_working_papers` W, `compliance_schema.gst_filings` W, `compliance_schema.gst_reconciliation_items` W, `compliance_schema.gst_return_3b_entries` W, `compliance_schema.gst_return_annual_entries` W, `compliance_schema.gst_return_b2cl_invoices` W, `compliance_schema.gst_return_b2cs_items` W, `compliance_schema.gst_return_credit_debit_notes` W, `compliance_schema.gst_return_documents_issued` W, `compliance_schema.gst_return_exempt_supplies` W, `compliance_schema.tds_challans` W, `compliance_schema.tds_deductee_details` W, `compliance_schema.tds_returns` W, `core_schema.engagements` W, `document_schema.document_request_items` W, `document_schema.document_requests` W, `audit_schema.audit_evidence` R, `billing_schema.subscription_invoices` R, `billing_schema.subscriptions` R, `compliance_schema.gst_registrations` R, `compliance_schema.portal_credentials` R, `compliance_schema.reconciliation_runs` R, `compliance_schema.tds_configurations` R, `core_schema.branches` R, `core_schema.organization_addresses` R, `core_schema.organizations` R, `core_schema.roles` R, `core_schema.tenants` R, `core_schema.users` R, `document_schema.document_versions` R, `document_schema.documents` R, `notice_schema.notices` R, `security_schema.activity_logs` R, `workflow_schema.tasks` R |
| Settings | compliance, clients | `audit_schema.audit_clauses` W, `audit_schema.audit_engagements` W, `audit_schema.audit_observations` W, `audit_schema.audit_questionnaire_responses` W, `audit_schema.audit_questionnaires` W, `audit_schema.audit_risk_assessments` W, `audit_schema.audit_sign_offs` W, `audit_schema.audit_stages` W, `audit_schema.audit_working_papers` W, `compliance_schema.gst_filings` W, `compliance_schema.gst_reconciliation_items` W, `compliance_schema.gst_registrations` W, `compliance_schema.gst_return_3b_entries` W, `compliance_schema.gst_return_annual_entries` W, `compliance_schema.gst_return_b2cl_invoices` W, `compliance_schema.gst_return_b2cs_items` W, `compliance_schema.gst_return_credit_debit_notes` W, `compliance_schema.gst_return_documents_issued` W, `compliance_schema.gst_return_exempt_supplies` W, `compliance_schema.portal_credentials` W, `compliance_schema.tds_challans` W, `compliance_schema.tds_configurations` W, `compliance_schema.tds_deductee_details` W, `compliance_schema.tds_returns` W, `core_schema.branches` W, `core_schema.engagements` W, `core_schema.onboarding_status` W, `core_schema.organization_addresses` W, `core_schema.organization_contacts` W, `core_schema.organization_registrations` W, `core_schema.organizations` W, `document_schema.document_request_items` W, `document_schema.document_requests` W, `audit_schema.audit_evidence` R, `billing_schema.subscription_invoices` R, `billing_schema.subscriptions` R, `compliance_schema.reconciliation_runs` R, `core_schema.roles` R, `core_schema.tenants` R, `core_schema.user_organizations` R, `core_schema.users` R, `document_schema.document_versions` R, `document_schema.documents` R, `notice_schema.notices` R, `security_schema.activity_logs` R, `workflow_schema.tasks` R |
| Platform | platform | `billing_schema.payments` W, `billing_schema.subscription_invoices` W, `billing_schema.subscription_plans` W, `billing_schema.subscriptions` W, `core_schema.financial_years` W, `core_schema.tenants` W, `core_schema.user_sessions` W, `core_schema.users` W, `billing_schema.pan_ledger` R, `core_schema.organizations` R, `core_schema.roles` R, `document_schema.document_versions` R, `document_schema.documents` R, `security_schema.activity_logs` R |
| Sign-in | auth | `core_schema.financial_years` W, `core_schema.roles` W, `core_schema.tenants` W, `core_schema.user_sessions` W, `core_schema.users` W, `core_schema.user_mfa` R |

## 3. Links between tables (diagrams)

### audit_schema
```mermaid
erDiagram
  audit_clauses ||--o{ audit_clause_responses : has
  audit_clauses ||--o{ audit_evidence : has
  audit_clauses ||--o{ audit_observations : has
  audit_engagements ||--o{ audit_clause_responses : has
  audit_engagements ||--o{ audit_clauses : has
  audit_engagements ||--o{ audit_evidence : has
  audit_engagements ||--o{ audit_observations : has
  audit_engagements ||--o{ audit_questionnaire_responses : has
  audit_engagements ||--o{ audit_questionnaires : has
  audit_engagements ||--o{ audit_risk_assessments : has
  audit_engagements ||--o{ audit_sign_offs : has
  audit_engagements ||--o{ audit_stages : has
  audit_engagements ||--o{ audit_working_papers : has
  audit_observations ||--o{ audit_evidence : has
  audit_questionnaires ||--o{ audit_questionnaire_responses : has
  audit_stages ||--o{ audit_working_papers : has
  audit_templates ||--o{ organization_clause_configurations : has
```

### billing_schema
```mermaid
erDiagram
  subscription_invoices ||--o{ payments : has
  subscription_plans ||--o{ subscriptions : has
  subscriptions ||--o{ subscription_history : has
  subscriptions ||--o{ subscription_invoices : has
```

### communication_schema
```mermaid
erDiagram
  conversations ||--o{ access_log : has
  conversations ||--o{ conversation_participants : has
  conversations ||--o{ messages : has
  messages ||--o{ message_attachments : has
  messages ||--o{ reminder_log : has
```

### compliance_schema
```mermaid
erDiagram
  gst_filings ||--o{ gst_challans : has
  gst_filings ||--o{ gst_return_3b_entries : has
  gst_filings ||--o{ gst_return_annual_entries : has
  gst_filings ||--o{ gst_return_b2b_invoices : has
  gst_filings ||--o{ gst_return_b2cl_invoices : has
  gst_filings ||--o{ gst_return_b2cs_items : has
  gst_filings ||--o{ gst_return_credit_debit_notes : has
  gst_filings ||--o{ gst_return_documents_issued : has
  gst_filings ||--o{ gst_return_exempt_supplies : has
  gst_filings ||--o{ gst_return_hsn_summary : has
  gst_filings ||--o{ gst_tds_challans : has
  gst_registrations ||--o{ gst_filings : has
  reconciliation_runs ||--o{ gst_reconciliation_items : has
  reconciliation_runs ||--o{ tds_reconciliation_items : has
  tds_challans ||--o{ tds_deductee_details : has
  tds_configurations ||--o{ tds_returns : has
  tds_configurations ||--o{ tds_transactions : has
  tds_returns ||--o{ tds_challans : has
  tds_returns ||--o{ tds_deductee_details : has
  vendors ||--o{ tds_transactions : has
```

### core_schema
```mermaid
erDiagram
  branches ||--o{ client_notes : has
  branches ||--o{ engagements : has
  branches ||--o{ key_management_persons : has
  branches ||--o{ onboarding_status : has
  branches ||--o{ organization_addresses : has
  branches ||--o{ organization_bank_accounts : has
  branches ||--o{ organization_contacts : has
  branches ||--o{ organization_registrations : has
  engagements ||--o{ client_notes : has
  organizations ||--o{ branches : has
  organizations ||--o{ client_notes : has
  organizations ||--o{ engagements : has
  organizations ||--o{ key_management_persons : has
  organizations ||--o{ onboarding_status : has
  organizations ||--o{ organization_addresses : has
  organizations ||--o{ organization_bank_accounts : has
  organizations ||--o{ organization_contacts : has
  organizations ||--o{ organization_registrations : has
  organizations ||--o{ user_organizations : has
  roles ||--o{ users : has
  tenants ||--o{ branches : has
  tenants ||--o{ client_notes : has
  tenants ||--o{ engagements : has
  tenants ||--o{ financial_years : has
  tenants ||--o{ organization_bank_accounts : has
  tenants ||--o{ organization_contacts : has
  tenants ||--o{ organization_registrations : has
  tenants ||--o{ organizations : has
  tenants ||--o{ user_organizations : has
  tenants ||--o{ user_permissions : has
  tenants ||--o{ user_sessions : has
  tenants ||--o{ users : has
  users ||--o{ branches : has
  users ||--o{ client_notes : has
  users ||--o{ engagements : has
  users ||--o{ financial_years : has
  users ||--o{ key_management_persons : has
  users ||--o{ onboarding_status : has
  users ||--o{ organization_addresses : has
  users ||--o{ organization_registrations : has
  users ||--o{ organizations : has
  users ||--o{ roles : has
  users ||--o{ tenants : has
  users ||--o{ user_invitations : has
  users ||--o{ user_mfa : has
  users ||--o{ user_organizations : has
  users ||--o{ user_permissions : has
  users ||--o{ user_sessions : has
```

### document_schema
```mermaid
erDiagram
  document_requests ||--o{ document_request_items : has
  documents ||--o{ document_request_items : has
  documents ||--o{ document_versions : has
  documents ||--o{ file_processing_jobs : has
  documents ||--o{ parquet_record_refs : has
  parquet_files ||--o{ parquet_record_refs : has
```

### notice_schema
```mermaid
erDiagram
  notices ||--o{ notice_responses : has
  notices ||--o{ notice_workflow_history : has
```

### system_schema
```mermaid
erDiagram
  report_templates ||--o{ report_instances : has
```

### workflow_schema
```mermaid
erDiagram
  calendar_events ||--o{ calendar_event_shares : has
  checklist_sub_heads ||--o{ checklist_items : has
  checklists ||--o{ checklist_assignees : has
  checklists ||--o{ checklist_sub_heads : has
  tasks ||--o{ checklists : has
  tasks ||--o{ pending_actions : has
  tasks ||--o{ queries : has
  tasks ||--o{ task_assignees : has
  tasks ||--o{ task_extension_requests : has
  tasks ||--o{ task_reminders : has
  tasks ||--o{ task_status_history : has
```

Links to tables of other schemas (for example every table's `tenant_id` → `core_schema.tenants`) are listed per table in section 4.

## 4. Every table

### Schema `audit_schema`

#### `audit_schema.audit_clause_responses`

Live rows: **3**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `response_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `audit_engagement_id` | uuid | no |  |
| `clause_id` | uuid | no |  |
| `response_data` | jsonb | no |  |
| `response_status` | character varying(30) | no |  |
| `review_comments` | text | yes |  |
| `reviewed_by` | uuid | yes |  |
| `reviewed_at` | timestamp with time zone | yes |  |
| `evidence_count` | integer | yes |  |
| `risk_level` | character varying(20) | yes |  |
| `is_exception` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_clause_responses_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `audit_clause_responses_clause_id_fkey` | `FOREIGN KEY (clause_id) REFERENCES audit_schema.audit_clauses(clause_id)` |
| Foreign key | `audit_clause_responses_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_clause_responses_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `audit_clause_responses_reviewed_by_fkey` | `FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_clause_responses_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `audit_clause_responses_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_audit_clause_responses_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_audit_clause_responses_same_clause` | `FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses(clause_id, audit_engagement_id)` |
| n | `audit_clause_responses_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_clause_responses_clause_id_not_null` | `NOT NULL clause_id` |
| n | `audit_clause_responses_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_clause_responses_is_active_not_null` | `NOT NULL is_active` |
| n | `audit_clause_responses_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `audit_clause_responses_is_exception_not_null` | `NOT NULL is_exception` |
| n | `audit_clause_responses_organization_id_not_null` | `NOT NULL organization_id` |
| n | `audit_clause_responses_response_data_not_null` | `NOT NULL response_data` |
| n | `audit_clause_responses_response_id_not_null` | `NOT NULL response_id` |
| n | `audit_clause_responses_response_status_not_null` | `NOT NULL response_status` |
| n | `audit_clause_responses_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_clause_responses_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `audit_clause_responses_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `audit_clause_responses_pkey` | `PRIMARY KEY (response_id)` |
| Index | `ix_audit_clause_responses_audit_engagement` | `btree (audit_engagement_id)` |
| Index | `ix_audit_clause_responses_clause` | `btree (clause_id)` |
| Index | `ix_audit_clause_responses_organization` | `btree (organization_id)` |

#### `audit_schema.audit_clauses`

Live rows: **6**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `clause_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `audit_engagement_id` | uuid | no |  |
| `clause_number` | character varying(50) | no |  |
| `clause_title` | character varying(255) | no |  |
| `clause_description` | text | yes |  |
| `audit_area` | character varying(100) | no |  |
| `risk_category` | character varying(50) | yes |  |
| `mandatory_flag` | boolean | no |  |
| `expected_evidence` | text | yes |  |
| `assigned_to` | uuid | yes |  |
| `due_date` | date | yes |  |
| `clause_status` | character varying(30) | no |  |
| `completion_percentage` | numeric(5,2) | no |  |
| `remarks` | text | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_clauses_assigned_to_fkey` | `FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_clauses_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `audit_clauses_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_clauses_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `audit_clauses_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `audit_clauses_audit_area_not_null` | `NOT NULL audit_area` |
| n | `audit_clauses_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_clauses_clause_id_not_null` | `NOT NULL clause_id` |
| n | `audit_clauses_clause_number_not_null` | `NOT NULL clause_number` |
| n | `audit_clauses_clause_status_not_null` | `NOT NULL clause_status` |
| n | `audit_clauses_clause_title_not_null` | `NOT NULL clause_title` |
| n | `audit_clauses_completion_percentage_not_null` | `NOT NULL completion_percentage` |
| n | `audit_clauses_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_clauses_is_active_not_null` | `NOT NULL is_active` |
| n | `audit_clauses_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `audit_clauses_mandatory_flag_not_null` | `NOT NULL mandatory_flag` |
| n | `audit_clauses_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_clauses_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `audit_clauses_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `audit_clauses_pkey` | `PRIMARY KEY (clause_id)` |
| Unique | `uq_audit_clauses_owner` | `UNIQUE (clause_id, audit_engagement_id)` |
| Index | `uq_audit_clauses_no` | `btree (audit_engagement_id, clause_number) WHERE (is_deleted = false)` (unique) |

#### `audit_schema.audit_engagements`

Live rows: **4**. Written by: compliance. Read by: communication, compliance, script store_sample_files.py, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `audit_engagement_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | no |  |
| `engagement_id` | uuid | no |  |
| `audit_code` | character varying(50) | no |  |
| `audit_name` | character varying(255) | no |  |
| `audit_type` | character varying(50) | no |  |
| `financial_year` | character varying(20) | no |  |
| `audit_period_from` | date | no |  |
| `audit_period_to` | date | no |  |
| `internal_audit_required` | boolean | no |  |
| `statutory_audit_required` | boolean | no |  |
| `tax_audit_required` | boolean | no |  |
| `concurrent_audit_required` | boolean | no |  |
| `previous_auditor_name` | character varying(255) | yes |  |
| `last_audit_date` | date | yes |  |
| `assigned_partner_id` | uuid | yes |  |
| `assigned_manager_id` | uuid | yes |  |
| `assigned_auditor_id` | uuid | yes |  |
| `risk_level` | character varying(20) | no |  |
| `risk_score` | numeric(5,2) | yes |  |
| `audit_status` | character varying(30) | no |  |
| `completion_percentage` | numeric(5,2) | no |  |
| `review_status` | character varying(30) | no |  |
| `reviewed_by` | uuid | yes |  |
| `reviewed_at` | timestamp with time zone | yes |  |
| `start_date` | date | no |  |
| `target_completion_date` | date | yes |  |
| `actual_completion_date` | date | yes |  |
| `remarks` | text | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |
| `materiality_overall` | numeric(18,2) | yes |  |
| `materiality_performance` | numeric(18,2) | yes |  |
| `materiality_trivial` | numeric(18,2) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_engagements_assigned_auditor_id_fkey` | `FOREIGN KEY (assigned_auditor_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_engagements_assigned_manager_id_fkey` | `FOREIGN KEY (assigned_manager_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_engagements_assigned_partner_id_fkey` | `FOREIGN KEY (assigned_partner_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_engagements_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `audit_engagements_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_engagements_engagement_id_fkey` | `FOREIGN KEY (engagement_id) REFERENCES core_schema.engagements(engagement_id)` |
| Foreign key | `audit_engagements_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `audit_engagements_reviewed_by_fkey` | `FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_engagements_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `audit_engagements_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_audit_engagements_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_audit_engagements_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_audit_engagements_same_engagement` | `FOREIGN KEY (engagement_id, organization_id) REFERENCES core_schema.engagements(engagement_id, organization_id)` |
| n | `audit_engagements_audit_code_not_null` | `NOT NULL audit_code` |
| n | `audit_engagements_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_engagements_audit_name_not_null` | `NOT NULL audit_name` |
| n | `audit_engagements_audit_period_from_not_null` | `NOT NULL audit_period_from` |
| n | `audit_engagements_audit_period_to_not_null` | `NOT NULL audit_period_to` |
| n | `audit_engagements_audit_status_not_null` | `NOT NULL audit_status` |
| n | `audit_engagements_audit_type_not_null` | `NOT NULL audit_type` |
| n | `audit_engagements_branch_id_not_null` | `NOT NULL branch_id` |
| n | `audit_engagements_completion_percentage_not_null` | `NOT NULL completion_percentage` |
| n | `audit_engagements_concurrent_audit_required_not_null` | `NOT NULL concurrent_audit_required` |
| n | `audit_engagements_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_engagements_engagement_id_not_null` | `NOT NULL engagement_id` |
| n | `audit_engagements_financial_year_not_null` | `NOT NULL financial_year` |
| n | `audit_engagements_internal_audit_required_not_null` | `NOT NULL internal_audit_required` |
| n | `audit_engagements_is_active_not_null` | `NOT NULL is_active` |
| n | `audit_engagements_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `audit_engagements_organization_id_not_null` | `NOT NULL organization_id` |
| n | `audit_engagements_review_status_not_null` | `NOT NULL review_status` |
| n | `audit_engagements_risk_level_not_null` | `NOT NULL risk_level` |
| n | `audit_engagements_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_engagements_start_date_not_null` | `NOT NULL start_date` |
| n | `audit_engagements_statutory_audit_required_not_null` | `NOT NULL statutory_audit_required` |
| n | `audit_engagements_tax_audit_required_not_null` | `NOT NULL tax_audit_required` |
| n | `audit_engagements_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `audit_engagements_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `audit_engagements_pkey` | `PRIMARY KEY (audit_engagement_id)` |
| Unique | `uq_audit_engagements_audit_code` | `UNIQUE (audit_code)` |
| Index | `ix_audit_eng_selector` | `btree (tenant_id, organization_id, financial_year, audit_type) WHERE (is_deleted = false)` |
| Index | `ix_audit_engagements_engagement` | `btree (engagement_id)` |
| Index | `uq_audit_engagements_tenant_code` | `btree (tenant_id, audit_code) WHERE (is_deleted = false)` (unique) |

#### `audit_schema.audit_evidence`

Live rows: **2**. Written by: —. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `evidence_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `audit_engagement_id` | uuid | no |  |
| `clause_id` | uuid | yes |  |
| `observation_id` | uuid | yes |  |
| `document_id` | uuid | yes |  |
| `evidence_type` | character varying(50) | no |  |
| `evidence_title` | character varying(255) | no |  |
| `evidence_description` | text | yes |  |
| `file_name` | character varying(255) | no |  |
| `file_path` | text | yes |  |
| `file_size` | bigint | yes |  |
| `uploaded_by` | uuid | no |  |
| `uploaded_at` | timestamp with time zone | no |  |
| `verified_by` | uuid | yes |  |
| `verified_at` | timestamp with time zone | yes |  |
| `verification_status` | character varying(30) | no |  |
| `remarks` | text | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_audit_evidence_has_file` | `CHECK (((document_id IS NOT NULL) OR (file_path IS NOT NULL)))` |
| Foreign key | `audit_evidence_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `audit_evidence_clause_id_fkey` | `FOREIGN KEY (clause_id) REFERENCES audit_schema.audit_clauses(clause_id)` |
| Foreign key | `audit_evidence_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_evidence_document_id_fkey` | `FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `audit_evidence_observation_id_fkey` | `FOREIGN KEY (observation_id) REFERENCES audit_schema.audit_observations(observation_id)` |
| Foreign key | `audit_evidence_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `audit_evidence_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_evidence_uploaded_by_fkey` | `FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_evidence_verified_by_fkey` | `FOREIGN KEY (verified_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_audit_evidence_same_clause` | `FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses(clause_id, audit_engagement_id)` |
| Foreign key | `fk_audit_evidence_same_observation` | `FOREIGN KEY (observation_id, audit_engagement_id) REFERENCES audit_schema.audit_observations(observation_id, audit_engagement_id)` |
| n | `audit_evidence_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_evidence_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_evidence_evidence_id_not_null` | `NOT NULL evidence_id` |
| n | `audit_evidence_evidence_title_not_null` | `NOT NULL evidence_title` |
| n | `audit_evidence_evidence_type_not_null` | `NOT NULL evidence_type` |
| n | `audit_evidence_file_name_not_null` | `NOT NULL file_name` |
| n | `audit_evidence_is_active_not_null` | `NOT NULL is_active` |
| n | `audit_evidence_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `audit_evidence_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_evidence_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `audit_evidence_updated_at_not_null` | `NOT NULL updated_at` |
| n | `audit_evidence_uploaded_at_not_null` | `NOT NULL uploaded_at` |
| n | `audit_evidence_uploaded_by_not_null` | `NOT NULL uploaded_by` |
| n | `audit_evidence_verification_status_not_null` | `NOT NULL verification_status` |
| Primary key | `audit_evidence_pkey` | `PRIMARY KEY (evidence_id)` |
| Index | `ix_audit_evidence_clause` | `btree (clause_id)` |
| Index | `ix_audit_evidence_document` | `btree (document_id)` |
| Index | `ix_audit_evidence_eng` | `btree (audit_engagement_id) WHERE (is_deleted = false)` |
| Index | `ix_audit_evidence_observation` | `btree (observation_id)` |

#### `audit_schema.audit_observations`

Live rows: **4**. Written by: compliance. Read by: compliance, script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `observation_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `audit_engagement_id` | uuid | no |  |
| `clause_id` | uuid | yes |  |
| `observation_number` | character varying(50) | no |  |
| `observation_title` | character varying(255) | no |  |
| `observation_description` | text | no |  |
| `observation_type` | character varying(50) | no |  |
| `severity` | character varying(20) | no |  |
| `risk_rating` | character varying(20) | no |  |
| `root_cause` | text | yes |  |
| `recommendation` | text | yes |  |
| `management_response` | text | yes |  |
| `target_resolution_date` | date | yes |  |
| `actual_resolution_date` | date | yes |  |
| `status` | character varying(30) | no |  |
| `assigned_to` | uuid | yes |  |
| `created_by` | uuid | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |
| `audit_area` | character varying(100) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_observations_assigned_to_fkey` | `FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_observations_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `audit_observations_clause_id_fkey` | `FOREIGN KEY (clause_id) REFERENCES audit_schema.audit_clauses(clause_id)` |
| Foreign key | `audit_observations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_observations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `audit_observations_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_audit_observations_same_clause` | `FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses(clause_id, audit_engagement_id)` |
| n | `audit_observations_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_observations_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_observations_created_by_not_null` | `NOT NULL created_by` |
| n | `audit_observations_is_active_not_null` | `NOT NULL is_active` |
| n | `audit_observations_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `audit_observations_observation_description_not_null` | `NOT NULL observation_description` |
| n | `audit_observations_observation_id_not_null` | `NOT NULL observation_id` |
| n | `audit_observations_observation_number_not_null` | `NOT NULL observation_number` |
| n | `audit_observations_observation_title_not_null` | `NOT NULL observation_title` |
| n | `audit_observations_observation_type_not_null` | `NOT NULL observation_type` |
| n | `audit_observations_risk_rating_not_null` | `NOT NULL risk_rating` |
| n | `audit_observations_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_observations_severity_not_null` | `NOT NULL severity` |
| n | `audit_observations_status_not_null` | `NOT NULL status` |
| n | `audit_observations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `audit_observations_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `audit_observations_pkey` | `PRIMARY KEY (observation_id)` |
| Unique | `uq_audit_observations_observation_number` | `UNIQUE (observation_number)` |
| Unique | `uq_audit_observations_owner` | `UNIQUE (observation_id, audit_engagement_id)` |
| Index | `ix_audit_obs_eng_status` | `btree (audit_engagement_id, status) WHERE (is_deleted = false)` |
| Index | `ix_audit_observations_clause` | `btree (clause_id)` |
| Index | `uq_audit_observations_tenant_no` | `btree (tenant_id, observation_number) WHERE (is_deleted = false)` (unique) |

#### `audit_schema.audit_questionnaire_responses`

Live rows: **3**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `response_id` | uuid | no | next counter id |
| `questionnaire_id` | uuid | no |  |
| `audit_engagement_id` | uuid | no |  |
| `response_value` | text | no |  |
| `responded_by` | uuid | yes |  |
| `responded_at` | timestamp with time zone | yes | now() |
| `documentation` | character varying(30) | yes |  |
| `location` | character varying(100) | yes |  |
| `remarks` | text | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_questionnaire_responses_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `audit_questionnaire_responses_questionnaire_id_fkey` | `FOREIGN KEY (questionnaire_id) REFERENCES audit_schema.audit_questionnaires(questionnaire_id)` |
| Foreign key | `audit_questionnaire_responses_responded_by_fkey` | `FOREIGN KEY (responded_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_audit_questionnaire_responses_same_question` | `FOREIGN KEY (questionnaire_id, audit_engagement_id) REFERENCES audit_schema.audit_questionnaires(questionnaire_id, audit_engagement_id)` |
| n | `audit_questionnaire_responses_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_questionnaire_responses_questionnaire_id_not_null` | `NOT NULL questionnaire_id` |
| n | `audit_questionnaire_responses_response_id_not_null` | `NOT NULL response_id` |
| n | `audit_questionnaire_responses_response_value_not_null` | `NOT NULL response_value` |
| Primary key | `audit_questionnaire_responses_pkey` | `PRIMARY KEY (response_id)` |
| Index | `ix_audit_questionnaire_responses_audit_engagement` | `btree (audit_engagement_id)` |
| Index | `ix_audit_questionnaire_responses_questionnaire` | `btree (questionnaire_id)` |

#### `audit_schema.audit_questionnaires`

Live rows: **3**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `questionnaire_id` | uuid | no | next counter id |
| `audit_engagement_id` | uuid | no |  |
| `section` | character varying(100) | yes |  |
| `question_text` | text | no |  |
| `question_type` | character varying(15) | no |  |
| `options` | jsonb | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `audit_questionnaires_question_type_check` | `CHECK (((question_type)::text = ANY ((ARRAY['yes_no'::character varying, 'yes_no_na'::character varying, 'text'::character varying, 'multiple'::character varying, 'tabular'::character varying])::text[])))` |
| Foreign key | `audit_questionnaires_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| n | `audit_questionnaires_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_questionnaires_question_text_not_null` | `NOT NULL question_text` |
| n | `audit_questionnaires_question_type_not_null` | `NOT NULL question_type` |
| n | `audit_questionnaires_questionnaire_id_not_null` | `NOT NULL questionnaire_id` |
| Primary key | `audit_questionnaires_pkey` | `PRIMARY KEY (questionnaire_id)` |
| Unique | `uq_audit_questionnaires_owner` | `UNIQUE (questionnaire_id, audit_engagement_id)` |
| Index | `ix_audit_questionnaires_audit_engagement` | `btree (audit_engagement_id)` |

#### `audit_schema.audit_risk_assessments`

Live rows: **4**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `assessment_id` | uuid | no | next counter id |
| `audit_engagement_id` | uuid | no |  |
| `area` | character varying(100) | no |  |
| `inherent_risk` | character varying(10) | yes |  |
| `control_risk` | character varying(10) | yes |  |
| `detection_risk` | character varying(10) | yes |  |
| `overall_risk` | character varying(10) | yes |  |
| `remarks` | text | yes |  |
| `likelihood` | smallint | yes |  |
| `impact` | smallint | yes |  |
| `risk_score` | numeric(5,2) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `audit_risk_assessments_control_risk_check` | `CHECK (((control_risk)::text = ANY ((ARRAY['low'::character varying, 'medium'::character varying, 'high'::character varying])::text[])))` |
| Check | `audit_risk_assessments_detection_risk_check` | `CHECK (((detection_risk)::text = ANY ((ARRAY['low'::character varying, 'medium'::character varying, 'high'::character varying])::text[])))` |
| Check | `audit_risk_assessments_inherent_risk_check` | `CHECK (((inherent_risk)::text = ANY ((ARRAY['low'::character varying, 'medium'::character varying, 'high'::character varying])::text[])))` |
| Check | `audit_risk_assessments_overall_risk_check` | `CHECK (((overall_risk)::text = ANY ((ARRAY['low'::character varying, 'medium'::character varying, 'high'::character varying, 'critical'::character varying])::text[])))` |
| Check | `ck_audit_risk_impact` | `CHECK (((impact >= 1) AND (impact <= 5)))` |
| Check | `ck_audit_risk_likelihood` | `CHECK (((likelihood >= 1) AND (likelihood <= 5)))` |
| Foreign key | `audit_risk_assessments_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| n | `audit_risk_assessments_area_not_null` | `NOT NULL area` |
| n | `audit_risk_assessments_assessment_id_not_null` | `NOT NULL assessment_id` |
| n | `audit_risk_assessments_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| Primary key | `audit_risk_assessments_pkey` | `PRIMARY KEY (assessment_id)` |
| Index | `ix_audit_risk_eng` | `btree (audit_engagement_id)` |

#### `audit_schema.audit_sign_offs`

Live rows: **2**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `sign_off_id` | uuid | no | next counter id |
| `audit_engagement_id` | uuid | no |  |
| `signed_by` | uuid | no |  |
| `sign_off_level` | character varying(30) | yes |  |
| `signed_at` | timestamp with time zone | no | now() |
| `comments` | text | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_sign_offs_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `audit_sign_offs_signed_by_fkey` | `FOREIGN KEY (signed_by) REFERENCES core_schema.users(user_id)` |
| n | `audit_sign_offs_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_sign_offs_sign_off_id_not_null` | `NOT NULL sign_off_id` |
| n | `audit_sign_offs_signed_at_not_null` | `NOT NULL signed_at` |
| n | `audit_sign_offs_signed_by_not_null` | `NOT NULL signed_by` |
| Primary key | `audit_sign_offs_pkey` | `PRIMARY KEY (sign_off_id)` |
| Index | `ix_audit_sign_offs_audit_engagement` | `btree (audit_engagement_id)` |

#### `audit_schema.audit_stages`

Live rows: **24**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `stage_id` | uuid | no | next counter id |
| `audit_engagement_id` | uuid | no |  |
| `stage_name` | character varying(100) | no |  |
| `stage_order` | smallint | no |  |
| `status` | character varying(15) | no | 'not_started'::character varying |
| `completed_by` | uuid | yes |  |
| `completed_at` | timestamp with time zone | yes |  |
| `notes` | text | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `audit_stages_status_check` | `CHECK (((status)::text = ANY ((ARRAY['not_started'::character varying, 'in_progress'::character varying, 'completed'::character varying, 'na'::character varying])::text[])))` |
| Foreign key | `audit_stages_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `audit_stages_completed_by_fkey` | `FOREIGN KEY (completed_by) REFERENCES core_schema.users(user_id)` |
| n | `audit_stages_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_stages_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_stages_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_stages_stage_id_not_null` | `NOT NULL stage_id` |
| n | `audit_stages_stage_name_not_null` | `NOT NULL stage_name` |
| n | `audit_stages_stage_order_not_null` | `NOT NULL stage_order` |
| n | `audit_stages_status_not_null` | `NOT NULL status` |
| n | `audit_stages_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `audit_stages_pkey` | `PRIMARY KEY (stage_id)` |
| Unique | `uq_audit_stages_owner` | `UNIQUE (stage_id, audit_engagement_id)` |
| Index | `uq_audit_stages` | `btree (audit_engagement_id, stage_name)` (unique) |

#### `audit_schema.audit_templates`

Live rows: **2**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `template_id` | uuid | no | next counter id |
| `tenant_id` | uuid | yes |  |
| `template_code` | character varying(50) | no |  |
| `template_name` | character varying(255) | no |  |
| `audit_type` | character varying(50) | no |  |
| `description` | text | yes |  |
| `clause_structure` | jsonb | no | '{}'::jsonb |
| `is_system` | boolean | no | false |
| `is_active` | boolean | no | true |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_templates_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `fk_audit_templates_created_by` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_audit_templates_updated_by` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `audit_templates_audit_type_not_null` | `NOT NULL audit_type` |
| n | `audit_templates_clause_structure_not_null` | `NOT NULL clause_structure` |
| n | `audit_templates_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_templates_is_active_not_null` | `NOT NULL is_active` |
| n | `audit_templates_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `audit_templates_is_system_not_null` | `NOT NULL is_system` |
| n | `audit_templates_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_templates_template_code_not_null` | `NOT NULL template_code` |
| n | `audit_templates_template_id_not_null` | `NOT NULL template_id` |
| n | `audit_templates_template_name_not_null` | `NOT NULL template_name` |
| n | `audit_templates_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `audit_templates_pkey` | `PRIMARY KEY (template_id)` |
| Unique | `uq_audit_templates_code` | `UNIQUE (template_code)` |

#### `audit_schema.audit_working_papers`

Live rows: **3**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `paper_id` | uuid | no | next counter id |
| `audit_engagement_id` | uuid | no |  |
| `stage_id` | uuid | yes |  |
| `paper_ref` | character varying(50) | yes |  |
| `title` | character varying(255) | no |  |
| `description` | text | yes |  |
| `prepared_by` | uuid | yes |  |
| `reviewed_by` | uuid | yes |  |
| `status` | character varying(20) | yes | 'draft'::character varying |
| `document_id` | uuid | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_working_papers_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `audit_working_papers_document_id_fkey` | `FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `audit_working_papers_prepared_by_fkey` | `FOREIGN KEY (prepared_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_working_papers_reviewed_by_fkey` | `FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_working_papers_stage_id_fkey` | `FOREIGN KEY (stage_id) REFERENCES audit_schema.audit_stages(stage_id)` |
| Foreign key | `fk_audit_working_papers_same_stage` | `FOREIGN KEY (stage_id, audit_engagement_id) REFERENCES audit_schema.audit_stages(stage_id, audit_engagement_id)` |
| n | `audit_working_papers_audit_engagement_id_not_null` | `NOT NULL audit_engagement_id` |
| n | `audit_working_papers_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_working_papers_paper_id_not_null` | `NOT NULL paper_id` |
| n | `audit_working_papers_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_working_papers_title_not_null` | `NOT NULL title` |
| n | `audit_working_papers_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `audit_working_papers_pkey` | `PRIMARY KEY (paper_id)` |
| Index | `ix_audit_working_papers_document` | `btree (document_id)` |
| Index | `ix_audit_working_papers_stage` | `btree (stage_id)` |
| Index | `ix_audit_wp_eng` | `btree (audit_engagement_id)` |

#### `audit_schema.custom_audit_clauses`

Live rows: **1**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `custom_clause_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `audit_type` | character varying(50) | no |  |
| `financial_year` | character varying(20) | no |  |
| `clause_code` | character varying(50) | no |  |
| `clause_title` | character varying(255) | no |  |
| `clause_description` | text | yes |  |
| `audit_area` | character varying(100) | yes |  |
| `risk_category` | character varying(50) | yes |  |
| `mandatory_flag` | boolean | no |  |
| `expected_evidence` | text | yes |  |
| `clause_order` | integer | yes |  |
| `status` | character varying(30) | no |  |
| `created_by` | uuid | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `custom_audit_clauses_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `custom_audit_clauses_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `custom_audit_clauses_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `custom_audit_clauses_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `custom_audit_clauses_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_custom_audit_clauses_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_custom_audit_clauses_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| n | `custom_audit_clauses_audit_type_not_null` | `NOT NULL audit_type` |
| n | `custom_audit_clauses_clause_code_not_null` | `NOT NULL clause_code` |
| n | `custom_audit_clauses_clause_title_not_null` | `NOT NULL clause_title` |
| n | `custom_audit_clauses_created_at_not_null` | `NOT NULL created_at` |
| n | `custom_audit_clauses_created_by_not_null` | `NOT NULL created_by` |
| n | `custom_audit_clauses_custom_clause_id_not_null` | `NOT NULL custom_clause_id` |
| n | `custom_audit_clauses_financial_year_not_null` | `NOT NULL financial_year` |
| n | `custom_audit_clauses_is_active_not_null` | `NOT NULL is_active` |
| n | `custom_audit_clauses_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `custom_audit_clauses_mandatory_flag_not_null` | `NOT NULL mandatory_flag` |
| n | `custom_audit_clauses_organization_id_not_null` | `NOT NULL organization_id` |
| n | `custom_audit_clauses_row_version_not_null` | `NOT NULL row_version` |
| n | `custom_audit_clauses_status_not_null` | `NOT NULL status` |
| n | `custom_audit_clauses_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `custom_audit_clauses_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `custom_audit_clauses_pkey` | `PRIMARY KEY (custom_clause_id)` |
| Unique | `uq_custom_audit_clauses_clause_code` | `UNIQUE (clause_code)` |
| Index | `ix_custom_audit_clauses_organization` | `btree (organization_id)` |
| Index | `uq_custom_audit_clauses_tenant_code` | `btree (tenant_id, clause_code) WHERE (is_deleted = false)` (unique) |

#### `audit_schema.organization_clause_configurations`

Live rows: **1**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `config_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `template_id` | uuid | no |  |
| `audit_type` | character varying(50) | no |  |
| `financial_year` | character varying(20) | no |  |
| `enabled_clauses` | jsonb | no |  |
| `disabled_clauses` | jsonb | yes |  |
| `custom_clauses` | jsonb | yes |  |
| `configuration_version` | integer | no |  |
| `is_active` | boolean | no |  |
| `created_by` | uuid | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_organization_clause_configurations_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_organization_clause_configurations_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `organization_clause_configurations_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `organization_clause_configurations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organization_clause_configurations_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `organization_clause_configurations_template_id_fkey` | `FOREIGN KEY (template_id) REFERENCES audit_schema.audit_templates(template_id)` |
| Foreign key | `organization_clause_configurations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `organization_clause_configurations_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `organization_clause_configuratio_configuration_version_not_null` | `NOT NULL configuration_version` |
| n | `organization_clause_configurations_audit_type_not_null` | `NOT NULL audit_type` |
| n | `organization_clause_configurations_config_id_not_null` | `NOT NULL config_id` |
| n | `organization_clause_configurations_created_at_not_null` | `NOT NULL created_at` |
| n | `organization_clause_configurations_created_by_not_null` | `NOT NULL created_by` |
| n | `organization_clause_configurations_enabled_clauses_not_null` | `NOT NULL enabled_clauses` |
| n | `organization_clause_configurations_financial_year_not_null` | `NOT NULL financial_year` |
| n | `organization_clause_configurations_is_active_not_null` | `NOT NULL is_active` |
| n | `organization_clause_configurations_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `organization_clause_configurations_organization_id_not_null` | `NOT NULL organization_id` |
| n | `organization_clause_configurations_row_version_not_null` | `NOT NULL row_version` |
| n | `organization_clause_configurations_template_id_not_null` | `NOT NULL template_id` |
| n | `organization_clause_configurations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `organization_clause_configurations_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `organization_clause_configurations_pkey` | `PRIMARY KEY (config_id)` |
| Index | `ix_organization_clause_configurations_organization` | `btree (organization_id)` |
| Index | `ix_organization_clause_configurations_template` | `btree (template_id)` |

### Schema `billing_schema`

#### `billing_schema.pan_ledger`

Live rows: **7**. Written by: core/subscriptions. Read by: core/subscriptions, platform.

| Column | Type | Null | Default |
|---|---|---|---|
| `ledger_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `pan` | character(10) | no |  |
| `status` | character varying(10) | no |  |
| `organization_id` | uuid | yes |  |
| `reserved_at` | timestamp with time zone | no | now() |
| `expires_at` | timestamp with time zone | yes |  |
| `confirmed_at` | timestamp with time zone | yes |  |
| `released_at` | timestamp with time zone | yes |  |
| `release_reason` | character varying(255) | yes |  |
| `reserved_by` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_pan_ledger_active` | `CHECK ((((status)::text <> 'active'::text) OR ((organization_id IS NOT NULL) AND (confirmed_at IS NOT NULL))))` |
| Check | `ck_pan_ledger_pan` | `CHECK ((pan ~ '^[A-Z]{5}[0-9]{4}[A-Z]$'::text))` |
| Check | `ck_pan_ledger_released` | `CHECK ((((status)::text <> 'released'::text) OR (released_at IS NOT NULL)))` |
| Check | `ck_pan_ledger_reserved` | `CHECK ((((status)::text <> 'reserved'::text) OR (expires_at IS NOT NULL)))` |
| Check | `ck_pan_ledger_status` | `CHECK (((status)::text = ANY ((ARRAY['reserved'::character varying, 'active'::character varying, 'released'::character varying])::text[])))` |
| Foreign key | `pan_ledger_reserved_by_fkey` | `FOREIGN KEY (reserved_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `pan_ledger_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `pan_ledger_ledger_id_not_null` | `NOT NULL ledger_id` |
| n | `pan_ledger_pan_not_null` | `NOT NULL pan` |
| n | `pan_ledger_reserved_at_not_null` | `NOT NULL reserved_at` |
| n | `pan_ledger_status_not_null` | `NOT NULL status` |
| n | `pan_ledger_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `pan_ledger_pkey` | `PRIMARY KEY (ledger_id)` |
| Index | `ix_pan_ledger_org` | `btree (tenant_id, organization_id)` |
| Index | `uq_pan_ledger_open` | `btree (tenant_id, pan) WHERE ((status)::text <> 'released'::text)` (unique) |

#### `billing_schema.payments`

Live rows: **1**. Written by: platform. Read by: platform.

| Column | Type | Null | Default |
|---|---|---|---|
| `payment_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `invoice_id` | uuid | no |  |
| `amount` | numeric(18,2) | no |  |
| `currency_code` | character varying(10) | no | 'INR'::character varying |
| `paid_on` | date | no |  |
| `mode` | character varying(20) | no |  |
| `reference` | character varying(100) | yes |  |
| `status` | character varying(10) | no | 'received'::character varying |
| `note` | text | yes |  |
| `recorded_by` | uuid | yes |  |
| `created_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_payments_amount` | `CHECK ((amount > (0)::numeric))` |
| Check | `ck_payments_mode` | `CHECK (((mode)::text = ANY ((ARRAY['bank_transfer'::character varying, 'upi'::character varying, 'cheque'::character varying, 'card'::character varying, 'cash'::character varying, 'other'::character varying])::text[])))` |
| Check | `ck_payments_status` | `CHECK (((status)::text = ANY ((ARRAY['received'::character varying, 'failed'::character varying, 'refunded'::character varying])::text[])))` |
| Foreign key | `fk_payments_invoice` | `FOREIGN KEY (invoice_id, tenant_id) REFERENCES billing_schema.subscription_invoices(invoice_id, tenant_id)` |
| Foreign key | `payments_recorded_by_fkey` | `FOREIGN KEY (recorded_by) REFERENCES core_schema.users(user_id)` |
| n | `payments_amount_not_null` | `NOT NULL amount` |
| n | `payments_created_at_not_null` | `NOT NULL created_at` |
| n | `payments_currency_code_not_null` | `NOT NULL currency_code` |
| n | `payments_invoice_id_not_null` | `NOT NULL invoice_id` |
| n | `payments_mode_not_null` | `NOT NULL mode` |
| n | `payments_paid_on_not_null` | `NOT NULL paid_on` |
| n | `payments_payment_id_not_null` | `NOT NULL payment_id` |
| n | `payments_status_not_null` | `NOT NULL status` |
| n | `payments_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `payments_pkey` | `PRIMARY KEY (payment_id)` |
| Index | `ix_payments_invoice` | `btree (invoice_id)` |
| Index | `uq_payments_reference` | `btree (tenant_id, mode, reference) WHERE (reference IS NOT NULL)` (unique) |

#### `billing_schema.subscription_history`

Live rows: **2**. Written by: core/subscriptions. Read by: —.

| Column | Type | Null | Default |
|---|---|---|---|
| `history_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `subscription_id` | uuid | no |  |
| `change_type` | character varying(20) | no |  |
| `before_value` | jsonb | yes |  |
| `after_value` | jsonb | yes |  |
| `note` | text | yes |  |
| `changed_by` | uuid | yes |  |
| `changed_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_subscription_history_type` | `CHECK (((change_type)::text = ANY ((ARRAY['created'::character varying, 'backfilled'::character varying, 'plan_changed'::character varying, 'capacity_changed'::character varying, 'renewed'::character varying, 'status_changed'::character varying, 'dates_changed'::character varying])::text[])))` |
| Foreign key | `fk_subscription_history_sub` | `FOREIGN KEY (subscription_id, tenant_id) REFERENCES billing_schema.subscriptions(subscription_id, tenant_id)` |
| Foreign key | `subscription_history_changed_by_fkey` | `FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id)` |
| n | `subscription_history_change_type_not_null` | `NOT NULL change_type` |
| n | `subscription_history_changed_at_not_null` | `NOT NULL changed_at` |
| n | `subscription_history_history_id_not_null` | `NOT NULL history_id` |
| n | `subscription_history_subscription_id_not_null` | `NOT NULL subscription_id` |
| n | `subscription_history_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `subscription_history_pkey` | `PRIMARY KEY (history_id)` |
| Index | `ix_subscription_history_sub` | `btree (subscription_id, changed_at DESC)` |

#### `billing_schema.subscription_invoices`

Live rows: **1**. Written by: platform. Read by: compliance, platform.

| Column | Type | Null | Default |
|---|---|---|---|
| `invoice_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `subscription_id` | uuid | no |  |
| `invoice_no` | character varying(50) | no |  |
| `amount` | numeric(10,2) | no |  |
| `status` | character varying(10) | no | 'unpaid'::character varying |
| `due_date` | date | no |  |
| `paid_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `subscription_invoices_status_check` | `CHECK (((status)::text = ANY ((ARRAY['paid'::character varying, 'unpaid'::character varying, 'overdue'::character varying])::text[])))` |
| Foreign key | `subscription_invoices_subscription_id_fkey` | `FOREIGN KEY (subscription_id) REFERENCES billing_schema.subscriptions(subscription_id)` |
| Foreign key | `subscription_invoices_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `subscription_invoices_amount_not_null` | `NOT NULL amount` |
| n | `subscription_invoices_due_date_not_null` | `NOT NULL due_date` |
| n | `subscription_invoices_invoice_id_not_null` | `NOT NULL invoice_id` |
| n | `subscription_invoices_invoice_no_not_null` | `NOT NULL invoice_no` |
| n | `subscription_invoices_status_not_null` | `NOT NULL status` |
| n | `subscription_invoices_subscription_id_not_null` | `NOT NULL subscription_id` |
| n | `subscription_invoices_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `subscription_invoices_pkey` | `PRIMARY KEY (invoice_id)` |
| Unique | `uq_subscription_invoices_id_tenant` | `UNIQUE (invoice_id, tenant_id)` |
| Unique | `uq_subscription_invoices_invoice_no` | `UNIQUE (invoice_no)` |
| Unique | `uq_subscription_invoices_no` | `UNIQUE (invoice_no)` |
| Index | `ix_subscription_invoices_subscription` | `btree (subscription_id)` |

#### `billing_schema.subscription_plans`

Live rows: **2**. Written by: platform. Read by: platform.

| Column | Type | Null | Default |
|---|---|---|---|
| `plan_id` | uuid | no | next counter id |
| `name` | character varying(100) | no |  |
| `billing_cycle` | character varying(10) | no |  |
| `max_clients` | integer | yes |  |
| `max_users` | integer | yes |  |
| `features` | jsonb | no | '{}'::jsonb |
| `price` | numeric(10,2) | no |  |
| `is_active` | boolean | no | true |
| `created_at` | timestamp with time zone | no | now() |
| `plan_code` | character varying(30) | no |  |
| `currency_code` | character varying(10) | no | 'INR'::character varying |
| `tax_percent` | numeric(5,2) | yes |  |
| `trial_days` | integer | yes |  |
| `grace_days` | integer | yes |  |
| `description` | text | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_plans_capacity` | `CHECK (((max_clients >= 0) AND (max_users >= 0) AND (price >= (0)::numeric)))` |
| Check | `ck_plans_grace` | `CHECK ((grace_days >= 0))` |
| Check | `ck_plans_tax` | `CHECK (((tax_percent >= (0)::numeric) AND (tax_percent <= (100)::numeric)))` |
| Check | `ck_plans_trial` | `CHECK ((trial_days >= 0))` |
| Check | `subscription_plans_billing_cycle_check` | `CHECK (((billing_cycle)::text = ANY ((ARRAY['monthly'::character varying, 'annual'::character varying])::text[])))` |
| n | `subscription_plans_billing_cycle_not_null` | `NOT NULL billing_cycle` |
| n | `subscription_plans_created_at_not_null` | `NOT NULL created_at` |
| n | `subscription_plans_currency_code_not_null` | `NOT NULL currency_code` |
| n | `subscription_plans_features_not_null` | `NOT NULL features` |
| n | `subscription_plans_is_active_not_null` | `NOT NULL is_active` |
| n | `subscription_plans_name_not_null` | `NOT NULL name` |
| n | `subscription_plans_plan_code_not_null` | `NOT NULL plan_code` |
| n | `subscription_plans_plan_id_not_null` | `NOT NULL plan_id` |
| n | `subscription_plans_price_not_null` | `NOT NULL price` |
| Primary key | `subscription_plans_pkey` | `PRIMARY KEY (plan_id)` |
| Unique | `uq_subscription_plans_code` | `UNIQUE (plan_code)` |
| Unique | `uq_subscription_plans_name` | `UNIQUE (name)` |

#### `billing_schema.subscriptions`

Live rows: **3**. Written by: core/subscriptions, platform. Read by: compliance, core/subscriptions, platform.

| Column | Type | Null | Default |
|---|---|---|---|
| `subscription_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `subscription_code` | character varying(50) | no |  |
| `plan_name` | character varying(100) | no |  |
| `plan_type` | character varying(50) | no |  |
| `purchased_units` | integer | no |  |
| `used_units` | integer | no |  |
| `max_organizations` | integer | no |  |
| `max_users` | integer | no |  |
| `storage_limit_gb` | integer | no |  |
| `billing_frequency` | character varying(30) | no |  |
| `start_date` | date | no |  |
| `expiry_date` | date | no |  |
| `renewal_date` | date | yes |  |
| `subscription_status` | character varying(30) | no |  |
| `amount_paid` | numeric(18,2) | yes |  |
| `currency_code` | character varying(10) | yes |  |
| `auto_renewal` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |
| `plan_id` | uuid | yes |  |
| `extra_pan_capacity` | integer | no | 0 |
| `trial_ends_on` | date | yes |  |
| `grace_ends_on` | date | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_subscriptions_capacity` | `CHECK (((max_organizations >= 0) AND (extra_pan_capacity >= 0) AND (max_users >= 0)))` |
| Check | `ck_subscriptions_dates` | `CHECK ((expiry_date >= start_date))` |
| Check | `ck_subscriptions_status` | `CHECK (((subscription_status)::text = ANY ((ARRAY['trial'::character varying, 'active'::character varying, 'grace'::character varying, 'expired'::character varying, 'suspended'::character varying, 'cancelled'::character varying])::text[])))` |
| Foreign key | `subscriptions_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `subscriptions_plan_id_fkey` | `FOREIGN KEY (plan_id) REFERENCES billing_schema.subscription_plans(plan_id)` |
| Foreign key | `subscriptions_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `subscriptions_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `subscriptions_auto_renewal_not_null` | `NOT NULL auto_renewal` |
| n | `subscriptions_billing_frequency_not_null` | `NOT NULL billing_frequency` |
| n | `subscriptions_created_at_not_null` | `NOT NULL created_at` |
| n | `subscriptions_expiry_date_not_null` | `NOT NULL expiry_date` |
| n | `subscriptions_extra_pan_capacity_not_null` | `NOT NULL extra_pan_capacity` |
| n | `subscriptions_is_active_not_null` | `NOT NULL is_active` |
| n | `subscriptions_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `subscriptions_max_organizations_not_null` | `NOT NULL max_organizations` |
| n | `subscriptions_max_users_not_null` | `NOT NULL max_users` |
| n | `subscriptions_plan_name_not_null` | `NOT NULL plan_name` |
| n | `subscriptions_plan_type_not_null` | `NOT NULL plan_type` |
| n | `subscriptions_purchased_units_not_null` | `NOT NULL purchased_units` |
| n | `subscriptions_row_version_not_null` | `NOT NULL row_version` |
| n | `subscriptions_start_date_not_null` | `NOT NULL start_date` |
| n | `subscriptions_storage_limit_gb_not_null` | `NOT NULL storage_limit_gb` |
| n | `subscriptions_subscription_code_not_null` | `NOT NULL subscription_code` |
| n | `subscriptions_subscription_id_not_null` | `NOT NULL subscription_id` |
| n | `subscriptions_subscription_status_not_null` | `NOT NULL subscription_status` |
| n | `subscriptions_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `subscriptions_updated_at_not_null` | `NOT NULL updated_at` |
| n | `subscriptions_used_units_not_null` | `NOT NULL used_units` |
| Primary key | `subscriptions_pkey` | `PRIMARY KEY (subscription_id)` |
| Unique | `uq_subscriptions_id_tenant` | `UNIQUE (subscription_id, tenant_id)` |
| Unique | `uq_subscriptions_subscription_code` | `UNIQUE (subscription_code)` |
| Index | `ix_subscriptions_plan` | `btree (plan_id)` |
| Index | `ix_subscriptions_status` | `btree (tenant_id, subscription_status) WHERE (is_deleted = false)` |
| Index | `uq_subscriptions_current` | `btree (tenant_id) WHERE (is_active AND (NOT is_deleted))` (unique) |

### Schema `communication_schema`

#### `communication_schema.access_log`

Live rows: **0**. Written by: communication. Read by: communication.

| Column | Type | Null | Default |
|---|---|---|---|
| `access_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `conversation_id` | uuid | no |  |
| `reason` | text | yes |  |
| `opened_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `access_log_conversation_id_fkey` | `FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id)` |
| Foreign key | `fk_access_log_user` | `FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| n | `access_log_access_id_not_null` | `NOT NULL access_id` |
| n | `access_log_conversation_id_not_null` | `NOT NULL conversation_id` |
| n | `access_log_opened_at_not_null` | `NOT NULL opened_at` |
| n | `access_log_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `access_log_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `access_log_pkey` | `PRIMARY KEY (access_id)` |
| Index | `ix_access_log_tenant` | `btree (tenant_id, opened_at DESC)` |

#### `communication_schema.channel_settings`

Live rows: **6**. Written by: communication. Read by: communication.

| Column | Type | Null | Default |
|---|---|---|---|
| `channel_setting_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `channel` | character varying(10) | no |  |
| `provider` | character varying(10) | no | 'test'::character varying |
| `is_enabled` | boolean | no | false |
| `sender_address` | character varying(255) | yes |  |
| `auto_reminders` | boolean | no | true |
| `reminder_days` | integer | no | 3 |
| `updated_by` | uuid | yes |  |
| `updated_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_channel_settings_channel` | `CHECK (((channel)::text = ANY ((ARRAY['whatsapp'::character varying, 'email'::character varying])::text[])))` |
| Check | `ck_channel_settings_days` | `CHECK (((reminder_days >= 0) AND (reminder_days <= 30)))` |
| Check | `ck_channel_settings_provider` | `CHECK (((provider)::text = ANY ((ARRAY['test'::character varying, 'meta'::character varying, 'gmail'::character varying])::text[])))` |
| Foreign key | `channel_settings_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `fk_channel_settings_updated_by` | `FOREIGN KEY (updated_by, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| n | `channel_settings_auto_reminders_not_null` | `NOT NULL auto_reminders` |
| n | `channel_settings_channel_not_null` | `NOT NULL channel` |
| n | `channel_settings_channel_setting_id_not_null` | `NOT NULL channel_setting_id` |
| n | `channel_settings_is_enabled_not_null` | `NOT NULL is_enabled` |
| n | `channel_settings_provider_not_null` | `NOT NULL provider` |
| n | `channel_settings_reminder_days_not_null` | `NOT NULL reminder_days` |
| n | `channel_settings_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `channel_settings_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `channel_settings_pkey` | `PRIMARY KEY (channel_setting_id)` |
| Unique | `uq_channel_settings` | `UNIQUE (tenant_id, channel)` |

#### `communication_schema.conversation_participants`

Live rows: **44**. Written by: communication. Read by: communication, documents.

| Column | Type | Null | Default |
|---|---|---|---|
| `participant_id` | uuid | no | next counter id |
| `conversation_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `role` | character varying(10) | no | 'member'::character varying |
| `joined_at` | timestamp with time zone | no | now() |
| `tenant_id` | uuid | no |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `conversation_participants_role_check` | `CHECK (((role)::text = ANY ((ARRAY['owner'::character varying, 'member'::character varying])::text[])))` |
| Foreign key | `conversation_participants_conversation_id_fkey` | `FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id)` |
| Foreign key | `conversation_participants_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_participants_conv_tenant` | `FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id)` |
| Foreign key | `fk_participants_user_tenant` | `FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| n | `conversation_participants_conversation_id_not_null` | `NOT NULL conversation_id` |
| n | `conversation_participants_joined_at_not_null` | `NOT NULL joined_at` |
| n | `conversation_participants_participant_id_not_null` | `NOT NULL participant_id` |
| n | `conversation_participants_role_not_null` | `NOT NULL role` |
| n | `conversation_participants_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `conversation_participants_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `conversation_participants_pkey` | `PRIMARY KEY (participant_id)` |
| Unique | `uq_conversation_participants` | `UNIQUE (conversation_id, user_id)` |
| Index | `ix_conv_participants_user` | `btree (user_id)` |
| Index | `uq_conv_participants` | `btree (conversation_id, user_id)` (unique) |
| Trigger | `trg_participants_max_two` | `trg_participants_max_two BEFORE INSERT → communication_schema.fn_participants_max_two()` |

#### `communication_schema.conversations`

Live rows: **22**. Written by: communication. Read by: communication.

| Column | Type | Null | Default |
|---|---|---|---|
| `conversation_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | yes |  |
| `branch_id` | uuid | yes |  |
| `task_id` | uuid | yes |  |
| `channel` | character varying(15) | no |  |
| `title` | character varying(255) | yes |  |
| `is_resolved` | boolean | no | false |
| `created_at` | timestamp with time zone | no | now() |
| `is_group` | boolean | no | false |
| `is_sensitive` | boolean | no | false |
| `status` | character varying(12) | no | 'open'::character varying |
| `external_address` | character varying(255) | yes |  |
| `assigned_to` | uuid | yes |  |
| `audit_engagement_id` | uuid | yes |  |
| `created_by` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_conversations_group_internal` | `CHECK (((NOT is_group) OR ((channel)::text = 'internal'::text)))` |
| Check | `ck_conversations_status` | `CHECK (((status)::text = ANY ((ARRAY['open'::character varying, 'unassigned'::character varying, 'closed'::character varying])::text[])))` |
| Check | `ck_conversations_unassigned` | `CHECK ((((status)::text = 'unassigned'::text) = (((channel)::text = ANY ((ARRAY['whatsapp'::character varying, 'email'::character varying])::text[])) AND (organization_id IS NULL))))` |
| Check | `conversations_channel_check` | `CHECK (((channel)::text = ANY ((ARRAY['internal'::character varying, 'whatsapp'::character varying, 'email'::character varying, 'sms'::character varying, 'portal'::character varying])::text[])))` |
| Foreign key | `conversations_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `conversations_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `conversations_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| Foreign key | `conversations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `fk_conversations_assigned_to` | `FOREIGN KEY (assigned_to, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| Foreign key | `fk_conversations_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_conversations_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_conversations_created_by` | `FOREIGN KEY (created_by, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| Foreign key | `fk_conversations_engagement` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| n | `conversations_channel_not_null` | `NOT NULL channel` |
| n | `conversations_conversation_id_not_null` | `NOT NULL conversation_id` |
| n | `conversations_created_at_not_null` | `NOT NULL created_at` |
| n | `conversations_is_group_not_null` | `NOT NULL is_group` |
| n | `conversations_is_resolved_not_null` | `NOT NULL is_resolved` |
| n | `conversations_is_sensitive_not_null` | `NOT NULL is_sensitive` |
| n | `conversations_status_not_null` | `NOT NULL status` |
| n | `conversations_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `conversations_pkey` | `PRIMARY KEY (conversation_id)` |
| Unique | `uq_conversations_id_tenant` | `UNIQUE (conversation_id, tenant_id)` |
| Index | `ix_conversations_org` | `btree (tenant_id, organization_id)` |
| Index | `ix_conversations_task` | `btree (task_id)` |
| Index | `uq_conversations_client_channel` | `btree (tenant_id, organization_id, channel) WHERE (((channel)::text = ANY ((ARRAY['whatsapp'::character varying, 'email'::character varying])::text[])) AND (organization_id IS NOT NULL))` (unique) |
| Index | `uq_conversations_unknown_sender` | `btree (tenant_id, channel, lower((external_address)::text)) WHERE ((status)::text = 'unassigned'::text)` (unique) |

#### `communication_schema.message_attachments`

Live rows: **10**. Written by: communication. Read by: communication, documents, script add_sample_firms.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `attachment_id` | uuid | no | next counter id |
| `message_id` | uuid | no |  |
| `document_id` | uuid | yes |  |
| `file_name` | character varying(500) | yes |  |
| `file_url` | text | yes |  |
| `tenant_id` | uuid | no |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_attachment_has_target` | `CHECK (((document_id IS NOT NULL) OR (file_name IS NOT NULL)))` |
| Check | `ck_attachment_url_not_presigned` | `CHECK (((file_url IS NULL) OR (file_url !~* 'x-amz-'::text)))` |
| Foreign key | `fk_attachments_doc_tenant` | `FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `fk_attachments_msg_tenant` | `FOREIGN KEY (message_id, tenant_id) REFERENCES communication_schema.messages(message_id, tenant_id)` |
| Foreign key | `message_attachments_document_id_fkey` | `FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `message_attachments_message_id_fkey` | `FOREIGN KEY (message_id) REFERENCES communication_schema.messages(message_id)` |
| n | `message_attachments_attachment_id_not_null` | `NOT NULL attachment_id` |
| n | `message_attachments_message_id_not_null` | `NOT NULL message_id` |
| n | `message_attachments_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `message_attachments_pkey` | `PRIMARY KEY (attachment_id)` |
| Index | `ix_attachments_document` | `btree (document_id) WHERE (document_id IS NOT NULL)` |
| Index | `ix_attachments_message` | `btree (message_id)` |
| Index | `uq_attachment_message_document` | `btree (message_id, document_id) WHERE (document_id IS NOT NULL)` (unique) |

#### `communication_schema.messages`

Live rows: **52**. Written by: communication. Read by: communication, documents, script add_sample_firms.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `message_id` | uuid | no | next counter id |
| `conversation_id` | uuid | no |  |
| `sender_id` | uuid | yes |  |
| `content` | text | no |  |
| `message_type` | character varying(15) | no | 'text'::character varying |
| `source` | character varying(15) | no | 'internal'::character varying |
| `sent_at` | timestamp with time zone | no | now() |
| `is_read` | boolean | no | false |
| `subject` | character varying(500) | yes |  |
| `external_ref` | character varying(255) | yes |  |
| `read_at` | timestamp with time zone | yes |  |
| `tenant_id` | uuid | no |  |
| `direction` | character varying(8) | no | 'internal'::character varying |
| `purpose` | character varying(20) | yes |  |
| `delivery_status` | character varying(10) | yes |  |
| `delivery_error` | text | yes |  |
| `delivery_updated_at` | timestamp with time zone | yes |  |
| `document_request_id` | uuid | yes |  |
| `external_address` | character varying(255) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_messages_delivery` | `CHECK (((delivery_status)::text = ANY ((ARRAY['queued'::character varying, 'sent'::character varying, 'delivered'::character varying, 'read'::character varying, 'failed'::character varying, 'received'::character varying])::text[])))` |
| Check | `ck_messages_direction` | `CHECK (((direction)::text = ANY ((ARRAY['internal'::character varying, 'in'::character varying, 'out'::character varying])::text[])))` |
| Check | `ck_messages_direction_source` | `CHECK ((((direction)::text = 'internal'::text) = ((source)::text = 'internal'::text)))` |
| Check | `ck_messages_purpose` | `CHECK (((purpose)::text = ANY ((ARRAY['message'::character varying, 'document_request'::character varying, 'reminder'::character varying, 'overdue'::character varying, 'query'::character varying, 'query_reply'::character varying, 'update'::character varying])::text[])))` |
| Check | `ck_messages_read_at_needs_read` | `CHECK (((read_at IS NULL) OR is_read))` |
| Check | `messages_message_type_check` | `CHECK (((message_type)::text = ANY ((ARRAY['text'::character varying, 'document'::character varying, 'system'::character varying])::text[])))` |
| Check | `messages_source_check` | `CHECK (((source)::text = ANY ((ARRAY['internal'::character varying, 'whatsapp'::character varying, 'email'::character varying, 'portal'::character varying])::text[])))` |
| Foreign key | `fk_messages_conv_tenant` | `FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id)` |
| Foreign key | `fk_messages_document_request` | `FOREIGN KEY (document_request_id) REFERENCES document_schema.document_requests(request_id)` |
| Foreign key | `messages_conversation_id_fkey` | `FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id)` |
| Foreign key | `messages_sender_id_fkey` | `FOREIGN KEY (sender_id) REFERENCES core_schema.users(user_id)` |
| n | `messages_content_not_null` | `NOT NULL content` |
| n | `messages_conversation_id_not_null` | `NOT NULL conversation_id` |
| n | `messages_direction_not_null` | `NOT NULL direction` |
| n | `messages_is_read_not_null` | `NOT NULL is_read` |
| n | `messages_message_id_not_null` | `NOT NULL message_id` |
| n | `messages_message_type_not_null` | `NOT NULL message_type` |
| n | `messages_sent_at_not_null` | `NOT NULL sent_at` |
| n | `messages_source_not_null` | `NOT NULL source` |
| n | `messages_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `messages_pkey` | `PRIMARY KEY (message_id)` |
| Unique | `uq_messages_id_tenant` | `UNIQUE (message_id, tenant_id)` |
| Index | `ix_messages_content_search` | `gin (to_tsvector('simple'::regconfig, content))` |
| Index | `ix_messages_conv_sent` | `btree (conversation_id, sent_at)` |
| Index | `ix_messages_document_request` | `btree (document_request_id) WHERE (document_request_id IS NOT NULL)` |
| Index | `ix_messages_unread` | `btree (conversation_id, sender_id) WHERE (is_read = false)` |
| Index | `uq_messages_external_ref` | `btree (tenant_id, source, external_ref) WHERE (external_ref IS NOT NULL)` (unique) |

#### `communication_schema.reminder_log`

Live rows: **0**. Written by: communication. Read by: —.

| Column | Type | Null | Default |
|---|---|---|---|
| `request_id` | uuid | no |  |
| `kind` | character varying(8) | no |  |
| `sent_on` | date | no |  |
| `message_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_reminder_log_kind` | `CHECK (((kind)::text = ANY ((ARRAY['reminder'::character varying, 'overdue'::character varying])::text[])))` |
| Foreign key | `reminder_log_message_id_fkey` | `FOREIGN KEY (message_id) REFERENCES communication_schema.messages(message_id)` |
| Foreign key | `reminder_log_request_id_fkey` | `FOREIGN KEY (request_id) REFERENCES document_schema.document_requests(request_id)` |
| n | `reminder_log_kind_not_null` | `NOT NULL kind` |
| n | `reminder_log_request_id_not_null` | `NOT NULL request_id` |
| n | `reminder_log_sent_on_not_null` | `NOT NULL sent_on` |
| Primary key | `reminder_log_pkey` | `PRIMARY KEY (request_id, kind, sent_on)` |

### Schema `compliance_schema`

#### `compliance_schema.compliance_master`

Live rows: **8**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `master_id` | uuid | no | next counter id |
| `master_type` | character varying(100) | no |  |
| `master_category` | character varying(100) | yes |  |
| `master_code` | character varying(100) | no |  |
| `master_name` | character varying(255) | no |  |
| `description` | text | yes |  |
| `parent_master_code` | character varying(100) | yes |  |
| `gst_rate` | numeric(5,2) | yes |  |
| `display_order` | integer | yes |  |
| `effective_from` | date | yes |  |
| `effective_to` | date | yes |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_compliance_master_created_by` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_compliance_master_updated_by` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `compliance_master_created_at_not_null` | `NOT NULL created_at` |
| n | `compliance_master_is_active_not_null` | `NOT NULL is_active` |
| n | `compliance_master_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `compliance_master_master_code_not_null` | `NOT NULL master_code` |
| n | `compliance_master_master_id_not_null` | `NOT NULL master_id` |
| n | `compliance_master_master_name_not_null` | `NOT NULL master_name` |
| n | `compliance_master_master_type_not_null` | `NOT NULL master_type` |
| n | `compliance_master_row_version_not_null` | `NOT NULL row_version` |
| n | `compliance_master_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `compliance_master_pkey` | `PRIMARY KEY (master_id)` |

#### `compliance_schema.gst_challans`

Live rows: **1**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `challan_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `challan_no` | character varying(50) | yes |  |
| `bsr_code` | character varying(7) | yes |  |
| `deposit_date` | date | no |  |
| `amount` | numeric(18,2) | no |  |
| `mode` | character varying(10) | yes |  |
| `created_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `gst_challans_mode_check` | `CHECK (((mode)::text = ANY ((ARRAY['online'::character varying, 'offline'::character varying])::text[])))` |
| Foreign key | `gst_challans_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_challans_amount_not_null` | `NOT NULL amount` |
| n | `gst_challans_challan_id_not_null` | `NOT NULL challan_id` |
| n | `gst_challans_created_at_not_null` | `NOT NULL created_at` |
| n | `gst_challans_deposit_date_not_null` | `NOT NULL deposit_date` |
| n | `gst_challans_filing_id_not_null` | `NOT NULL filing_id` |
| Primary key | `gst_challans_pkey` | `PRIMARY KEY (challan_id)` |
| Index | `ix_gst_challans_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_filings`

Live rows: **9**. Written by: compliance. Read by: compliance, dashboard, script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `filing_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `gst_registration_id` | uuid | no |  |
| `return_type` | character varying(20) | no |  |
| `financial_year` | character varying(20) | no |  |
| `tax_period` | character varying(20) | no |  |
| `due_date` | date | no |  |
| `filed_date` | date | yes |  |
| `filing_status` | character varying(30) | no |  |
| `acknowledgement_number` | character varying(100) | yes |  |
| `taxable_turnover` | numeric(18,2) | yes |  |
| `output_tax` | numeric(18,2) | yes |  |
| `input_tax_credit` | numeric(18,2) | yes |  |
| `net_tax_liability` | numeric(18,2) | yes |  |
| `late_fee` | numeric(18,2) | yes |  |
| `interest_amount` | numeric(18,2) | yes |  |
| `remarks` | text | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |
| `preparation_mode` | character varying(10) | yes |  |
| `import_document_id` | uuid | yes |  |
| `acknowledgement_document_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_gst_filings_preparation_mode` | `CHECK (((preparation_mode)::text = ANY ((ARRAY['nil'::character varying, 'online'::character varying, 'import'::character varying])::text[])))` |
| Foreign key | `fk_gst_filings_ack_doc` | `FOREIGN KEY (acknowledgement_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `fk_gst_filings_import_doc` | `FOREIGN KEY (import_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `gst_filings_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `gst_filings_gst_registration_id_fkey` | `FOREIGN KEY (gst_registration_id) REFERENCES compliance_schema.gst_registrations(gst_registration_id)` |
| Foreign key | `gst_filings_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `gst_filings_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `gst_filings_created_at_not_null` | `NOT NULL created_at` |
| n | `gst_filings_due_date_not_null` | `NOT NULL due_date` |
| n | `gst_filings_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_filings_filing_status_not_null` | `NOT NULL filing_status` |
| n | `gst_filings_financial_year_not_null` | `NOT NULL financial_year` |
| n | `gst_filings_gst_registration_id_not_null` | `NOT NULL gst_registration_id` |
| n | `gst_filings_is_active_not_null` | `NOT NULL is_active` |
| n | `gst_filings_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `gst_filings_return_type_not_null` | `NOT NULL return_type` |
| n | `gst_filings_row_version_not_null` | `NOT NULL row_version` |
| n | `gst_filings_tax_period_not_null` | `NOT NULL tax_period` |
| n | `gst_filings_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `gst_filings_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `gst_filings_pkey` | `PRIMARY KEY (filing_id)` |
| Unique | `uq_gst_filings_acknowledgement_number` | `UNIQUE (acknowledgement_number)` |
| Index | `ix_gst_filings_reg_period` | `btree (gst_registration_id, financial_year, tax_period) WHERE (is_deleted = false)` |
| Index | `ix_gst_filings_status_due` | `btree (tenant_id, filing_status, due_date) WHERE (is_deleted = false)` |

#### `compliance_schema.gst_reconciliation_items`

Live rows: **3**. Written by: compliance. Read by: compliance, script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `item_id` | uuid | no | next counter id |
| `run_id` | uuid | no |  |
| `invoice_no` | character varying(50) | yes |  |
| `invoice_date` | date | yes |  |
| `gstin` | character varying(15) | yes |  |
| `party_name` | character varying(255) | yes |  |
| `books_amount` | numeric(18,2) | yes |  |
| `portal_amount` | numeric(18,2) | yes |  |
| `difference` | numeric(18,2) | yes | (COALESCE(books_amount, (0)::numeric) - COALESCE(portal_amount, (0)::numeric)) |
| `match_status` | character varying(20) | no |  |
| `remarks` | text | yes |  |
| `row_version` | integer | no | 1 |

| Rule | Name | Definition |
|---|---|---|
| Check | `gst_reconciliation_items_match_status_check` | `CHECK (((match_status)::text = ANY ((ARRAY['matched'::character varying, 'partial'::character varying, 'mismatched'::character varying, 'missing'::character varying, 'duplicate'::character varying])::text[])))` |
| Foreign key | `gst_reconciliation_items_run_id_fkey` | `FOREIGN KEY (run_id) REFERENCES compliance_schema.reconciliation_runs(run_id)` |
| n | `gst_reconciliation_items_item_id_not_null` | `NOT NULL item_id` |
| n | `gst_reconciliation_items_match_status_not_null` | `NOT NULL match_status` |
| n | `gst_reconciliation_items_row_version_not_null` | `NOT NULL row_version` |
| n | `gst_reconciliation_items_run_id_not_null` | `NOT NULL run_id` |
| Primary key | `gst_reconciliation_items_pkey` | `PRIMARY KEY (item_id)` |
| Index | `ix_gst_recon_items_run` | `btree (run_id)` |

#### `compliance_schema.gst_registrations`

Live rows: **5**. Written by: clients. Read by: compliance, dashboard, script store_sample_files.py, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `gst_registration_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | no |  |
| `gstin_number` | character varying(15) | no |  |
| `gst_registration_type` | character varying(50) | no |  |
| `legal_name` | character varying(255) | no |  |
| `trade_name` | character varying(255) | yes |  |
| `registration_date` | date | yes |  |
| `gst_filing_frequency` | character varying(30) | no |  |
| `return_types` | jsonb | yes |  |
| `e_invoicing_applicable` | boolean | no |  |
| `lut_applicable` | boolean | no |  |
| `export_applicable` | boolean | no |  |
| `reverse_charge_applicable` | boolean | no |  |
| `hsn_summary_required` | boolean | no |  |
| `is_sez_taxpayer` | boolean | no |  |
| `gst_username` | character varying(255) | yes |  |
| `encrypted_gst_password` | text | yes |  |
| `last_sync_at` | timestamp with time zone | yes |  |
| `status` | character varying(30) | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |
| `certificate_document_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_gst_registrations_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_gst_registrations_certificate` | `FOREIGN KEY (certificate_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `fk_gst_registrations_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `gst_registrations_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `gst_registrations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `gst_registrations_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `gst_registrations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `gst_registrations_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `gst_registrations_branch_id_not_null` | `NOT NULL branch_id` |
| n | `gst_registrations_created_at_not_null` | `NOT NULL created_at` |
| n | `gst_registrations_e_invoicing_applicable_not_null` | `NOT NULL e_invoicing_applicable` |
| n | `gst_registrations_export_applicable_not_null` | `NOT NULL export_applicable` |
| n | `gst_registrations_gst_filing_frequency_not_null` | `NOT NULL gst_filing_frequency` |
| n | `gst_registrations_gst_registration_id_not_null` | `NOT NULL gst_registration_id` |
| n | `gst_registrations_gst_registration_type_not_null` | `NOT NULL gst_registration_type` |
| n | `gst_registrations_gstin_number_not_null` | `NOT NULL gstin_number` |
| n | `gst_registrations_hsn_summary_required_not_null` | `NOT NULL hsn_summary_required` |
| n | `gst_registrations_is_active_not_null` | `NOT NULL is_active` |
| n | `gst_registrations_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `gst_registrations_is_sez_taxpayer_not_null` | `NOT NULL is_sez_taxpayer` |
| n | `gst_registrations_legal_name_not_null` | `NOT NULL legal_name` |
| n | `gst_registrations_lut_applicable_not_null` | `NOT NULL lut_applicable` |
| n | `gst_registrations_organization_id_not_null` | `NOT NULL organization_id` |
| n | `gst_registrations_reverse_charge_applicable_not_null` | `NOT NULL reverse_charge_applicable` |
| n | `gst_registrations_row_version_not_null` | `NOT NULL row_version` |
| n | `gst_registrations_status_not_null` | `NOT NULL status` |
| n | `gst_registrations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `gst_registrations_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `gst_registrations_pkey` | `PRIMARY KEY (gst_registration_id)` |
| Index | `ix_gst_registrations_org` | `btree (organization_id) WHERE (is_deleted = false)` |
| Index | `uq_gst_registrations_tenant_gstin` | `btree (tenant_id, gstin_number) WHERE (is_deleted = false)` (unique) |

#### `compliance_schema.gst_return_3b_entries`

Live rows: **7**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `entry_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `section_code` | character varying(10) | no |  |
| `line_label` | character varying(255) | no |  |
| `line_order` | smallint | no | 0 |
| `taxable_value` | numeric(18,2) | yes |  |
| `igst` | numeric(18,2) | yes |  |
| `cgst` | numeric(18,2) | yes |  |
| `sgst` | numeric(18,2) | yes |  |
| `cess` | numeric(18,2) | yes |  |
| `inter_state_value` | numeric(18,2) | yes |  |
| `intra_state_value` | numeric(18,2) | yes |  |
| `tax_payable` | numeric(18,2) | yes |  |
| `itc_paid` | numeric(18,2) | yes |  |
| `cash_paid` | numeric(18,2) | yes |  |
| `additional_cash_required` | numeric(18,2) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `gst_return_3b_entries_section_code_check` | `CHECK (((section_code)::text = ANY ((ARRAY['3.1'::character varying, '4'::character varying, '5'::character varying, '6.1'::character varying])::text[])))` |
| Foreign key | `gst_return_3b_entries_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_3b_entries_entry_id_not_null` | `NOT NULL entry_id` |
| n | `gst_return_3b_entries_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_return_3b_entries_line_label_not_null` | `NOT NULL line_label` |
| n | `gst_return_3b_entries_line_order_not_null` | `NOT NULL line_order` |
| n | `gst_return_3b_entries_section_code_not_null` | `NOT NULL section_code` |
| Primary key | `gst_return_3b_entries_pkey` | `PRIMARY KEY (entry_id)` |
| Index | `ix_gst_3b_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_return_annual_entries`

Live rows: **3**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `annual_entry_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `particulars` | character varying(255) | no |  |
| `line_order` | smallint | no | 0 |
| `books_value` | numeric(18,2) | yes |  |
| `returns_value` | numeric(18,2) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `gst_return_annual_entries_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_annual_entries_annual_entry_id_not_null` | `NOT NULL annual_entry_id` |
| n | `gst_return_annual_entries_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_return_annual_entries_line_order_not_null` | `NOT NULL line_order` |
| n | `gst_return_annual_entries_particulars_not_null` | `NOT NULL particulars` |
| Primary key | `gst_return_annual_entries_pkey` | `PRIMARY KEY (annual_entry_id)` |
| Index | `ix_gst_annual_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_return_b2b_invoices`

Live rows: **4**. Written by: —. Read by: script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `invoice_line_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `invoice_no` | character varying(50) | no |  |
| `invoice_date` | date | no |  |
| `buyer_gstin` | character varying(15) | no |  |
| `taxable_value` | numeric(18,2) | no |  |
| `igst` | numeric(18,2) | yes | 0 |
| `cgst` | numeric(18,2) | yes | 0 |
| `sgst` | numeric(18,2) | yes | 0 |
| `cess` | numeric(18,2) | yes | 0 |
| `invoice_type` | character varying(20) | yes |  |
| `receiver_name` | character varying(255) | yes |  |
| `invoice_value` | numeric(18,2) | yes |  |
| `place_of_supply` | character varying(2) | yes |  |
| `rate` | numeric(5,2) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `gst_return_b2b_invoices_invoice_type_check` | `CHECK (((invoice_type)::text = ANY ((ARRAY['regular'::character varying, 'debit_note'::character varying, 'credit_note'::character varying, 'advance'::character varying, 'revised'::character varying])::text[])))` |
| Foreign key | `gst_return_b2b_invoices_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_b2b_invoices_buyer_gstin_not_null` | `NOT NULL buyer_gstin` |
| n | `gst_return_b2b_invoices_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_return_b2b_invoices_invoice_date_not_null` | `NOT NULL invoice_date` |
| n | `gst_return_b2b_invoices_invoice_line_id_not_null` | `NOT NULL invoice_line_id` |
| n | `gst_return_b2b_invoices_invoice_no_not_null` | `NOT NULL invoice_no` |
| n | `gst_return_b2b_invoices_taxable_value_not_null` | `NOT NULL taxable_value` |
| Primary key | `gst_return_b2b_invoices_pkey` | `PRIMARY KEY (invoice_line_id)` |
| Index | `ix_gst_b2b_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_return_b2cl_invoices`

Live rows: **1**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `b2cl_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `invoice_no` | character varying(50) | no |  |
| `invoice_date` | date | no |  |
| `invoice_value` | numeric(18,2) | no |  |
| `place_of_supply` | character varying(2) | no |  |
| `rate` | numeric(5,2) | no |  |
| `taxable_value` | numeric(18,2) | no |  |
| `igst` | numeric(18,2) | yes | 0 |
| `cess` | numeric(18,2) | yes | 0 |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `gst_return_b2cl_invoices_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_b2cl_invoices_b2cl_id_not_null` | `NOT NULL b2cl_id` |
| n | `gst_return_b2cl_invoices_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_return_b2cl_invoices_invoice_date_not_null` | `NOT NULL invoice_date` |
| n | `gst_return_b2cl_invoices_invoice_no_not_null` | `NOT NULL invoice_no` |
| n | `gst_return_b2cl_invoices_invoice_value_not_null` | `NOT NULL invoice_value` |
| n | `gst_return_b2cl_invoices_place_of_supply_not_null` | `NOT NULL place_of_supply` |
| n | `gst_return_b2cl_invoices_rate_not_null` | `NOT NULL rate` |
| n | `gst_return_b2cl_invoices_taxable_value_not_null` | `NOT NULL taxable_value` |
| Primary key | `gst_return_b2cl_invoices_pkey` | `PRIMARY KEY (b2cl_id)` |
| Index | `ix_gst_b2cl_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_return_b2cs_items`

Live rows: **2**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `b2cs_item_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `state_code` | character varying(2) | no |  |
| `rate` | numeric(5,2) | no |  |
| `taxable_value` | numeric(18,2) | no |  |
| `igst` | numeric(18,2) | yes | 0 |
| `cgst` | numeric(18,2) | yes | 0 |
| `sgst` | numeric(18,2) | yes | 0 |
| `supply_type` | character varying(10) | yes |  |
| `cess` | numeric(18,2) | yes | 0 |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `gst_return_b2cs_items_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_b2cs_items_b2cs_item_id_not_null` | `NOT NULL b2cs_item_id` |
| n | `gst_return_b2cs_items_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_return_b2cs_items_rate_not_null` | `NOT NULL rate` |
| n | `gst_return_b2cs_items_state_code_not_null` | `NOT NULL state_code` |
| n | `gst_return_b2cs_items_taxable_value_not_null` | `NOT NULL taxable_value` |
| Primary key | `gst_return_b2cs_items_pkey` | `PRIMARY KEY (b2cs_item_id)` |
| Index | `ix_gst_b2cs_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_return_credit_debit_notes`

Live rows: **2**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `note_line_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `is_registered` | boolean | no |  |
| `buyer_gstin` | character varying(15) | yes |  |
| `receiver_name` | character varying(255) | yes |  |
| `ur_type` | character varying(30) | yes |  |
| `note_no` | character varying(50) | no |  |
| `note_date` | date | no |  |
| `note_type` | character varying(10) | no |  |
| `note_value` | numeric(18,2) | yes |  |
| `place_of_supply` | character varying(2) | yes |  |
| `rate` | numeric(5,2) | yes |  |
| `taxable_value` | numeric(18,2) | no |  |
| `igst` | numeric(18,2) | yes | 0 |
| `cgst` | numeric(18,2) | yes | 0 |
| `sgst` | numeric(18,2) | yes | 0 |
| `cess` | numeric(18,2) | yes | 0 |

| Rule | Name | Definition |
|---|---|---|
| Check | `gst_return_credit_debit_notes_note_type_check` | `CHECK (((note_type)::text = ANY ((ARRAY['credit'::character varying, 'debit'::character varying])::text[])))` |
| Foreign key | `gst_return_credit_debit_notes_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_credit_debit_notes_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_return_credit_debit_notes_is_registered_not_null` | `NOT NULL is_registered` |
| n | `gst_return_credit_debit_notes_note_date_not_null` | `NOT NULL note_date` |
| n | `gst_return_credit_debit_notes_note_line_id_not_null` | `NOT NULL note_line_id` |
| n | `gst_return_credit_debit_notes_note_no_not_null` | `NOT NULL note_no` |
| n | `gst_return_credit_debit_notes_note_type_not_null` | `NOT NULL note_type` |
| n | `gst_return_credit_debit_notes_taxable_value_not_null` | `NOT NULL taxable_value` |
| Primary key | `gst_return_credit_debit_notes_pkey` | `PRIMARY KEY (note_line_id)` |
| Index | `ix_gst_cdn_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_return_documents_issued`

Live rows: **2**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `doc_issued_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `nature_of_document` | character varying(255) | no |  |
| `sr_no_from` | character varying(50) | yes |  |
| `sr_no_to` | character varying(50) | yes |  |
| `total_issued` | integer | no | 0 |
| `cancelled` | integer | no | 0 |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `gst_return_documents_issued_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_documents_issued_cancelled_not_null` | `NOT NULL cancelled` |
| n | `gst_return_documents_issued_doc_issued_id_not_null` | `NOT NULL doc_issued_id` |
| n | `gst_return_documents_issued_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_return_documents_issued_nature_of_document_not_null` | `NOT NULL nature_of_document` |
| n | `gst_return_documents_issued_total_issued_not_null` | `NOT NULL total_issued` |
| Primary key | `gst_return_documents_issued_pkey` | `PRIMARY KEY (doc_issued_id)` |
| Index | `ix_gst_docs_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_return_exempt_supplies`

Live rows: **1**. Written by: compliance. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `exempt_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `description` | character varying(255) | no |  |
| `nature` | character varying(50) | yes |  |
| `inter_state_value` | numeric(18,2) | yes | 0 |
| `intra_state_value` | numeric(18,2) | yes | 0 |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `gst_return_exempt_supplies_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_exempt_supplies_description_not_null` | `NOT NULL description` |
| n | `gst_return_exempt_supplies_exempt_id_not_null` | `NOT NULL exempt_id` |
| n | `gst_return_exempt_supplies_filing_id_not_null` | `NOT NULL filing_id` |
| Primary key | `gst_return_exempt_supplies_pkey` | `PRIMARY KEY (exempt_id)` |
| Index | `ix_gst_exempt_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_return_hsn_summary`

Live rows: **3**. Written by: —. Read by: script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `hsn_summary_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `hsn_code` | character varying(8) | no |  |
| `description` | character varying(255) | yes |  |
| `uom` | character varying(10) | yes |  |
| `total_qty` | numeric(18,3) | yes |  |
| `taxable_value` | numeric(18,2) | no |  |
| `igst` | numeric(18,2) | yes | 0 |
| `cgst` | numeric(18,2) | yes | 0 |
| `sgst` | numeric(18,2) | yes | 0 |
| `cess` | numeric(18,2) | yes | 0 |
| `total_value` | numeric(18,2) | yes |  |
| `rate` | numeric(5,2) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `gst_return_hsn_summary_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_return_hsn_summary_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_return_hsn_summary_hsn_code_not_null` | `NOT NULL hsn_code` |
| n | `gst_return_hsn_summary_hsn_summary_id_not_null` | `NOT NULL hsn_summary_id` |
| n | `gst_return_hsn_summary_taxable_value_not_null` | `NOT NULL taxable_value` |
| Primary key | `gst_return_hsn_summary_pkey` | `PRIMARY KEY (hsn_summary_id)` |
| Index | `ix_gst_hsn_filing` | `btree (filing_id)` |

#### `compliance_schema.gst_tds_challans`

Live rows: **1**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `gst_tds_challan_id` | uuid | no | next counter id |
| `filing_id` | uuid | no |  |
| `deductor_gstin` | character varying(15) | no |  |
| `deductee_gstin` | character varying(15) | no |  |
| `gross_value` | numeric(18,2) | no |  |
| `tds_amount` | numeric(18,2) | no |  |
| `challan_date` | date | no |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `gst_tds_challans_filing_id_fkey` | `FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id)` |
| n | `gst_tds_challans_challan_date_not_null` | `NOT NULL challan_date` |
| n | `gst_tds_challans_deductee_gstin_not_null` | `NOT NULL deductee_gstin` |
| n | `gst_tds_challans_deductor_gstin_not_null` | `NOT NULL deductor_gstin` |
| n | `gst_tds_challans_filing_id_not_null` | `NOT NULL filing_id` |
| n | `gst_tds_challans_gross_value_not_null` | `NOT NULL gross_value` |
| n | `gst_tds_challans_gst_tds_challan_id_not_null` | `NOT NULL gst_tds_challan_id` |
| n | `gst_tds_challans_tds_amount_not_null` | `NOT NULL tds_amount` |
| Primary key | `gst_tds_challans_pkey` | `PRIMARY KEY (gst_tds_challan_id)` |
| Index | `ix_gst_tds_challans_filing` | `btree (filing_id)` |

#### `compliance_schema.hsn_sac_master`

Live rows: **6**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `hsn_sac_id` | uuid | no | next counter id |
| `code_type` | character varying(20) | no |  |
| `code` | character varying(20) | no |  |
| `description` | text | no |  |
| `short_description` | character varying(255) | yes |  |
| `chapter_code` | character varying(10) | yes |  |
| `chapter_name` | character varying(255) | yes |  |
| `section_code` | character varying(10) | yes |  |
| `section_name` | character varying(255) | yes |  |
| `gst_rate` | numeric(5,2) | yes |  |
| `cgst_rate` | numeric(5,2) | yes |  |
| `sgst_rate` | numeric(5,2) | yes |  |
| `igst_rate` | numeric(5,2) | yes |  |
| `cess_rate` | numeric(5,2) | yes |  |
| `reverse_charge_applicable` | boolean | no |  |
| `rcm_category` | character varying(100) | yes |  |
| `itc_eligible` | boolean | no |  |
| `goods_or_services` | character varying(20) | no |  |
| `effective_from` | date | yes |  |
| `effective_to` | date | yes |  |
| `notification_reference` | character varying(255) | yes |  |
| `risk_category` | character varying(50) | yes |  |
| `keywords` | jsonb | yes |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_hsn_sac_master_created_by` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_hsn_sac_master_updated_by` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `hsn_sac_master_code_not_null` | `NOT NULL code` |
| n | `hsn_sac_master_code_type_not_null` | `NOT NULL code_type` |
| n | `hsn_sac_master_created_at_not_null` | `NOT NULL created_at` |
| n | `hsn_sac_master_description_not_null` | `NOT NULL description` |
| n | `hsn_sac_master_goods_or_services_not_null` | `NOT NULL goods_or_services` |
| n | `hsn_sac_master_hsn_sac_id_not_null` | `NOT NULL hsn_sac_id` |
| n | `hsn_sac_master_is_active_not_null` | `NOT NULL is_active` |
| n | `hsn_sac_master_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `hsn_sac_master_itc_eligible_not_null` | `NOT NULL itc_eligible` |
| n | `hsn_sac_master_reverse_charge_applicable_not_null` | `NOT NULL reverse_charge_applicable` |
| n | `hsn_sac_master_row_version_not_null` | `NOT NULL row_version` |
| n | `hsn_sac_master_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `hsn_sac_master_pkey` | `PRIMARY KEY (hsn_sac_id)` |
| Unique | `uq_hsn_sac_master_code` | `UNIQUE (code)` |

#### `compliance_schema.organization_filing_configurations`

Live rows: **11**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `filing_configuration_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `compliance_type` | character varying(100) | no |  |
| `return_type` | character varying(100) | yes |  |
| `registration_type` | character varying(100) | yes |  |
| `filing_frequency` | character varying(50) | no |  |
| `default_reviewer_user_id` | uuid | yes |  |
| `default_approver_user_id` | uuid | yes |  |
| `applicable_from` | date | no |  |
| `applicable_to` | date | yes |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_organization_filing_configurations_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_organization_filing_configurations_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `organization_filing_configuration_default_approver_user_id_fkey` | `FOREIGN KEY (default_approver_user_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organization_filing_configuration_default_reviewer_user_id_fkey` | `FOREIGN KEY (default_reviewer_user_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organization_filing_configurations_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `organization_filing_configurations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organization_filing_configurations_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `organization_filing_configurations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `organization_filing_configurations_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `organization_filing_configurat_filing_configuration_id_not_null` | `NOT NULL filing_configuration_id` |
| n | `organization_filing_configurations_applicable_from_not_null` | `NOT NULL applicable_from` |
| n | `organization_filing_configurations_compliance_type_not_null` | `NOT NULL compliance_type` |
| n | `organization_filing_configurations_created_at_not_null` | `NOT NULL created_at` |
| n | `organization_filing_configurations_filing_frequency_not_null` | `NOT NULL filing_frequency` |
| n | `organization_filing_configurations_is_active_not_null` | `NOT NULL is_active` |
| n | `organization_filing_configurations_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `organization_filing_configurations_organization_id_not_null` | `NOT NULL organization_id` |
| n | `organization_filing_configurations_row_version_not_null` | `NOT NULL row_version` |
| n | `organization_filing_configurations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `organization_filing_configurations_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `organization_filing_configurations_pkey` | `PRIMARY KEY (filing_configuration_id)` |
| Index | `ix_organization_filing_configurations_organization` | `btree (organization_id)` |

#### `compliance_schema.portal_credentials`

Live rows: **3**. Written by: clients. Read by: compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `credential_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `portal_type` | character varying(100) | no |  |
| `portal_username` | character varying(255) | no |  |
| `encrypted_password` | text | no |  |
| `encryption_key_reference` | character varying(255) | yes |  |
| `registered_mobile` | character varying(20) | yes |  |
| `registered_email` | character varying(255) | yes |  |
| `otp_required` | boolean | no |  |
| `last_verified_at` | timestamp with time zone | yes |  |
| `credential_status` | character varying(30) | no |  |
| `remarks` | text | yes |  |
| `is_active` | boolean | no |  |
| `created_by` | uuid | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_portal_credentials_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_portal_credentials_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `portal_credentials_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `portal_credentials_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `portal_credentials_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `portal_credentials_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `portal_credentials_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `portal_credentials_created_at_not_null` | `NOT NULL created_at` |
| n | `portal_credentials_created_by_not_null` | `NOT NULL created_by` |
| n | `portal_credentials_credential_id_not_null` | `NOT NULL credential_id` |
| n | `portal_credentials_credential_status_not_null` | `NOT NULL credential_status` |
| n | `portal_credentials_encrypted_password_not_null` | `NOT NULL encrypted_password` |
| n | `portal_credentials_is_active_not_null` | `NOT NULL is_active` |
| n | `portal_credentials_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `portal_credentials_organization_id_not_null` | `NOT NULL organization_id` |
| n | `portal_credentials_otp_required_not_null` | `NOT NULL otp_required` |
| n | `portal_credentials_portal_type_not_null` | `NOT NULL portal_type` |
| n | `portal_credentials_portal_username_not_null` | `NOT NULL portal_username` |
| n | `portal_credentials_row_version_not_null` | `NOT NULL row_version` |
| n | `portal_credentials_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `portal_credentials_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `portal_credentials_pkey` | `PRIMARY KEY (credential_id)` |
| Index | `ix_portal_credentials_organization` | `btree (organization_id)` |

#### `compliance_schema.reconciliation_runs`

Live rows: **2**. Written by: —. Read by: compliance, script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `run_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `module` | character varying(5) | no |  |
| `recon_type` | character varying(50) | no |  |
| `financial_year` | character varying(20) | yes |  |
| `period_from` | character varying(20) | yes |  |
| `period_to` | character varying(20) | yes |  |
| `source_document_id_a` | uuid | yes |  |
| `source_document_id_b` | uuid | yes |  |
| `status` | character varying(20) | no | 'draft'::character varying |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `reconciliation_runs_module_check` | `CHECK (((module)::text = ANY ((ARRAY['gst'::character varying, 'tds'::character varying])::text[])))` |
| Foreign key | `fk_recon_runs_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_reconciliation_runs_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `reconciliation_runs_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `reconciliation_runs_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `reconciliation_runs_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `reconciliation_runs_source_document_id_a_fkey` | `FOREIGN KEY (source_document_id_a) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `reconciliation_runs_source_document_id_b_fkey` | `FOREIGN KEY (source_document_id_b) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `reconciliation_runs_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `reconciliation_runs_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `reconciliation_runs_created_at_not_null` | `NOT NULL created_at` |
| n | `reconciliation_runs_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `reconciliation_runs_module_not_null` | `NOT NULL module` |
| n | `reconciliation_runs_organization_id_not_null` | `NOT NULL organization_id` |
| n | `reconciliation_runs_recon_type_not_null` | `NOT NULL recon_type` |
| n | `reconciliation_runs_row_version_not_null` | `NOT NULL row_version` |
| n | `reconciliation_runs_run_id_not_null` | `NOT NULL run_id` |
| n | `reconciliation_runs_status_not_null` | `NOT NULL status` |
| n | `reconciliation_runs_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `reconciliation_runs_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `reconciliation_runs_pkey` | `PRIMARY KEY (run_id)` |
| Index | `ix_reconciliation_runs_organization` | `btree (organization_id)` |
| Index | `ix_reconciliation_runs_source_document_a` | `btree (source_document_id_a)` |
| Index | `ix_reconciliation_runs_source_document_b` | `btree (source_document_id_b)` |

#### `compliance_schema.tds_challans`

Live rows: **8**. Written by: compliance. Read by: compliance, script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `tds_challan_id` | uuid | no | next counter id |
| `tds_return_id` | uuid | no |  |
| `bsr_code` | character varying(7) | no |  |
| `challan_date` | date | no |  |
| `challan_no` | character varying(5) | yes |  |
| `deposit_amount` | numeric(18,2) | no |  |
| `tds_amount` | numeric(18,2) | no |  |
| `interest` | numeric(18,2) | yes | 0 |
| `late_fee` | numeric(18,2) | yes | 0 |
| `payment_mode` | character varying(10) | yes |  |
| `minor_head` | character varying(3) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `tds_challans_payment_mode_check` | `CHECK (((payment_mode)::text = ANY ((ARRAY['online'::character varying, 'offline'::character varying])::text[])))` |
| Foreign key | `tds_challans_tds_return_id_fkey` | `FOREIGN KEY (tds_return_id) REFERENCES compliance_schema.tds_returns(tds_return_id)` |
| n | `tds_challans_bsr_code_not_null` | `NOT NULL bsr_code` |
| n | `tds_challans_challan_date_not_null` | `NOT NULL challan_date` |
| n | `tds_challans_deposit_amount_not_null` | `NOT NULL deposit_amount` |
| n | `tds_challans_tds_amount_not_null` | `NOT NULL tds_amount` |
| n | `tds_challans_tds_challan_id_not_null` | `NOT NULL tds_challan_id` |
| n | `tds_challans_tds_return_id_not_null` | `NOT NULL tds_return_id` |
| Primary key | `tds_challans_pkey` | `PRIMARY KEY (tds_challan_id)` |
| Unique | `uq_tds_challans_owner` | `UNIQUE (tds_challan_id, tds_return_id)` |
| Index | `ix_tds_challans_return` | `btree (tds_return_id)` |

#### `compliance_schema.tds_configurations`

Live rows: **4**. Written by: clients. Read by: compliance, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `tds_configuration_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | no |  |
| `tan_number` | character varying(20) | no |  |
| `tan_registration_date` | date | yes |  |
| `salary_tds_applicable` | boolean | no |  |
| `vendor_tds_applicable` | boolean | no |  |
| `contractor_tds_applicable` | boolean | no |  |
| `tds_filing_frequency` | character varying(30) | no |  |
| `payroll_integration` | boolean | no |  |
| `rule_configuration` | jsonb | yes |  |
| `last_filing_date` | date | yes |  |
| `next_due_date` | date | yes |  |
| `status` | character varying(30) | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |
| `certificate_document_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_tds_configurations_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_tds_configurations_certificate` | `FOREIGN KEY (certificate_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `fk_tds_configurations_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `tds_configurations_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `tds_configurations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `tds_configurations_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `tds_configurations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `tds_configurations_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `tds_configurations_branch_id_not_null` | `NOT NULL branch_id` |
| n | `tds_configurations_contractor_tds_applicable_not_null` | `NOT NULL contractor_tds_applicable` |
| n | `tds_configurations_created_at_not_null` | `NOT NULL created_at` |
| n | `tds_configurations_is_active_not_null` | `NOT NULL is_active` |
| n | `tds_configurations_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `tds_configurations_organization_id_not_null` | `NOT NULL organization_id` |
| n | `tds_configurations_payroll_integration_not_null` | `NOT NULL payroll_integration` |
| n | `tds_configurations_row_version_not_null` | `NOT NULL row_version` |
| n | `tds_configurations_salary_tds_applicable_not_null` | `NOT NULL salary_tds_applicable` |
| n | `tds_configurations_status_not_null` | `NOT NULL status` |
| n | `tds_configurations_tan_number_not_null` | `NOT NULL tan_number` |
| n | `tds_configurations_tds_configuration_id_not_null` | `NOT NULL tds_configuration_id` |
| n | `tds_configurations_tds_filing_frequency_not_null` | `NOT NULL tds_filing_frequency` |
| n | `tds_configurations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `tds_configurations_updated_at_not_null` | `NOT NULL updated_at` |
| n | `tds_configurations_vendor_tds_applicable_not_null` | `NOT NULL vendor_tds_applicable` |
| Primary key | `tds_configurations_pkey` | `PRIMARY KEY (tds_configuration_id)` |
| Unique | `uq_tds_configurations_owner` | `UNIQUE (tds_configuration_id, organization_id)` |
| Index | `ix_tds_configurations_organization` | `btree (organization_id)` |
| Index | `uq_tds_configurations_tenant_tan` | `btree (tenant_id, tan_number) WHERE (is_deleted = false)` (unique) |

#### `compliance_schema.tds_deductee_details`

Live rows: **9**. Written by: compliance. Read by: compliance, script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `deductee_id` | uuid | no | next counter id |
| `tds_return_id` | uuid | no |  |
| `tds_challan_id` | uuid | yes |  |
| `deductee_name` | character varying(255) | no |  |
| `pan` | character varying(10) | yes |  |
| `amount_paid` | numeric(18,2) | no |  |
| `tds_deducted` | numeric(18,2) | no |  |
| `tds_rate` | numeric(5,2) | yes |  |
| `section_code` | character varying(10) | yes |  |
| `remarks` | character varying(300) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_tds_deductee_details_same_challan` | `FOREIGN KEY (tds_challan_id, tds_return_id) REFERENCES compliance_schema.tds_challans(tds_challan_id, tds_return_id)` |
| Foreign key | `tds_deductee_details_tds_challan_id_fkey` | `FOREIGN KEY (tds_challan_id) REFERENCES compliance_schema.tds_challans(tds_challan_id)` |
| Foreign key | `tds_deductee_details_tds_return_id_fkey` | `FOREIGN KEY (tds_return_id) REFERENCES compliance_schema.tds_returns(tds_return_id)` |
| n | `tds_deductee_details_amount_paid_not_null` | `NOT NULL amount_paid` |
| n | `tds_deductee_details_deductee_id_not_null` | `NOT NULL deductee_id` |
| n | `tds_deductee_details_deductee_name_not_null` | `NOT NULL deductee_name` |
| n | `tds_deductee_details_tds_deducted_not_null` | `NOT NULL tds_deducted` |
| n | `tds_deductee_details_tds_return_id_not_null` | `NOT NULL tds_return_id` |
| Primary key | `tds_deductee_details_pkey` | `PRIMARY KEY (deductee_id)` |
| Index | `ix_tds_deductee_details_tds_challan` | `btree (tds_challan_id)` |
| Index | `ix_tds_deductees_return` | `btree (tds_return_id)` |

#### `compliance_schema.tds_reconciliation_items`

Live rows: **3**. Written by: —. Read by: script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `item_id` | uuid | no | next counter id |
| `run_id` | uuid | no |  |
| `voucher_no` | character varying(100) | yes |  |
| `voucher_date` | date | yes |  |
| `pan` | character varying(10) | yes |  |
| `party_name` | character varying(255) | yes |  |
| `amount_paid` | numeric(18,2) | yes |  |
| `tds_books` | numeric(18,2) | yes |  |
| `tds_challan` | numeric(18,2) | yes |  |
| `tds_ais` | numeric(18,2) | yes |  |
| `match_status` | character varying(20) | no |  |
| `remarks` | text | yes |  |
| `row_version` | integer | no | 1 |

| Rule | Name | Definition |
|---|---|---|
| Check | `tds_reconciliation_items_match_status_check` | `CHECK (((match_status)::text = ANY ((ARRAY['matched'::character varying, 'partial'::character varying, 'mismatched'::character varying, 'missing'::character varying, 'duplicate'::character varying])::text[])))` |
| Foreign key | `tds_reconciliation_items_run_id_fkey` | `FOREIGN KEY (run_id) REFERENCES compliance_schema.reconciliation_runs(run_id)` |
| n | `tds_reconciliation_items_item_id_not_null` | `NOT NULL item_id` |
| n | `tds_reconciliation_items_match_status_not_null` | `NOT NULL match_status` |
| n | `tds_reconciliation_items_row_version_not_null` | `NOT NULL row_version` |
| n | `tds_reconciliation_items_run_id_not_null` | `NOT NULL run_id` |
| Primary key | `tds_reconciliation_items_pkey` | `PRIMARY KEY (item_id)` |
| Index | `ix_tds_recon_items_run` | `btree (run_id)` |

#### `compliance_schema.tds_returns`

Live rows: **5**. Written by: compliance. Read by: compliance, dashboard, script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `tds_return_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | no |  |
| `tan` | character varying(10) | no |  |
| `form_type` | character varying(5) | no |  |
| `quarter` | character varying(6) | no |  |
| `financial_year` | character varying(7) | no |  |
| `status` | character varying(20) | no | 'draft'::character varying |
| `filing_date` | date | yes |  |
| `ack_no` | character varying(50) | yes |  |
| `assigned_to` | uuid | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `tds_configuration_id` | uuid | yes |  |
| `fvu_document_id` | uuid | yes |  |
| `acknowledgement_document_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `tds_returns_form_type_check` | `CHECK (((form_type)::text = ANY ((ARRAY['24Q'::character varying, '26Q'::character varying, '27Q'::character varying, '27EQ'::character varying])::text[])))` |
| Check | `tds_returns_status_check` | `CHECK (((status)::text = ANY ((ARRAY['draft'::character varying, 'in_review'::character varying, 'submitted'::character varying, 'filed'::character varying])::text[])))` |
| Foreign key | `fk_tds_returns_ack_doc` | `FOREIGN KEY (acknowledgement_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `fk_tds_returns_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_tds_returns_fvu_doc` | `FOREIGN KEY (fvu_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `fk_tds_returns_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_tds_returns_same_config` | `FOREIGN KEY (tds_configuration_id, organization_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id, organization_id)` |
| Foreign key | `tds_returns_assigned_to_fkey` | `FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id)` |
| Foreign key | `tds_returns_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `tds_returns_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `tds_returns_tds_configuration_id_fkey` | `FOREIGN KEY (tds_configuration_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id)` |
| Foreign key | `tds_returns_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `tds_returns_branch_id_not_null` | `NOT NULL branch_id` |
| n | `tds_returns_created_at_not_null` | `NOT NULL created_at` |
| n | `tds_returns_financial_year_not_null` | `NOT NULL financial_year` |
| n | `tds_returns_form_type_not_null` | `NOT NULL form_type` |
| n | `tds_returns_organization_id_not_null` | `NOT NULL organization_id` |
| n | `tds_returns_quarter_not_null` | `NOT NULL quarter` |
| n | `tds_returns_row_version_not_null` | `NOT NULL row_version` |
| n | `tds_returns_status_not_null` | `NOT NULL status` |
| n | `tds_returns_tan_not_null` | `NOT NULL tan` |
| n | `tds_returns_tds_return_id_not_null` | `NOT NULL tds_return_id` |
| n | `tds_returns_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `tds_returns_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `tds_returns_pkey` | `PRIMARY KEY (tds_return_id)` |
| Index | `ix_tds_returns_lookup` | `btree (organization_id, financial_year, quarter, form_type)` |
| Index | `ix_tds_returns_tds_configuration` | `btree (tds_configuration_id)` |

#### `compliance_schema.tds_section_master`

Live rows: **7**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `section_id` | uuid | no | next counter id |
| `form_type` | character varying(5) | no |  |
| `section_code` | character varying(20) | no |  |
| `description` | character varying(255) | yes |  |
| `default_rate` | numeric(5,2) | no |  |
| `threshold_amount` | numeric(18,2) | yes |  |
| `effective_from` | date | no | '1900-01-01'::date |
| `effective_to` | date | yes |  |
| `is_active` | boolean | no | true |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `tds_section_master_form_type_check` | `CHECK (((form_type)::text = ANY ((ARRAY['24Q'::character varying, '26Q'::character varying, '27Q'::character varying, '27EQ'::character varying])::text[])))` |
| n | `tds_section_master_created_at_not_null` | `NOT NULL created_at` |
| n | `tds_section_master_default_rate_not_null` | `NOT NULL default_rate` |
| n | `tds_section_master_effective_from_not_null` | `NOT NULL effective_from` |
| n | `tds_section_master_form_type_not_null` | `NOT NULL form_type` |
| n | `tds_section_master_is_active_not_null` | `NOT NULL is_active` |
| n | `tds_section_master_row_version_not_null` | `NOT NULL row_version` |
| n | `tds_section_master_section_code_not_null` | `NOT NULL section_code` |
| n | `tds_section_master_section_id_not_null` | `NOT NULL section_id` |
| n | `tds_section_master_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `tds_section_master_pkey` | `PRIMARY KEY (section_id)` |
| Unique | `uq_tds_section_master` | `UNIQUE (form_type, section_code, effective_from)` |

#### `compliance_schema.tds_transactions`

Live rows: **7**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `tds_transaction_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | no |  |
| `vendor_id` | uuid | no |  |
| `tds_configuration_id` | uuid | no |  |
| `transaction_date` | date | no |  |
| `voucher_number` | character varying(100) | yes |  |
| `invoice_number` | character varying(100) | yes |  |
| `section_code` | character varying(20) | no |  |
| `transaction_amount` | numeric(18,2) | no |  |
| `threshold_amount` | numeric(18,2) | yes |  |
| `taxable_amount` | numeric(18,2) | no |  |
| `tds_rate` | numeric(5,2) | no |  |
| `tds_amount` | numeric(18,2) | no |  |
| `payment_date` | date | yes |  |
| `challan_number` | character varying(100) | yes |  |
| `filing_status` | character varying(30) | no |  |
| `remarks` | text | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_tds_transactions_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_tds_transactions_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_tds_transactions_same_config` | `FOREIGN KEY (tds_configuration_id, organization_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id, organization_id)` |
| Foreign key | `fk_tds_transactions_same_vendor` | `FOREIGN KEY (vendor_id, organization_id) REFERENCES compliance_schema.vendors(vendor_id, organization_id)` |
| Foreign key | `tds_transactions_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `tds_transactions_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `tds_transactions_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `tds_transactions_tds_configuration_id_fkey` | `FOREIGN KEY (tds_configuration_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id)` |
| Foreign key | `tds_transactions_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `tds_transactions_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `tds_transactions_vendor_id_fkey` | `FOREIGN KEY (vendor_id) REFERENCES compliance_schema.vendors(vendor_id)` |
| n | `tds_transactions_branch_id_not_null` | `NOT NULL branch_id` |
| n | `tds_transactions_created_at_not_null` | `NOT NULL created_at` |
| n | `tds_transactions_filing_status_not_null` | `NOT NULL filing_status` |
| n | `tds_transactions_is_active_not_null` | `NOT NULL is_active` |
| n | `tds_transactions_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `tds_transactions_organization_id_not_null` | `NOT NULL organization_id` |
| n | `tds_transactions_row_version_not_null` | `NOT NULL row_version` |
| n | `tds_transactions_section_code_not_null` | `NOT NULL section_code` |
| n | `tds_transactions_taxable_amount_not_null` | `NOT NULL taxable_amount` |
| n | `tds_transactions_tds_amount_not_null` | `NOT NULL tds_amount` |
| n | `tds_transactions_tds_configuration_id_not_null` | `NOT NULL tds_configuration_id` |
| n | `tds_transactions_tds_rate_not_null` | `NOT NULL tds_rate` |
| n | `tds_transactions_tds_transaction_id_not_null` | `NOT NULL tds_transaction_id` |
| n | `tds_transactions_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `tds_transactions_transaction_amount_not_null` | `NOT NULL transaction_amount` |
| n | `tds_transactions_transaction_date_not_null` | `NOT NULL transaction_date` |
| n | `tds_transactions_updated_at_not_null` | `NOT NULL updated_at` |
| n | `tds_transactions_vendor_id_not_null` | `NOT NULL vendor_id` |
| Primary key | `tds_transactions_pkey` | `PRIMARY KEY (tds_transaction_id)` |
| Index | `ix_tds_transactions_organization` | `btree (organization_id)` |
| Index | `ix_tds_transactions_tds_configuration` | `btree (tds_configuration_id)` |
| Index | `ix_tds_transactions_vendor` | `btree (vendor_id)` |

#### `compliance_schema.vendors`

Live rows: **8**. Written by: —. Read by: script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `vendor_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | no |  |
| `vendor_code` | character varying(50) | no |  |
| `vendor_name` | character varying(255) | no |  |
| `vendor_type` | character varying(50) | yes |  |
| `pan_number` | character varying(10) | yes |  |
| `gstin_number` | character varying(15) | yes |  |
| `contact_person` | character varying(255) | yes |  |
| `mobile_number` | character varying(20) | yes |  |
| `email` | character varying(255) | yes |  |
| `address` | text | yes |  |
| `city` | character varying(100) | yes |  |
| `state` | character varying(100) | yes |  |
| `pincode` | character varying(10) | yes |  |
| `payment_terms` | character varying(100) | yes |  |
| `risk_category` | character varying(30) | yes |  |
| `status` | character varying(30) | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_vendors_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_vendors_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `vendors_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `vendors_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `vendors_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `vendors_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `vendors_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `vendors_branch_id_not_null` | `NOT NULL branch_id` |
| n | `vendors_created_at_not_null` | `NOT NULL created_at` |
| n | `vendors_is_active_not_null` | `NOT NULL is_active` |
| n | `vendors_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `vendors_organization_id_not_null` | `NOT NULL organization_id` |
| n | `vendors_row_version_not_null` | `NOT NULL row_version` |
| n | `vendors_status_not_null` | `NOT NULL status` |
| n | `vendors_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `vendors_updated_at_not_null` | `NOT NULL updated_at` |
| n | `vendors_vendor_code_not_null` | `NOT NULL vendor_code` |
| n | `vendors_vendor_id_not_null` | `NOT NULL vendor_id` |
| n | `vendors_vendor_name_not_null` | `NOT NULL vendor_name` |
| Primary key | `vendors_pkey` | `PRIMARY KEY (vendor_id)` |
| Unique | `uq_vendors_owner` | `UNIQUE (vendor_id, organization_id)` |
| Index | `ix_vendors_organization` | `btree (organization_id)` |
| Index | `uq_vendors_tenant_code` | `btree (tenant_id, vendor_code) WHERE (is_deleted = false)` (unique) |

### Schema `core_schema`

#### `core_schema.branches`

Live rows: **9**. Written by: clients. Read by: clients, compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `branch_id` | uuid | no | next counter id |
| `organization_id` | uuid | no |  |
| `branch_name` | character varying(255) | no |  |
| `branch_code` | character varying(50) | no |  |
| `gstin` | character varying(15) | yes |  |
| `branch_manager` | character varying(255) | yes |  |
| `state_code` | character varying(10) | no |  |
| `branch_email` | character varying(255) | yes |  |
| `branch_mobile` | character varying(20) | yes |  |
| `branch_address` | text | yes |  |
| `is_gst_applicable` | boolean | no |  |
| `is_tds_applicable` | boolean | no |  |
| `is_audit_applicable` | boolean | no |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `pan_number` | character varying(10) | yes |  |
| `tenant_id` | uuid | no |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `branches_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `branches_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `branches_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `branches_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_branches_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| n | `branches_branch_code_not_null` | `NOT NULL branch_code` |
| n | `branches_branch_id_not_null` | `NOT NULL branch_id` |
| n | `branches_branch_name_not_null` | `NOT NULL branch_name` |
| n | `branches_created_at_not_null` | `NOT NULL created_at` |
| n | `branches_is_active_not_null` | `NOT NULL is_active` |
| n | `branches_is_audit_applicable_not_null` | `NOT NULL is_audit_applicable` |
| n | `branches_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `branches_is_gst_applicable_not_null` | `NOT NULL is_gst_applicable` |
| n | `branches_is_tds_applicable_not_null` | `NOT NULL is_tds_applicable` |
| n | `branches_organization_id_not_null` | `NOT NULL organization_id` |
| n | `branches_row_version_not_null` | `NOT NULL row_version` |
| n | `branches_state_code_not_null` | `NOT NULL state_code` |
| n | `branches_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `branches_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `branches_pkey` | `PRIMARY KEY (branch_id)` |
| Unique | `uq_branches_owner` | `UNIQUE (branch_id, organization_id)` |
| Index | `ix_branches_organization` | `btree (organization_id)` |
| Index | `uq_branches_tenant_code` | `btree (tenant_id, branch_code) WHERE (is_deleted = false)` (unique) |
| Index | `uq_branches_tenant_gstin` | `btree (tenant_id, gstin) WHERE ((gstin IS NOT NULL) AND (is_deleted = false))` (unique) |

#### `core_schema.client_notes`

Live rows: **2**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `note_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `engagement_id` | uuid | yes |  |
| `created_by` | uuid | no |  |
| `communication_type` | character varying(50) | no |  |
| `communication_channel` | character varying(50) | no |  |
| `subject` | character varying(255) | yes |  |
| `summary` | text | yes |  |
| `ai_summary` | text | yes |  |
| `storage_provider` | character varying(50) | no |  |
| `storage_container` | character varying(255) | yes |  |
| `storage_file_path` | text | no |  |
| `file_name` | character varying(255) | yes |  |
| `file_size_bytes` | bigint | yes |  |
| `message_count` | integer | yes |  |
| `attachment_count` | integer | yes |  |
| `conversation_start_at` | timestamp with time zone | yes |  |
| `conversation_end_at` | timestamp with time zone | yes |  |
| `last_message_at` | timestamp with time zone | yes |  |
| `follow_up_required` | boolean | no |  |
| `follow_up_date` | date | yes |  |
| `follow_up_status` | character varying(30) | yes |  |
| `tags` | jsonb | yes |  |
| `communication_metadata` | jsonb | yes |  |
| `is_internal` | boolean | no |  |
| `is_important` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no |  |
| `row_version` | integer | no | 1 |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `client_notes_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `client_notes_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `client_notes_engagement_id_fkey` | `FOREIGN KEY (engagement_id) REFERENCES core_schema.engagements(engagement_id)` |
| Foreign key | `client_notes_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `client_notes_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `client_notes_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_client_notes_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_client_notes_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_client_notes_same_engagement` | `FOREIGN KEY (engagement_id, organization_id) REFERENCES core_schema.engagements(engagement_id, organization_id)` |
| n | `client_notes_communication_channel_not_null` | `NOT NULL communication_channel` |
| n | `client_notes_communication_type_not_null` | `NOT NULL communication_type` |
| n | `client_notes_created_at_not_null` | `NOT NULL created_at` |
| n | `client_notes_created_by_not_null` | `NOT NULL created_by` |
| n | `client_notes_follow_up_required_not_null` | `NOT NULL follow_up_required` |
| n | `client_notes_is_active_not_null` | `NOT NULL is_active` |
| n | `client_notes_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `client_notes_is_important_not_null` | `NOT NULL is_important` |
| n | `client_notes_is_internal_not_null` | `NOT NULL is_internal` |
| n | `client_notes_note_id_not_null` | `NOT NULL note_id` |
| n | `client_notes_organization_id_not_null` | `NOT NULL organization_id` |
| n | `client_notes_row_version_not_null` | `NOT NULL row_version` |
| n | `client_notes_storage_file_path_not_null` | `NOT NULL storage_file_path` |
| n | `client_notes_storage_provider_not_null` | `NOT NULL storage_provider` |
| n | `client_notes_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `client_notes_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `client_notes_pkey` | `PRIMARY KEY (note_id)` |
| Index | `ix_client_notes_engagement` | `btree (engagement_id)` |
| Index | `ix_client_notes_organization` | `btree (organization_id)` |

#### `core_schema.engagements`

Live rows: **5**. Written by: compliance. Read by: —.

| Column | Type | Null | Default |
|---|---|---|---|
| `engagement_id` | uuid | no | next counter id |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | no |  |
| `engagement_code` | character varying(50) | no |  |
| `engagement_name` | character varying(255) | no |  |
| `engagement_type` | character varying(100) | no |  |
| `engagement_category` | character varying(100) | yes |  |
| `service_line` | character varying(100) | yes |  |
| `financial_year` | character varying(20) | no |  |
| `start_date` | date | no |  |
| `end_date` | date | yes |  |
| `billing_frequency` | character varying(50) | yes |  |
| `engagement_value` | numeric(18,2) | yes |  |
| `assigned_partner_id` | uuid | yes |  |
| `engagement_status` | character varying(30) | no |  |
| `priority_level` | character varying(20) | yes |  |
| `remarks` | text | yes |  |
| `is_renewable` | boolean | no |  |
| `renewal_date` | date | yes |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `tenant_id` | uuid | no |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `engagements_assigned_partner_id_fkey` | `FOREIGN KEY (assigned_partner_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `engagements_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `engagements_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `engagements_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `engagements_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `engagements_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_engagements_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_engagements_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| n | `engagements_branch_id_not_null` | `NOT NULL branch_id` |
| n | `engagements_created_at_not_null` | `NOT NULL created_at` |
| n | `engagements_engagement_code_not_null` | `NOT NULL engagement_code` |
| n | `engagements_engagement_id_not_null` | `NOT NULL engagement_id` |
| n | `engagements_engagement_name_not_null` | `NOT NULL engagement_name` |
| n | `engagements_engagement_status_not_null` | `NOT NULL engagement_status` |
| n | `engagements_engagement_type_not_null` | `NOT NULL engagement_type` |
| n | `engagements_financial_year_not_null` | `NOT NULL financial_year` |
| n | `engagements_is_active_not_null` | `NOT NULL is_active` |
| n | `engagements_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `engagements_is_renewable_not_null` | `NOT NULL is_renewable` |
| n | `engagements_organization_id_not_null` | `NOT NULL organization_id` |
| n | `engagements_row_version_not_null` | `NOT NULL row_version` |
| n | `engagements_start_date_not_null` | `NOT NULL start_date` |
| n | `engagements_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `engagements_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `engagements_pkey` | `PRIMARY KEY (engagement_id)` |
| Unique | `uq_engagements_engagement_code` | `UNIQUE (engagement_code)` |
| Unique | `uq_engagements_owner` | `UNIQUE (engagement_id, organization_id)` |
| Index | `ix_engagements_organization` | `btree (organization_id)` |
| Index | `uq_engagements_tenant_code` | `btree (tenant_id, engagement_code) WHERE (is_deleted = false)` (unique) |

#### `core_schema.financial_years`
The financial years of a firm. Nothing can be added, replaced or deleted in a closed year; reading always works. Managed with backend/scripts/financial_year.py

Live rows: **12**. Written by: auth, platform, script add_sample_firms.py, script financial_year.py. Read by: auth, communication, core/financial_years, platform, script check_storage.py, script create_folders.py, script rename_stored_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `financial_year_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `year_code` | character varying(7) | no |  |
| `starts_on` | date | no |  |
| `ends_on` | date | no |  |
| `status` | character varying(6) | no | 'open'::character varying |
| `is_current` | boolean | no | false |
| `closed_at` | timestamp with time zone | yes |  |
| `closed_by` | uuid | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_financial_years_closed` | `CHECK ((((status)::text = 'closed'::text) = (closed_at IS NOT NULL)))` |
| Check | `ck_financial_years_code` | `CHECK (((year_code)::text ~ '^[0-9]{4}-[0-9]{2}$'::text))` |
| Check | `ck_financial_years_current` | `CHECK (((NOT is_current) OR ((status)::text = 'open'::text)))` |
| Check | `ck_financial_years_dates` | `CHECK (((starts_on = make_date(("left"((year_code)::text, 4))::integer, 4, 1)) AND (ends_on = make_date((("left"((year_code)::text, 4))::integer + 1), 3, 31)) AND (("right"((year_code)::text, 2))::integer = ((("left"((year_code)::text, 4))::integer + 1) % 100))))` |
| Check | `ck_financial_years_status` | `CHECK (((status)::text = ANY ((ARRAY['open'::character varying, 'closed'::character varying])::text[])))` |
| Foreign key | `financial_years_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `fk_financial_years_closed_by` | `FOREIGN KEY (closed_by, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| n | `financial_years_created_at_not_null` | `NOT NULL created_at` |
| n | `financial_years_ends_on_not_null` | `NOT NULL ends_on` |
| n | `financial_years_financial_year_id_not_null` | `NOT NULL financial_year_id` |
| n | `financial_years_is_current_not_null` | `NOT NULL is_current` |
| n | `financial_years_row_version_not_null` | `NOT NULL row_version` |
| n | `financial_years_starts_on_not_null` | `NOT NULL starts_on` |
| n | `financial_years_status_not_null` | `NOT NULL status` |
| n | `financial_years_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `financial_years_updated_at_not_null` | `NOT NULL updated_at` |
| n | `financial_years_year_code_not_null` | `NOT NULL year_code` |
| Primary key | `financial_years_pkey` | `PRIMARY KEY (financial_year_id)` |
| Unique | `uq_financial_years` | `UNIQUE (tenant_id, year_code)` |
| Index | `uq_financial_years_current` | `btree (tenant_id) WHERE is_current` (unique) |

#### `core_schema.key_management_persons`

Live rows: **5**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `kmp_id` | uuid | no | next counter id |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `full_name` | character varying(255) | no |  |
| `designation` | character varying(100) | no |  |
| `din_number` | character varying(30) | yes |  |
| `pan_number` | character varying(10) | yes |  |
| `mobile` | character varying(20) | yes |  |
| `email` | character varying(255) | yes |  |
| `date_of_birth` | date | yes |  |
| `joining_date` | date | yes |  |
| `status` | character varying(30) | no |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_key_management_persons_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `key_management_persons_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `key_management_persons_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `key_management_persons_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `key_management_persons_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `key_management_persons_created_at_not_null` | `NOT NULL created_at` |
| n | `key_management_persons_designation_not_null` | `NOT NULL designation` |
| n | `key_management_persons_full_name_not_null` | `NOT NULL full_name` |
| n | `key_management_persons_is_active_not_null` | `NOT NULL is_active` |
| n | `key_management_persons_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `key_management_persons_kmp_id_not_null` | `NOT NULL kmp_id` |
| n | `key_management_persons_organization_id_not_null` | `NOT NULL organization_id` |
| n | `key_management_persons_row_version_not_null` | `NOT NULL row_version` |
| n | `key_management_persons_status_not_null` | `NOT NULL status` |
| n | `key_management_persons_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `key_management_persons_pkey` | `PRIMARY KEY (kmp_id)` |
| Index | `uq_kmp_org_din` | `btree (organization_id, din_number) WHERE ((din_number IS NOT NULL) AND (is_deleted = false))` (unique) |

#### `core_schema.onboarding_status`

Live rows: **7**. Written by: clients. Read by: —.

| Column | Type | Null | Default |
|---|---|---|---|
| `onboarding_status_id` | uuid | no | next counter id |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `profile_completion_percentage` | numeric(5,2) | no |  |
| `gst_setup_completed` | boolean | no |  |
| `tds_setup_completed` | boolean | no |  |
| `audit_setup_completed` | boolean | no |  |
| `document_setup_completed` | boolean | no |  |
| `user_setup_completed` | boolean | no |  |
| `branch_setup_completed` | boolean | no |  |
| `engagement_setup_completed` | boolean | no |  |
| `activation_ready` | boolean | no |  |
| `onboarding_stage` | character varying(50) | no |  |
| `onboarding_owner` | uuid | yes |  |
| `last_reviewed_at` | timestamp with time zone | yes |  |
| `reviewed_by` | uuid | yes |  |
| `onboarding_notes` | text | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_onboarding_status_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_onboarding_status_owner` | `FOREIGN KEY (onboarding_owner) REFERENCES core_schema.users(user_id)` |
| Foreign key | `onboarding_status_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `onboarding_status_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `onboarding_status_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `onboarding_status_reviewed_by_fkey` | `FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `onboarding_status_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `onboarding_status_activation_ready_not_null` | `NOT NULL activation_ready` |
| n | `onboarding_status_audit_setup_completed_not_null` | `NOT NULL audit_setup_completed` |
| n | `onboarding_status_branch_setup_completed_not_null` | `NOT NULL branch_setup_completed` |
| n | `onboarding_status_created_at_not_null` | `NOT NULL created_at` |
| n | `onboarding_status_document_setup_completed_not_null` | `NOT NULL document_setup_completed` |
| n | `onboarding_status_engagement_setup_completed_not_null` | `NOT NULL engagement_setup_completed` |
| n | `onboarding_status_gst_setup_completed_not_null` | `NOT NULL gst_setup_completed` |
| n | `onboarding_status_is_active_not_null` | `NOT NULL is_active` |
| n | `onboarding_status_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `onboarding_status_onboarding_stage_not_null` | `NOT NULL onboarding_stage` |
| n | `onboarding_status_onboarding_status_id_not_null` | `NOT NULL onboarding_status_id` |
| n | `onboarding_status_organization_id_not_null` | `NOT NULL organization_id` |
| n | `onboarding_status_profile_completion_percentage_not_null` | `NOT NULL profile_completion_percentage` |
| n | `onboarding_status_row_version_not_null` | `NOT NULL row_version` |
| n | `onboarding_status_tds_setup_completed_not_null` | `NOT NULL tds_setup_completed` |
| n | `onboarding_status_updated_at_not_null` | `NOT NULL updated_at` |
| n | `onboarding_status_user_setup_completed_not_null` | `NOT NULL user_setup_completed` |
| Primary key | `onboarding_status_pkey` | `PRIMARY KEY (onboarding_status_id)` |
| Index | `ix_onboarding_status_organization` | `btree (organization_id)` |

#### `core_schema.organization_addresses`

Live rows: **7**. Written by: clients. Read by: clients, compliance.

| Column | Type | Null | Default |
|---|---|---|---|
| `address_id` | uuid | no | next counter id |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `address_type` | character varying(50) | no |  |
| `address_line_1` | text | no |  |
| `address_line_2` | text | yes |  |
| `city` | character varying(100) | no |  |
| `district` | character varying(100) | yes |  |
| `state` | character varying(100) | no |  |
| `state_code` | character varying(10) | no |  |
| `country` | character varying(100) | no |  |
| `pincode` | character varying(10) | no |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_organization_addresses_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `organization_addresses_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `organization_addresses_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organization_addresses_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `organization_addresses_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `organization_addresses_address_id_not_null` | `NOT NULL address_id` |
| n | `organization_addresses_address_line_1_not_null` | `NOT NULL address_line_1` |
| n | `organization_addresses_address_type_not_null` | `NOT NULL address_type` |
| n | `organization_addresses_city_not_null` | `NOT NULL city` |
| n | `organization_addresses_country_not_null` | `NOT NULL country` |
| n | `organization_addresses_created_at_not_null` | `NOT NULL created_at` |
| n | `organization_addresses_is_active_not_null` | `NOT NULL is_active` |
| n | `organization_addresses_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `organization_addresses_organization_id_not_null` | `NOT NULL organization_id` |
| n | `organization_addresses_pincode_not_null` | `NOT NULL pincode` |
| n | `organization_addresses_row_version_not_null` | `NOT NULL row_version` |
| n | `organization_addresses_state_code_not_null` | `NOT NULL state_code` |
| n | `organization_addresses_state_not_null` | `NOT NULL state` |
| n | `organization_addresses_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `organization_addresses_pkey` | `PRIMARY KEY (address_id)` |
| Index | `ix_organization_addresses_organization` | `btree (organization_id)` |

#### `core_schema.organization_bank_accounts`

Live rows: **5**. Written by: —. Read by: script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `bank_account_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `bank_name` | character varying(100) | no |  |
| `account_no` | character varying(30) | no |  |
| `ifsc` | character varying(11) | no |  |
| `branch` | character varying(100) | yes |  |
| `account_type` | character varying(20) | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no | true |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `organization_bank_accounts_account_type_check` | `CHECK (((account_type)::text = ANY ((ARRAY['current'::character varying, 'savings'::character varying, 'cc'::character varying, 'od'::character varying])::text[])))` |
| Foreign key | `fk_organization_bank_accounts_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_organization_bank_accounts_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `organization_bank_accounts_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `organization_bank_accounts_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `organization_bank_accounts_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `organization_bank_accounts_account_no_not_null` | `NOT NULL account_no` |
| n | `organization_bank_accounts_bank_account_id_not_null` | `NOT NULL bank_account_id` |
| n | `organization_bank_accounts_bank_name_not_null` | `NOT NULL bank_name` |
| n | `organization_bank_accounts_created_at_not_null` | `NOT NULL created_at` |
| n | `organization_bank_accounts_ifsc_not_null` | `NOT NULL ifsc` |
| n | `organization_bank_accounts_is_active_not_null` | `NOT NULL is_active` |
| n | `organization_bank_accounts_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `organization_bank_accounts_organization_id_not_null` | `NOT NULL organization_id` |
| n | `organization_bank_accounts_row_version_not_null` | `NOT NULL row_version` |
| n | `organization_bank_accounts_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `organization_bank_accounts_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `organization_bank_accounts_pkey` | `PRIMARY KEY (bank_account_id)` |
| Index | `ix_organization_bank_accounts_organization` | `btree (organization_id)` |

#### `core_schema.organization_contacts`

Live rows: **9**. Written by: clients. Read by: communication.

| Column | Type | Null | Default |
|---|---|---|---|
| `contact_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `contact_type` | character varying(50) | yes |  |
| `name` | character varying(255) | no |  |
| `email` | character varying(255) | yes |  |
| `phone` | character varying(20) | yes |  |
| `is_primary` | boolean | no | false |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `designation` | character varying(100) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_organization_contacts_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_organization_contacts_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `organization_contacts_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `organization_contacts_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `organization_contacts_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `organization_contacts_contact_id_not_null` | `NOT NULL contact_id` |
| n | `organization_contacts_created_at_not_null` | `NOT NULL created_at` |
| n | `organization_contacts_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `organization_contacts_is_primary_not_null` | `NOT NULL is_primary` |
| n | `organization_contacts_name_not_null` | `NOT NULL name` |
| n | `organization_contacts_organization_id_not_null` | `NOT NULL organization_id` |
| n | `organization_contacts_row_version_not_null` | `NOT NULL row_version` |
| n | `organization_contacts_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `organization_contacts_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `organization_contacts_pkey` | `PRIMARY KEY (contact_id)` |
| Index | `ix_organization_contacts_organization` | `btree (organization_id)` |

#### `core_schema.organization_registrations`

Live rows: **13**. Written by: clients. Read by: script store_sample_files.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `registration_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `registration_type` | character varying(50) | no |  |
| `registration_number` | character varying(100) | yes |  |
| `details` | jsonb | yes |  |
| `valid_from` | date | yes |  |
| `valid_to` | date | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_active` | boolean | no | true |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `document_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_org_registrations_document` | `FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `fk_org_registrations_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_organization_registrations_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `organization_registrations_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `organization_registrations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organization_registrations_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `organization_registrations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `organization_registrations_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `organization_registrations_created_at_not_null` | `NOT NULL created_at` |
| n | `organization_registrations_is_active_not_null` | `NOT NULL is_active` |
| n | `organization_registrations_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `organization_registrations_organization_id_not_null` | `NOT NULL organization_id` |
| n | `organization_registrations_registration_id_not_null` | `NOT NULL registration_id` |
| n | `organization_registrations_registration_type_not_null` | `NOT NULL registration_type` |
| n | `organization_registrations_row_version_not_null` | `NOT NULL row_version` |
| n | `organization_registrations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `organization_registrations_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `organization_registrations_pkey` | `PRIMARY KEY (registration_id)` |
| Index | `uq_org_registrations_active` | `btree (organization_id, registration_type, COALESCE(registration_number, ''::character varying)) WHERE (is_deleted = false)` (unique) |

#### `core_schema.organizations`

Live rows: **7**. Written by: clients. Read by: clients, communication, compliance, dashboard, document_requests, documents, planner, platform, script add_sample_firms.py, script create_folders.py, script send_reminders.py, script store_sample_files.py, tasks, users, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `organization_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `display_name` | character varying(255) | no |  |
| `legal_name` | character varying(255) | no |  |
| `trade_name` | character varying(255) | yes |  |
| `organization_type` | character varying(50) | no |  |
| `pan_number` | character varying(10) | yes |  |
| `aadhaar_number` | character varying(12) | yes |  |
| `cin_number` | character varying(21) | yes |  |
| `llpin` | character varying(20) | yes |  |
| `incorporation_date` | date | yes |  |
| `nature_of_business` | text | yes |  |
| `industry_type` | character varying(100) | yes |  |
| `annual_turnover` | numeric(18,2) | yes |  |
| `employee_count` | integer | yes |  |
| `website_url` | character varying(500) | yes |  |
| `primary_contact_name` | character varying(255) | no |  |
| `primary_contact_email` | character varying(255) | no |  |
| `primary_contact_mobile` | character varying(20) | no |  |
| `lead_source` | character varying(100) | yes |  |
| `client_category` | character varying(50) | yes |  |
| `risk_category` | character varying(50) | yes |  |
| `priority_level` | character varying(20) | yes |  |
| `sla_classification` | character varying(50) | yes |  |
| `relationship_manager_id` | uuid | yes |  |
| `assigned_auditor_id` | uuid | yes |  |
| `escalation_manager_id` | uuid | yes |  |
| `compliance_configuration` | jsonb | yes |  |
| `communication_preferences` | jsonb | yes |  |
| `storage_limit_gb` | integer | yes |  |
| `storage_used_gb` | integer | yes |  |
| `onboarding_status` | character varying(30) | no |  |
| `activation_ready` | boolean | no |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `pan_holder_name` | character varying(255) | yes |  |
| `authorized_capital` | numeric(18,2) | yes |  |
| `paid_up_capital` | numeric(18,2) | yes |  |
| `gst_enabled` | boolean | no | false |
| `tds_enabled` | boolean | no | false |
| `audit_enabled` | boolean | no | false |
| `assigned_article_id` | uuid | yes |  |
| `storage_folder` | character varying(90) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `organizations_assigned_article_id_fkey` | `FOREIGN KEY (assigned_article_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organizations_assigned_auditor_id_fkey` | `FOREIGN KEY (assigned_auditor_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organizations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organizations_escalation_manager_id_fkey` | `FOREIGN KEY (escalation_manager_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organizations_relationship_manager_id_fkey` | `FOREIGN KEY (relationship_manager_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `organizations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `organizations_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `organizations_activation_ready_not_null` | `NOT NULL activation_ready` |
| n | `organizations_audit_enabled_not_null` | `NOT NULL audit_enabled` |
| n | `organizations_created_at_not_null` | `NOT NULL created_at` |
| n | `organizations_display_name_not_null` | `NOT NULL display_name` |
| n | `organizations_gst_enabled_not_null` | `NOT NULL gst_enabled` |
| n | `organizations_is_active_not_null` | `NOT NULL is_active` |
| n | `organizations_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `organizations_legal_name_not_null` | `NOT NULL legal_name` |
| n | `organizations_onboarding_status_not_null` | `NOT NULL onboarding_status` |
| n | `organizations_organization_id_not_null` | `NOT NULL organization_id` |
| n | `organizations_organization_type_not_null` | `NOT NULL organization_type` |
| n | `organizations_primary_contact_email_not_null` | `NOT NULL primary_contact_email` |
| n | `organizations_primary_contact_mobile_not_null` | `NOT NULL primary_contact_mobile` |
| n | `organizations_primary_contact_name_not_null` | `NOT NULL primary_contact_name` |
| n | `organizations_row_version_not_null` | `NOT NULL row_version` |
| n | `organizations_tds_enabled_not_null` | `NOT NULL tds_enabled` |
| n | `organizations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `organizations_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `organizations_pkey` | `PRIMARY KEY (organization_id)` |
| Unique | `uq_organizations_org_tenant` | `UNIQUE (organization_id, tenant_id)` |
| Index | `ix_organizations_tenant_active` | `btree (tenant_id, is_active) WHERE (is_deleted = false)` |
| Index | `uq_organizations_tenant_cin` | `btree (tenant_id, cin_number) WHERE ((cin_number IS NOT NULL) AND (is_deleted = false))` (unique) |
| Index | `uq_organizations_tenant_llpin` | `btree (tenant_id, llpin) WHERE ((llpin IS NOT NULL) AND (is_deleted = false))` (unique) |
| Index | `uq_organizations_tenant_pan` | `btree (tenant_id, pan_number) WHERE ((pan_number IS NOT NULL) AND (is_deleted = false))` (unique) |

#### `core_schema.roles`

Live rows: **5**. Written by: auth, script platform_owner.py. Read by: auth, clients, communication, compliance, core/deps, core/keys, document_requests, documents, planner, platform, script add_sample_firms.py, script create_folders.py, script upload_templates.py, users, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `role_id` | uuid | no | next counter id |
| `role_name` | character varying(100) | no |  |
| `role_code` | character varying(50) | no |  |
| `permissions` | jsonb | no |  |
| `description` | text | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |
| `last_user_number` | integer | no | 0 |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_roles_created_by` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_roles_updated_by` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `roles_created_at_not_null` | `NOT NULL created_at` |
| n | `roles_is_active_not_null` | `NOT NULL is_active` |
| n | `roles_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `roles_last_user_number_not_null` | `NOT NULL last_user_number` |
| n | `roles_permissions_not_null` | `NOT NULL permissions` |
| n | `roles_role_code_not_null` | `NOT NULL role_code` |
| n | `roles_role_id_not_null` | `NOT NULL role_id` |
| n | `roles_role_name_not_null` | `NOT NULL role_name` |
| n | `roles_row_version_not_null` | `NOT NULL row_version` |
| n | `roles_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `roles_pkey` | `PRIMARY KEY (role_id)` |
| Unique | `uq_roles_role_code` | `UNIQUE (role_code)` |
| Unique | `uq_roles_role_name` | `UNIQUE (role_name)` |

#### `core_schema.tenants`

Live rows: **4**. Written by: auth, platform, script add_sample_firms.py, script platform_owner.py. Read by: auth, compliance, core/deps, core/links, platform, script check_storage.py, script financial_year.py, script setup_database.py, script store_sample_files.py, users.

| Column | Type | Null | Default |
|---|---|---|---|
| `tenant_id` | uuid | no | next counter id |
| `tenant_code` | character varying(50) | no |  |
| `company_name` | character varying(255) | no |  |
| `company_email` | character varying(255) | no |  |
| `company_mobile` | character varying(20) | no |  |
| `gstin` | character varying(15) | yes |  |
| `pan_number` | character varying(10) | yes |  |
| `subscription_plan` | character varying(50) | no |  |
| `max_users` | integer | no |  |
| `storage_limit_gb` | integer | no |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `storage_folder` | character varying(90) | yes |  |
| `public_id` | uuid | no | gen_random_uuid() |
| `status` | character varying(30) | no | 'active'::character varying |
| `display_name` | character varying(255) | yes |  |
| `firm_type` | character varying(20) | yes |  |
| `registration_no` | character varying(50) | yes |  |
| `icai_frn` | character varying(20) | yes |  |
| `tan` | character varying(10) | yes |  |
| `website` | character varying(255) | yes |  |
| `address_line1` | character varying(255) | yes |  |
| `address_line2` | character varying(255) | yes |  |
| `city` | character varying(100) | yes |  |
| `district` | character varying(100) | yes |  |
| `state` | character varying(100) | yes |  |
| `country` | character varying(100) | no | 'India'::character varying |
| `pin_code` | character varying(10) | yes |  |
| `timezone` | character varying(50) | no | 'Asia/Kolkata'::character varying |
| `fy_start_month` | smallint | no | 4 |
| `logo_path` | character varying(1024) | yes |  |
| `billing_contact_name` | character varying(255) | yes |  |
| `billing_email` | character varying(255) | yes |  |
| `billing_mobile` | character varying(20) | yes |  |
| `billing_address` | text | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_tenants_active_status` | `CHECK ((is_active = ((status)::text = ANY ((ARRAY['active'::character varying, 'connection_unavailable'::character varying])::text[]))))` |
| Check | `ck_tenants_firm_type` | `CHECK (((firm_type)::text = ANY ((ARRAY['proprietorship'::character varying, 'partnership'::character varying, 'llp'::character varying, 'company'::character varying, 'other'::character varying])::text[])))` |
| Check | `ck_tenants_fy_month` | `CHECK (((fy_start_month >= 1) AND (fy_start_month <= 12)))` |
| Check | `ck_tenants_pin` | `CHECK ((((pin_code)::text ~ '^[0-9]{6}$'::text) OR ((country)::text <> 'India'::text)))` |
| Check | `ck_tenants_status` | `CHECK (((status)::text = ANY ((ARRAY['pending_configuration'::character varying, 'pending_validation'::character varying, 'validation_failed'::character varying, 'provisioning'::character varying, 'active'::character varying, 'connection_unavailable'::character varying, 'suspended'::character varying, 'archived'::character varying])::text[])))` |
| Check | `ck_tenants_tan` | `CHECK (((tan)::text ~ '^[A-Z]{4}[0-9]{5}[A-Z]$'::text))` |
| Foreign key | `fk_tenants_created_by` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_tenants_updated_by` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `tenants_company_email_not_null` | `NOT NULL company_email` |
| n | `tenants_company_mobile_not_null` | `NOT NULL company_mobile` |
| n | `tenants_company_name_not_null` | `NOT NULL company_name` |
| n | `tenants_country_not_null` | `NOT NULL country` |
| n | `tenants_created_at_not_null` | `NOT NULL created_at` |
| n | `tenants_fy_start_month_not_null` | `NOT NULL fy_start_month` |
| n | `tenants_is_active_not_null` | `NOT NULL is_active` |
| n | `tenants_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `tenants_max_users_not_null` | `NOT NULL max_users` |
| n | `tenants_public_id_not_null` | `NOT NULL public_id` |
| n | `tenants_row_version_not_null` | `NOT NULL row_version` |
| n | `tenants_status_not_null` | `NOT NULL status` |
| n | `tenants_storage_limit_gb_not_null` | `NOT NULL storage_limit_gb` |
| n | `tenants_subscription_plan_not_null` | `NOT NULL subscription_plan` |
| n | `tenants_tenant_code_not_null` | `NOT NULL tenant_code` |
| n | `tenants_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `tenants_timezone_not_null` | `NOT NULL timezone` |
| n | `tenants_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `tenants_pkey` | `PRIMARY KEY (tenant_id)` |
| Unique | `uq_tenants_company_email` | `UNIQUE (company_email)` |
| Unique | `uq_tenants_gstin` | `UNIQUE (gstin)` |
| Unique | `uq_tenants_pan_number` | `UNIQUE (pan_number)` |
| Unique | `uq_tenants_public_id` | `UNIQUE (public_id)` |
| Unique | `uq_tenants_tan` | `UNIQUE (tan)` |
| Unique | `uq_tenants_tenant_code` | `UNIQUE (tenant_code)` |
| Trigger | `trg_firm_infrastructure_default` | `trg_firm_infrastructure_default AFTER INSERT → platform_schema.fn_firm_infrastructure_default()` |
| Trigger | `trg_tenant_status_sync` | `trg_tenant_status_sync BEFORE INSERT OR UPDATE OF is_active, status → core_schema.fn_tenant_status_sync()` |

#### `core_schema.user_invitations`

Live rows: **0**. Written by: core/links. Read by: core/links.

| Column | Type | Null | Default |
|---|---|---|---|
| `invitation_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `purpose` | character varying(20) | no |  |
| `token_hash` | character(64) | no |  |
| `expires_at` | timestamp with time zone | no |  |
| `used_at` | timestamp with time zone | yes |  |
| `revoked_at` | timestamp with time zone | yes |  |
| `created_by` | uuid | yes |  |
| `created_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_user_invitations_expiry` | `CHECK ((expires_at > created_at))` |
| Check | `ck_user_invitations_hash` | `CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))` |
| Check | `ck_user_invitations_purpose` | `CHECK (((purpose)::text = ANY ((ARRAY['activation'::character varying, 'password_reset'::character varying])::text[])))` |
| Foreign key | `fk_user_invitations_user` | `FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| Foreign key | `user_invitations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| n | `user_invitations_created_at_not_null` | `NOT NULL created_at` |
| n | `user_invitations_expires_at_not_null` | `NOT NULL expires_at` |
| n | `user_invitations_invitation_id_not_null` | `NOT NULL invitation_id` |
| n | `user_invitations_purpose_not_null` | `NOT NULL purpose` |
| n | `user_invitations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `user_invitations_token_hash_not_null` | `NOT NULL token_hash` |
| n | `user_invitations_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `user_invitations_pkey` | `PRIMARY KEY (invitation_id)` |
| Unique | `uq_user_invitations_token` | `UNIQUE (token_hash)` |
| Index | `uq_user_invitations_open` | `btree (user_id, purpose) WHERE ((used_at IS NULL) AND (revoked_at IS NULL))` (unique) |

#### `core_schema.user_mfa`  — NOT LIVE YET (M026)

Live rows: **— (table not live yet)**. Written by: core/mfa. Read by: auth, core/mfa.

| Column | Type | Null | Default |
|---|---|---|---|
| `mfa_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `secret_encrypted` | text | no |  |
| `enabled_at` | timestamp with time zone | yes |  |
| `last_step` | bigint | yes |  |
| `recovery_hashes` | text[] | no | '{}'::text[] |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_user_mfa_recovery` | `CHECK ((cardinality(recovery_hashes) <= 10))` |
| Check | `ck_user_mfa_secret` | `CHECK ((secret_encrypted ~~ 'gAAAAA%'::text))` |
| Foreign key | `fk_user_mfa_user` | `FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| n | `user_mfa_created_at_not_null` | `NOT NULL created_at` |
| n | `user_mfa_mfa_id_not_null` | `NOT NULL mfa_id` |
| n | `user_mfa_recovery_hashes_not_null` | `NOT NULL recovery_hashes` |
| n | `user_mfa_secret_encrypted_not_null` | `NOT NULL secret_encrypted` |
| n | `user_mfa_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `user_mfa_updated_at_not_null` | `NOT NULL updated_at` |
| n | `user_mfa_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `user_mfa_pkey` | `PRIMARY KEY (mfa_id)` |
| Unique | `uq_user_mfa_user` | `UNIQUE (user_id)` |

#### `core_schema.user_organizations`

Live rows: **7**. Written by: users. Read by: clients, communication, dashboard, document_requests, documents, tasks, users.

| Column | Type | Null | Default |
|---|---|---|---|
| `user_organization_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `is_primary` | boolean | no | false |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_active` | boolean | no | true |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_user_organizations_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `user_organizations_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `user_organizations_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `user_organizations_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `user_organizations_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `user_organizations_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `user_organizations_created_at_not_null` | `NOT NULL created_at` |
| n | `user_organizations_is_active_not_null` | `NOT NULL is_active` |
| n | `user_organizations_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `user_organizations_is_primary_not_null` | `NOT NULL is_primary` |
| n | `user_organizations_organization_id_not_null` | `NOT NULL organization_id` |
| n | `user_organizations_row_version_not_null` | `NOT NULL row_version` |
| n | `user_organizations_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `user_organizations_updated_at_not_null` | `NOT NULL updated_at` |
| n | `user_organizations_user_id_not_null` | `NOT NULL user_id` |
| n | `user_organizations_user_organization_id_not_null` | `NOT NULL user_organization_id` |
| Primary key | `user_organizations_pkey` | `PRIMARY KEY (user_organization_id)` |
| Index | `uq_user_organizations_active` | `btree (user_id, organization_id) WHERE (is_deleted = false)` (unique) |
| Index | `uq_user_organizations_one_primary` | `btree (user_id) WHERE (is_primary AND (is_deleted = false))` (unique) |

#### `core_schema.user_permissions`

Live rows: **16**. Written by: users. Read by: core/deps, users.

| Column | Type | Null | Default |
|---|---|---|---|
| `permission_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `screen` | character varying(100) | no |  |
| `can_view` | boolean | no | false |
| `can_edit` | boolean | no | false |
| `can_delete` | boolean | no | false |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no | true |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `can_create` | boolean | no | false |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `user_permissions_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `user_permissions_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `user_permissions_can_create_not_null` | `NOT NULL can_create` |
| n | `user_permissions_can_delete_not_null` | `NOT NULL can_delete` |
| n | `user_permissions_can_edit_not_null` | `NOT NULL can_edit` |
| n | `user_permissions_can_view_not_null` | `NOT NULL can_view` |
| n | `user_permissions_created_at_not_null` | `NOT NULL created_at` |
| n | `user_permissions_is_active_not_null` | `NOT NULL is_active` |
| n | `user_permissions_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `user_permissions_permission_id_not_null` | `NOT NULL permission_id` |
| n | `user_permissions_row_version_not_null` | `NOT NULL row_version` |
| n | `user_permissions_screen_not_null` | `NOT NULL screen` |
| n | `user_permissions_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `user_permissions_updated_at_not_null` | `NOT NULL updated_at` |
| n | `user_permissions_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `user_permissions_pkey` | `PRIMARY KEY (permission_id)` |
| Index | `uq_user_permissions_user_screen` | `btree (user_id, screen) WHERE (is_deleted = false)` (unique) |

#### `core_schema.user_sessions`

Live rows: **81**. Written by: auth, core/links, core/mfa, platform, users. Read by: auth, platform.

| Column | Type | Null | Default |
|---|---|---|---|
| `session_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `refresh_token` | text | no |  |
| `ip_address` | inet | yes |  |
| `device_info` | text | yes |  |
| `login_at` | timestamp with time zone | no |  |
| `expires_at` | timestamp with time zone | no |  |
| `revoked_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `refresh_token_hash` | character(64) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `user_sessions_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `user_sessions_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `user_sessions_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `user_sessions_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `user_sessions_created_at_not_null` | `NOT NULL created_at` |
| n | `user_sessions_expires_at_not_null` | `NOT NULL expires_at` |
| n | `user_sessions_is_active_not_null` | `NOT NULL is_active` |
| n | `user_sessions_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `user_sessions_login_at_not_null` | `NOT NULL login_at` |
| n | `user_sessions_refresh_token_not_null` | `NOT NULL refresh_token` |
| n | `user_sessions_row_version_not_null` | `NOT NULL row_version` |
| n | `user_sessions_session_id_not_null` | `NOT NULL session_id` |
| n | `user_sessions_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `user_sessions_updated_at_not_null` | `NOT NULL updated_at` |
| n | `user_sessions_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `user_sessions_pkey` | `PRIMARY KEY (session_id)` |
| Unique | `uq_user_sessions_refresh_token` | `UNIQUE (refresh_token)` |
| Index | `ix_user_sessions_user` | `btree (user_id) WHERE is_active` |
| Index | `uq_user_sessions_refresh_hash` | `btree (refresh_token_hash) WHERE (refresh_token_hash IS NOT NULL)` (unique) |

#### `core_schema.users`

Live rows: **21**. Written by: auth, core/links, core/mfa, planner, platform, script add_sample_firms.py, script platform_owner.py, users. Read by: auth, clients, communication, compliance, core/deps, core/keys, core/links, document_requests, documents, planner, platform, script create_folders.py, script password_link.py, script reset_mfa.py, script store_sample_files.py, script upload_templates.py, tasks, users, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `user_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `role_id` | uuid | no |  |
| `employee_code` | character varying(50) | no |  |
| `first_name` | character varying(100) | no |  |
| `last_name` | character varying(100) | yes |  |
| `full_name` | character varying(255) | no |  |
| `email` | character varying(255) | no |  |
| `mobile` | character varying(20) | yes |  |
| `password_hash` | text | no |  |
| `designation` | character varying(100) | yes |  |
| `department` | character varying(100) | yes |  |
| `joining_date` | date | yes |  |
| `last_login_at` | timestamp with time zone | yes |  |
| `password_changed_at` | timestamp with time zone | yes |  |
| `failed_login_attempts` | integer | no |  |
| `account_locked_until` | timestamp with time zone | yes |  |
| `email_verified` | boolean | no |  |
| `mobile_verified` | boolean | no |  |
| `mfa_enabled` | boolean | no |  |
| `is_active` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `emergency_contact_name` | character varying(255) | yes |  |
| `emergency_contact_mobile` | character varying(20) | yes |  |
| `reports_to` | uuid | yes |  |
| `storage_folder` | character varying(90) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_users_reports_to_other` | `CHECK ((reports_to <> user_id))` |
| Foreign key | `fk_users_reports_to_same_firm` | `FOREIGN KEY (reports_to, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| Foreign key | `users_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `users_role_id_fkey` | `FOREIGN KEY (role_id) REFERENCES core_schema.roles(role_id)` |
| Foreign key | `users_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `users_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `users_created_at_not_null` | `NOT NULL created_at` |
| n | `users_email_not_null` | `NOT NULL email` |
| n | `users_email_verified_not_null` | `NOT NULL email_verified` |
| n | `users_employee_code_not_null` | `NOT NULL employee_code` |
| n | `users_failed_login_attempts_not_null` | `NOT NULL failed_login_attempts` |
| n | `users_first_name_not_null` | `NOT NULL first_name` |
| n | `users_full_name_not_null` | `NOT NULL full_name` |
| n | `users_is_active_not_null` | `NOT NULL is_active` |
| n | `users_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `users_mfa_enabled_not_null` | `NOT NULL mfa_enabled` |
| n | `users_mobile_verified_not_null` | `NOT NULL mobile_verified` |
| n | `users_password_hash_not_null` | `NOT NULL password_hash` |
| n | `users_role_id_not_null` | `NOT NULL role_id` |
| n | `users_row_version_not_null` | `NOT NULL row_version` |
| n | `users_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `users_updated_at_not_null` | `NOT NULL updated_at` |
| n | `users_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `users_pkey` | `PRIMARY KEY (user_id)` |
| Unique | `uq_users_id_tenant` | `UNIQUE (user_id, tenant_id)` |
| Index | `ix_users_reports_to` | `btree (reports_to)` |
| Index | `ix_users_tenant_role` | `btree (tenant_id, role_id) WHERE (is_deleted = false)` |
| Index | `uq_users_email_active` | `btree (lower((email)::text)) WHERE (is_deleted = false)` (unique) |
| Index | `uq_users_mobile_active` | `btree (mobile) WHERE ((mobile IS NOT NULL) AND (is_deleted = false))` (unique) |
| Index | `uq_users_tenant_employee_code` | `btree (tenant_id, employee_code) WHERE ((employee_code IS NOT NULL) AND (is_deleted = false))` (unique) |
| Trigger | `give_role_id` | `give_role_id BEFORE INSERT OR UPDATE OF role_id, employee_code → core_schema.give_role_id()` |

### Schema `document_schema`

#### `document_schema.document_folders`

Live rows: **3**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `folder_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | yes |  |
| `branch_id` | uuid | yes |  |
| `parent_folder_id` | uuid | yes |  |
| `name` | character varying(255) | no |  |
| `path` | text | no |  |
| `created_by` | uuid | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no | true |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `document_folders_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `document_folders_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `document_folders_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `document_folders_parent_folder_id_fkey` | `FOREIGN KEY (parent_folder_id) REFERENCES document_schema.document_folders(folder_id)` |
| Foreign key | `document_folders_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `fk_document_folders_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_document_folders_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| n | `document_folders_created_at_not_null` | `NOT NULL created_at` |
| n | `document_folders_folder_id_not_null` | `NOT NULL folder_id` |
| n | `document_folders_is_active_not_null` | `NOT NULL is_active` |
| n | `document_folders_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `document_folders_name_not_null` | `NOT NULL name` |
| n | `document_folders_path_not_null` | `NOT NULL path` |
| n | `document_folders_row_version_not_null` | `NOT NULL row_version` |
| n | `document_folders_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `document_folders_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `document_folders_pkey` | `PRIMARY KEY (folder_id)` |
| Index | `ix_document_folders_organization` | `btree (organization_id)` |
| Index | `ix_document_folders_parent_folder` | `btree (parent_folder_id)` |

#### `document_schema.document_request_items`

Live rows: **8**. Written by: compliance, document_requests, documents, tasks. Read by: communication, compliance, document_requests, documents, tasks, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `item_id` | uuid | no | next counter id |
| `request_id` | uuid | no |  |
| `document_name` | character varying(255) | no |  |
| `is_required` | boolean | no | true |
| `is_received` | boolean | no | false |
| `document_id` | uuid | yes |  |
| `received_at` | timestamp with time zone | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `description` | text | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `document_request_items_document_id_fkey` | `FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `document_request_items_request_id_fkey` | `FOREIGN KEY (request_id) REFERENCES document_schema.document_requests(request_id)` |
| n | `document_request_items_created_at_not_null` | `NOT NULL created_at` |
| n | `document_request_items_document_name_not_null` | `NOT NULL document_name` |
| n | `document_request_items_is_received_not_null` | `NOT NULL is_received` |
| n | `document_request_items_is_required_not_null` | `NOT NULL is_required` |
| n | `document_request_items_item_id_not_null` | `NOT NULL item_id` |
| n | `document_request_items_request_id_not_null` | `NOT NULL request_id` |
| n | `document_request_items_row_version_not_null` | `NOT NULL row_version` |
| n | `document_request_items_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `document_request_items_pkey` | `PRIMARY KEY (item_id)` |
| Index | `ix_doc_request_items_req` | `btree (request_id)` |
| Index | `ix_document_request_items_document` | `btree (document_id)` |

#### `document_schema.document_requests`

Live rows: **5**. Written by: compliance, document_requests, documents, tasks. Read by: communication, compliance, document_requests, documents, script send_reminders.py, tasks, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `request_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `task_id` | uuid | yes |  |
| `requested_by` | uuid | yes |  |
| `title` | character varying(255) | no |  |
| `description` | text | yes |  |
| `due_date` | date | yes |  |
| `status` | character varying(10) | no | 'pending'::character varying |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no | true |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `audit_engagement_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `document_requests_status_check` | `CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'partial'::character varying, 'complete'::character varying])::text[])))` |
| Foreign key | `document_requests_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `document_requests_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `document_requests_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `document_requests_requested_by_fkey` | `FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `document_requests_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| Foreign key | `document_requests_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `fk_document_requests_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_document_requests_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| n | `document_requests_created_at_not_null` | `NOT NULL created_at` |
| n | `document_requests_is_active_not_null` | `NOT NULL is_active` |
| n | `document_requests_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `document_requests_organization_id_not_null` | `NOT NULL organization_id` |
| n | `document_requests_request_id_not_null` | `NOT NULL request_id` |
| n | `document_requests_row_version_not_null` | `NOT NULL row_version` |
| n | `document_requests_status_not_null` | `NOT NULL status` |
| n | `document_requests_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `document_requests_title_not_null` | `NOT NULL title` |
| n | `document_requests_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `document_requests_pkey` | `PRIMARY KEY (request_id)` |
| Index | `ix_document_requests_engagement` | `btree (audit_engagement_id) WHERE (audit_engagement_id IS NOT NULL)` |
| Index | `ix_document_requests_organization` | `btree (organization_id)` |
| Index | `ix_document_requests_task` | `btree (task_id)` |

#### `document_schema.document_versions`

Live rows: **159**. Written by: documents, script move_to_new_bucket.py, script rename_stored_files.py, script store_sample_files.py. Read by: communication, compliance, core/keys, documents, platform, script add_sample_firms.py, script check_storage.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `version_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `document_id` | uuid | no |  |
| `version_number` | integer | no |  |
| `version_label` | character varying(50) | yes |  |
| `file_name` | character varying(255) | no |  |
| `file_path` | text | no |  |
| `file_size_bytes` | bigint | no |  |
| `change_summary` | text | yes |  |
| `uploaded_by` | uuid | no |  |
| `uploaded_at` | timestamp with time zone | no |  |
| `approval_status` | character varying(30) | no |  |
| `approved_by` | uuid | yes |  |
| `approved_at` | timestamp with time zone | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no | true |
| `storage_provider` | character varying(10) | yes |  |
| `storage_region` | character varying(30) | yes |  |
| `storage_bucket` | character varying(63) | yes |  |
| `storage_version_id` | character varying(255) | yes |  |
| `checksum_sha256` | character(64) | yes |  |
| `storage_uri` | text | yes | 
CASE
    WHEN (storage_bucket IS NOT NULL) THEN ((('s3://'::text // (storage_bucket)::text) // '/'::text) // file_path)
    ELSE NULL::text
END |
| `upload_status` | character varying(10) | no | 'available'::character varying |
| `purged_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_docversions_bucket_when_provider` | `CHECK (((storage_provider IS NULL) = (storage_bucket IS NULL)))` |
| Check | `ck_docversions_key_not_url` | `CHECK (((storage_bucket IS NULL) OR ((file_path <> ''::text) AND (file_path !~ '^/'::text) AND (file_path !~ '://'::text) AND (file_path !~* 'x-amz-'::text))))` |
| Check | `ck_docversions_storage_provider` | `CHECK (((storage_provider IS NULL) OR ((storage_provider)::text = 's3'::text)))` |
| Check | `ck_docversions_upload_status` | `CHECK (((upload_status)::text = ANY ((ARRAY['pending'::character varying, 'scanning'::character varying, 'available'::character varying, 'rejected'::character varying, 'failed'::character varying])::text[])))` |
| Foreign key | `document_versions_approved_by_fkey` | `FOREIGN KEY (approved_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `document_versions_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `document_versions_document_id_fkey` | `FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `document_versions_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `document_versions_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `document_versions_uploaded_by_fkey` | `FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id)` |
| n | `document_versions_approval_status_not_null` | `NOT NULL approval_status` |
| n | `document_versions_created_at_not_null` | `NOT NULL created_at` |
| n | `document_versions_document_id_not_null` | `NOT NULL document_id` |
| n | `document_versions_file_name_not_null` | `NOT NULL file_name` |
| n | `document_versions_file_path_not_null` | `NOT NULL file_path` |
| n | `document_versions_file_size_bytes_not_null` | `NOT NULL file_size_bytes` |
| n | `document_versions_is_active_not_null` | `NOT NULL is_active` |
| n | `document_versions_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `document_versions_row_version_not_null` | `NOT NULL row_version` |
| n | `document_versions_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `document_versions_updated_at_not_null` | `NOT NULL updated_at` |
| n | `document_versions_upload_status_not_null` | `NOT NULL upload_status` |
| n | `document_versions_uploaded_at_not_null` | `NOT NULL uploaded_at` |
| n | `document_versions_uploaded_by_not_null` | `NOT NULL uploaded_by` |
| n | `document_versions_version_id_not_null` | `NOT NULL version_id` |
| n | `document_versions_version_number_not_null` | `NOT NULL version_number` |
| Primary key | `document_versions_pkey` | `PRIMARY KEY (version_id)` |
| Index | `uq_doc_versions` | `btree (document_id, version_number)` (unique) |
| Index | `uq_docversions_bucket_key` | `btree (storage_bucket, file_path) WHERE (storage_bucket IS NOT NULL)` (unique) |

#### `document_schema.documents`

Live rows: **156**. Written by: documents, script move_to_new_bucket.py, script rename_stored_files.py, script store_sample_files.py. Read by: communication, compliance, document_requests, documents, platform, script add_sample_firms.py, script check_storage.py, script upload_templates.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `document_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | yes |  |
| `branch_id` | uuid | yes |  |
| `document_code` | character varying(50) | no |  |
| `document_name` | character varying(255) | no |  |
| `document_type` | character varying(100) | no |  |
| `document_category` | character varying(100) | no |  |
| `financial_year` | character varying(20) | yes |  |
| `document_source` | character varying(50) | yes |  |
| `file_name` | character varying(255) | no |  |
| `original_file_name` | character varying(255) | no |  |
| `file_path` | text | no |  |
| `file_extension` | character varying(20) | no |  |
| `mime_type` | character varying(100) | no |  |
| `file_size_bytes` | bigint | no |  |
| `uploaded_by` | uuid | no |  |
| `uploaded_at` | timestamp with time zone | no |  |
| `expiry_date` | date | yes |  |
| `retention_until` | date | yes |  |
| `document_status` | character varying(30) | no |  |
| `ocr_status` | character varying(30) | yes |  |
| `ocr_processed_at` | timestamp with time zone | yes |  |
| `ai_classification` | character varying(100) | yes |  |
| `ai_confidence_score` | numeric(5,2) | yes |  |
| `extracted_data` | jsonb | yes |  |
| `tags` | jsonb | yes |  |
| `remarks` | text | yes |  |
| `is_locked` | boolean | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `is_active` | boolean | no | true |
| `storage_provider` | character varying(10) | yes |  |
| `storage_region` | character varying(30) | yes |  |
| `storage_bucket` | character varying(63) | yes |  |
| `storage_version_id` | character varying(255) | yes |  |
| `checksum_sha256` | character(64) | yes |  |
| `storage_uri` | text | yes | 
CASE
    WHEN (storage_bucket IS NOT NULL) THEN ((('s3://'::text // (storage_bucket)::text) // '/'::text) // file_path)
    ELSE NULL::text
END |
| `owner_scope` | character varying(10) | no | 'client'::character varying |
| `owner_user_id` | uuid | yes |  |
| `module` | character varying(30) | no | 'general'::character varying |
| `upload_status` | character varying(10) | no | 'available'::character varying |
| `upload_error` | text | yes |  |
| `purged_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_documents_bucket_when_provider` | `CHECK (((storage_provider IS NULL) = (storage_bucket IS NULL)))` |
| Check | `ck_documents_key_not_url` | `CHECK (((storage_bucket IS NULL) OR ((file_path <> ''::text) AND (file_path !~ '^/'::text) AND (file_path !~ '://'::text) AND (file_path !~* 'x-amz-'::text))))` |
| Check | `ck_documents_module` | `CHECK (((module)::text ~ '^[a-z][a-z0-9_]*$'::text))` |
| Check | `ck_documents_owner` | `CHECK (((((owner_scope)::text = 'client'::text) AND (organization_id IS NOT NULL) AND (owner_user_id IS NULL)) OR (((owner_scope)::text = 'staff'::text) AND (organization_id IS NULL) AND (owner_user_id IS NOT NULL)) OR (((owner_scope)::text = 'firm'::text) AND (organization_id IS NULL) AND (owner_user_id IS NULL))))` |
| Check | `ck_documents_purged` | `CHECK (((purged_at IS NULL) OR is_deleted OR ((upload_status)::text = ANY ((ARRAY['rejected'::character varying, 'failed'::character varying])::text[]))))` |
| Check | `ck_documents_size` | `CHECK ((file_size_bytes >= 0))` |
| Check | `ck_documents_storage_provider` | `CHECK (((storage_provider IS NULL) OR ((storage_provider)::text = 's3'::text)))` |
| Check | `ck_documents_upload_status` | `CHECK (((upload_status)::text = ANY ((ARRAY['pending'::character varying, 'scanning'::character varying, 'available'::character varying, 'rejected'::character varying, 'failed'::character varying])::text[])))` |
| Foreign key | `documents_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `documents_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `documents_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `documents_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `documents_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `documents_uploaded_by_fkey` | `FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `fk_documents_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_documents_financial_year` | `FOREIGN KEY (tenant_id, financial_year) REFERENCES core_schema.financial_years(tenant_id, year_code)` |
| Foreign key | `fk_documents_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_documents_owner_user` | `FOREIGN KEY (owner_user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| n | `documents_created_at_not_null` | `NOT NULL created_at` |
| n | `documents_document_category_not_null` | `NOT NULL document_category` |
| n | `documents_document_code_not_null` | `NOT NULL document_code` |
| n | `documents_document_id_not_null` | `NOT NULL document_id` |
| n | `documents_document_name_not_null` | `NOT NULL document_name` |
| n | `documents_document_status_not_null` | `NOT NULL document_status` |
| n | `documents_document_type_not_null` | `NOT NULL document_type` |
| n | `documents_file_extension_not_null` | `NOT NULL file_extension` |
| n | `documents_file_name_not_null` | `NOT NULL file_name` |
| n | `documents_file_path_not_null` | `NOT NULL file_path` |
| n | `documents_file_size_bytes_not_null` | `NOT NULL file_size_bytes` |
| n | `documents_is_active_not_null` | `NOT NULL is_active` |
| n | `documents_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `documents_is_locked_not_null` | `NOT NULL is_locked` |
| n | `documents_mime_type_not_null` | `NOT NULL mime_type` |
| n | `documents_module_not_null` | `NOT NULL module` |
| n | `documents_original_file_name_not_null` | `NOT NULL original_file_name` |
| n | `documents_owner_scope_not_null` | `NOT NULL owner_scope` |
| n | `documents_row_version_not_null` | `NOT NULL row_version` |
| n | `documents_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `documents_updated_at_not_null` | `NOT NULL updated_at` |
| n | `documents_upload_status_not_null` | `NOT NULL upload_status` |
| n | `documents_uploaded_at_not_null` | `NOT NULL uploaded_at` |
| n | `documents_uploaded_by_not_null` | `NOT NULL uploaded_by` |
| Primary key | `documents_pkey` | `PRIMARY KEY (document_id)` |
| Unique | `uq_documents_document_code` | `UNIQUE (document_code)` |
| Unique | `uq_documents_id_tenant` | `UNIQUE (document_id, tenant_id)` |
| Index | `ix_documents_checksum` | `btree (tenant_id, checksum_sha256) WHERE ((checksum_sha256 IS NOT NULL) AND (is_deleted = false))` |
| Index | `ix_documents_filters` | `btree (tenant_id, organization_id, document_category, financial_year) WHERE (is_deleted = false)` |
| Index | `ix_documents_owner_user` | `btree (tenant_id, owner_user_id) WHERE ((owner_user_id IS NOT NULL) AND (is_deleted = false))` |
| Index | `ix_documents_unfinished` | `btree (created_at) WHERE ((upload_status)::text = ANY ((ARRAY['pending'::character varying, 'scanning'::character varying])::text[]))` |
| Index | `uq_documents_bucket_key` | `btree (storage_bucket, file_path) WHERE (storage_bucket IS NOT NULL)` (unique) |
| Index | `uq_documents_tenant_code` | `btree (tenant_id, document_code) WHERE (is_deleted = false)` (unique) |

#### `document_schema.file_processing_jobs`

Live rows: **2**. Written by: script store_sample_files.py. Read by: —.

| Column | Type | Null | Default |
|---|---|---|---|
| `job_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `document_id` | uuid | no |  |
| `job_type` | character varying(50) | no |  |
| `processing_engine` | character varying(100) | yes |  |
| `job_status` | character varying(30) | no |  |
| `queue_time` | timestamp with time zone | yes |  |
| `started_at` | timestamp with time zone | yes |  |
| `completed_at` | timestamp with time zone | yes |  |
| `processing_duration_seconds` | integer | yes |  |
| `records_extracted` | integer | yes |  |
| `confidence_score` | numeric(5,2) | yes |  |
| `output_data` | jsonb | yes |  |
| `error_message` | text | yes |  |
| `retry_count` | integer | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `file_processing_jobs_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `file_processing_jobs_document_id_fkey` | `FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `file_processing_jobs_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `file_processing_jobs_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `file_processing_jobs_created_at_not_null` | `NOT NULL created_at` |
| n | `file_processing_jobs_document_id_not_null` | `NOT NULL document_id` |
| n | `file_processing_jobs_is_active_not_null` | `NOT NULL is_active` |
| n | `file_processing_jobs_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `file_processing_jobs_job_id_not_null` | `NOT NULL job_id` |
| n | `file_processing_jobs_job_status_not_null` | `NOT NULL job_status` |
| n | `file_processing_jobs_job_type_not_null` | `NOT NULL job_type` |
| n | `file_processing_jobs_retry_count_not_null` | `NOT NULL retry_count` |
| n | `file_processing_jobs_row_version_not_null` | `NOT NULL row_version` |
| n | `file_processing_jobs_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `file_processing_jobs_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `file_processing_jobs_pkey` | `PRIMARY KEY (job_id)` |
| Index | `ix_file_processing_jobs_document` | `btree (document_id)` |

#### `document_schema.parquet_files`

Live rows: **15**. Written by: communication, script move_to_new_bucket.py, script rename_stored_files.py, script store_sample_files.py. Read by: communication, script check_storage.py, script export_messages.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `parquet_file_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `dataset_type` | character varying(30) | no |  |
| `conversation_id` | uuid | yes |  |
| `storage_provider` | character varying(10) | no | 's3'::character varying |
| `storage_region` | character varying(30) | yes |  |
| `storage_bucket` | character varying(63) | no |  |
| `storage_key` | text | no |  |
| `storage_version_id` | character varying(255) | yes |  |
| `storage_uri` | text | yes | ((('s3://'::text // (storage_bucket)::text) // '/'::text) // storage_key) |
| `file_name` | character varying(255) | no |  |
| `file_size_bytes` | bigint | yes |  |
| `checksum_sha256` | character(64) | yes |  |
| `schema_version` | character varying(20) | yes |  |
| `record_count` | integer | yes |  |
| `period_from` | timestamp with time zone | yes |  |
| `period_to` | timestamp with time zone | yes |  |
| `partition_info` | jsonb | yes |  |
| `storage_status` | character varying(15) | no | 'available'::character varying |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `created_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `financial_year` | character varying(7) | yes |  |
| `organization_id` | uuid | yes |  |
| `owner_user_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_parquet_key_not_url` | `CHECK (((storage_key <> ''::text) AND (storage_key !~ '^/'::text) AND (storage_key !~ '://'::text) AND (storage_key !~* 'x-amz-'::text)))` |
| Check | `ck_parquet_one_owner` | `CHECK (((organization_id IS NULL) OR (owner_user_id IS NULL)))` |
| Check | `ck_parquet_period` | `CHECK (((period_from IS NULL) OR (period_to IS NULL) OR (period_from <= period_to)))` |
| Check | `parquet_files_dataset_type_check` | `CHECK (((dataset_type)::text = ANY ((ARRAY['communication'::character varying, 'document_metadata'::character varying, 'other'::character varying])::text[])))` |
| Check | `parquet_files_storage_provider_check` | `CHECK (((storage_provider)::text = 's3'::text))` |
| Check | `parquet_files_storage_status_check` | `CHECK (((storage_status)::text = ANY ((ARRAY['pending'::character varying, 'available'::character varying, 'failed'::character varying, 'archived'::character varying])::text[])))` |
| Foreign key | `fk_parquet_client` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `fk_parquet_files_conv_tenant` | `FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id)` |
| Foreign key | `fk_parquet_user` | `FOREIGN KEY (owner_user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id)` |
| Foreign key | `fk_parquet_year` | `FOREIGN KEY (tenant_id, financial_year) REFERENCES core_schema.financial_years(tenant_id, year_code)` |
| Foreign key | `parquet_files_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `parquet_files_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `parquet_files_created_at_not_null` | `NOT NULL created_at` |
| n | `parquet_files_dataset_type_not_null` | `NOT NULL dataset_type` |
| n | `parquet_files_file_name_not_null` | `NOT NULL file_name` |
| n | `parquet_files_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `parquet_files_parquet_file_id_not_null` | `NOT NULL parquet_file_id` |
| n | `parquet_files_row_version_not_null` | `NOT NULL row_version` |
| n | `parquet_files_storage_bucket_not_null` | `NOT NULL storage_bucket` |
| n | `parquet_files_storage_key_not_null` | `NOT NULL storage_key` |
| n | `parquet_files_storage_provider_not_null` | `NOT NULL storage_provider` |
| n | `parquet_files_storage_status_not_null` | `NOT NULL storage_status` |
| n | `parquet_files_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `parquet_files_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `parquet_files_pkey` | `PRIMARY KEY (parquet_file_id)` |
| Unique | `uq_parquet_files_id_tenant` | `UNIQUE (parquet_file_id, tenant_id)` |
| Index | `ix_parquet_files_conv` | `btree (tenant_id, conversation_id, dataset_type) WHERE (is_deleted = false)` |
| Index | `uq_parquet_files_bucket_key` | `btree (storage_bucket, storage_key) WHERE (is_deleted = false)` (unique) |

#### `document_schema.parquet_record_refs`

Live rows: **55**. Written by: communication, script store_sample_files.py. Read by: communication, script check_storage.py.

| Column | Type | Null | Default |
|---|---|---|---|
| `ref_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `parquet_file_id` | uuid | no |  |
| `message_id` | uuid | yes |  |
| `document_id` | uuid | yes |  |
| `row_number` | integer | yes |  |
| `created_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_parquet_ref_target` | `CHECK (((message_id IS NOT NULL) OR (document_id IS NOT NULL)))` |
| Foreign key | `fk_parquet_ref_doc_tenant` | `FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `fk_parquet_ref_file_tenant` | `FOREIGN KEY (parquet_file_id, tenant_id) REFERENCES document_schema.parquet_files(parquet_file_id, tenant_id)` |
| Foreign key | `fk_parquet_ref_msg_tenant` | `FOREIGN KEY (message_id, tenant_id) REFERENCES communication_schema.messages(message_id, tenant_id)` |
| Foreign key | `parquet_record_refs_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `parquet_record_refs_created_at_not_null` | `NOT NULL created_at` |
| n | `parquet_record_refs_parquet_file_id_not_null` | `NOT NULL parquet_file_id` |
| n | `parquet_record_refs_ref_id_not_null` | `NOT NULL ref_id` |
| n | `parquet_record_refs_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `parquet_record_refs_pkey` | `PRIMARY KEY (ref_id)` |
| Index | `ix_parquet_refs_document` | `btree (document_id) WHERE (document_id IS NOT NULL)` |
| Index | `ix_parquet_refs_file` | `btree (parquet_file_id)` |
| Index | `ix_parquet_refs_message` | `btree (message_id) WHERE (message_id IS NOT NULL)` |
| Index | `uq_parquet_ref` | `btree (parquet_file_id, COALESCE(message_id, '00000000-0000-0000-0000-000000000000'::uuid), COALESCE(document_id, '00000000-0000-0000-0000-000000000000'::uuid))` (unique) |

### Schema `notice_schema`

#### `notice_schema.notice_responses`

Live rows: **1**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `response_id` | uuid | no | next counter id |
| `notice_id` | uuid | no |  |
| `response_date` | date | no |  |
| `response_text` | text | yes |  |
| `filed_by` | uuid | yes |  |
| `ack_no` | character varying(100) | yes |  |
| `document_id` | uuid | yes |  |
| `created_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `notice_responses_document_id_fkey` | `FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id)` |
| Foreign key | `notice_responses_filed_by_fkey` | `FOREIGN KEY (filed_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `notice_responses_notice_id_fkey` | `FOREIGN KEY (notice_id) REFERENCES notice_schema.notices(notice_id)` |
| n | `notice_responses_created_at_not_null` | `NOT NULL created_at` |
| n | `notice_responses_notice_id_not_null` | `NOT NULL notice_id` |
| n | `notice_responses_response_date_not_null` | `NOT NULL response_date` |
| n | `notice_responses_response_id_not_null` | `NOT NULL response_id` |
| Primary key | `notice_responses_pkey` | `PRIMARY KEY (response_id)` |
| Index | `ix_notice_responses_document` | `btree (document_id)` |
| Index | `ix_notice_responses_notice` | `btree (notice_id)` |

#### `notice_schema.notice_workflow_history`

Live rows: **6**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `history_id` | uuid | no | next counter id |
| `notice_id` | uuid | no |  |
| `from_stage` | character varying(50) | yes |  |
| `to_stage` | character varying(50) | no |  |
| `changed_by` | uuid | yes |  |
| `changed_at` | timestamp with time zone | no | now() |
| `note` | text | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `notice_workflow_history_changed_by_fkey` | `FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `notice_workflow_history_notice_id_fkey` | `FOREIGN KEY (notice_id) REFERENCES notice_schema.notices(notice_id)` |
| n | `notice_workflow_history_changed_at_not_null` | `NOT NULL changed_at` |
| n | `notice_workflow_history_history_id_not_null` | `NOT NULL history_id` |
| n | `notice_workflow_history_notice_id_not_null` | `NOT NULL notice_id` |
| n | `notice_workflow_history_to_stage_not_null` | `NOT NULL to_stage` |
| Primary key | `notice_workflow_history_pkey` | `PRIMARY KEY (history_id)` |
| Index | `ix_notice_workflow_history_notice` | `btree (notice_id)` |

#### `notice_schema.notices`

Live rows: **4**. Written by: workcenter. Read by: compliance, script store_sample_files.py, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `notice_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | no |  |
| `branch_id` | uuid | yes |  |
| `notice_no` | character varying(100) | yes |  |
| `notice_type` | character varying(100) | no |  |
| `issuing_authority` | character varying(255) | no |  |
| `notice_date` | date | no |  |
| `response_due_date` | date | yes |  |
| `severity` | character varying(10) | no | 'medium'::character varying |
| `status` | character varying(20) | no | 'open'::character varying |
| `assigned_to` | uuid | yes |  |
| `workflow_stage` | character varying(50) | yes |  |
| `description` | text | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no | true |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `subject` | character varying(500) | yes |  |
| `notice_sub_type` | character varying(100) | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `notices_severity_check` | `CHECK (((severity)::text = ANY ((ARRAY['low'::character varying, 'medium'::character varying, 'high'::character varying, 'critical'::character varying])::text[])))` |
| Check | `notices_status_check` | `CHECK (((status)::text = ANY ((ARRAY['open'::character varying, 'in_progress'::character varying, 'responded'::character varying, 'closed'::character varying])::text[])))` |
| Foreign key | `fk_notices_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_notices_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `notices_assigned_to_fkey` | `FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id)` |
| Foreign key | `notices_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `notices_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `notices_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `notices_created_at_not_null` | `NOT NULL created_at` |
| n | `notices_is_active_not_null` | `NOT NULL is_active` |
| n | `notices_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `notices_issuing_authority_not_null` | `NOT NULL issuing_authority` |
| n | `notices_notice_date_not_null` | `NOT NULL notice_date` |
| n | `notices_notice_id_not_null` | `NOT NULL notice_id` |
| n | `notices_notice_type_not_null` | `NOT NULL notice_type` |
| n | `notices_organization_id_not_null` | `NOT NULL organization_id` |
| n | `notices_row_version_not_null` | `NOT NULL row_version` |
| n | `notices_severity_not_null` | `NOT NULL severity` |
| n | `notices_status_not_null` | `NOT NULL status` |
| n | `notices_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `notices_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `notices_pkey` | `PRIMARY KEY (notice_id)` |
| Index | `ix_notices_organization` | `btree (organization_id)` |
| Index | `ix_notices_status_due` | `btree (tenant_id, status, response_due_date) WHERE (is_deleted = false)` |

### Schema `platform_schema`

#### `platform_schema.firm_infrastructure`

Live rows: **3**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `infrastructure_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `db_mode` | character varying(10) | no | 'managed'::character varying |
| `db_engine` | character varying(20) | yes |  |
| `db_engine_version` | character varying(20) | yes |  |
| `db_host` | character varying(255) | yes |  |
| `db_port` | integer | yes |  |
| `db_name` | character varying(63) | yes |  |
| `db_user` | character varying(63) | yes |  |
| `db_secret_ref` | character varying(512) | yes |  |
| `db_tls_mode` | character varying(15) | yes |  |
| `db_ca_cert_ref` | character varying(512) | yes |  |
| `db_status` | character varying(15) | no | 'not_checked'::character varying |
| `db_checked_at` | timestamp with time zone | yes |  |
| `aws_mode` | character varying(10) | no | 'managed'::character varying |
| `aws_account_id` | character varying(12) | yes |  |
| `aws_region` | character varying(30) | yes |  |
| `s3_bucket` | character varying(63) | yes |  |
| `s3_prefix` | character varying(255) | yes |  |
| `iam_role_arn` | character varying(2048) | yes |  |
| `external_id` | uuid | no | gen_random_uuid() |
| `kms_key_arn` | character varying(2048) | yes |  |
| `aws_status` | character varying(15) | no | 'not_checked'::character varying |
| `aws_checked_at` | timestamp with time zone | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `updated_by` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_infra_aws_account` | `CHECK (((aws_account_id)::text ~ '^[0-9]{12}$'::text))` |
| Check | `ck_infra_aws_managed` | `CHECK ((((aws_mode)::text = 'firm'::text) OR ((aws_account_id IS NULL) AND (s3_bucket IS NULL) AND (iam_role_arn IS NULL) AND (kms_key_arn IS NULL))))` |
| Check | `ck_infra_aws_mode` | `CHECK (((aws_mode)::text = ANY ((ARRAY['managed'::character varying, 'firm'::character varying])::text[])))` |
| Check | `ck_infra_aws_status` | `CHECK (((aws_status)::text = ANY ((ARRAY['not_checked'::character varying, 'ok'::character varying, 'failed'::character varying, 'unavailable'::character varying])::text[])))` |
| Check | `ck_infra_db_engine` | `CHECK (((db_engine)::text = 'postgresql'::text))` |
| Check | `ck_infra_db_managed` | `CHECK ((((db_mode)::text = 'firm'::text) OR ((db_host IS NULL) AND (db_port IS NULL) AND (db_name IS NULL) AND (db_user IS NULL) AND (db_secret_ref IS NULL))))` |
| Check | `ck_infra_db_mode` | `CHECK (((db_mode)::text = ANY ((ARRAY['managed'::character varying, 'firm'::character varying])::text[])))` |
| Check | `ck_infra_db_port` | `CHECK (((db_port >= 1) AND (db_port <= 65535)))` |
| Check | `ck_infra_db_status` | `CHECK (((db_status)::text = ANY ((ARRAY['not_checked'::character varying, 'ok'::character varying, 'failed'::character varying, 'unavailable'::character varying])::text[])))` |
| Check | `ck_infra_db_tls` | `CHECK (((db_tls_mode)::text = ANY ((ARRAY['require'::character varying, 'verify-ca'::character varying, 'verify-full'::character varying])::text[])))` |
| Check | `ck_infra_kms_arn` | `CHECK (((kms_key_arn)::text ~ '^arn:aws:kms:'::text))` |
| Check | `ck_infra_prefix` | `CHECK (((s3_prefix)::text !~ '(^//\.\.)'::text))` |
| Check | `ck_infra_role_arn` | `CHECK (((iam_role_arn)::text ~ '^arn:aws:iam::[0-9]{12}:role/.+'::text))` |
| Foreign key | `firm_infrastructure_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `firm_infrastructure_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `firm_infrastructure_aws_mode_not_null` | `NOT NULL aws_mode` |
| n | `firm_infrastructure_aws_status_not_null` | `NOT NULL aws_status` |
| n | `firm_infrastructure_created_at_not_null` | `NOT NULL created_at` |
| n | `firm_infrastructure_db_mode_not_null` | `NOT NULL db_mode` |
| n | `firm_infrastructure_db_status_not_null` | `NOT NULL db_status` |
| n | `firm_infrastructure_external_id_not_null` | `NOT NULL external_id` |
| n | `firm_infrastructure_infrastructure_id_not_null` | `NOT NULL infrastructure_id` |
| n | `firm_infrastructure_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `firm_infrastructure_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `firm_infrastructure_pkey` | `PRIMARY KEY (infrastructure_id)` |
| Unique | `uq_firm_infrastructure_external_id` | `UNIQUE (external_id)` |
| Unique | `uq_firm_infrastructure_tenant` | `UNIQUE (tenant_id)` |

#### `platform_schema.infrastructure_checks`

Live rows: **0**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `check_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `target` | character varying(10) | no |  |
| `check_name` | character varying(50) | no |  |
| `result` | character varying(10) | no |  |
| `detail` | text | yes |  |
| `checked_by` | uuid | yes |  |
| `checked_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_infra_checks_result` | `CHECK (((result)::text = ANY ((ARRAY['passed'::character varying, 'failed'::character varying, 'skipped'::character varying])::text[])))` |
| Check | `ck_infra_checks_target` | `CHECK (((target)::text = ANY ((ARRAY['database'::character varying, 'aws'::character varying])::text[])))` |
| Foreign key | `infrastructure_checks_checked_by_fkey` | `FOREIGN KEY (checked_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `infrastructure_checks_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `infrastructure_checks_check_id_not_null` | `NOT NULL check_id` |
| n | `infrastructure_checks_check_name_not_null` | `NOT NULL check_name` |
| n | `infrastructure_checks_checked_at_not_null` | `NOT NULL checked_at` |
| n | `infrastructure_checks_result_not_null` | `NOT NULL result` |
| n | `infrastructure_checks_target_not_null` | `NOT NULL target` |
| n | `infrastructure_checks_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `infrastructure_checks_pkey` | `PRIMARY KEY (check_id)` |
| Index | `ix_infrastructure_checks_tenant` | `btree (tenant_id, checked_at DESC)` |

### Schema `security_schema`

#### `security_schema.activity_logs`

Live rows: **868**. Written by: core/audit. Read by: clients, compliance, platform.

| Column | Type | Null | Default |
|---|---|---|---|
| `activity_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | yes |  |
| `entity_type` | character varying(50) | no |  |
| `entity_id` | uuid | no |  |
| `action` | character varying(20) | no |  |
| `old_values` | jsonb | yes |  |
| `new_values` | jsonb | yes |  |
| `ip_address` | inet | yes |  |
| `created_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `activity_logs_action_check` | `CHECK (((action)::text = ANY ((ARRAY['create'::character varying, 'update'::character varying, 'delete'::character varying, 'view'::character varying, 'status_change'::character varying])::text[])))` |
| Foreign key | `activity_logs_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `activity_logs_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `activity_logs_action_not_null` | `NOT NULL action` |
| n | `activity_logs_activity_id_not_null` | `NOT NULL activity_id` |
| n | `activity_logs_created_at_not_null` | `NOT NULL created_at` |
| n | `activity_logs_entity_id_not_null` | `NOT NULL entity_id` |
| n | `activity_logs_entity_type_not_null` | `NOT NULL entity_type` |
| n | `activity_logs_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `activity_logs_pkey` | `PRIMARY KEY (activity_id)` |
| Index | `ix_activity_entity` | `btree (entity_type, entity_id, created_at DESC)` |

#### `security_schema.audit_logs`

Live rows: **2**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `audit_log_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | yes |  |
| `entity_name` | character varying(100) | no |  |
| `entity_id` | uuid | yes |  |
| `action_type` | character varying(50) | no |  |
| `old_value` | jsonb | yes |  |
| `new_value` | jsonb | yes |  |
| `ip_address` | inet | yes |  |
| `device_info` | text | yes |  |
| `browser_info` | text | yes |  |
| `request_id` | character varying(100) | yes |  |
| `action_timestamp` | timestamp with time zone | no |  |
| `status` | character varying(30) | no |  |
| `created_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `updated_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `audit_logs_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_logs_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `audit_logs_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `audit_logs_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `audit_logs_action_timestamp_not_null` | `NOT NULL action_timestamp` |
| n | `audit_logs_action_type_not_null` | `NOT NULL action_type` |
| n | `audit_logs_audit_log_id_not_null` | `NOT NULL audit_log_id` |
| n | `audit_logs_created_at_not_null` | `NOT NULL created_at` |
| n | `audit_logs_entity_name_not_null` | `NOT NULL entity_name` |
| n | `audit_logs_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `audit_logs_row_version_not_null` | `NOT NULL row_version` |
| n | `audit_logs_status_not_null` | `NOT NULL status` |
| n | `audit_logs_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `audit_logs_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `audit_logs_pkey` | `PRIMARY KEY (audit_log_id)` |

### Schema `system_schema`

#### `system_schema.email_templates`

Live rows: **2**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `template_id` | uuid | no | next counter id |
| `tenant_id` | uuid | yes |  |
| `event_type` | character varying(100) | no |  |
| `subject` | character varying(500) | no |  |
| `body_html` | text | no |  |
| `variables` | jsonb | yes |  |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `email_templates_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `email_templates_body_html_not_null` | `NOT NULL body_html` |
| n | `email_templates_event_type_not_null` | `NOT NULL event_type` |
| n | `email_templates_is_active_not_null` | `NOT NULL is_active` |
| n | `email_templates_subject_not_null` | `NOT NULL subject` |
| n | `email_templates_template_id_not_null` | `NOT NULL template_id` |
| Primary key | `email_templates_pkey` | `PRIMARY KEY (template_id)` |

#### `system_schema.report_instances`

Live rows: **1**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `instance_id` | uuid | no | next counter id |
| `template_id` | uuid | no |  |
| `tenant_id` | uuid | no |  |
| `generated_by` | uuid | yes |  |
| `parameters` | jsonb | yes |  |
| `output_path` | text | yes |  |
| `status` | character varying(15) | no | 'queued'::character varying |
| `generated_at` | timestamp with time zone | yes |  |
| `document_id` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `report_instances_status_check` | `CHECK (((status)::text = ANY ((ARRAY['queued'::character varying, 'generating'::character varying, 'completed'::character varying, 'failed'::character varying])::text[])))` |
| Foreign key | `fk_report_instances_document` | `FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id)` |
| Foreign key | `report_instances_generated_by_fkey` | `FOREIGN KEY (generated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `report_instances_template_id_fkey` | `FOREIGN KEY (template_id) REFERENCES system_schema.report_templates(template_id)` |
| Foreign key | `report_instances_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `report_instances_instance_id_not_null` | `NOT NULL instance_id` |
| n | `report_instances_status_not_null` | `NOT NULL status` |
| n | `report_instances_template_id_not_null` | `NOT NULL template_id` |
| n | `report_instances_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `report_instances_pkey` | `PRIMARY KEY (instance_id)` |
| Index | `ix_report_instances_template` | `btree (template_id)` |

#### `system_schema.report_templates`

Live rows: **2**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `template_id` | uuid | no | next counter id |
| `tenant_id` | uuid | yes |  |
| `name` | character varying(255) | no |  |
| `report_type` | character varying(50) | no |  |
| `config` | jsonb | no | '{}'::jsonb |
| `is_system` | boolean | no | false |
| `created_by` | uuid | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `report_templates_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `report_templates_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `report_templates_config_not_null` | `NOT NULL config` |
| n | `report_templates_is_system_not_null` | `NOT NULL is_system` |
| n | `report_templates_name_not_null` | `NOT NULL name` |
| n | `report_templates_report_type_not_null` | `NOT NULL report_type` |
| n | `report_templates_template_id_not_null` | `NOT NULL template_id` |
| Primary key | `report_templates_pkey` | `PRIMARY KEY (template_id)` |

#### `system_schema.scheduled_jobs`

Live rows: **2**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `job_id` | uuid | no | next counter id |
| `tenant_id` | uuid | yes |  |
| `job_type` | character varying(100) | no |  |
| `cron_expression` | character varying(50) | no |  |
| `last_run_at` | timestamp with time zone | yes |  |
| `next_run_at` | timestamp with time zone | yes |  |
| `status` | character varying(15) | yes | 'active'::character varying |
| `config` | jsonb | yes | '{}'::jsonb |

| Rule | Name | Definition |
|---|---|---|
| Check | `scheduled_jobs_status_check` | `CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'paused'::character varying, 'failed'::character varying])::text[])))` |
| Foreign key | `scheduled_jobs_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `scheduled_jobs_cron_expression_not_null` | `NOT NULL cron_expression` |
| n | `scheduled_jobs_job_id_not_null` | `NOT NULL job_id` |
| n | `scheduled_jobs_job_type_not_null` | `NOT NULL job_type` |
| Primary key | `scheduled_jobs_pkey` | `PRIMARY KEY (job_id)` |

#### `system_schema.system_settings`

Live rows: **3**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `setting_id` | uuid | no | next counter id |
| `scope` | character varying(10) | no |  |
| `tenant_id` | uuid | yes |  |
| `key` | character varying(200) | no |  |
| `value` | jsonb | no |  |
| `updated_by` | uuid | yes |  |
| `updated_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `system_settings_scope_check` | `CHECK (((scope)::text = ANY ((ARRAY['global'::character varying, 'firm'::character varying])::text[])))` |
| Foreign key | `system_settings_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `system_settings_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `system_settings_key_not_null` | `NOT NULL key` |
| n | `system_settings_scope_not_null` | `NOT NULL scope` |
| n | `system_settings_setting_id_not_null` | `NOT NULL setting_id` |
| n | `system_settings_updated_at_not_null` | `NOT NULL updated_at` |
| n | `system_settings_value_not_null` | `NOT NULL value` |
| Primary key | `system_settings_pkey` | `PRIMARY KEY (setting_id)` |
| Index | `uq_system_settings` | `btree (scope, COALESCE(tenant_id, '00000000-0000-0000-0000-000000000000'::uuid), key)` (unique) |

### Schema `workflow_schema`

#### `workflow_schema.approval_requests`

Live rows: **3**. Written by: planner. Read by: planner.

| Column | Type | Null | Default |
|---|---|---|---|
| `approval_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `approval_type` | character varying(40) | no |  |
| `entity_type` | character varying(50) | yes |  |
| `entity_id` | uuid | yes |  |
| `target_user_id` | uuid | yes |  |
| `requested_by` | uuid | no |  |
| `payload` | jsonb | no | '{}'::jsonb |
| `status` | character varying(15) | no | 'pending'::character varying |
| `reject_reason` | text | yes |  |
| `resolved_by` | uuid | yes |  |
| `resolved_at` | timestamp with time zone | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |

| Rule | Name | Definition |
|---|---|---|
| Check | `approval_requests_status_check` | `CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'approved'::character varying, 'rejected'::character varying, 'cancelled'::character varying])::text[])))` |
| Foreign key | `approval_requests_requested_by_fkey` | `FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `approval_requests_resolved_by_fkey` | `FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `approval_requests_target_user_id_fkey` | `FOREIGN KEY (target_user_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `approval_requests_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `approval_requests_approval_id_not_null` | `NOT NULL approval_id` |
| n | `approval_requests_approval_type_not_null` | `NOT NULL approval_type` |
| n | `approval_requests_created_at_not_null` | `NOT NULL created_at` |
| n | `approval_requests_payload_not_null` | `NOT NULL payload` |
| n | `approval_requests_requested_by_not_null` | `NOT NULL requested_by` |
| n | `approval_requests_row_version_not_null` | `NOT NULL row_version` |
| n | `approval_requests_status_not_null` | `NOT NULL status` |
| n | `approval_requests_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `approval_requests_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `approval_requests_pkey` | `PRIMARY KEY (approval_id)` |

#### `workflow_schema.calendar_event_shares`

Live rows: **7**. Written by: planner. Read by: planner.

| Column | Type | Null | Default |
|---|---|---|---|
| `share_id` | uuid | no | next counter id |
| `event_id` | uuid | no |  |
| `user_id` | uuid | no |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `calendar_event_shares_event_id_fkey` | `FOREIGN KEY (event_id) REFERENCES workflow_schema.calendar_events(event_id)` |
| Foreign key | `calendar_event_shares_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `calendar_event_shares_event_id_not_null` | `NOT NULL event_id` |
| n | `calendar_event_shares_share_id_not_null` | `NOT NULL share_id` |
| n | `calendar_event_shares_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `calendar_event_shares_pkey` | `PRIMARY KEY (share_id)` |
| Unique | `uq_calendar_event_shares` | `UNIQUE (event_id, user_id)` |
| Index | `ix_calendar_shares_user` | `btree (user_id)` |

#### `workflow_schema.calendar_events`

Live rows: **5**. Written by: planner. Read by: planner.

| Column | Type | Null | Default |
|---|---|---|---|
| `event_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `owner_user_id` | uuid | no |  |
| `title` | character varying(255) | no |  |
| `description` | text | yes |  |
| `event_date` | date | no |  |
| `start_time` | time without time zone | yes |  |
| `end_time` | time without time zone | yes |  |
| `event_type` | character varying(30) | no |  |
| `remind_minutes` | integer | no | 30 |
| `is_completed` | boolean | no | false |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `calendar_events_owner_user_id_fkey` | `FOREIGN KEY (owner_user_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `calendar_events_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `calendar_events_created_at_not_null` | `NOT NULL created_at` |
| n | `calendar_events_event_date_not_null` | `NOT NULL event_date` |
| n | `calendar_events_event_id_not_null` | `NOT NULL event_id` |
| n | `calendar_events_event_type_not_null` | `NOT NULL event_type` |
| n | `calendar_events_is_completed_not_null` | `NOT NULL is_completed` |
| n | `calendar_events_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `calendar_events_owner_user_id_not_null` | `NOT NULL owner_user_id` |
| n | `calendar_events_remind_minutes_not_null` | `NOT NULL remind_minutes` |
| n | `calendar_events_row_version_not_null` | `NOT NULL row_version` |
| n | `calendar_events_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `calendar_events_title_not_null` | `NOT NULL title` |
| n | `calendar_events_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `calendar_events_pkey` | `PRIMARY KEY (event_id)` |
| Index | `ix_calendar_owner_date` | `btree (owner_user_id, event_date) WHERE (is_deleted = false)` |

#### `workflow_schema.checklist_assignees`

Live rows: **5**. Written by: planner. Read by: planner.

| Column | Type | Null | Default |
|---|---|---|---|
| `checklist_id` | uuid | no |  |
| `user_id` | uuid | no |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `checklist_assignees_checklist_id_fkey` | `FOREIGN KEY (checklist_id) REFERENCES workflow_schema.checklists(checklist_id)` |
| Foreign key | `checklist_assignees_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `checklist_assignees_checklist_id_not_null` | `NOT NULL checklist_id` |
| n | `checklist_assignees_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `checklist_assignees_pkey` | `PRIMARY KEY (checklist_id, user_id)` |

#### `workflow_schema.checklist_items`

Live rows: **6**. Written by: planner. Read by: planner.

| Column | Type | Null | Default |
|---|---|---|---|
| `item_id` | uuid | no | next counter id |
| `sub_head_id` | uuid | no |  |
| `label` | character varying(500) | no |  |
| `sort_order` | smallint | no | 0 |
| `is_done` | boolean | no | false |
| `done_by` | uuid | yes |  |
| `done_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `checklist_items_done_by_fkey` | `FOREIGN KEY (done_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `checklist_items_sub_head_id_fkey` | `FOREIGN KEY (sub_head_id) REFERENCES workflow_schema.checklist_sub_heads(sub_head_id)` |
| n | `checklist_items_is_done_not_null` | `NOT NULL is_done` |
| n | `checklist_items_item_id_not_null` | `NOT NULL item_id` |
| n | `checklist_items_label_not_null` | `NOT NULL label` |
| n | `checklist_items_sort_order_not_null` | `NOT NULL sort_order` |
| n | `checklist_items_sub_head_id_not_null` | `NOT NULL sub_head_id` |
| Primary key | `checklist_items_pkey` | `PRIMARY KEY (item_id)` |
| Index | `ix_checklist_items_sub_head` | `btree (sub_head_id)` |

#### `workflow_schema.checklist_sub_heads`

Live rows: **3**. Written by: planner. Read by: planner.

| Column | Type | Null | Default |
|---|---|---|---|
| `sub_head_id` | uuid | no | next counter id |
| `checklist_id` | uuid | no |  |
| `title` | character varying(255) | no |  |
| `sort_order` | smallint | no | 0 |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `checklist_sub_heads_checklist_id_fkey` | `FOREIGN KEY (checklist_id) REFERENCES workflow_schema.checklists(checklist_id)` |
| n | `checklist_sub_heads_checklist_id_not_null` | `NOT NULL checklist_id` |
| n | `checklist_sub_heads_sort_order_not_null` | `NOT NULL sort_order` |
| n | `checklist_sub_heads_sub_head_id_not_null` | `NOT NULL sub_head_id` |
| n | `checklist_sub_heads_title_not_null` | `NOT NULL title` |
| Primary key | `checklist_sub_heads_pkey` | `PRIMARY KEY (sub_head_id)` |
| Index | `ix_checklist_sub_heads_checklist` | `btree (checklist_id)` |

#### `workflow_schema.checklists`

Live rows: **2**. Written by: planner. Read by: planner.

| Column | Type | Null | Default |
|---|---|---|---|
| `checklist_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | yes |  |
| `task_id` | uuid | yes |  |
| `scope` | character varying(15) | no |  |
| `title` | character varying(255) | no |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `created_by` | uuid | no |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `checklists_scope_check` | `CHECK (((scope)::text = ANY ((ARRAY['custom'::character varying, 'work_item'::character varying])::text[])))` |
| Foreign key | `checklists_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `checklists_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `checklists_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| Foreign key | `checklists_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `fk_checklists_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| n | `checklists_checklist_id_not_null` | `NOT NULL checklist_id` |
| n | `checklists_created_at_not_null` | `NOT NULL created_at` |
| n | `checklists_created_by_not_null` | `NOT NULL created_by` |
| n | `checklists_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `checklists_row_version_not_null` | `NOT NULL row_version` |
| n | `checklists_scope_not_null` | `NOT NULL scope` |
| n | `checklists_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `checklists_title_not_null` | `NOT NULL title` |
| n | `checklists_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `checklists_pkey` | `PRIMARY KEY (checklist_id)` |
| Index | `ix_checklists_organization` | `btree (organization_id)` |
| Index | `ix_checklists_task` | `btree (task_id)` |

#### `workflow_schema.comments`

Live rows: **2**. Written by: workcenter. Read by: workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `comment_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `entity_type` | character varying(50) | no |  |
| `entity_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `content` | text | no |  |
| `is_resolved` | boolean | no | false |
| `parent_comment_id` | uuid | yes |  |
| `row_version` | integer | no | 1 |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `comments_parent_comment_id_fkey` | `FOREIGN KEY (parent_comment_id) REFERENCES workflow_schema.comments(comment_id)` |
| Foreign key | `comments_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `comments_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `comments_comment_id_not_null` | `NOT NULL comment_id` |
| n | `comments_content_not_null` | `NOT NULL content` |
| n | `comments_created_at_not_null` | `NOT NULL created_at` |
| n | `comments_entity_id_not_null` | `NOT NULL entity_id` |
| n | `comments_entity_type_not_null` | `NOT NULL entity_type` |
| n | `comments_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `comments_is_resolved_not_null` | `NOT NULL is_resolved` |
| n | `comments_row_version_not_null` | `NOT NULL row_version` |
| n | `comments_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `comments_updated_at_not_null` | `NOT NULL updated_at` |
| n | `comments_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `comments_pkey` | `PRIMARY KEY (comment_id)` |
| Index | `ix_comments_parent_comment` | `btree (parent_comment_id)` |

#### `workflow_schema.notification_preferences`

Live rows: **42**. Written by: —. Read by: —. **Not used by the application code** (reserved, or filled only by a trigger or the sample data).

| Column | Type | Null | Default |
|---|---|---|---|
| `preference_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `event_type` | character varying(50) | no |  |
| `channel` | character varying(15) | no |  |
| `is_enabled` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Check | `notification_preferences_channel_check` | `CHECK (((channel)::text = ANY ((ARRAY['in_app'::character varying, 'email'::character varying, 'sms'::character varying, 'whatsapp'::character varying])::text[])))` |
| Foreign key | `notification_preferences_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `notification_preferences_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `notification_preferences_channel_not_null` | `NOT NULL channel` |
| n | `notification_preferences_event_type_not_null` | `NOT NULL event_type` |
| n | `notification_preferences_is_enabled_not_null` | `NOT NULL is_enabled` |
| n | `notification_preferences_preference_id_not_null` | `NOT NULL preference_id` |
| n | `notification_preferences_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `notification_preferences_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `notification_preferences_pkey` | `PRIMARY KEY (preference_id)` |
| Index | `uq_notification_prefs` | `btree (user_id, event_type, channel)` (unique) |

#### `workflow_schema.notifications`

Live rows: **15**. Written by: alerts. Read by: alerts.

| Column | Type | Null | Default |
|---|---|---|---|
| `notification_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | yes |  |
| `branch_id` | uuid | yes |  |
| `user_id` | uuid | yes |  |
| `notification_type` | character varying(50) | no |  |
| `channel` | character varying(20) | no |  |
| `subject` | character varying(255) | yes |  |
| `message_body` | text | no |  |
| `reference_entity` | character varying(100) | yes |  |
| `reference_id` | uuid | yes |  |
| `scheduled_at` | timestamp with time zone | yes |  |
| `sent_at` | timestamp with time zone | yes |  |
| `delivery_status` | character varying(30) | no |  |
| `delivery_response` | text | yes |  |
| `retry_count` | integer | no |  |
| `is_read` | boolean | no |  |
| `read_at` | timestamp with time zone | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |
| `updated_at` | timestamp with time zone | no | now() |
| `is_active` | boolean | no | true |
| `severity` | character varying(10) | no | 'info'::character varying |

| Rule | Name | Definition |
|---|---|---|
| Check | `ck_notifications_severity` | `CHECK (((severity)::text = ANY ((ARRAY['info'::character varying, 'warning'::character varying, 'danger'::character varying])::text[])))` |
| Foreign key | `fk_notifications_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_notifications_client_of_firm` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `notifications_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `notifications_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `notifications_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `notifications_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `notifications_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `notifications_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `notifications_channel_not_null` | `NOT NULL channel` |
| n | `notifications_created_at_not_null` | `NOT NULL created_at` |
| n | `notifications_delivery_status_not_null` | `NOT NULL delivery_status` |
| n | `notifications_is_active_not_null` | `NOT NULL is_active` |
| n | `notifications_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `notifications_is_read_not_null` | `NOT NULL is_read` |
| n | `notifications_message_body_not_null` | `NOT NULL message_body` |
| n | `notifications_notification_id_not_null` | `NOT NULL notification_id` |
| n | `notifications_notification_type_not_null` | `NOT NULL notification_type` |
| n | `notifications_retry_count_not_null` | `NOT NULL retry_count` |
| n | `notifications_row_version_not_null` | `NOT NULL row_version` |
| n | `notifications_severity_not_null` | `NOT NULL severity` |
| n | `notifications_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `notifications_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `notifications_pkey` | `PRIMARY KEY (notification_id)` |
| Index | `ix_notifications_organization` | `btree (organization_id)` |
| Index | `ix_notifications_user_read` | `btree (user_id, is_read, created_at DESC) WHERE (is_deleted = false)` |

#### `workflow_schema.pending_actions`

Live rows: **3**. Written by: workcenter. Read by: workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `action_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `action_type` | character varying(30) | no |  |
| `task_id` | uuid | yes |  |
| `requested_by` | uuid | yes |  |
| `assigned_to` | uuid | yes |  |
| `note` | text | yes |  |
| `new_date` | date | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `resolved_at` | timestamp with time zone | yes |  |
| `resolved_by` | uuid | yes |  |
| `row_version` | integer | no | 1 |
| `is_active` | boolean | no | true |

| Rule | Name | Definition |
|---|---|---|
| Check | `pending_actions_action_type_check` | `CHECK (((action_type)::text = ANY ((ARRAY['in_review'::character varying, 'extension_request'::character varying, 'doc_request'::character varying, 'query'::character varying])::text[])))` |
| Foreign key | `pending_actions_assigned_to_fkey` | `FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id)` |
| Foreign key | `pending_actions_requested_by_fkey` | `FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `pending_actions_resolved_by_fkey` | `FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `pending_actions_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| Foreign key | `pending_actions_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `pending_actions_action_id_not_null` | `NOT NULL action_id` |
| n | `pending_actions_action_type_not_null` | `NOT NULL action_type` |
| n | `pending_actions_created_at_not_null` | `NOT NULL created_at` |
| n | `pending_actions_is_active_not_null` | `NOT NULL is_active` |
| n | `pending_actions_row_version_not_null` | `NOT NULL row_version` |
| n | `pending_actions_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `pending_actions_pkey` | `PRIMARY KEY (action_id)` |
| Index | `ix_pending_actions_task` | `btree (task_id)` |

#### `workflow_schema.personal_items`

Live rows: **6**. Written by: planner. Read by: planner.

| Column | Type | Null | Default |
|---|---|---|---|
| `personal_item_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `owner_user_id` | uuid | no |  |
| `item_kind` | character varying(20) | no |  |
| `title` | character varying(255) | no |  |
| `detail` | text | yes |  |
| `item_at` | timestamp with time zone | no | now() |
| `row_version` | integer | no | 1 |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `personal_items_item_kind_check` | `CHECK (((item_kind)::text = ANY ((ARRAY['task'::character varying, 'reminder'::character varying, 'meeting'::character varying, 'communication'::character varying, 'document'::character varying, 'alert'::character varying])::text[])))` |
| Foreign key | `personal_items_owner_user_id_fkey` | `FOREIGN KEY (owner_user_id) REFERENCES core_schema.users(user_id)` |
| Foreign key | `personal_items_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `personal_items_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `personal_items_item_at_not_null` | `NOT NULL item_at` |
| n | `personal_items_item_kind_not_null` | `NOT NULL item_kind` |
| n | `personal_items_owner_user_id_not_null` | `NOT NULL owner_user_id` |
| n | `personal_items_personal_item_id_not_null` | `NOT NULL personal_item_id` |
| n | `personal_items_row_version_not_null` | `NOT NULL row_version` |
| n | `personal_items_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `personal_items_title_not_null` | `NOT NULL title` |
| Primary key | `personal_items_pkey` | `PRIMARY KEY (personal_item_id)` |

#### `workflow_schema.queries`

Live rows: **2**. Written by: workcenter. Read by: workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `query_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `task_id` | uuid | no |  |
| `raised_by` | uuid | no |  |
| `assigned_to` | uuid | yes |  |
| `question` | text | no |  |
| `response` | text | yes |  |
| `status` | character varying(10) | no | 'open'::character varying |
| `raised_at` | timestamp with time zone | no | now() |
| `resolved_at` | timestamp with time zone | yes |  |
| `row_version` | integer | no | 1 |

| Rule | Name | Definition |
|---|---|---|
| Check | `queries_status_check` | `CHECK (((status)::text = ANY ((ARRAY['open'::character varying, 'resolved'::character varying])::text[])))` |
| Foreign key | `queries_assigned_to_fkey` | `FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id)` |
| Foreign key | `queries_raised_by_fkey` | `FOREIGN KEY (raised_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `queries_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| Foreign key | `queries_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| n | `queries_query_id_not_null` | `NOT NULL query_id` |
| n | `queries_question_not_null` | `NOT NULL question` |
| n | `queries_raised_at_not_null` | `NOT NULL raised_at` |
| n | `queries_raised_by_not_null` | `NOT NULL raised_by` |
| n | `queries_row_version_not_null` | `NOT NULL row_version` |
| n | `queries_status_not_null` | `NOT NULL status` |
| n | `queries_task_id_not_null` | `NOT NULL task_id` |
| n | `queries_tenant_id_not_null` | `NOT NULL tenant_id` |
| Primary key | `queries_pkey` | `PRIMARY KEY (query_id)` |
| Index | `ix_queries_task` | `btree (task_id)` |

#### `workflow_schema.task_assignees`

Live rows: **7**. Written by: tasks, workcenter. Read by: users, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `task_assignee_id` | uuid | no | next counter id |
| `task_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `is_lead` | boolean | no | false |
| `assigned_by` | uuid | yes |  |
| `assigned_at` | timestamp with time zone | no | now() |
| `removed_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `task_assignees_assigned_by_fkey` | `FOREIGN KEY (assigned_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `task_assignees_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| Foreign key | `task_assignees_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `task_assignees_assigned_at_not_null` | `NOT NULL assigned_at` |
| n | `task_assignees_is_lead_not_null` | `NOT NULL is_lead` |
| n | `task_assignees_task_assignee_id_not_null` | `NOT NULL task_assignee_id` |
| n | `task_assignees_task_id_not_null` | `NOT NULL task_id` |
| n | `task_assignees_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `task_assignees_pkey` | `PRIMARY KEY (task_assignee_id)` |
| Index | `ix_task_assignees_user` | `btree (user_id) WHERE (removed_at IS NULL)` |
| Index | `uq_task_assignees_active` | `btree (task_id, user_id) WHERE (removed_at IS NULL)` (unique) |
| Index | `uq_task_assignees_one_lead` | `btree (task_id) WHERE (is_lead AND (removed_at IS NULL))` (unique) |

#### `workflow_schema.task_extension_requests`

Live rows: **1**. Written by: workcenter. Read by: —.

| Column | Type | Null | Default |
|---|---|---|---|
| `request_id` | uuid | no | next counter id |
| `task_id` | uuid | no |  |
| `requested_by` | uuid | no |  |
| `original_due_date` | date | no |  |
| `proposed_due_date` | date | no |  |
| `reason` | text | no |  |
| `status` | character varying(10) | no | 'pending'::character varying |
| `resolved_by` | uuid | yes |  |
| `resolved_at` | timestamp with time zone | yes |  |
| `resolution_note` | text | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Check | `task_extension_requests_status_check` | `CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'approved'::character varying, 'rejected'::character varying])::text[])))` |
| Foreign key | `task_extension_requests_requested_by_fkey` | `FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `task_extension_requests_resolved_by_fkey` | `FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `task_extension_requests_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| n | `task_extension_requests_original_due_date_not_null` | `NOT NULL original_due_date` |
| n | `task_extension_requests_proposed_due_date_not_null` | `NOT NULL proposed_due_date` |
| n | `task_extension_requests_reason_not_null` | `NOT NULL reason` |
| n | `task_extension_requests_request_id_not_null` | `NOT NULL request_id` |
| n | `task_extension_requests_requested_by_not_null` | `NOT NULL requested_by` |
| n | `task_extension_requests_status_not_null` | `NOT NULL status` |
| n | `task_extension_requests_task_id_not_null` | `NOT NULL task_id` |
| Primary key | `task_extension_requests_pkey` | `PRIMARY KEY (request_id)` |
| Index | `ix_task_extension_requests_task` | `btree (task_id)` |

#### `workflow_schema.task_reminders`

Live rows: **2**. Written by: workcenter. Read by: workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `reminder_id` | uuid | no | next counter id |
| `task_id` | uuid | no |  |
| `user_id` | uuid | no |  |
| `remind_at` | timestamp with time zone | no |  |
| `note` | text | yes |  |
| `is_sent` | boolean | no | false |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `task_reminders_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| Foreign key | `task_reminders_user_id_fkey` | `FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id)` |
| n | `task_reminders_is_sent_not_null` | `NOT NULL is_sent` |
| n | `task_reminders_remind_at_not_null` | `NOT NULL remind_at` |
| n | `task_reminders_reminder_id_not_null` | `NOT NULL reminder_id` |
| n | `task_reminders_task_id_not_null` | `NOT NULL task_id` |
| n | `task_reminders_user_id_not_null` | `NOT NULL user_id` |
| Primary key | `task_reminders_pkey` | `PRIMARY KEY (reminder_id)` |
| Index | `ix_task_reminders_task` | `btree (task_id)` |

#### `workflow_schema.task_status_history`

Live rows: **7**. Written by: tasks, workcenter. Read by: —.

| Column | Type | Null | Default |
|---|---|---|---|
| `history_id` | uuid | no | next counter id |
| `task_id` | uuid | no |  |
| `from_status` | character varying(50) | yes |  |
| `to_status` | character varying(50) | no |  |
| `changed_by` | uuid | yes |  |
| `changed_at` | timestamp with time zone | no | now() |
| `note` | text | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `task_status_history_changed_by_fkey` | `FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `task_status_history_task_id_fkey` | `FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id)` |
| n | `task_status_history_changed_at_not_null` | `NOT NULL changed_at` |
| n | `task_status_history_history_id_not_null` | `NOT NULL history_id` |
| n | `task_status_history_task_id_not_null` | `NOT NULL task_id` |
| n | `task_status_history_to_status_not_null` | `NOT NULL to_status` |
| Primary key | `task_status_history_pkey` | `PRIMARY KEY (history_id)` |
| Index | `ix_task_status_history_task` | `btree (task_id)` |

#### `workflow_schema.tasks`

Live rows: **6**. Written by: tasks, workcenter. Read by: compliance, dashboard, planner, script store_sample_files.py, tasks, users, workcenter.

| Column | Type | Null | Default |
|---|---|---|---|
| `task_id` | uuid | no | next counter id |
| `tenant_id` | uuid | no |  |
| `organization_id` | uuid | yes |  |
| `branch_id` | uuid | yes |  |
| `audit_engagement_id` | uuid | yes |  |
| `task_code` | character varying(50) | no |  |
| `task_title` | character varying(255) | no |  |
| `task_description` | text | yes |  |
| `task_type` | character varying(50) | no |  |
| `task_category` | character varying(50) | yes |  |
| `task_source` | character varying(50) | yes |  |
| `assignee_type` | character varying(30) | yes |  |
| `priority` | character varying(20) | no |  |
| `assigned_to` | uuid | yes |  |
| `assigned_by` | uuid | yes |  |
| `assigned_at` | timestamp with time zone | yes |  |
| `start_date` | date | yes |  |
| `due_date` | date | yes |  |
| `due_time` | timestamp with time zone | yes |  |
| `reminder_date` | timestamp with time zone | yes |  |
| `completed_date` | date | yes |  |
| `completed_at` | timestamp with time zone | yes |  |
| `escalation_required` | boolean | no |  |
| `escalation_level` | integer | yes |  |
| `escalated_to` | uuid | yes |  |
| `escalated_at` | timestamp with time zone | yes |  |
| `workflow_data` | jsonb | yes |  |
| `status` | character varying(30) | no |  |
| `completion_percentage` | numeric(5,2) | no |  |
| `remarks` | text | yes |  |
| `created_at` | timestamp with time zone | no | now() |
| `updated_at` | timestamp with time zone | no | now() |
| `created_by` | uuid | yes |  |
| `updated_by` | uuid | yes |  |
| `is_active` | boolean | no |  |
| `row_version` | integer | no | 1 |
| `is_deleted` | boolean | no | false |
| `deleted_at` | timestamp with time zone | yes |  |

| Rule | Name | Definition |
|---|---|---|
| Foreign key | `fk_tasks_branch_of_client` | `FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id)` |
| Foreign key | `fk_tasks_org_tenant` | `FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id)` |
| Foreign key | `tasks_assigned_by_fkey` | `FOREIGN KEY (assigned_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `tasks_assigned_to_fkey` | `FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id)` |
| Foreign key | `tasks_audit_engagement_id_fkey` | `FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id)` |
| Foreign key | `tasks_branch_id_fkey` | `FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id)` |
| Foreign key | `tasks_created_by_fkey` | `FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id)` |
| Foreign key | `tasks_escalated_to_fkey` | `FOREIGN KEY (escalated_to) REFERENCES core_schema.users(user_id)` |
| Foreign key | `tasks_organization_id_fkey` | `FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id)` |
| Foreign key | `tasks_tenant_id_fkey` | `FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id)` |
| Foreign key | `tasks_updated_by_fkey` | `FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id)` |
| n | `tasks_completion_percentage_not_null` | `NOT NULL completion_percentage` |
| n | `tasks_created_at_not_null` | `NOT NULL created_at` |
| n | `tasks_escalation_required_not_null` | `NOT NULL escalation_required` |
| n | `tasks_is_active_not_null` | `NOT NULL is_active` |
| n | `tasks_is_deleted_not_null` | `NOT NULL is_deleted` |
| n | `tasks_priority_not_null` | `NOT NULL priority` |
| n | `tasks_row_version_not_null` | `NOT NULL row_version` |
| n | `tasks_status_not_null` | `NOT NULL status` |
| n | `tasks_task_code_not_null` | `NOT NULL task_code` |
| n | `tasks_task_id_not_null` | `NOT NULL task_id` |
| n | `tasks_task_title_not_null` | `NOT NULL task_title` |
| n | `tasks_task_type_not_null` | `NOT NULL task_type` |
| n | `tasks_tenant_id_not_null` | `NOT NULL tenant_id` |
| n | `tasks_updated_at_not_null` | `NOT NULL updated_at` |
| Primary key | `tasks_pkey` | `PRIMARY KEY (task_id)` |
| Unique | `uq_tasks_task_code` | `UNIQUE (task_code)` |
| Index | `ix_tasks_assigned_status` | `btree (assigned_to, status) WHERE (is_deleted = false)` |
| Index | `ix_tasks_audit_engagement` | `btree (audit_engagement_id)` |
| Index | `ix_tasks_organization` | `btree (organization_id) WHERE (is_deleted = false)` |
| Index | `ix_tasks_tenant_status_due` | `btree (tenant_id, status, due_date) WHERE (is_deleted = false)` |
| Index | `uq_tasks_tenant_code` | `btree (tenant_id, task_code) WHERE (is_deleted = false)` (unique) |

## 5. Functions

| Function | Arguments | Returns |
|---|---|---|
| `communication_schema.fn_participants_max_two` | — | trigger |
| `core_schema.fn_tenant_status_sync` | — | trigger |
| `core_schema.give_role_id` | — | trigger |
| `core_schema.next_id` | counter regclass | uuid |
| `platform_schema.fn_firm_infrastructure_default` | — | trigger |

## 6. Tables the application does not use

25 tables exist but no application code reads or writes them. They are kept (removing a table is a deletion and needs its own approval). Some are filled by a trigger or by the sample data, or are reserved for later steps (A7 infrastructure).

| Table | Live rows |
|---|---|
| `audit_schema.audit_clause_responses` | 3 |
| `audit_schema.audit_templates` | 2 |
| `audit_schema.custom_audit_clauses` | 1 |
| `audit_schema.organization_clause_configurations` | 1 |
| `compliance_schema.compliance_master` | 8 |
| `compliance_schema.gst_challans` | 1 |
| `compliance_schema.gst_tds_challans` | 1 |
| `compliance_schema.hsn_sac_master` | 6 |
| `compliance_schema.organization_filing_configurations` | 11 |
| `compliance_schema.tds_section_master` | 7 |
| `compliance_schema.tds_transactions` | 7 |
| `core_schema.client_notes` | 2 |
| `core_schema.key_management_persons` | 5 |
| `document_schema.document_folders` | 3 |
| `notice_schema.notice_responses` | 1 |
| `notice_schema.notice_workflow_history` | 6 |
| `platform_schema.firm_infrastructure` | 3 |
| `platform_schema.infrastructure_checks` | 0 |
| `security_schema.audit_logs` | 2 |
| `system_schema.email_templates` | 2 |
| `system_schema.report_instances` | 1 |
| `system_schema.report_templates` | 2 |
| `system_schema.scheduled_jobs` | 2 |
| `system_schema.system_settings` | 3 |
| `workflow_schema.notification_preferences` | 42 |

Column `core_schema.roles.permissions` (jsonb) is also never used by the code; screen rights live in `core_schema.user_permissions`.

## 7. Migrations and rollback

Applied in this order by `backend/scripts/apply_migrations.sh`; `database/full/AuditLens_Create_All.sql` is the same result in one file (checked identical by `build_create_all.sh`).

| # | File | First line | Rollback file |
|---|---|---|---|
| 1 | `000_schemas.sql` | Step 1: Bootstrap schemas (optional if using Create_All_Tables.sql — it includes this) | — |
| 2 | `010_baseline_tables.sql` | Audit Lens — Create All Tables (schemas + tables in one file) | — |
| 3 | `040_indexes_M012_run_outside_transaction.sql` | ===================================================================== | — |
| 4 | `050_gst_tds_audit_M016.sql` | ===================================================================== | — |
| 5 | `060_file_storage_M017.sql` | ===================================================================== | — |
| 6 | `070_mapping_rules_M018.sql` | ===================================================================== | — |
| 7 | `080_article_reports_to_ca_M019.sql` | ===================================================================== | — |
| 8 | `090_simple_ids_M020.sql` | ===================================================================== | — |
| 9 | `100_checklist_notes_M021.sql` | M021: the audit checklist keeps three notes next to each answer: papers obtained, where they are filed, and remarks. | — |
| 10 | `110_role_ids_M022.sql` | ===================================================================== | — |
| 11 | `120_financial_years_M023.sql` | ===================================================================== | `M023_rollback.sql` |
| 12 | `130_communication_M024.sql` | ===================================================================== | `M024_rollback.sql` |
| 13 | `140_platform_M025.sql` | ===================================================================== | `M025_rollback.sql` |
| 14 | `150_mfa_M026.sql` | ===================================================================== | `M026_rollback.sql` |

## 8. Check of this document

| Check | How | Result |
|---|---|---|
| All tables | catalogue of a database built from Create_All (copy) | 111 tables, 1780 columns, 445 foreign keys |
| Same as live | live catalogue compared with the copy | live = the same 110 tables; `core_schema.user_mfa` (M026) not live yet |
| Row counts | exact `count(*)` per table on live, read only | 1,973 rows |
| Flow maps | each column name and type looked up in the catalogue by the generator (an unknown column stops it) | all found |
| Who uses each table | the SQL text of the backend code and scripts | see section 4 and 6 |
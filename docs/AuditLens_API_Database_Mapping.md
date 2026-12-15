# AuditLens — API ↔ Database Mapping

> **IDs in the API (12 Dec 2026):** the API shows and accepts every id as a plain number (`"5"`). The database keeps the stored form `00000000-0000-0000-0000-000000000005` (counter per table, M020). The translation is only in `backend/app/core/ids.py`. The OpenAPI page still says `uuid`; numbers and the long form are both accepted.


**Verification level.** FE side (endpoint, method, payload types, consumers) is read directly from `shared/api/*.ts`, `shared/types/index.ts` and the consuming components. **The backend → database stage is UNVERIFIED for every row** (no backend/API spec was supplied; the Postman collection in Downloads belongs to a different project — a school system — and was excluded). "Database operations" below are the operations the *DB structure would need to support*, not behaviour confirmed in code.

Chain: UI → form state → validation → API payload → *(backend — unverified)* → DB → API response → UI state.
`mock?` = routed through `USE_MOCK` toggle (`VITE_USE_MOCK==='true'` bypasses HTTP entirely).

| # | Method + endpoint | Request (FE type) | Response (FE type) | Consumers | mock? | DB tables involved | Expected DB operations | Gaps / uncertainty |
|---|---|---|---|---|---|---|---|---|
| 1 | POST `/auth/login` | `{email, password}` | `{access_token}` | LoginPage | yes | users, roles, user_sessions | SELECT user by email (global unique), verify `password_hash`, INSERT session, UPDATE `last_login_at`, `failed_login_attempts` | token/hash policy unverified; refresh token stored raw (C-03) |
| 2 | POST `/auth/refresh` | cookie / none (client.ts interceptor, queue on 401) | new access token | axios interceptor | no | user_sessions | SELECT by refresh token, check `expires_at`/`revoked_at`, rotate | rotation unverified |
| 3 | POST `/auth/logout` | – | – | TopBar, MobileNav | yes | user_sessions | UPDATE `revoked_at`, `is_active=false` | |
| 4 | GET `/auth/me` | – | `User` | LoginPage, bootstrap | yes | users, roles, user_permissions, user_organizations (A-01) | SELECT user + role + permissions + primary client link | `client_id` has no source until A-01; `last_active` approximated |
| 5 | POST `/auth/seed-demo` | – | `{message, users[]}` | LoginPage (demo button) | yes | tenants, roles, users | INSERT seed rows | seed content = data task, not schema |
| 6 | GET `/users` | – | `User[]` | UsersPage | **no (usersApi has no mock)** | users, roles, user_permissions | SELECT by tenant | tenant scoping unverified |
| 7 | GET `/users/{id}` | id:number | `User` | — | no | users… | SELECT | id is `number` in FE vs UUID (D10) |
| 8 | POST `/users` | `Partial<User> & {password}` + `emergency_name`,`emergency_phone` | `User` | UsersPage (super admin only; others → approval store) | no | users, roles, user_permissions | INSERT user (split `full_name` → first/last; hash password; `role` code→`role_id`) | `mobile NOT NULL` (A-03); emergency cols (A-02); Role select not wired in FE → role always `article` |
| 9 | PATCH `/users/{id}` | `Partial<User>` | `User` | — | no | users | UPDATE | optimistic `row_version` use unverified |
| 10 | DELETE `/users/{id}` | – | – | UsersPage | no | users | soft delete (`is_deleted`, `deleted_at`) | Design doc: admins never delete users — rule enforcement is backend/permission |
| 11 | PUT `/users/{id}/permissions` | `PermissionOverride[]` `{screen, can_view, can_create, can_edit, can_delete}` | `PermissionOverride[]` | UsersPage | no | user_permissions | replace set (DELETE+INSERT or upsert on `(user_id, screen)`) | `can_create` missing and no unique (A-04) |
| 12 | GET `/clients` | – | `Client[]` | ClientsPage, GST, ComplianceShell(orphan) | yes | organizations, organization_addresses, gst_registrations, users | SELECT with joins; `gstin` = one of many | `gstin` primary undefined; `gst_enabled/..` columns (A-07) |
| 13 | POST `/clients` | `Partial<Client>` | `Client` | **no caller** (onboarding wizard does not call it) | yes | organizations (+ addresses, contacts, branches, registrations, gst_registrations, tds_configurations, portal_credentials, onboarding_status) | multi-table INSERT in one transaction | the FE payload type is far smaller than the wizard data; wizard→API contract **undefined** |
| 14 | GET/PATCH `/clients/{id}` | `Partial<Client>` | `Client` | ClientDetailPage | yes | organizations … | SELECT/UPDATE | |
| 15 | GET `/clients/{id}/activity` | – | `any[]` | ClientDetailPage | yes | activity_logs | SELECT by entity | response shape untyped (`any[]`); index D-03 |
| 16 | GET `/alerts?unread_only` | optional param | `Alert[]` `{id,severity,title,message,entity_type?,entity_id?,is_read,created_at}` | AppShell (60 s poll), TopBar | yes | notifications | SELECT by `user_id`, `is_read` | `severity` missing (A-05) |
| 17 | PATCH `/alerts/{id}/read` | – | – | TopBar | yes | notifications | UPDATE `is_read`, `read_at` | |
| 18 | POST `/alerts/read-all` | – | – | TopBar | yes | notifications | UPDATE all for user | |
| 19 | GET `/dashboard` | – | `DashboardData` `{stats{total_clients,active_tasks,pending_filings,overdue_count}, recent_alerts, upcoming_deadlines[]}` | DashboardPage | yes | organizations, tasks, gst_filings, tds_returns, notifications | aggregates | derived; FE falls back to constants 3/5/2/2 if absent |
| 20 | GET `/tasks` | – | `Task[]` | **TasksPage (orphan)** | yes | tasks, document_requests, document_request_items | SELECT + nested | Work Center does **not** use this API |
| 21 | POST `/tasks` | `data:any` (`client_id,title,task_type,assigned_to_id?,priority,deadline?,description?`) | `Task` | TasksPage (orphan) | yes | tasks (+ task_assignees B-02) | INSERT; `task_code` generated | `task_code` NOT NULL UNIQUE not supplied by FE; priority numeric vs text |
| 22 | GET/PATCH `/tasks/{id}` | `Partial<Task>` | `Task` | — | yes | tasks, task_status_history | UPDATE + history | |
| 23 | PATCH `/tasks/{taskId}/documents/{docId}/upload` | – | – | TasksPage (orphan) | yes | document_request_items | UPDATE `is_received`, `received_at`, `document_id` | no file upload endpoint exists in the FE API layer |
| 24 | GET `/filings?client_id&filing_type` | params | `Filing[]` | **ComplianceShell (orphan)** | yes | gst_filings / tds_returns / audit_engagements | UNION by `filing_type` | FE single entity vs three tables (DX3) |
| 25 | POST `/filings` | `data:any` | `Filing` | ComplianceShell (orphan) | yes | same | INSERT into the right table | routing rule undefined |
| 26 | GET/PATCH `/filings/{id}` | `Partial<Filing>` (status) | `Filing` | ComplianceShell (orphan) | yes | same | UPDATE status | `in_review` not allowed in tds_returns (B-09b) |
| 27 | GET `/communications/threads` | – | `Thread[]` | **none (commsApi unused)** | no | conversations, conversation_participants | SELECT | `is_group` derived |
| 28 | POST `/communications/threads` | `{title?, participant_ids[], is_group?}` | `Thread` | none | no | conversations, participants | INSERT | |
| 29 | GET `/communications/threads/{id}/messages` | – | `Message[]` | none | no | messages, message_attachments | SELECT | |
| 30 | POST `/communications/threads/{id}/messages` | `{content}` | `Message` | none | no | messages | INSERT | channel dispatch (WhatsApp/email) not in contract |

## Flows with **no API call** (state is local) — DB support still required if they are to persist
Client onboarding submit · Work Center (create/status/comments/queries/reminders) · GST returns & reconciliation (save, file, auto-match, inline edit) · TDS return build/submit/reconciliation · Audit (all stages, custom checklist item, tax forms, sign-off) · Communication send · Documents share/upload/checklists · Calendar events · Personal items · Settings edits · Profile update · Approvals (non-super-admin). Each is covered row-by-row in `AuditLens_Frontend_Database_Field_Mapping.csv`.

## API properties not originating from visible UI
`firm_id`, `created_at`, `updated_at`, `assigned_by_id` (from session), `Filing.filled_by_id/reviewed_by_id`, `Task.document_requests[]` (from request items), `DashboardData.*`, `Alert.*` (system generated) — server/derived.

## DB columns with no current FE consumer (informational)
`gst_challans`, `gst_tds_challans`, `tds_transactions`, `vendors`, `hsn_sac_master`, `compliance_master`, `audit_questionnaire*`, `document_versions`, `document_folders`, `file_processing_jobs`, `organization_bank_accounts`, `client_notes`, `scheduled_jobs`, `email_templates`, `subscription_plans`, most `users` columns (employee_code, joining_date, mfa_*, lock fields), `organizations` risk/SLA/lead fields, all `row_version` columns (no FE sends a version → optimistic concurrency unused by FE).

# AuditLens — Phase 1 Frontend Analysis Report

Scope: `/Users/spicarts/Downloads/src 3` (90 files, ~22,080 lines). Read-only analysis. No source file was modified. No database analysis was performed.

Evidence tags: **[O]** directly observed in code · **[I]** inferred from code · **[U]** unresolved / not determinable from `src`.

---

## 1. Project Architecture

- **[O]** React 18 + TypeScript + Vite (`vite-env.d.ts` declares `VITE_USE_MOCK`, `VITE_API_BASE_URL?`). Entry `main.tsx` → `initPalette()` → `Providers` + `RouterProvider`.
- **[O]** Routing: react-router-dom v6 `createBrowserRouter`, lazy routes, `ProtectedRoute screen=…` (`app/router.tsx`, `app/guards/ProtectedRoute.tsx`).
- **[O]** Server state: `@tanstack/react-query` (retry 1, staleTime 30 s) in `app/providers.tsx`. Client state: zustand with `persist` (localStorage).
- **[O]** HTTP: axios (`shared/api/client.ts`), `baseURL=/api/v1`, `withCredentials`, bearer token from `localStorage['access_token']`, 401 → silent refresh (`POST /api/v1/auth/refresh`, queued retries) → redirect `/login`.
- **[O]** Forms: react-hook-form + zod + `@hookform/resolvers` (Login, Users, orphan Tasks). Other forms are hand-rolled `useState`.
- **[O]** UI: Tailwind classes + inline styles using the `G` token object (`shared/components/GrayKpi.tsx`); CSS in `styles/tokens.css` (65 custom properties), `styles/global.css` (Tailwind directives, keyframes `fadeIn`, `shimmer`, `pulse-dot`). Path alias `@/` = `src/`.
- **[O]** Mock toggle: `USE_MOCK ? mockX : realX` for alerts, auth, clients, dashboard, filings, tasks. `usersApi`, `commsApi` have no toggle.
- **[O]** Most feature pages import `mockComplianceApi` / `mock/data` directly and bypass the API layer.
- **[O]** Roles: `super_admin | admin | article | client`; `usePermission.canAccess(screen)` combines approval-store `extraScreens`, per-user `permissions` overrides and per-role lists.
- **[I]** The app is a frontend prototype: business data is predominantly hard-coded/mocked.

## 2. Module Inventory

| Module | Route | Primary files | Data source |
|---|---|---|---|
| Auth | `/login` | `features/auth/LoginPage.tsx`, `shared/api/auth.ts`, `useAuthStore` | real/mock via toggle |
| Dashboard | `/` | `features/dashboard/*` | `dashboardApi` + mock data + hard-coded fallbacks |
| Work Center | `/workcenter` | `features/workcenter/*` | in-memory local data |
| Clients | `/clients`, `/clients/new`, `/clients/:id` | `features/clients/*` | `clientsApi` + mock |
| Users | `/users` | `features/users/UsersPage.tsx` | `usersApi` + approval store |
| GST | `/gst` | `features/gst/GSTPage.tsx` | mock + static |
| TDS | `/tds` | `features/tds/TDSPage.tsx` | mock + static |
| Audit | `/audit` | `features/audit/AuditPage.tsx` | static (2231 lines) |
| Communication | `/communication` | `features/communication/CommunicationPage.tsx` | `MOCK_THREADS`, outbox store |
| Documents | `/documents` | `features/documents/*` | mock + stores |
| Settings | `/settings` | `features/settings/*` | `mockComplianceApi.firm()` |
| Error | `/403`, `*` | `features/error/*` | — |
| Orphans (not routed) | — | `FilingConfigPage`, `ComplianceShell`, `ComplianceWorkspace`, `TasksPage`, `CalendarPage`, `NoticesPage`, `ReportsPage`, `ProfileSettingsModal` | see §3 |

Redirects: `/workspace`, `/tasks`, `/notices` → `/workcenter`; `/calendar`, `/reports` → `/`.

## 3. Page and Component Inventory

**Pages (routed)** [O]
- `LoginPage` — zod schema (email valid, password min 1); demo account buttons with hard-coded passwords; `seedDemo`.
- `DashboardPage` — KPI cards (`stats?.overdue_count ?? 3`, others hard-coded 5/2/2; Approvals = `max(1, pendingApprovals)`); period filter upcoming/this_week/month; deadline list merges `dashData.upcoming_deadlines`, `MOCK_TASKS`, 4 hard-coded `extraDeadlines` (dated Nov 2026, with id 101–104); `DashboardPersonalCard` (kinds task/reminder/meeting/communication/document/alert; add personal item via `usePersonalSpace`); `DashboardRightPanel` (calendar CRUD via `useCalendarStore`, reminder types, remind minutes default 30); right panel state in `localStorage['al-right-panel']`.
- `WorkCenterPage` (+ `workcenterUx.ts`, `ReminderSettings`, `AssigneePicker`) — see §6/§11.
- `ClientsPage`, `ClientDetailPage` (tabs overview/communication/documents via `?tab=`), `ClientOnboardPage` (7-step wizard, §7).
- `UsersPage` — create user, permission matrix (12 screens), approvals tab, reject reason.
- `GSTPage`, `TDSPage`, `AuditPage` — §4–6.
- `CommunicationPage`, `DocumentsPage` (+ `ChecklistsPanel`, `docsUi.tsx`).
- `SettingsPage` — subscription card, usage bars (PAN/Storage/Seats), firm settings rows (static text), plan features list, "AI Add-ons (Coming Soon)", `ColorPickerPanel`, `FontPreferencePanel`. Articles see only personal preferences. Buttons Upgrade/Billing/Edit are `toast.info` only. Fallbacks: plan "Professional", 37/50 PANs, 42/100 GB, 4/10 seats.
- `ForbiddenPage`, NotFound.

**Orphans (not imported/routed; [O] by reference trace)**
- `FilingConfigPage` — GST/TAN/Audit config UI, local state, toast saves.
- `ComplianceShell` — uses `clientsApi` + `filingsApi` (list/create/update), 4-step workflow labels (Data Entry, Reconciliation, Review, Submit).
- `ComplianceWorkspace` — mock filings, local `queries` state, `missingDocs`/`approvals` from `mockComplianceApi`.
- `TasksPage` — kanban/list over `tasksApi`; zod `taskSchema` (client_id, title, task_type gst/tds/audit/other, assigned_to_id?, priority string, deadline?, description?); priority labels 1 High/2 Medium/3 Low.
- `CalendarPage`, `NoticesPage` (stats total/active/overdue/critical; workflow Notice Received→Closure; toasts only), `ReportsPage` (firm/client tabs; export is toast).
- `ProfileSettingsModal` — tabs profile/password/sessions/notifications; password/sessions are placeholder text "(mock UI)"; only `Profile updated` toast.

**Layouts** [O]: `AppShell` (alerts polling 60 s; client role restricted to `/clients/{client_id}`, `/communication`, `/documents`), `Sidebar` (NAV_ITEMS), `TopBar`, `MobileNav`, `AuthLayout`.

**Shared components** [O]: Avatar, Badge, Button, Can, Card, EmptyState, GrayKpi (exports `G`, `GrayKpi`, `PageHeader`, `DarkBtn`, `OutlineBtn`, `TabBar`, `FilterPills`, `ContentCard`, `StatusBadge`, `SectionHead`), Input, Modal, MultiSelectFilter (+`FilterChips`), PageHeader, Select, Skeleton, StatCard, StatusPill, Table, `cn`, `Toast.tsx` (2-line re-export of sonner `Toaster`/`toast`; not imported anywhere [O]).

## 4. GST Functional Analysis (`features/gst/GSTPage.tsx`)

- **[O]** Tabs: Overview | Clients | Returns | Reconciliation. Data: `mockComplianceApi.gstReturns()`, `clientsApi.list()`.
- **[O]** Constants: RETURN_TYPES GSTR-1/1A/3B/9/9C; MONTHS Apr–Mar; YEARS 2024-25..2026-27. `mapStatus`: filed→filed; pending/in_review→submitted; else save_draft.
- **[O]** Returns flow: Client → GSTIN → FY → Month → Return Type; prep modes Nil / Online / Import (.xlsx/.xls/.csv; simulated 1.8 s `setTimeout`). Sheets defined statically — GSTR-1: b2b, b2cl, b2cs, cdnr, cdnur, exemp, hsn, docs; GSTR-3B: 3.1, 4, 5, 6.1; Annual: summary. All cell values are pre-formatted strings.
- **[O]** Save Draft / File & Submit are toasts only. No network call.
- **[O]** Reconciliation: six types (3B vs 1, 3B vs 2B, Books vs 1, Books vs 2B, Sales, Purchase); From/To month; two simulated uploads; `MOCK_RECON` rows; `autoMatch`: rows with status partial/mismatched and `parseInt(diff) <= 500` become matched; inline edit of inv/books/portal values.
- **[O]** Hard-coded `CLIENT_GSTINS` and `PORTAL_CREDS` (username/password in plaintext with show/hide toggle).
- **[O]** There is **no** CGST/SGST/IGST/ITC/interest/late-fee computation. **[U]** where real return values would originate.
- **[O]** Dependencies: due-day map in WorkCenter (§11), onboarding GST entries (§7), `GST_STATE_CODES`.

## 5. TDS Functional Analysis (`features/tds/TDSPage.tsx`)

- **[O]** Tabs as GST. `FORM_TYPES` 24Q/26Q/27Q/27EQ; quarters list; hard-coded `TAN_CREDS`.
- **[O]** `buildFormData`: FY via regex `FY (\d{4}-\d{2})`; period map Q1 Apr–Jun etc.; challan date map (Q1 15-Jun … Q4 15-Mar); BSR `0012345`, serial `00001`, minor head `200` (`206` for 27EQ); deductor category fixed "Company".
- **[O]** Static section/rate tables: 26Q 194C 2%, 194J 10%, 194I 10%, 194H ≈2%; 27Q 195/196C 10%; 27EQ 206C(1) 1%, 206C(1H) 0.1%. These are display data, not applied to inputs.
- **[O]** FVU upload (.txt/.fvu) simulated; Submit Return and Acknowledgement are toasts.
- **[O]** Reconciliation compares books TDS vs challan vs AIS/26AS using static rows. Overview shows `₹{(total_tds/1000).toFixed(0)}K`.
- **[O]** No real TDS computation. **[U]** Data origin for amounts.

## 6. Auditing Functional Analysis (`features/audit/AuditPage.tsx`, Work Center audit items)

- **[O]** Fully static; no API. Eight audit types; Statutory stages (preliminary, caro, reconciliation, documentation, checklist, observations, review, signoff); Tax stages (tax_forms, documentation).
- **[O]** Static data: ENGAGEMENTS (3), STAGE_STATUS, DOCUMENTS, RISKS (score/likelihood/impact), CARO_CLAUSES (6), FORM_3CD_CLAUSES (15), WORKING_PAPERS_DATA, OBS_LIST (open / mgmt_pending / under_review / resolved), checklist sections 1–5 (21 items). Tax forms 3CA/3CB/3CD/3CE; 3CD answers derived via `statusToAnswer`.
- **[O]** Materiality shown as text only (0.5% revenue, 75% performance, 5% trivial) — not calculated.
- **[O]** Local-state only: `addCustomItem` (id `c{section}.{n}`). Save Draft / Request Docs / Generate Report / Complete Audit are toasts. Review and SignOff static.
- **[O]** Work Center audit work items carry `audit_type`, severity, etc.; naming varies ("Tax Audit" vs "Tax Audit (u/s 44AB)").

## 7. Frontend Field Inventory (as implemented)

**Login**: email (valid email), password (min 1).

**User create** (`UsersPage`, zod): full_name, email, password (min 8), role (enum), phone, emergency_name, emergency_phone. Role `<Select>` is not registered with RHF → value never captured (default `article`) **[O defect]**. `emergency_*` are sent but absent from `User` type.

**Client onboarding** (camelCase local state; 7 steps: Basic Info, Contact, Address, Org Details, Registrations, Registration Details, Settings Profile)
- Validations: PAN `^[A-Z]{5}[0-9]{4}[A-Z]$`; mobile `^\d{10}$`; email regex; pincode `^\d{6}$`; TAN `^[A-Z]{4}[0-9]{5}[A-Z]$`; GSTIN length 15 only (state derived from first 2 digits via `GST_STATE_CODES`); branch PAN required; settings: admin assignment required, ≥1 module, ≥1 comm mode with matching contact.
- Individual vs non-individual name fields; `DESIGNATION_MAP` per org type; 17 registration types; GST entries (gstin, state, regType Regular/Composition/ISD/E-Commerce, filingFrequency Monthly/Quarterly, username, password); `gstr1Due`/`gstr3bDue`/`gstr9Due` declared, never set.
- `MODULE_DOC_TEMPLATES` for gst/tds/audit; `SettingsProfile` (notifications, comm modes, whatsapp, email, portal, language).
- Draft saved to `localStorage['auditlens-onboard-draft']`. **Final submit calls no API**: clears draft, toast, navigate `/clients`. Several inputs (Factory License, Trade License, RERA, SEBI, 12A, 80G, NGO) are uncontrolled (`value=""`, no-op onChange).

**Work Center create** (3 steps: Company → Module → Task; `canSubmit` per module): title, module, priority, assignee, due date, return period, GSTIN, quarter, form_type, notice_no, authority, severity, audit_type, ack_no etc.

**Calendar event**: title, description, date, startTime, endTime, type (REMINDER_TYPES), remindMinutes. **Personal item**: kind, title, detail. **Reject reason** (approvals).

**Orphan TasksPage**: see §3.

## 8. Data Models and Structures (frontend-declared)

Declared in `shared/types/index.ts` [O]: `User`, `PermissionOverride`, `Client`, `Task`, `DocumentRequest`, `Filing` (FilingType gstr1/2b/3b/9/9c, tds_24q/26q, audit_statutory/tax; FilingStatus draft/in_review/submitted/filed), `Alert`, `Thread`, `Message`, `DashboardData`. API/domain types use snake_case; onboarding form state uses camelCase.
Additional shapes in `mock/data.ts`, `mock/api.ts`, `mock/uxEnhancements.ts`: firm, GST returns/reconciliation, TDS returns/issues, audits, working papers, observations, approvals, missing docs, notices, documents, calendar events, reports, activity. Local types: `WorkItem`, `CalendarEvent`, `SettingsProfile`, `GSTINConfig`/`TANConfig`/`AuditConfig`.
ID types are mixed: numeric (shared types), string (`w1`, `c1`, `ce_p_*`, `th-*`) **[O]**. These are frontend facts only; no persistence-layer inference.

## 9. API Integration Inventory

| Method | Endpoint | File | Consumers |
|---|---|---|---|
| POST | `/auth/login` | `shared/api/auth.ts` | LoginPage |
| POST | `/auth/logout` | auth.ts | TopBar/MobileNav |
| GET | `/auth/me` | auth.ts | LoginPage |
| POST | `/auth/seed-demo` | auth.ts | LoginPage |
| POST | `/auth/refresh` | `client.ts` interceptor | all |
| GET | `/alerts?unread_only` | alerts.ts | AppShell (60 s poll) |
| PATCH | `/alerts/{id}/read` | alerts.ts | alerts UI |
| POST | `/alerts/read-all` | alerts.ts | alerts UI |
| GET/POST | `/clients` | clients.ts | ClientsPage, GST, ComplianceShell |
| GET/PATCH | `/clients/{id}` | clients.ts | ClientDetailPage |
| GET | `/clients/{id}/activity` | clients.ts | ClientDetailPage |
| GET | `/dashboard` | dashboard.ts | DashboardPage |
| GET/POST | `/filings`; GET/PATCH `/filings/{id}` | filings.ts | orphan ComplianceShell only |
| GET/POST | `/tasks`; GET/PATCH `/tasks/{id}`; PATCH `/tasks/{taskId}/documents/{docId}/upload` | tasks.ts | orphan TasksPage only |
| GET/POST | `/users`; GET/PATCH/DELETE `/users/{id}`; PUT `/users/{id}/permissions` | users.ts | UsersPage |
| GET/POST | `/communications/threads`; GET/POST `/communications/threads/{id}/messages` | communications.ts | **unused** |

Headers: `Authorization: Bearer <access_token>`; `withCredentials`. Payload/response shapes follow the types in §8. Error handling: global 401 refresh/redirect; per-call `toast.error` in mutations (ComplianceShell), otherwise react-query default. **[U]** Server-side response envelopes beyond the declared types. Under `VITE_USE_MOCK=true` none of the toggled calls leave the browser.

## 10. Data Flow Documentation

- **Login**: form → zod → `authApi.login` → `localStorage.access_token` → `authApi.me` → `useAuthStore.setAuth` (persisted `auditlens-auth`, user only) → navigate (client role → `/clients/{client_id}`) → guards use `usePermission`.
- **Users (super admin)**: form → zod → `usersApi.create` → react-query invalidate → table. **Non-super-admin**: form → `useApprovalStore.submitApproval` (localStorage) → super admin approves in Users › Approvals.
- **Client onboarding**: step state → per-step validation → draft in localStorage → final submit → toast + navigate (no service call).
- **GST/TDS/Audit/Work Center/Communication/Documents**: user input → local state → toast; data from mock modules. No payload is built or sent.
- **Persistence stores (localStorage)**: `auditlens-approvals`, `-calendar`, `-comm-outbox`, `-custom-checklists-v2`, `-font`, `-palette`, `-personal-space`, `-theme`, `-auth`, `-onboard-draft`, `al-right-panel`, `access_token`.
- **Communication**: outbox (`useCommOutbox`) items → new thread id `9000+` and messages in local state; document share enqueues to outbox.

CRUD / search / filter / pagination: list pages have client-side search and filters (clients by name/PAN + active; Work Center by search/type/priority/status/assignee/company/FY/due range/`?kpi=`; communication by channel/search). **[O]** No server-side pagination parameters exist in any API call. File upload/download: all simulated (setTimeout/toast); templates referenced at `/templates/*.pdf|xlsx` (public folder not provided → **[U]**); preview/print via `window.open`; CSV templates generated client-side.

## 11. Validation and Calculation Inventory

Validations: see §7 (regexes, zod schemas, wizard rules). `canSubmit` rules per Work Center module.

Calculations/rules actually implemented [O]:
- GST `autoMatch` tolerance `diff ≤ 500`.
- Work Center priority score: critical 90 / high 70 / medium 50 / low 20.
- `gstAutoDueDate` day map: GSTR-1 11, 1A 13, 3B 20, 2B 14; GSTR-9/9C → `${y+1}-12-31`. **Defect**: month-only parsing uses `new Date('1 April')` — verified in Node to yield year 2001; engine-dependent.
- `eligibleAssignees`: article → admin/super_admin only; others → articles only.
- Dashboard KPI fallbacks; `Math.max(1, pendingApprovals)`.
- Usage-bar percent `round(used/max*100)`, red when >85; renewal alert when <60 days (amber <30).
- Audit health/progress percentages (display); materiality percentages are text only.
- TDS static section rates and period/challan maps (§5).
- Not present: any tax, interest, penalty, ITC or TDS amount computation.

## 12. Module Dependencies

- All routed pages → `shared/components`, `shared/hooks`, `mock/*`.
- GST/TDS → `clientsApi` / `mockComplianceApi`; credentials maps hard-coded.
- Work Center → local `MOCK_CLIENTS` (ids `c1`–`c5`, shadows global mock with different ids), `useTaskPrefill`, `useCalendarStore`.
- Documents ↔ Communication via `useCommOutbox`; Dashboard ↔ Calendar/Personal stores; Users ↔ Approvals ↔ `usePermission` ↔ ProtectedRoute/Sidebar.
- External npm packages used in `src`: react, react-dom, react-router-dom, @tanstack/react-query, zustand, axios, react-hook-form, @hookform/resolvers, zod, sonner, lucide-react, date-fns, recharts, class-variance-authority, clsx, tailwind-merge. Tailwind/PostCSS via directives in `global.css`.
- Missing from the provided folder: `package.json`, `tsconfig*.json`, `vite.config.*`, `tailwind.config.*`, ESLint config, `index.html`, `public/templates/*`.

## 13. Frontend Data Requirements (what the UI consumes/produces; no storage assumptions)

- **Reads**: users, clients (incl. GSTIN/PAN/TAN-like fields, assignment, module flags), tasks/work items, filings, alerts, dashboard stats + upcoming deadlines, threads/messages, documents & checklists, GST returns/reconciliation, TDS returns/issues, audits/observations/working papers, notices, reports, firm/subscription info, activity.
- **Writes the UI would issue (declared in the API layer)**: login/logout/refresh, user CRUD + permissions, client create/update, filing create/update, task create/update + document upload, alert read, thread/message create.
- **Writes the UI currently does NOT send** (local/toast only): onboarding submit, GST/TDS save/file, audit actions, work item create/status, calendar/personal items, communication send, settings edits.
- **[U]** Which of these will be backed by server data is not determinable from `src`.

## 14. Open Questions and Gaps

1. No build/config files → cannot confirm dependency versions or compile status.
2. Onboarding submit has no service call — intended target endpoint unknown.
3. Users Role select not registered with RHF (role never captured).
4. `new Date('1 April')` year bug in `gstAutoDueDate`.
5. Plaintext portal credentials (GST/TRACES/EPF/ESI etc.) shown/entered in UI; hard-coded demo passwords in LoginPage.
6. Uncontrolled onboarding registration inputs; `gstr*Due` unused.
7. ID-type inconsistency (numeric vs string); duplicate client datasets with different ids.
8. Naming drift: 24Q vs "138-TDS (24Q)"; audit type labels; GST client GSTINs vs mock client GSTINs.
9. `emergency_name/emergency_phone` sent on user create but not in `User` type.
10. Dead code: orphans listed in §3, `commsApi`, `filingsApi`/`tasksApi` consumers only orphan, `MOCK_LOGIN_LOGS`, `MOCK_CHECKLISTS`, `initTheme` (never called), `useThemeStore` only in TopBar, `Toast.tsx` unused.
11. Hard-coded dashboard fallbacks and dated extra deadlines (Nov 2026).
12. `/templates/*` assets and any real GST/TDS calculation source are not in `src`.
13. `recharts.d.ts` types everything as `any`.

---

## Verification Results

| Check | Command | Result |
|---|---|---|
| Config discovery | `find . -maxdepth 2 -name package.json -o -name "tsconfig*.json" -o -name "vite.config.*" -o -name ".eslintrc*" -o -name "eslint.config.*" -o -name "tailwind.config.*"` | **None found** |
| tsc | `which tsc` | **Could not run** (no tsconfig/package.json; tsc not installed) |
| eslint | `which eslint` | **Could not run** (no config; not installed) |
| build / tests | — | **Could not run** (no package.json/scripts) |
| Reference trace (orphans/unused) | custom bash grep script | **Passed** (results in §3, §14) |
| `new Date('1 April')` behaviour | `node -e` | **Observed** year 2001 |
| TODO/FIXME/console.log scan | grep | 0 matches |

No dependencies were installed and nothing was executed that modifies the project.

## File Coverage

All 90 files were inventoried. Fully read: entry, app, shared (types, api, hooks), mock, layouts (AppShell, Sidebar, AuthLayout), Login, error pages, GST, TDS, Audit, clientProfileData, ClientOnboard, FilingConfig, Users, WorkCenter, Settings. Read by targeted grep/structure scan (logic and fields extracted; presentational JSX not line-by-line reviewed): TopBar, MobileNav, ClientsPage, ClientDetailPage, CommunicationPage (core logic read), Documents/Checklists, Dashboard components, orphan pages (Compliance*, Tasks, Calendar, Notices, Reports), shared UI primitives (exports/props), CSS. Statements about those files are limited to what the scans showed.

## Confirmation

No database schema, tables, columns, keys or SQL were analysed, proposed or inferred. No SQL files were opened. No source files were modified. **Phase 1 is complete (with the coverage note above). STOPPED — waiting for the database schema and table-creation scripts before Phase 2.**

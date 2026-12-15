# AuditLens project documentation

_12 Dec 2026. How the whole system fits together, in the order a firm meets it: the Superior Super Admin onboards a firm with its Super Admin; the Super Admin adds Admins (CA) and Articles and sets their rights; then the daily work starts._

The two companion documents carry the details:
- **API** (every route, its fields, who may call it, a real sample answer): `AuditLens_API_Documentation_2026-12-12.md`
- **Database** (every table and column, and where each screen field is stored): `AuditLens_Database_Documentation_2026-12-12.md`

**Release status.** "Live" means running on this Mac today. Built and tested, but **not live yet**:
- two-step login (M026);
- one-time password links;
- the tab gap fixes in section 9.

They go live only with your approval.

---

## 1. What AuditLens is

AuditLens is a SaaS for CA firms. It covers GST, TDS and Audit work, plus clients, documents, a Work Center, communication with clients, a calendar and checklists. Many firms share one installation; each firm sees only its own data. A platform owner (the **Superior Super Admin**) sits above the firms and runs the business side: firms, plans, PAN-based subscriptions, billing and logs. The owner never sees a firm's client data.

## 2. Architecture

```mermaid
flowchart LR
  B[Browser] -->|http://localhost:5173| W[Web app<br/>React + Vite]
  W -->|/api/v1 proxy| A[API<br/>FastAPI, port 8000]
  A -->|psycopg3 pool, raw SQL| D[(PostgreSQL<br/>Audit_lens<br/>11 schemas)]
  A -->|boto3, signed links| S[(AWS S3<br/>bucket auditlens2)]
  B -.->|file bytes go straight to S3<br/>with a signed link| S
  X[WhatsApp / e-mail] -->|webhooks| A
```

| Part | Technology | Where | Notes |
|---|---|---|---|
| Web app | React 18, Vite 7, TanStack Query, zustand, axios, Tailwind | `frontend/src` (`app/router.tsx`, `features/*`, `shared/api/*`, `layouts/*`) | `/api` is sent to the API by the Vite proxy (`vite.config.ts`) |
| API | FastAPI on Python 3.9, uvicorn | `backend/app` (`main.py`, `core/*`, `modules/*`) | 149 routes under `/api/v1`, plus `/health`. Swagger at `/docs` |
| Database | PostgreSQL, raw SQL (no ORM), one connection pool | `backend/app/core/db.py`; schema in `database/*.sql` | `db.tx()` commits, or rolls back on any error |
| Files | AWS S3 | `backend/app/core/storage/*` | the browser uploads and downloads with short-lived signed links |
| Hosting | this Mac; no public address yet | | start and stop: section 10 |

**Settings** are kept in `backend/.env` (values are never written in documents). The key names are: `ENV`, `DATABASE_URL`, `JWT_SECRET`, `ACCESS_TOKEN_MINUTES`, `REFRESH_TOKEN_DAYS`, `COOKIE_SECURE`, `CORS_ORIGINS`, `AWS_REGION`, `AWS_STORAGE_BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `PORTAL_SECRET_KEY`.
- `PORTAL_SECRET_KEY` (Fernet) encrypts GST/TDS portal passwords and, after A3, the two-step login keys.

## 3. The five roles

| Role (code) | Who | Sees | Cannot |
|---|---|---|---|
| Superior Super Admin (`platform_owner`) | the AuditLens owner; lives in the hidden firm `PLATFORM` | the Platform screen only: Firms, Billing, Logs | open any firm's clients, files or messages. The server refuses every route except `/platform/*` and `/auth/*` (`core/deps.py`) |
| Super Admin (`super_admin`) | the head of one firm | the whole firm; the only role that adds people and sets permissions | see other firms |
| Admin CA (`admin`) | a CA of the firm | clients, Work Center, GST/TDS/Audit, documents, communication; can **ask** the Super Admin for a new person | add people directly |
| Article (`article`) | staff or intern | their work, GST/TDS/Audit, documents, communication | add clients or people |
| Client (`client`) | a client's login (portal) | their own company page, documents, messages | anything of other clients |

**How the server checks access**, in this order:
1. A valid token (30 minutes). It is renewed through the `refresh_token` cookie.
2. The role, using `require_roles(...)` on the route.
3. For some screens, the person's **ticks** in User Management › Permissions (`core_schema.user_permissions`):
   - the view tick for Documents, Communication and Work Center actions;
   - the create, edit and delete ticks for Clients and Documents.
4. Rows of other firms are never found. Every query filters by the caller's `tenant_id`, so the answer is 404.

**Two-step login** (not live yet):
- Required for the Superior Super Admin and for every Super Admin; optional for everyone else.
- It uses an authenticator app with time-based 6-digit codes, plus 10 recovery codes.
- A lost phone: the Super Admin (for their people) or the owner (for any firm user) can press "Reset two-step". For the owner's own login, run `backend/scripts/reset_mfa.py` on the server.

## 4. The main flow

```mermaid
sequenceDiagram
  autonumber
  actor O as Superior Super Admin
  actor S as Firm Super Admin
  actor P as Admin CA / Article
  participant API
  participant DB as PostgreSQL
  O->>API: sign in (password + 6-digit code)
  O->>API: POST /platform/firms (firm, plan, first Super Admin)
  API->>DB: tenants, financial_years, subscriptions, subscription_history,<br/>users (no usable password), user_invitations (link hash)
  API-->>O: firm + one-time activation link (shown once)
  O-->>S: sends the link (outside AuditLens)
  S->>API: /auth/link/check, /auth/link/use (own password)
  S->>API: sign in, set up two-step login, keep recovery codes
  S->>API: POST /users (Admin CA, Article; link or first password)
  S->>API: PUT /users/{id}/permissions (screen ticks)
  P->>API: sign in, daily work
  S->>API: POST /clients (PAN required; uses one PAN place)
```

1. **The owner signs in.** The login is made once on the server with `backend/scripts/platform_owner.py`, which asks for the password and never prints or stores it in plain text. If the password is forgotten: `backend/scripts/password_link.py` (not live yet) prints a one-time link.
2. **The owner adds a firm** (Platform › Add firm). In one transaction the server:
   - checks the plan in the catalogue;
   - creates the firm with its current and previous financial year;
   - starts the subscription. Its period follows the plan's billing cycle: annual runs to 31 March, monthly runs one month. Limits left empty come from the plan;
   - creates the firm's first Super Admin, without a usable password;
   - makes a one-time activation link, valid 72 hours, of which only a hash is stored.

   The owner can later edit every firm detail and its status (Platform › Edit). Suspended or archived blocks every sign-in of the firm; nothing is deleted.
3. **The Super Admin activates.** They open the link and choose a password nobody else knows. At their first sign-in they set up two-step login.
4. **The Super Admin builds the team** (User Management › Add Team Member):
   - The role is Admin CA or Article; an Article "works under" a CA.
   - With the password left empty, a one-time link is made instead.
   - The people limit counts switched-on people only.
   - Ticks per screen (View / Create / Edit / Delete) narrow what each person may do.
   - An Admin CA can only send the same form as a request (Approvals); the Super Admin approves or refuses it.
5. **Daily work** (section 5). Clients need a PAN. Each PAN takes one place of the firm's PAN limit:
   - the same PAN counts once;
   - switching a client off frees its place;
   - an expired subscription blocks new clients only, and nothing is ever deleted.

## 5. Modules and how they connect

| Module (backend `app/modules/…`) | Routes | Web screen (`frontend/src/features/…`) | Main tables | Connects to |
|---|---|---|---|---|
| `auth` | 16 | `auth/LoginPage`, `auth/ActivatePage`, `auth/TwoStep` (menu › Two-step login) | users, user_sessions, user_invitations, user_mfa | `core/security.py` (tokens), `core/mfa.py`, `core/links.py` |
| `platform` | 15 | `platform/PlatformPage` (Firms, Billing, Logs) | tenants, subscriptions, subscription_plans, subscription_history, subscription_invoices, payments | `core/subscriptions.py`, `core/links.py`, `core/mfa.py` |
| `users` | 8 | `users/UsersPage`, `EditUserDialog` | users, user_permissions, user_organizations | `planner` (approval requests), `core/links.py` |
| `planner` | 16 | Dashboard panels, Approvals, `documents/ChecklistsPanel` | calendar_events, checklists*, personal_items, approval_requests | `users` (approved requests become people) |
| `clients` | 6 | `clients/ClientsPage`, `ClientOnboardPage`, `ClientDetailPage`, `ImportClientsDialog` | organizations and its child tables, gst_registrations, tds_configurations, portal_credentials | `core/subscriptions.py` (PAN ledger), `documents`, `communication` |
| `documents` | 10 | `documents/DocumentsPage`, client detail | documents, document_versions, parquet_files | `core/storage` (S3 keys and links); Excel/CSV files get a Parquet copy |
| `document_requests` | 3 | client detail, Work Center | document_requests, document_request_items | `documents`, `communication` (reminders) |
| `workcenter` | 10 | `workcenter/WorkCenterPage` | tasks, task_assignees, comments, queries, task_reminders, task_extension_requests, pending_actions | Dashboard, Audit and Documents read its board |
| `communication` | 18 | `communication/CommunicationPage` | conversations, conversation_participants, messages, message_attachments, channel_settings | `documents` (attachments), webhooks (WhatsApp / e-mail), `scripts/export_messages.py` (Parquet in S3) |
| `alerts` | 3 | top bar bell, Dashboard | notifications | every module that notifies |
| `dashboard` | 1 | `dashboard/DashboardPage` | reads many | workcenter, planner, alerts |
| `compliance` (GST / TDS / Audit) | 42 | `gst`, `tds`, `audit` pages, Settings (firm part) | compliance_schema.*, audit_schema.* | **not changed in this work** (your instruction) |

**Shared core** (`backend/app/core`):
- `db.py`: the pool and transactions.
- `deps.py`: who may call (role, ticks, owner guard).
- `security.py`: passwords (bcrypt) and tokens (JWT).
- `ids.py`: number ↔ UUID in requests and answers.
- `subscriptions.py`: PAN limit and subscription periods.
- `mfa.py`: two-step login.
- `links.py`: one-time links.
- `audit.py`: activity log.
- `storage/`: S3.
- `financial_years.py`.
- `secrets.py`: Fernet.

**Known leftovers** (documented, not removed):
- `modules/tasks/router.py` is not connected to the app; the Work Center replaced it. Only its input model is still used.
- 25 database tables are not used by the code (database document, section 6).
- The frontend folders `features/calendar`, `notices`, `reports`, `tasks` and `workspace` are empty.

## 6. Files in S3

`backend/app/core/storage/keys.py` builds every object key; no other code writes a path:

```
AuditLens/{Firm}_{id}/FY_2026_2027/{super_admin|admins|articles|clients}/{Name}_{id}/
      documents/{gst|tds|audit|...}/{file}_{number}.{ext}
      communication/documents/{file}_{number}.{ext}
      communication/parquet/messages/part-{number}.parquet
      firm_documents/{templates|checklists}/...          (Super Admin only)
AuditLens/{Firm}_{id}/common/...                         (files of no year, profile_images/)
```

- The database decides who may open a file; the path never does. Each version stores its bucket and key (`document_schema.document_versions`).
- Uploads and downloads use signed links valid for a few minutes. The file never passes through the API.

## 7. Subscriptions and the PAN limit

- **Plans:** kept in `billing_schema.subscription_plans`, one row per plan. Nothing about plans is written in the code. Live today: Starter (monthly) and Professional (annual).
- **Subscription:** one current row per firm in `billing_schema.subscriptions`. Every change adds a row to `subscription_history`.
- **PAN ledger** (`billing_schema.pan_ledger`):
  - one row per firm and PAN;
  - a unique rule stops double counting, and parallel adds can never pass the limit (the subscription row is locked);
  - capacity = `max_organizations + extra_pan_capacity`.
- **Your policies (approved):**
  - PAN is required;
  - a switched-off client frees its place;
  - an expired subscription blocks new clients only;
  - a downgrade below current use is allowed with a warning, and then new clients are refused.
- **Still open, for you to decide:** tax %, trial days, grace days.

## 8. Logs and safety

- `security_schema.activity_logs` stores who did what, with old and new values: firm changes, people, permissions, links, recovery-code use, subscriptions.
- Passwords are stored only as bcrypt hashes. Link tokens and recovery codes are stored only as SHA-256 hashes. Portal passwords and two-step keys are encrypted with `PORTAL_SECRET_KEY`.
- 5 wrong passwords or codes lock a login for 15 minutes (answer 423).
- Signing out, suspending a firm, switching a person off, a password change or a two-step change ends that person's other sessions.

## 9. Changes of this release (on the copy, not live yet)

| Area | Change |
|---|---|
| Sign-in | Two-step login (required for the owner and Super Admins); one-time activation and reset links; new `/activate` page; "Two-step login" in the profile menu |
| Platform | Add firm: plans from the database, empty limits use the plan, no typed password (activation link). New **Edit firm** dialog (19 details + status). Firm list shows PANs used / limit and the status. "Password link" and "Reset two-step" per person. Monthly plans get a one-month period. Emptying a firm detail now clears it |
| User Management | Password optional (activation link); "Password link" and "Reset two-step" on each card; permission list = the 10 real screens (Calendar and Reports removed: those screens do not exist) |
| Server rules | Work Center actions need the Work Center tick; screen names are checked; the people limit counts switched-on people, also when someone is switched back on |
| Clients | Import requires and checks the PAN, and shows the free PAN places |
| Settings | PAN bar uses the real PAN rule; the firm part follows the "Settings" tick, and personal preferences are for everyone |
| Database | M026: `core_schema.user_mfa` (rollback file included) |

**Tests:** 190 backend tests pass. Browser checks on a test copy covered:
- the owner's two-step set-up;
- add firm, then the activation link;
- the Super Admin's two-step set-up;
- add a person by link;
- the Two-step dialog;
- Edit firm;
- the Settings PAN bar.

**Not changed:** GST, TDS and Audit (your instruction).

## 10. Running it

| Task | Command |
|---|---|
| Start the API | `cd /Users/spicarts/Downloads/AuditLens/backend && .venv/bin/uvicorn app.main:app --port 8000` |
| Start the web app | `cd /Users/spicarts/Downloads/AuditLens/frontend && node_modules/.bin/vite --port 5173` |
| Open | http://localhost:5173 (API list: http://localhost:8000/docs) |
| Make the owner login (once) | `.venv/bin/python scripts/platform_owner.py --name "…" --email …` (from `backend/`) |
| Forgotten password (any login) | `.venv/bin/python scripts/password_link.py --email …` (not live yet) |
| Lost phone of the owner | `.venv/bin/python scripts/reset_mfa.py` (not live yet) |
| Apply database changes | `backend/scripts/apply_migrations.sh`; one-file build: `database/full/AuditLens_Create_All.sql` |
| Tests | `backend/tests` (pytest; uses a temporary database and a fake S3, never live) |
| Backups | full database dumps in `/Users/spicarts/Downloads/AuditLens_backup_<date>_<step>/` before every database change |

## 11. Open items

| Item | Who decides |
|---|---|
| Put this release live (M026 + code) | you |
| Tax %, trial days, grace days of the plans | you |
| Should a Super Admin see GST/TDS/Audit? (today the screen hides them, the server allows them) | you |
| Plans / invoices / payments screens for the owner (step A4) | separate approval |
| Firm-owned database or AWS (steps A5–A7) | separate approval |
| Unused tables and `roles.permissions` column | removal needs its own approval |

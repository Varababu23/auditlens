# AuditLens Backend (FastAPI, modular monolith)

Backend for the AuditLens React app. It implements the API the frontend already calls (`/api/v1/...`, see `src/shared/api/*.ts`)
on top of the verified PostgreSQL schema. The GST, TDS, audit, notice, Work Center and planner modules are in `app/modules/{compliance,workcenter,planner}`.

## Layout
```
app/
  main.py                  app factory, router registration, /health
  core/storage/            S3: keys (paths), policies (types, sizes, roles), s3 (the only AWS code)
  core/                    config, db pool + transaction helper, security (JWT, bcrypt, token hashing), deps (auth/roles), audit log
  modules/<name>/          one folder per module: router.py (HTTP) · service.py (business rules + SQL) · schemas.py (validation)
    auth  users  clients  alerts  dashboard  tasks  communication  documents  document_requests
../database/              baseline schema + verified migrations (single source; apply in file-name order)
scripts/apply_migrations.sh  loads ../database/*.sql into an EMPTY database
tests/                     pytest suite (starts its own throw-away local PostgreSQL)
```
Modules call each other only through `service.py` functions (e.g. tasks → `alerts.service.create_alert`).

## Run
```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
cp .env.example .env            # fill DATABASE_URL and JWT_SECRET yourself; never commit .env
scripts/apply_migrations.sh "$DATABASE_URL"     # only for a new, empty database
.venv/bin/uvicorn app.main:app --reload --port 8000
```
Vite dev proxy: forward `/api` to `http://localhost:8000`. Interactive docs: `/docs`. Tests: `.venv/bin/python -m pytest` (needs local PostgreSQL binaries; set `PG_BIN` if not in `/Library/PostgreSQL/18/bin`).

## Endpoints (all under `/api/v1`)
| Module | Endpoints |
|---|---|
| auth | `POST /auth/login`, `/auth/refresh` (httpOnly cookie, rotating), `/auth/logout`, `GET /auth/me`, `POST /auth/seed-demo` (development only, and only in an empty database) |
| users | `GET/POST /users`, `GET/PATCH/DELETE /users/{id}`, `PUT /users/{id}/permissions` (create/permissions/delete: super admin) |
| clients | `GET/POST /clients`, `GET/PATCH /clients/{id}`, `GET /clients/{id}/activity` |
| alerts | `GET /alerts?unread_only`, `PATCH /alerts/{id}/read`, `POST /alerts/read-all` |
| dashboard | `GET /dashboard` |
| tasks | switched off: work is changed only through `/workcenter`, which has the rules |
| communication | `GET/POST /communications/threads`, `GET/POST /communications/threads/{id}/messages`, **new:** `POST /communications/threads/{id}/read` |
| documents | `GET /documents?client_id&module&category`, `POST /documents/uploads`, `POST /documents/{id}/complete`, `GET/DELETE /documents/{id}`, `GET /documents/{id}/download-url?version`, `GET/POST /documents/{id}/versions`, `PUT /documents/{id}/verified` |
| document requests | `GET /document-requests?client_id`, `POST /document-requests`, `PUT /document-requests/items/{id}/document` |

Contract notes: ids are UUID strings (decision D10); errors use `{"detail": ...}` (what the UI reads). Additive fields only (e.g. threads carry
`unread_count`, `last_message`; messages carry `attachments`, `read_at`). Messages accept optional `attachments: [{document_id}]`.

## Rules implemented
- **Tenant isolation:** every query is scoped by the token's tenant; client-role users only see clients linked in `user_organizations`.
- **Passwords:** bcrypt hashes; lock after 5 failed logins for 15 min. **Refresh tokens:** random, stored only as SHA-256 (in both `refresh_token` and `refresh_token_hash`), rotated on each refresh.
- **Chat:** strictly 1-to-1 (a DB trigger also enforces two participants). A message is unread for the recipient until `POST .../read`; `unread_count` drives the UI badge.
- **Chat:** `GET /communications/contacts` lists who a person may write to; a client may write only to admins and their assigned article. One client's file can never be sent to another client.
- **Client logins:** a super admin sets `client_id` on `POST/PATCH /users` to link a client login to one client.
- **Documents:** start upload → the browser posts the file straight to S3 with a 10-minute link → `complete` checks size and contents and moves it into place. The server chooses every key; what may be uploaded or seen is listed in `core/storage/policies.py` and refused by default. Replacing adds a version; deleting is soft. A financial year must be in `core_schema.financial_years` and open. Presigned URLs and AWS keys are never stored. Design: `../docs/AuditLens_S3_Storage_Plan.md`.
- **Portal credentials** (`compliance_schema.portal_credentials`): passwords are encrypted with `PORTAL_SECRET_KEY` (`app/core/secrets.py`) and are never sent to the browser.

## Not done / assumptions (please review)
- Staff roles (super admin, admin, article) see all clients of their firm; clients see only linked ones. Adjust in `clients/service.py` if articles should only see assigned clients.
- Task `priority` 1/2/3 ↔ `high/medium/low`; task status/type stored as the UI strings.
- `POST /clients` saves the whole onboarding form when `details` is sent (`app/modules/clients/onboarding.py`).
- User approval queue, calendar, checklists, personal items, settings, onboarding wizard payload, Parquet registration endpoints, WhatsApp/email channels: not built.
- Storage is tested against a local S3 stand-in only. After filling in `.env`, run `.venv/bin/python scripts/check_s3.py` to check the real bucket. The clean-up job for abandoned and expired files is not built yet.
- Migrations in `../database/` were verified on a scratch PostgreSQL 18; run on your real database only after a backup.

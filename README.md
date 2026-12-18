# AuditLens

CA-firm compliance platform: React frontend + FastAPI backend + PostgreSQL.

```
AuditLens/
  frontend/   React + TypeScript + Vite (every screen reads and saves through the API)
  backend/    FastAPI modular monolith (app/modules/<module>)  -> see backend/README.md
  database/   PostgreSQL baseline schema + verified migrations M001–M023 (apply in file order); `full/` one-file script; `seed/` sample data
  docs/       Analysis, field/API mappings, decision register, architecture and verification reports
  not_used_pages/  old screens and mock data that nothing uses any more (kept, not deleted)
  dev.sh      setup | up | down | test
```

## Quick start (local, private database)
Run everything from this root folder (`npm install` here also installs the frontend; the Python venv is created by `./dev.sh setup`).
```bash
./dev.sh setup   # venv + npm install
./dev.sh up      # API :8000 + web :5173, on the database in backend/.env (or a private one on port 55450)
./dev.sh down
./dev.sh test    # backend tests on a throw-away Postgres
```
**Your own PostgreSQL:** `cd backend && .venv/bin/python scripts/setup_database.py`. It asks for the connection details (the password is typed hidden), creates the tables, offers the sample data and can save the connection in `backend/.env`. After that `./dev.sh up` uses that database. It never drops or overwrites anything.

**Sample data** (`database/seed/AuditLens_Sample_Data.sql`): 1 firm, its owner, 2 CAs, 4 articles (2 under each CA), 4 clients with a login each, and 615 connected rows across all 101 tables, for development and demos only (the demo logins have well-known passwords). It checks itself and refuses to run on a database that already has data. TDS/GST rates in it are samples: have them checked before real use.

**Templates and checklists:** `frontend/public/templates` (28 PDF + 28 Word) and `frontend/public/checklists`. To also store them in S3, fill in the AWS settings in `backend/.env`, then run `.venv/bin/python scripts/check_s3.py` and `.venv/bin/python scripts/upload_templates.py` from `backend/` (safe to repeat).

**One-shot alternative:** run `database/full/AuditLens_Create_All.sql` once on an EMPTY database (pgAdmin or psql). It creates all 10 schemas and 101 tables, the same result as the numbered files; use one or the other, not both.

**IDs:** every table counts 1, 2, 3 …. The columns are still of type `uuid`, so 1 is stored as `00000000-0000-0000-0000-000000000001`. Because the numbers repeat from table to table, never match a record by id alone: always use the table (or `entity_type`) as well.

**User ids by role:** each user also has an id such as `sup_001` (owner), `adm_001` (CA), `art_001` (article) or `cli_001` (client login), in `core_schema.users.employee_code`. The database gives it (M022, `database/110_role_ids_M022.sql`); a number is never used twice, and a user who changes role gets an id of the new role. `user_id` stays a `uuid` and links the tables.

**Updating a database made before M020:** take a backup, stop the app, then run `database/090_simple_ids_M020.sql`, `database/100_checklist_notes_M021.sql` and `database/110_role_ids_M022.sql` with `psql -v ON_ERROR_STOP=1`. Everyone has to log in again. Do this before uploading real files, because the S3 paths contain the ids.

**Updating a database made before M023 (new S3 folders):** take a backup, stop the app, run `database/120_financial_years_M023.sql` in the same way, then from `backend/`: `.venv/bin/python scripts/rename_stored_files.py` (shows the list), the same with `--go`, `scripts/export_messages.py --go` and `scripts/check_storage.py --contents`.

**Two more sample firms:** `backend/scripts/add_sample_firms.py` adds Lotus Associates and Banyan Associates: one login in every role, one client and every type of upload. Without `--go` it only shows what it would add. The random passwords are written to `backend/.env.sample_firms`.

**Financial years and monthly jobs:** `docs/AuditLens_S3_Storage_Plan.md`, section 1.

**Connecting S3:** from `backend/`, in this order (all safe to repeat):
1. `.venv/bin/python scripts/setup_s3.py --window`: asks for your AWS keys, checks them and saves them in `backend/.env`.
2. `.venv/bin/python scripts/check_s3.py`: uploads, downloads and deletes one tiny file.
3. `.venv/bin/python scripts/store_sample_files.py`: creates and stores a file, marked SAMPLE, for every sample document.
4. `.venv/bin/python scripts/upload_templates.py`: stores the 57 templates and checklists.

**Changing the bucket:** update `backend/.env`, give the AWS user the policy and the bucket the CORS rule (S3 plan, section 9), then run `.venv/bin/python scripts/move_to_new_bucket.py` to see what would move, and again with `--go` to do it. It only accepts files that match the checksum in the database, and lists the ones it cannot find.

**Portal passwords** (GST, TRACES …) are encrypted with `PORTAL_SECRET_KEY` in `backend/.env`. Create it once with `.venv/bin/python scripts/make_portal_key.py` and keep a safe copy: without it the saved passwords cannot be read again.

## Scope / status
Built: login and change password, users, permissions and approvals, client onboarding, dashboard, calendar, Work Center, GST returns, TDS returns, audits, notices, checklists, 1-to-1 communication with unread, documents (S3 upload, download, versions), templates.

Not built: reading figures or clients from Excel files, filing on the GST/TRACES portals, comparing newly uploaded files, sending WhatsApp messages or e-mail, reminders at the exact minute, the search box in the top bar, editing firm settings or the plan, virus scanning of uploads.

Before real use: change the demo logins' passwords, use SSL for PostgreSQL, move to Python 3.10 or newer, and have the tax rates, due dates and audit clause lists checked by a CA.
`frontend/tailwind.config.js` is reconstructed from `src/styles/tokens.css` (the original config was not in the supplied source).


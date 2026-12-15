# AuditLens – gap fixes and Platform Owner (12 Dec 2026)

This document lists every change made today, why it was made, how it was tested, and what is still open.

- Full code difference: `docs/AuditLens_gaps_and_platform_owner_2026-12-12.diff` (1,902 lines)
- Backup of the old live files: `/Users/spicarts/Downloads/AuditLens_backup_2026-12-12_gaps_platform/` (18 changed files; `NEW_FILES.txt` lists the 13 new files)
- Earlier today (separate backup `AuditLens_backup_2026-12-12_future_year/`): future-year fix A1 and the Thrinethra login A2.

**Status:** live. The API was restarted (PID 82709). The web server reloaded the new screens by itself.

---

## 1. Work in order

| Step | What | Result |
|---|---|---|
| A1 | Future financial year: uploads into a year that has not started are refused; the folder script no longer makes folders for future years | Live (earlier today) |
| A2 | Client login for Thrinethra (client 5): user 20, code `cli_007`, thrinethra098@gmail.com | Live. Made through the real screen. The test password is in `.run/thrinethra_test_login.txt` (only you can read it) |
| Gap scan | Frontend ↔ backend ↔ database compared: every screen call, every API route, permission rows, duplicate rules | Section 2 |
| Gap fixes | 8 fixes | Section 3, live |
| Platform Owner | New top level above every firm | Section 4, live |

## 2. Gaps found

| # | Gap | Layer | Fixed? |
|---|---|---|---|
| G1 | Top-bar **Search** only showed "Search coming soon" | Frontend | Yes |
| G2 | Clients **"Import Client Template"** only showed "not built yet" | Frontend | Yes |
| G3 | Ticks **Add / Change / Delete** in User Management › Permissions had no effect. Only "View" was checked | Backend + frontend | Yes |
| G4 | The same client could be added twice under the same name (only PAN, CIN, LLPIN and GSTIN were checked) | Backend | Yes |
| G5 | **Profile photo / client logo**: the server and the S3 folder were ready, but no screen used them | Frontend | Yes |
| G6 | **Delete a document**: the API existed (`DELETE /documents/{id}`), but there was no button | Frontend | Yes |
| G7 | Onboarding: the "Saving" state was not used, so a double click could send the form twice | Frontend | Yes |
| G8 | Documents: a dead "Generate template" button that only pretended to work (all 28 templates already have files) | Frontend | Removed |
| G9 | No owner above the firms: firms could only be made by script, with no central password reset, billing or logs | All layers | Yes (section 4) |
| O1 | WhatsApp / e-mail sending | – | Not built (needs a provider account) |
| O2 | Automatic reminder sender (scheduler) | – | Not built |
| O3 | Settings: the firm cannot edit its own details. The Platform Owner can now do it | – | Partly |
| O4 | Document list shows at most 500 rows (no paging) | Backend | Open |
| O5 | Version history of a document: the API exists (`/documents/{id}/versions`), but there is no screen | Frontend | Open |
| O6 | TDS challans/deductees routes | GST/TDS/Audit | Not touched (out of scope by your rule) |
| O7 | S3: 66 empty `FY_2027_2028/` folder markers | AWS | **Waiting for your delete approval (A4)** |

## 3. Gap fixes (live)

| # | Change | Files | How it was tested |
|---|---|---|---|
| G1 | Search window (button or Ctrl/⌘ K). It searches clients, work items, documents and people that the person may already see. Nothing new is sent to the server; arrow keys and Enter work | `layouts/SearchDialog.tsx` (new), `layouts/TopBar.tsx` | Browser: "Sunrise" found the client, 2 work items and the files; another firm's name found nothing |
| G2 | CSV import. It reads the template columns and adds each line through the normal onboarding (all rules apply). Each line shows its result | `features/clients/ImportClientsDialog.tsx` (new), `ClientsPage.tsx` | Browser: 1 client added; the repeated name refused with a clear message |
| G3 | Server: `may_do` / `require_right`. Upload and new version need **Add**, Verify needs **Change**, Delete needs **Delete**; adding/editing a client needs Clients Add / Change. The Super Admin always may. Screen: the buttons are hidden when a tick is off (`canDo`) | `core/deps.py`, `documents/service.py`, `clients/service.py`, `usePermission.ts`, `DocumentsPage.tsx`, `ClientsPage.tsx`, `ClientDetailPage.tsx` | `tests/test_gaps.py`: 403 when the tick is off, allowed when it is on again |
| G4 | Same legal name in one firm is refused (capitals and spaces ignored), unless both clients have a PAN. Two different people with the same name and their own PANs are still allowed. A lock stops two people adding the same name at the same moment | `clients/service.py` | `tests/test_gaps.py` (5 cases), and the browser import |
| G5 | Photo picker (PNG/JPG up to 2 MB). Own photo in "My profile"; client logo on the client page. The photo is shown in the top bar. Stored in S3 `common/…/profile_images/` | `PhotoPicker.tsx`, `usePhoto.ts` (new), `EditUserDialog.tsx`, `ClientDetailPage.tsx`, `TopBar.tsx`, `api/documents.ts` | Type check and build; server rules already tested |
| G6 | Delete button next to Download, with a confirm question. It follows the Delete tick | `DocumentsPage.tsx`, `api/documents.ts` | `tests/test_gaps.py` (204 when allowed, 403 when not) |
| G7 | Final onboarding button is turned off while saving and shows "Saving…" | `ClientOnboardPage.tsx` | Type check and build |
| G8 | Fake Generate button removed | `DocumentsPage.tsx` | Type check and build |

## 4. Platform Owner ("Superior Admin")

**What it is.** A new role, `platform_owner`, above every CA firm. It sits in its own hidden firm `PLATFORM`, which has no clients, years or files and is never listed. The owner sees only the **Platform** screen. On purpose, the owner can **not** open the clients, files or messages inside a firm: the server refuses every address except `/platform/*` and `/auth/*`.

| Feature | Where | What it does |
|---|---|---|
| Firms list | Platform › Firms | Each firm with its plan, people (active / allowed), clients, files and storage, current year, subscription, last login, on/off |
| **Add firm** (company 1, company 2, …) | "Add firm" | One step makes the firm, its current and previous financial year, a one-year subscription and its **first Super Admin** (name, e-mail, first password). That Super Admin then adds everyone else as usual |
| Switch a firm off / on | "Switch off" | Everybody of that firm is signed out at once and cannot sign in ("This firm's AuditLens account is switched off"). **No data is deleted** |
| People of a firm | "People" | Every person, role, last login, locked or not |
| **Reset password** | People › Reset password | Sets a new password, unlocks a locked login and signs the person out everywhere |
| Switch a person off / on | People › Switch off | Same as above, for one person |
| **Billing** | Platform › Billing | All subscriptions and invoices. "Change" sets plan, state (active / suspended / expired / cancelled), end date, limits and amount paid. The firm's plan and user limit follow |
| **Logs** | Platform › Logs | "What people did" (activity log) and "Sign-ins" (time, IP, device), for all firms or one |

Every owner action is written to the activity log (firm create, status change, password reset, subscription change).

**Files:** `backend/app/modules/platform/` (new: schemas, service, router), `backend/scripts/platform_owner.py` (new), `core/deps.py`, `auth/service.py`, `main.py`; frontend `features/platform/PlatformPage.tsx`, `shared/api/platform.ts` (new), `router.tsx`, `Sidebar.tsx`, `TopBar.tsx`, `AppShell.tsx`, `usePermission.ts`, `types/index.ts`.

**Database:** no table changes. It uses the existing `tenants`, `users`, `roles`, `financial_years`, `billing_schema.subscriptions` / `subscription_invoices`, `activity_logs`, `user_sessions`.

**Tests:** `tests/test_platform.py` (4 tests). Browser test on the copy: owner login opens Platform; firm added from the screen; password reset with the message shown; billing and logs listed.

### Making the owner login (not done yet: you choose the e-mail and password)
Run this once from `AuditLens/backend`, with your own name and e-mail. It asks for the password twice and never shows or stores it in plain text:

```bash
cd /Users/spicarts/Downloads/AuditLens/backend && .venv/bin/python scripts/platform_owner.py --name "Your Name" --email you@example.com
```

It adds the role `platform_owner`, the hidden firm `PLATFORM` and the login. Running it again changes nothing. It refuses an e-mail that already belongs to a firm user.

## 5. Evidence

| Check | Result |
|---|---|
| Backend tests (copy, own temporary database and fake S3) | **140 passed** (was 133; new: test_future_year, test_gaps, test_platform) |
| Frontend type check (strict) | 0 errors |
| Frontend build | OK |
| Browser test on the copy | Platform: login, add firm, reset password, billing, logs. Firm: search, CSV import, duplicate refused |
| Found and fixed during the browser test | The owner's top bar asked for a profile photo (403). The owner's "My profile" used a firm address. Both are now hidden for the owner |
| Before going live (read only) | All 3 live firms are on (BANYAN 4, DEMO 12, LOTUS 4 active people), so the new "firm switched off" check locks nobody out |
| After going live | API health OK; `/platform/firms` without login → 401; 8 platform routes listed; the web server compiles every changed screen; no errors in the API log |
| Copy and live | The same, file by file (`diff -rq` empty) |

## 6. How to undo
1. Copy the 18 files from `AuditLens_backup_2026-12-12_gaps_platform/` back over `AuditLens/`.
2. Delete the 13 new files listed in `NEW_FILES.txt`.
3. Restart the API.

No database rows were changed by this release. If the owner login is made later, it is 1 role, 1 firm and 1 user row.

## 7. Still waiting for you
- **A3**: live upload / chat / Parquet tests with Thrinethra (writes rows and S3 files).
- **A4**: approved by you, but **not done**: see section 8.
- **A5**: removal of test data afterwards.
- Making the Platform Owner login (command in section 4).

## 8. A4 – S3 FY 2027-28 markers (approved, blocked by AWS permission)
- Fresh check before deleting (read only): 411 objects; 66 under `FY_2027_2028/` (DEMO 38, LOTUS 14, BANYAN 14). All end with `/` and are 0 bytes. Database links: 0 versions, 0 Parquet rows, 0 documents in 2027-28.
- Bucket versioning: cannot be read with the app's AWS user (AccessDenied).
- Delete attempt: the first delete was refused. The app's AWS user (`Thrinetra`) has no `s3:DeleteObject` permission. **Nothing was deleted.** A re-check shows the same 411 objects and the same 66 markers.
- The exact list of the 66 keys: `docs/S3_FY_2027_2028_markers_to_delete_2026-12-12.txt`.
- The AWS permissions were not changed (rule: no IAM changes).
- To finish it, someone with delete rights runs (one exact key at a time, no recursive delete):
  `while read -r k; do aws s3api delete-object --bucket auditlens2 --key "$k"; done < docs/S3_FY_2027_2028_markers_to_delete_2026-12-12.txt`
- Undo: the markers are empty, so `scripts/create_folders.py --go` can make them again. From 1 Apr 2027 the first real upload makes the folder by itself.

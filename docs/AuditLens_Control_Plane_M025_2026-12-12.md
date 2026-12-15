# AuditLens: control-plane tables (M025, approval A1), 12 Dec 2026

**Scope approved:** "Start A1 only". Database layer only. No backend, frontend, API or AWS change.
The app was not restarted because no code changed.

## What was added (live database `Audit_lens`)
| Object | What it is for |
|---|---|
| `core_schema.tenants` + 23 columns | Full firm details: display name, firm type, registration no., ICAI FRN, TAN, website, address, city, district, state, country, PIN, timezone, FY start month, logo path, billing contact. Plus **`status`** (lifecycle) and **`public_id`** (a random UUID that identifies the firm across databases and AWS; it is never a counter). |
| trigger `trg_tenant_status_sync` | Keeps the old on/off switch (`is_active`) and the new `status` in step, so today's screens keep working. Switching a firm off sets `suspended`; `archived` and the other non-working states switch it off. |
| new schema `platform_schema` | The control plane. |
| `platform_schema.firm_infrastructure` | How each firm is hosted: database `managed`/`firm` and AWS `managed`/`firm`, plus the non-secret settings (host, port, TLS, bucket, prefix, role ARN, KMS ARN). It keeps **only a reference** to a secret, never a password or key. The `external_id` is made by AuditLens. Only PostgreSQL is allowed as an engine. A managed firm cannot carry connection details. A new firm gets its row automatically (trigger); the PLATFORM firm gets none. |
| `platform_schema.infrastructure_checks` | History of every connection test (empty for now). |
| `billing_schema.subscription_plans` + columns | `plan_code` (unique), currency, tax %, trial days, grace days, description. Tax, trial and grace are **left empty**: these are your decisions. |
| `billing_schema.subscriptions` + columns and rules | `extra_pan_capacity`, `trial_ends_on`, `grace_ends_on`. Status must be trial / active / grace / expired / suspended / cancelled. The expiry date cannot be before the start date. **One current subscription per firm.** |
| `billing_schema.subscription_history` | Every change to a subscription. |
| `billing_schema.payments` | Payments against an invoice of the same firm. The same bank/UPI reference cannot be recorded twice. |
| `billing_schema.pan_ledger` | The PAN count: reserved → active → released. **A PAN counts once per firm**, and separately in each firm. The PAN must be in the normalised `AAAAA9999A` form. |
| `core_schema.user_invitations` | One-time activation / password-reset links. Only a SHA-256 hash of the link is stored, with one open link per user and purpose. |

Tables: 108 → **114**. Schemas: 10 → 11. All new ids use the existing counter rule (1, 2, 3 …), so a later BIGINT step (A8) would convert them with everything else.

## Rows written on live
| What | Rows | Notes |
|---|---|---|
| Firm status, display name | 4 firms | All `active` (all were switched on); display name = company name. |
| Hosting rows | 3 | DEMO, LOTUS, BANYAN: AuditLens database + AuditLens AWS (exactly today's setup). |
| Plan codes | 2 | `starter`, `professional` (taken from the names). |
| PAN ledger | 7 active | DEMO 5, LOTUS 1, BANYAN 1. Deleted clients and the firm's own PAN are left out (none existed). |
| Subscriptions | **2 added** | LOTUS and BANYAN. (The plan said 3 firms lacked one; the correct number is 2, because the PLATFORM firm must not have a subscription.) |
| Subscription history | 2 | Type `backfilled`, marked "to be confirmed". |
| Payments | 1 | DEMO's invoice INV-2026-001 was already marked paid (₹49,999 on 5 Apr 2026). The mode is unknown, so it is recorded as `other`. |

### ✔ Confirmed by you on 12 Dec 2026: the two added subscriptions (kept as they are)
I did not invent commercial terms. I used the rule the app already uses for a new firm:

| | LOTUS | BANYAN |
|---|---|---|
| Plan | `demo` (from the firm record; there is no "demo" plan in the plan list) | same |
| PAN capacity | 10 (= the firm's user limit, since no client limit was ever set) | same |
| Users / storage | 10 / 10 GB (from the firm record) | same |
| Period | 12 Dec 2026 – 31 Mar 2027, renewal 1 Apr 2027 | same |
| Status / amount | active / ₹0 | same |

You confirmed these terms on 12 Dec 2026. The note in the live subscription history still says "to be confirmed"; it was left unchanged (changing it would be another write to live).

## Checks done (evidence)
1. **Rehearsal on a copy of live** (full `pg_dump` restored into a temporary local PostgreSQL): apply ✔, results as above ✔, **undo ✔ (database identical to before, by fingerprint)**, re-apply ✔.
2. The one-file script was rebuilt and **proved identical** to the numbered migrations. The sample data loads and checks itself: 110 tables, 636 rows.
3. **Tests: 168 passed** (149 before + 19 new in `backend/tests/test_control_plane.py`). The new tests cover: a new firm gets its hosting row; status ↔ on/off; bad TAN / PIN / status refused; managed hosting cannot hold connection details; wrong role ARN, MySQL, `../` prefix and TLS off are refused; a PAN counts once per firm; a released PAN can be reused; a ledger needs a normalised PAN; one current subscription; bad dates and status refused; a payment needs the same firm's invoice; no duplicate reference; only hashes for invitations.
4. **Live, read-only before:** M025 not present, 7 valid client PANs, 0 missing, no duplicate invoice numbers, no bad statuses.
5. **Live apply:** exit 0, one transaction.
6. **Live after (fingerprint):** only `tenants`, `subscription_plans` and `subscriptions` changed, plus the new tables. Every other table is unchanged.
7. API still answers (`/docs` 200; protected routes 401 without login). No new errors in the API log.

## Not done / not verified
- **The PAN limit is still not enforced.** The ledger exists, but adding a client does not use it yet. That is A2.
- Nothing uses the new firm fields, hosting rows, payments or invitations yet (A2–A7).
- Small follow-up for A2: if the platform owner sets an expiry date before the start date, the database now refuses it, but the app shows a general error instead of a clear message.
- No login to the live app was done (not needed).

## Files
- New: `database/140_platform_M025.sql`, `database/rollback/M025_rollback.sql`, `backend/tests/test_control_plane.py`.
- Changed: `database/full/AuditLens_Create_All.sql`, `database/seed/AuditLens_Sample_Data.sql`, `backend/scripts/apply_migrations.sh` (adds 140), `backend/scripts/build_create_all.sh` (counts schemas in the header), `backend/tests/test_sample_data.py` (110 tables, 108 id tables).

## Backup and undo
- Backup: `/Users/spicarts/Downloads/AuditLens_backup_2026-12-12_M025/`: the full live dump `live_full_before_M025.dump`, the database, scripts and tests folders as before, and `db_fingerprint_before_M025.txt`.
- Undo: stop the app, then run `database/rollback/M025_rollback.sql` (one transaction). It removes everything above, **including the two added subscriptions**, and leaves all older data as it was. Tested on the copy.
- Full restore if ever needed: `pg_restore` of the dump above into an empty database.

## Decisions still open (yours)
Archived/inactive clients in the PAN count, downgrade below usage, grace days, tax %, trial length.

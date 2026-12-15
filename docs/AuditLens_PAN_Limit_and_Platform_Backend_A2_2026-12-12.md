# AuditLens: PAN limit and platform backend (approval A2), 12 Dec 2026

**Scope:** backend code only. No database schema change, no frontend change, no AWS change.
The live API was restarted to load the new code.

## Your policy decisions (now in the code)
| Question | Your answer | What the app does |
|---|---|---|
| Client without a PAN | **PAN required** | A new client must have a valid PAN. An existing PAN cannot be removed. Old clients without a PAN are not touched (there are none on live). |
| Switched-off client | **Frees its place** | Switching a client off frees its place. Switching it on again needs a free place; at the limit it is refused. A client can be added switched off even at the limit. |
| Expired subscription | **Block new clients** | When the status is expired / suspended / cancelled, or the last day has passed, adding or switching on a client is refused with a clear message. Everything else keeps working, and no data is touched. |
| Limit lowered below use | **Allow, freeze new** | The change is saved, and the answer carries a warning. Existing clients keep working; new ones wait until there is room. |

The "last day" is the grace end if one is set, else the trial end for a trial, else the expiry date. Grace and trial are not used until the platform owner sets them.

## How the PAN limit works
- Capacity = the current subscription's PAN limit (`max_organizations`) + `extra_pan_capacity`.
- Each switched-on client's PAN has one "active" row in `billing_schema.pan_ledger`. The same PAN is the same client, so it counts once. A new PAN on a client moves its place; it does not take a second one.
- Every add, switch-on or PAN change first **locks the firm's subscription row**, so two saves at the same moment cannot both take the last place. Tested: **20 clients added at the same moment against 5 free places → exactly 5 saved, 15 refused.**
- New page for the firm (Super Admin / Admin): `GET /api/v1/clients/pan-limit` shows used, capacity, free, and whether a client can be added (with the reason if not).
- Code: `backend/app/core/subscriptions.py` (new), used by `modules/clients/service.py`.

## Platform owner backend (new and changed routes)
| Route | What it does |
|---|---|
| `GET/POST /platform/plans`, `PATCH /platform/plans/{id}` | The plan catalogue lives in the database. The code no longer has a fixed list (starter/professional/enterprise). Plan fields: code, name, cycle, PAN limit, users, storage, price, currency, tax %, trial days, grace days, description, on/off. Changing a plan does not change subscriptions that already exist. |
| `POST /platform/firms` | The plan must be an active plan of the catalogue. Limits and amount left empty come **from the plan**. It accepts the new firm details (type, TAN, ICAI FRN, registration no., website, address, city, district, state, country, PIN, timezone, FY start month, billing contact). It writes a subscription history row. |
| `PATCH /platform/firms/{id}` | Edits the same details, plus **status**: active / suspended / archived. Suspended and archived sign everyone of the firm out at once. |
| `PATCH /platform/subscriptions/{id}` | Edits plan (checked only if it changes, so old plans such as "demo" keep working), status (trial, active, grace, expired, suspended, cancelled), start / expiry / trial-end / grace-end dates, users, PAN limit, extra PANs, amount, and a note. **An expiry date before the start date now gives a clear message** (A1 follow-up). Every change writes a history row; a lower limit returns the warning. |
| `GET /platform/billing` | Now also gives PAN used / capacity per subscription, the received amount per invoice, and the list of payments. |
| `POST /platform/invoices` | A new invoice for a subscription. Invoice numbers are unique. |
| `POST /platform/invoices/{id}/payments` | Records a payment (bank transfer, UPI, cheque, card, cash, other). The same reference cannot be recorded twice, and paying more than is due is refused. The invoice turns "paid" when the payments reach its amount. **No tax is added** (your tax decision is still open). |
| `GET /platform/firms` | Now also gives status, all firm details, PAN used and PAN capacity. |

The platform owner still cannot open any client data. Every change is written to the activity log.

## Other code that had to follow
- Dev-only demo seed (`auth/service.py seed_demo`) and `scripts/add_sample_firms.py` now give their firm a subscription, with the same terms M025 gave LOTUS and BANYAN.
- Three older tests assumed a client could be saved without a PAN; they now check that it is refused.

## Checks done (evidence)
1. **Tests: 175 passed** (168 before + 7 new A2 tests): plans from the catalogue; PAN counted once; refused when full; a switched-off client frees its place; switching on at the limit is refused; a PAN change keeps one place; a lower limit gives a warning and freezes new clients; extra places help; expired blocks new clients only (existing clients readable and editable); dates checked; 20 at once → 5; invoice, partial payment, duplicate reference, over-payment, paid; archived firm signs everyone out; bad TAN refused.
2. Live code = tested copy (file by file, and the whole `app` folder).
3. Live API restarted: new PID 9013, `/docs` 200, the new routes are present, and anonymous calls are refused with 401. No errors in the log.
4. **Live, read-only:** DEMO 5 of 50, LOTUS 1 of 10, BANYAN 1 of 10. All active until 31 Mar 2027. The places used match the switched-on clients exactly, so no firm is blocked.
5. No login to the live app was done.

## Not done / things to know
- **The current screens are not changed (that is A4):**
  - The add-firm screen still offers "enterprise". Live has only `starter` and `professional`, so choosing "enterprise" is refused with "Choose one of: professional, starter" until you add that plan.
  - The client form does not mark PAN as required yet. Saving without a PAN is refused, but the message shown is the technical one.
  - There are no screens yet for plans, payments, firm details or the PAN usage.
- The first Super Admin's password is still typed by the platform owner (A3 replaces this with an activation link).
- Reserve-then-confirm for firms with their own database comes with A7. For now, everything is in one database and one transaction.
- Still open (yours): tax %, trial length, grace days.

## Backup and undo
- The previous versions of the 11 changed files are in `/Users/spicarts/Downloads/AuditLens_backup_2026-12-12_A2/`. `app/core/subscriptions.py` is new.
- Undo: copy those files back, delete `app/core/subscriptions.py`, and restart the API. No database change needs undoing (A2 wrote no schema; the ledger rows it writes are normal data).

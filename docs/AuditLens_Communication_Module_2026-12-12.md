# AuditLens – Communication Module (live 12 Dec 2026)

**Status:** built, tested and live. WhatsApp and e-mail run in **test mode** (inside AuditLens) until real keys are added.
**On live, both channels are switched OFF.** The Super Admin switches them on in Communication → Admin.

## 1. What the module does

| Area | What works now |
|---|---|
| **Team chat (internal)** | One-to-one chats and **team groups** (with a name, optionally about one client). Staff only: a client can never see or join them. A group can be marked **Sensitive**. |
| **Client communication (external)** | Three channels per client: **Portal** (the in-app chat, as before), **WhatsApp** and **E-mail**. Each client has one WhatsApp and one e-mail conversation, so the full history stays together. |
| **Incoming** | A message from WhatsApp or e-mail is matched to the client by **mobile number** (last 10 digits, any format) or **e-mail**, using the client record, its contacts and its client logins. It is linked to the document request it answers (a reply to the request, or the only open request). Files are stored as normal client documents (type "requested"), with the same file-type checks as uploads. Refused files (e.g. `.exe`) are named in the message and never stored. The CA and the article get an alert. |
| **Unknown sender** | Goes to **Clients → Not linked**. A CA Admin or the Super Admin links it to a client with one click. Earlier messages from that client are kept and merged. |
| **Outgoing** | Send any message to a client by WhatsApp or e-mail (types: Message, Query, Query reply, Engagement update). On a client's **Documents → File requests**, the **WhatsApp** and **E-mail** buttons send the whole request (all open items and the due date). |
| **Automatic** | Reminder *N* days before the due date (N set per channel, default 3). Overdue alert the day after the due date, then once a week. Each one is sent at most once a day (`reminder_log`). It uses the channel the request was sent on. Run daily: `backend/scripts/send_reminders.py` (`--dry-run` only lists). |
| **Delivery status** | Every message sent to a client shows **Sent / Delivered / Read / Not delivered (with the reason)**. Status never goes backwards. |
| **Search** | The search box finds names and message text, across your chats and the client WhatsApp/e-mail conversations. |
| **Super Admin oversight** | **All** tab: every conversation, internal included. Opening one you are not in shows a yellow "you are reading this; it is logged" bar and no reply box. **Sensitive** chats ask for a reason first. Each reading is logged once (not on every screen refresh). **Admin** tab: channel settings, counts for 30 days, "Not delivered" list, "Waiting for the client" (requests asked with no answer yet), test form, access log. |
| **Separation rule** | Internal → never to a client. Enforced in the database (group = internal only; direction internal ⇔ source internal), in the API (team groups refuse client members; a client gets 403/404 on internal lists and chats), and on screen (a client sees only their portal chats). |

### Who can do what
| | Client | Article | CA Admin | Super Admin |
|---|---|---|---|---|
| Own portal chats | ✔ | ✔ (own) | ✔ (own) | ✔ |
| Team chats, groups | – | ✔ | ✔ | ✔ |
| WhatsApp / e-mail to a client | – | only clients assigned to them | ✔ | ✔ |
| Link an unknown sender | – | – | ✔ | ✔ |
| Read others' chats (logged) | – | – | – | ✔ |
| Channel settings, overview, access log | – | – | – | ✔ |

## 2. Database (migration M024, `database/130_communication_M024.sql`)
- `conversations`: new `is_group, is_sensitive, status (open/unassigned/closed), external_address, assigned_to, audit_engagement_id, created_by`; one WhatsApp and one e-mail conversation per client; one waiting conversation per unknown sender.
- `messages`: new `direction (internal/in/out), purpose, delivery_status, delivery_error, delivery_updated_at, document_request_id, external_address`; a provider message is never stored twice; full-text index for search.
- New tables: `channel_settings`, `access_log`, `reminder_log` (101 → 104 tables in the sample data; 105 → 108 on live).
- The two-people rule now applies only to one-to-one chats.
- **Data moved on live:** the 12 chats with a client became `portal`, each linked to its client and its CA; 10 team chats unchanged; all 52 messages kept.
- Undo: `database/rollback/M024_rollback.sql` (deletes WhatsApp/e-mail conversations and groups made after M024).
- `AuditLens_Create_All.sql` rebuilt and proven identical to the numbered files. The sample data has a WhatsApp conversation, an unknown sender, a reminder and an access-log row.

## 3. Files
Backend: `communication/channels.py` (new: test channel, WhatsApp Cloud API, Gmail API), `communication/external.py` (new: matching, files, sending, reminders, linking), `communication/service.py`, `router.py`, `schemas.py`, `archive.py` (unknown senders are archived only after linking; team groups go to the owner's folder, not a client's), `core/config.py`, `core/storage/s3.py`, `main.py`, `scripts/send_reminders.py`, `scripts/fetch_email.py`.
Frontend: `CommunicationPage.tsx` (Team / Clients / All / Admin), `CommAdminPanel.tsx` (new), `shared/api/communications.ts`, `ClientDetailPage.tsx` (send buttons), dashboard group names.
**No GST, TDS or Audit file was changed.**

## 4. Tests (all run, all passed)
- Backend: **149 passed** (140 earlier + 9 new in `tests/test_communication.py`): settings only by the Super Admin; channel off → refused; request by WhatsApp → reply with a PDF from a differently written number → matched, linked to the request, file stored, `.exe` refused, alert, unread, reply; the same provider message twice → stored once; unknown sender → not linked → article refused → CA links; failed delivery shown in the overview; reminders on the right days and once a day; groups staff-only, sensitive needs a reason, each reading logged once, reading ≠ taking part; portal chat counted as client communication; webhook refuses wrong token and unsigned posts.
- Type check and build: clean.
- Browser (copy, temporary database): Team list; Clients (all / not linked / WhatsApp filter); WhatsApp history with Read/Delivered marks; reply → Sent; test incoming WhatsApp → linked to Green Pharma and its request; unknown e-mail → linked; sensitive group → reason → read-only; request sent by e-mail from the client page; client page shows all channels; client login sees only portal chats.
- Live (read only, no login): migration counts above; 15 routes present; anonymous calls refused (401); webhook wrong token 403, unsigned 401; new screens served.

Bugs found and fixed while testing: a client did not see staff messages as unread; the screen refresh wrote an access-log row every 5 seconds; the Super Admin saw unread badges on chats they only read; the chat header scrolled out of view.

## 5. Switching on real WhatsApp and Gmail (later)
1. Add to `backend/.env` (values are secrets; never in chat or the database):
   - WhatsApp: `WHATSAPP_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_APP_SECRET`, `WHATSAPP_VERIFY_TOKEN`
   - Gmail: `GMAIL_CLIENT_ID`, `GMAIL_CLIENT_SECRET`, `GMAIL_REFRESH_TOKEN`, `GMAIL_SENDER`
2. Restart the API. In Communication → Admin choose **WhatsApp Business Cloud API (Meta)** / **Gmail API**, fill in the firm's number or address, switch on, Save.
3. **WhatsApp needs a public HTTPS address**: Meta must reach `https://<your-host>/api/v1/webhooks/whatsapp`. The app now runs only on this Mac, so it needs hosting or a tunnel first.
4. Gmail: run `backend/scripts/fetch_email.py` every few minutes (it reads unread mail, files it, marks it read).
5. Run `backend/scripts/send_reminders.py` once a day.
6. Meta allows free-form WhatsApp messages only within 24 hours of the client's last message; outside that window, Meta-approved templates are needed (not built yet).

## 6. Not built yet
- Sending files to clients **by WhatsApp or e-mail** (files go through the portal chat).
- WhatsApp message templates; Outlook (the channel design allows adding it as one more provider).
- Scheduling of the reminder and e-mail scripts (they exist; nothing runs them automatically yet).

## 7. Backups
`/Users/spicarts/Downloads/AuditLens_backup_2026-12-12_communication/`: the live code before the change, `communication_schema_before_M024.sql` (data dump) and `db_fingerprint_before_M024.txt`.

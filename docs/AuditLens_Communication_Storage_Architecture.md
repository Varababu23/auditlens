# AuditLens — Communication & Chat Storage Architecture

**Status: PROPOSAL ONLY. Nothing here has been executed. Items marked "not FE-evidenced" are driven by your brief, not by frontend code, and need your explicit approval.**
Backend unavailable ⇒ how messages are actually stored today is **unverified**.

## 1. What the frontend actually does (evidence)
| Topic | Evidence | Finding |
|---|---|---|
| API | `shared/api/communications.ts` | 4 calls: list threads, create thread `{title?, participant_ids[], is_group?}`, list messages, send message `{content}`. **No attachment/file parameter anywhere.** |
| Thread type | `shared/types` `Thread` | `{id, firm_id, title?, is_group, created_at}`. `firm_id` = tenant. |
| Message type | `Message` | `{id, thread_id, sender_id, content?, file_name?, is_read, created_at}` |
| UI extension | `mock/data.ts` `ThreadExt` / `MessageExt` | thread: `channel` (internal/whatsapp/email/sms/portal), `participants[]`, `unread_count`, `pinned`, `typing`, `last_message`, `last_message_at`. message: `source`, `sender_name` (external senders), `external_ref` (WhatsApp/email message id), `subject` (email), `attachments[{name,size}]` |
| Conversation kinds | `is_group` + `channel` | 1:1 internal, group internal, and client-facing threads over WhatsApp/email/SMS/portal. **Not always two users.** |
| Message identity | only `id` | The FE has **no separate "Communication ID"**; Communication ID ≡ DB `message_id`. No redundant identifier should be created. |
| Not in UI | search of `CommunicationPage.tsx` | No reply-to, edit, delete, reactions, forwarding, mentions, read receipts per user, or participant leave. (Search box filters thread titles; channel filter chips; pinned section.) |
| Attachments | `MessageExt.attachments`, `useCommOutbox` (`OutgoingAttachment {name,size:string,url?}`) | Name + display-size string only. Outbox kinds: `doc_request`, `template_share`, `checklist_share` → converted into a thread message. **No upload exists**: `ClientDetailPage.onFile` toasts "demo — not stored". |

## 2. Existing database (verified from DDL, loaded in PostgreSQL 18.4)
- `conversations(conversation_id, tenant_id, organization_id?, branch_id?, task_id?, channel, title, is_resolved, created_at)`
- `conversation_participants(participant_id, conversation_id, user_id, role owner|member, joined_at)`
- `messages(message_id, conversation_id, sender_id?, content NOT NULL, message_type text|document|system, source, sent_at, is_read)`
- `message_attachments(attachment_id, message_id, document_id?, file_name, file_url)`
- No `tenant_id` on messages/participants/attachments ⇒ **cross-tenant links are not prevented by the database**. `documents` has `tenant_id`.

## 3. Relationship chain required by your brief
`User → Chat → Communication → Attachment → Document → AWS bucket/key`
`users.user_id → conversation_participants.user_id`; `conversations.conversation_id → messages.conversation_id`; `messages.sender_id → users`; `messages.message_id → message_attachments.message_id → documents.document_id → (storage columns, see Document architecture)`.
This chain **already exists structurally**. Gaps: no tenant guard, no storage columns on `documents`, `message_attachments.file_url` invites storing presigned URLs, nothing prevents an attachment row with neither a document nor a name.

## 4. Proposed changes (minimal, additive) — SQL in the Plan addendum (E-01…E-05)
| ID | Change | Why / evidence |
|---|---|---|
| E-01 | `messages`: add `subject`, `external_ref`, `sender_name` | FE `MessageExt` fields; external WhatsApp/email senders have no `users` row (`sender_id` already nullable) |
| E-02 | Add `tenant_id` to `conversation_participants`, `messages`, `message_attachments` (backfilled from the conversation) + composite FKs `(conversation_id, tenant_id)`, `(user_id, tenant_id)`, `(message_id, tenant_id)`, `(document_id, tenant_id)` | Your requirement 11.5 (no cross-tenant links). Not FE-evidenced. Requires `UNIQUE(x, tenant_id)` on conversations, messages, documents, users. |
| E-03 | `conversation_participants.last_read_at` | FE shows per-thread `unread_count`; with groups this must be per user. `messages.is_read` (single flag) cannot express it. **Needs D17 answer** (is unread per user?) |
| E-04 | `message_attachments`: CHECK (`document_id` or `file_name` present); unique `(message_id, document_id)` where document present; indexes on `message_id`, `document_id` | integrity; the same document may be re-shared in *different* messages (separate attachment rows, no duplicated document) but not twice in one message |
| E-05 | Do **not** drop `file_url`; documented rule: never store presigned URLs there | backward compatibility |

**Deliberately NOT added** (no FE evidence): `reply_to`, `edited_at`, `deleted_at`, message status, per-message `updated_at`, participant `left_at`/status, conversation `created_by`/`status`/`updated_at`, reaction/mention tables. `last_message`/`last_message_at` are derivable (`MAX(sent_at)`); `typing` is transient UI state; `pinned` — see D17.
`is_resolved` on conversations has no FE consumer today (informational).
Value domains: `channel` includes `portal` after migration M008 (already verified on the scratch DB); `message_type='document'` is the right type for attachment messages.

## 5. Group, 1:1 and client conversations
- 1:1 vs group: `FE is_group` has **no DB column**. It is derivable (participant count > 2 or `channel`), but the FE sets it explicitly at creation. **Recommend a column `conversations.is_group BOOLEAN NOT NULL DEFAULT FALSE`** (E-06, FE-evidenced: `createThread.is_group`, `Thread.is_group`). Without it a group with 2 members is indistinguishable from a 1:1.
- Client-facing threads: `organization_id` links to the client; participants are firm users (client contacts without logins appear via `external_ref`/`sender_name`).

## 6. Storage of message bodies — options (Step 9 comparison)
| Criterion | A. Messages in PostgreSQL | B. Parquet-backed | C. Hybrid (PG live + Parquet archive) |
|---|---|---|---|
| Retrieval/pagination `(conversation_id, sent_at)` | index, ms | needs scan/Athena-like engine | PG for recent, files for old |
| Search (thread title now; content search not in UI) | `ILIKE`/FTS later | external engine | split |
| Updates/deletes/read state | row update | immutable files, rewrite | PG only live |
| Transaction consistency with attachments | single transaction | impossible across S3+PG | live in PG |
| Existing implementation | DDL already has `messages` | **no Parquet code in the frontend** (see Parquet doc) | n/a |
**Recommendation: A** (PostgreSQL authoritative), with C only if you later confirm a real archive/analytics need. **Not B.** No message data should move between storage systems without a migration plan and approval; none is proposed.

## 7. Integrity matrix after E-02
| Rule | Enforcement |
|---|---|
| message → valid chat | FK (existing) + composite tenant FK |
| sender → valid user | FK (existing); composite not applied to `sender_id` (nullable, external senders) |
| participant → chat, user | FKs + composite tenant FKs; unique `(conversation_id,user_id)` (M011, verified) |
| attachment → message, document | FKs + composite tenant FKs |
| cross-tenant | rejected by composite FKs |

## 8. Questions for you (D17 and related)
1. Is read/unread tracked **per user** (E-03)? Is "pinned" per user or per thread?
2. Do client contacts without logins need participant rows (needs a contact FK) or are they only `external_ref`/`sender_name`?
3. Should `is_group` become a column (E-06)?

---
## UPDATE 2026-12-10 (supersedes earlier text where it differs)
- **No group communication; no pinning.** `is_group` (E-06) and `last_read_at` (E-03) were removed. Every chat is 1-to-1. A trigger (`trg_participants_max_two`) rejects a third participant.
- **Unread indicator = per message.** `messages.is_read` (existing) + new `messages.read_at`. A message is unread for its recipient while `is_read = FALSE`; the UI badge count is `count(*) WHERE conversation_id = X AND sender_id <> me AND NOT is_read`. When the recipient opens the chat the backend sets `is_read = TRUE, read_at = now()`. A CHECK prevents `read_at` on an unread message. Partial index `ix_messages_unread` serves the badge query.
- **Document traceability:** user → `conversation_participants` → `conversations` → `messages` → `message_attachments` → `documents` (`storage_bucket`, `file_path` = key, generated `storage_uri`) → Parquet via `parquet_record_refs` → `parquet_files`. Verified end to end with one SQL join on a test database.

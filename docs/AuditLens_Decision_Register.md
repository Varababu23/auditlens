# AuditLens — Decision Register

Numbering note: your brief numbers the decisions **D1 uniqueness, D2 client-user, D3 calendar/checklists, D4 GST sheets**. The preliminary report numbered them differently (its D3 = approvals, D4 = registrations, D5 = persist-or-local, D6 = GST sheets). **This register follows your numbering** and re-maps the rest:

| This register | Topic | Preliminary-report ID |
|---|---|---|
| D1 | Multi-tenant uniqueness / ownership | D1 |
| D2 | Client-role user ↔ client | (A1) |
| D3 | Persist calendar / checklists / personal items | D5 |
| D4 | GST sheet storage | D6 |
| D5 | Approval workflow | D3 |
| D6 | General registrations | D4 |
| D7 | Reconciliation | D7 |
| D8 | Status / vocabulary / optional phone | D8 |
| D9 | Admin / Article assignment mapping | D9 |
| D10 | Identifier contract (numeric FE ids vs UUID) | D10 |
| DX1–DX4 | New decisions found during source re-verification | — |

**Approval status for every item: PENDING.** I have not treated any recommendation as approved. Items that depend on business ownership, legal or accounting interpretation are flagged **ASK**.

---
## D1 — Multi-tenant uniqueness and ownership  **ASK**
- **Evidence:** all 31 UNIQUE constraints are global (PAN, CIN, LLPIN, GSTIN, TAN, email, mobile, codes). `organizations.tenant_id NOT NULL` ⇒ a client record belongs to exactly one tenant today. Design doc: "Multi-Tenant SaaS", Super Admin creates clients inside a CA firm; B2C owners add "firms". Login payload `{email,password}` has no tenant (`shared/api/auth.ts`) ⇒ email must stay globally unique.
- **Alternatives:** (a) **Tenant-owned clients** — every tenant has its own client row; uniqueness per tenant. (b) **Shared global client entity** — one `organizations` row linked to many tenants via a link table. (c) Keep global.
- **(a)** + two CA firms can serve the same PAN independently; simple isolation; − duplicates of the same real-world entity across tenants; cross-firm consolidation impossible. **(b)** + single source of truth; − much larger redesign (every tenant-scoped table references a link), privacy risk (one firm's data visible to another), conflicts with all existing `tenant_id` columns. **(c)** − the second firm cannot onboard a client already onboarded elsewhere (a functional blocker for SaaS).
- **Frontend impact:** none for (a); (b) would change client search/onboarding semantics.
- **Existing data:** (a) cannot fail on current data (a stricter-than-needed rule already holds); only dropping old constraints changes behaviour.
- **Backward compatibility:** (a) additive-first (new tenant-scoped unique indexes, old ones dropped only after approval).
- **Recommended:** **(a)**, keep `users.email`/`mobile` global. Implemented as SQL-plan D-01/C-01/C-02.
- **Needs from you:** confirm that a client is owned by **one** CA-firm tenant (no cross-firm sharing), and that a B2C business owner is also a tenant. If sharing is required, C-01/C-02 are removed and (b) must be designed.
- **D1b (separate): Row-Level Security** — not proposed for now. Pros: defence-in-depth against missing `WHERE tenant_id`. Cons: needs a per-request `SET app.tenant_id` in the backend (unverified/unavailable), plus policies on 77+ tables. Decision: approve/defer RLS after the backend is reviewed.

## D2 — Client-role user ↔ client  **ASK**
- **Evidence:** `User.client_id?: number` (`shared/types`); `AppShell.tsx` limits `client` role to `/clients/{client_id}`, `/communication`, `/documents`; design roles "Client Admin", "Client User"; B2C admin manages multiple firms.
- **Alternatives:** (a) `users.organization_id` (one client per user). (b) join table `user_organizations`. (c) reuse `organization_contacts` (no `user_id` there).
- **(a)** simple but one client only; B2C admin and group-company users cannot be supported. **(b)** many-to-many, `is_primary` serves the FE's single `client_id`. **(c)** no FK to users; mixes contacts with login identities.
- **Frontend impact:** API returns `client_id` = primary link (unchanged contract). **Data impact:** none (new table). **Multi-tenant:** `tenant_id` in the link; composite FK (C-02) prevents cross-tenant links.
- **Recommended:** **(b)** → SQL A-01.
- **Needs from you:** is a Client Admin allowed to see several client entities, and may "Client User" exist without a login (contact only)?

## D3 — Which calendar / checklist / personal items are persisted  **ASK**
| Item | Class | Evidence | Recommendation |
|---|---|---|---|
| Calendar events | user-specific, shareable | `useCalendarStore` (`ownerId`, `sharedWith`, `completed`) | **Persist** → B-13 |
| Custom checklists | user/firm-created, assignable | `useCustomChecklists` | **Persist** → B-14 |
| Work-item checklists | task-bound | `MOCK_WORKITEM_CHECKLISTS` | **Persist** (same tables, `scope='work_item'`) |
| Default checklist packs (14) | firm-wide reference content, generated JSON | `defaultChecklists.generated.json` | **Keep static** (content, not user data); per-client "received" state is not persisted anywhere today — ask if needed |
| Personal items | user-specific | `usePersonalSpace` | **Persist** (small) → B-15, or defer |
| Comm outbox | transient hand-off | `useCommOutbox` | **Do not persist**; replace by direct conversation/message creation |
| Theme / font / palette | device preference | `use*Store` | **Keep local** |
| Onboarding draft | temporary UI state | `auditlens-onboard-draft` | **Keep local** (or ask if server drafts are wanted) |
| Per-task reminder flags | preference + instance | `ReminderPrefs` | flags in `tasks.workflow_data.reminders`; instances in `task_reminders` |
- **Advantages/disadvantages:** persisting enables multi-device/shared use and notifications (design doc: calendar views, reminders) but adds 8 tables and requires FE API wiring that does not exist yet; keeping local = zero DB change but data is per-browser and cannot be shared (`sharedWith` is meaningless locally).
- **Needs from you:** approve the table above (especially personal items and default-pack "received" state).

## D4 — GST sheet storage  **ASK**
- **Evidence:** column lists for b2b, b2cl, b2cs, cdnr, cdnur, exemp, hsn, docs, 3B 3.1/4/5/6.1, annual (`GSTPage.tsx`); existing DB already has typed tables for b2b/b2cs/hsn but **missing columns** (`receiver_name`, `invoice_value`, `place_of_supply`, `rate`; b2cs `supply_type`, `cess`; hsn `total_value`, `rate`) — i.e. the existing tables do not currently satisfy the UI.
- **Alternatives:** (1) dedicated table per sheet; (2) one generic `gst_return_sheets(filing_id, sheet_code, payload JSONB)`; (3) **hybrid** — keep existing typed tables (+columns), add typed tables for new sheets, share where shape matches (CDNR+CDNUR; one section-coded table for 3B).
- (1) fully typed but most tables; (2) fewest tables, but no typed sums/constraints, harder reconciliation and Overview aggregates; (3) typed where numbers are summed/reconciled, minimal table count.
- **Recommended:** **(3)** → SQL B-04/B-05 (6 new tables). **Existing data:** none touched. **Frontend:** grids map 1:1 to columns; "Difference" columns are derived.
- **Needs from you:** confirm (3) vs (2). Also confirm whether the 3B section table may use NULL for unused columns.

## D5 — Approval workflow
- **Evidence:** `useApprovalStore` (4 types, statuses), Users approvals tab, design doc "single approval engine for GST, TDS, Audit, Document Verification".
- **Alternatives:** (a) Users-only table; (b) **generic** `approval_requests` (type, entity, payload JSONB) usable by filings later; (c) keep local.
- **Recommended:** (b) in `workflow_schema` (not `core_schema` as in the preliminary report), `approval_type` unconstrained → SQL B-01. **Impact:** none to existing data. **Open:** multi-step review→approve chains (design doc) are not implemented in the FE and are **not** modelled.

## D6 — General registrations (17 types)
- **Evidence:** onboarding steps 4–6; typed columns exist only for PAN/CIN/LLPIN/GSTIN/TAN.
- **Alternatives:** (a) generic `organization_registrations`; (b) typed table per registration; (c) JSON on `organizations`.
- **Recommended:** (a) → A-09; credentials remain in `portal_credentials`. (c) rejected: needs expiry tracking/queries; (b) rejected: 15 near-identical tables.

## D7 — Reconciliation
- **Evidence:** GST six recon types and rows; TDS rows (voucher/PAN/AIS/challan). Design doc adds statuses missing/duplicate.
- **Alternatives:** one table for both (JSONB rows) / **shared run header + two typed item tables** / separate full sets.
- **Recommended:** run header + `gst_reconciliation_items` + `tds_reconciliation_items` → B-07; `difference` is a generated column; the ≤500 auto-match tolerance stays an application rule (should it become a firm setting? — **ASK**). **Frontend:** inline edit and auto-match need an update API that does not exist yet.

## D8 — Vocabulary and optionality
| Item | Source evidence | Resolution |
|---|---|---|
| TDS `in_review` | `FilingStatus` includes `in_review`; `tds_returns.status` CHECK lacks it | widen CHECK (B-09b) |
| Notice statuses | FE `assigned/response_preparation/overdue/closed` = 6-step workflow stage; `overdue` derived | map to `workflow_stage`; **no DDL** |
| `portal` channel | `ChannelType` + onboarding `CommMode` | widen CHECKs, keep `sms` (B-12) |
| Optional phone | `UsersPage` `phone` optional vs `mobile NOT NULL` | `DROP NOT NULL` (A-03) — **ASK** if mobile is business-mandatory |
| TAN length | FE regex = 10 chars; DB 10 vs 20 | **no change** (20 ≥ 10; narrowing is destructive) |
| Missing FKs | `tds_returns` ↔ `tds_configurations`, onboarding_owner, template audit users | additive FKs (B-09, C-05) |
| Subscription link | `subscriptions.plan_name` text | nullable `plan_id` (C-04, low priority) |
| Audit question types | FE `yes_no_na`,`tabular` vs CHECK | widen (B-10b) |
| Notice `priority` | same domain as `severity` | **no column** (corrects the preliminary report) |

## D9 — Admin / Article assignment  **ASK**
- **Evidence:** `Client.assigned_admin_id`, `assigned_article_id`; onboarding "Assigned Admin (CA)" required, "Assigned Article" optional. DB: `relationship_manager_id`, `assigned_auditor_id`, `escalation_manager_id`. Design doc: admin monitors, article fills.
- **Alternatives:** map article → `assigned_auditor_id` (overloads an audit-specific meaning) or add `assigned_article_id`.
- **Recommended:** admin → `relationship_manager_id`; **add** `assigned_article_id` (A-07). **Needs from you:** confirm that "Assigned Admin" = relationship manager and not escalation manager.

## D10 — Identifier contract  **ASK**
- **Evidence:** every FE type and API signature uses `number` ids (`usersApi.get(id: number)`, `Task.id: number`, route `/clients/:id`); DB keys are UUID; WorkCenter uses string ids (`w1`, `c1`); mock data numeric.
- **Alternatives:** (a) API exposes UUID strings, FE types change `number → string` (compile-time change; JSON passes through at runtime); (b) add a numeric surrogate (`public_id BIGINT GENERATED ALWAYS AS IDENTITY UNIQUE`) on each API-exposed table and keep FE numbers; (c) migrate DB PKs to integers (destructive, rejected).
- (a) one identifier everywhere, no new columns, but needs a frontend type change you have told me not to make casually; (b) FE untouched, but 2 identifiers per entity and ~15 more columns/sequences, leaking sequence guessability.
- **Recommended:** (a), implemented as a **frontend typing change outside this DB plan**, because DB convention is UUID ("do not change existing identifiers"). Not decided → no DDL produced for D10. **Needs from you:** (a) or (b).

## DX1 — Transformations and JSONB shapes
`orgTypeOther/industryOther` → stored into `organization_type`/`industry_type` (value replaced); `natureOfBusiness[]` → stored in TEXT column (serialisation format needed); `communication_preferences` keys (17 properties of `SettingsProfile`), `compliance_configuration` keys (`financialYear`, `requiredDocuments`); `firm settings` keys in `system_settings`; display-name fallback; first/last-name split for users; `document_source` semantics (received vs sent has no explicit column). **Needs approval** of the rules (or tell me to add columns instead).

## DX2 — Module flags: client-level vs branch-level
`Client.gst_enabled/tds_enabled/audit_enabled` (API type) vs `branches.is_*_applicable`. Recommended: explicit org-level columns (A-07), branch flags unchanged. Alternative: JSON in `compliance_configuration` (not filterable).

## DX3 — Task and filing model
(a) `WorkType` (7 values) vs `TaskType` (4) vs numeric/text priority; (b) `Filing` (one FE entity) vs three DB tables (`gst_filings`, `tds_returns`, `audit_engagements`) with no filler/reviewer columns; (c) module-specific task fields in `workflow_data`; (d) "Others" tasks without a client. Recommended: `workflow_data` JSONB + value-domain mapping table in the API layer; `organization_id` nullable (B-02b). **Needs approval** of (d) and of the vocabulary mapping.

## DX4 — Audit vocabulary and configuration
Audit type labels differ ("Tax Audit" vs "Tax Audit (u/s 44AB)"); `reportingStandard`, per-type `enabled` flag, `fyEnd` (FilingConfigPage, orphan) have no direct columns; materiality is display text only. Recommended: canonical type values via `compliance_master` (master_type='audit_type'); materiality columns nullable (B-10). **ASK** (accounting rule): is materiality entered or computed (0.5%/75%/5%)?

## Additional questions (cannot be answered from source)
- **Q-TDS:** authoritative section/rate list and thresholds for `tds_section_master` (the FE's "≈2%" for 194H is not a rate).
- **Q-AUD:** see DX4.
- **Q-SEC:** retention/masking/encryption policy for Aadhaar, PAN, portal credentials; who may reveal portal passwords (FE shows them in plaintext).
- **Q-BE:** backend/API specification — without it every "backend → DB" step stays UNVERIFIED.


---
# ADDENDUM — Architecture decisions D11–D18 (from the master brief). All PENDING.

Common facts: frontend has **no** S3/Parquet/file-upload code (searched; see Parquet mapping doc); backend unavailable. "Evidence" below is limited accordingly.

## D11 — Where live communication data lives  **ASK (confirm)**
Evidence: FE consumes JSON threads/messages; DDL already has `conversations/messages/participants/attachments`. Alternatives: A PostgreSQL / B Parquet-backed / C hybrid. A: transactional, indexable, supports read state and updates, no new storage. B: immutable files, no per-row update, cross-store transactions impossible. C: A plus archive. Impact: A none (no migration). Security: A allows tenant FKs. **Recommend A.** No data movement proposed.

## D12 — What `documents.file_path` means, and S3 reference columns  **ASK**
Evidence: `file_path TEXT NOT NULL` exists; `client_notes` has `storage_provider/container/file_path`; FE stores no path. Alternatives: (a) reuse `file_path` as the S3 object key and add provider/region/bucket/version/checksum (F-01); (b) add `storage_key` too (duplicates). **Recommend (a).** Needs your confirmation of what `file_path` currently contains; no backfill is proposed. Existing data: unaffected (nullable). Backward compat: full.

## D13 — Approve architecture-driven (non-FE-evidenced) structures
E-02 tenant columns/composite FKs, E-03, F-01/F-02. Pros: DB-enforced tenant isolation and S3 traceability. Cons: not demanded by current FE; E-02 adds a redundant `tenant_id` to 3 tables. **Recommend approve E-02, F-01, F-02; E-03 only if D17 = per-user read state.**

## D14 — Parquet usage and metadata table  **ASK (blocked)**
No evidence of Parquet anywhere I can read. Cannot choose; need: does it exist, where, schema, who reads it. Until answered no table is created and the acceptance item "Parquet references represented" stays **unmet**.

## D15 — AWS policy (retention, deletion, orphan cleanup, versioning, checksum)  **ASK**
DB stores `storage_version_id`, `checksum_sha256`, existing `retention_until`/`is_deleted`. Bucket encryption/versioning/presign are infrastructure and backend concerns, outside this task. Decide: soft-delete only vs physical delete; who cleans orphaned objects.

## D16 — JSONB policy  — see `AuditLens_JSONB_Design_Analysis.md`
Recommend: JSONB only for J1–J8 shapes; promote stable filterable keys (e.g. `primaryCommMode`, `financialYear`) to columns if the backend filters on them. Key names require approval (links to DX1).

## D17 — Chat read state and pinning  **ASK**
Evidence: `ThreadExt.unread_count`, `pinned`. Per-user or per-thread? Per-user ⇒ `participants.last_read_at` (E-03) and, if pinning is per user, a participant flag. Per-thread ⇒ no columns beyond what `messages.is_read` gives.

## D18 — Client contacts without logins in chats
FE shows `sender_name`/`external_ref` for external senders. Options: keep as text on messages (E-01, recommended) or participant rows referencing `organization_contacts` (needs an FK and alters participants). Needs your call.

---
# RECORDED ANSWERS (user, 2026-12-10) — supersedes "PENDING" above where stated
| ID | Answer | Effect |
|---|---|---|
| D12 | `file_path` semantics and AWS paths/credentials will be supplied later (final development stage) | F-01/F-02 stay nullable, no backfill; **still open for confirmation** |
| D14 | Parquet files will be stored on AWS; bucket details later | No Parquet table created; **still open** (need bucket, schema, reader) |
| D15 | Soft delete; store checksum if recommended | Soft delete already exists (`is_deleted`, `deleted_at`); `checksum_sha256` included (M014) |
| D17 | Unread indicator like WhatsApp | Per-user unread ⇒ `conversation_participants.last_read_at` approved (E-03). **Pinning not answered** — no column added |
| D18 | Participants must be logged-in users | No contact participants; `sender_name` dropped from E-01; `subject`, `external_ref` kept (FE-evidenced) |
| D13 | Approved | E-02 (tenant columns + composite FKs), F-01, F-02 approved |
| D10 | API returns UUID strings | No DDL. Frontend `number → string` typing is outside this task (documented only) |
| Q-TDS / Q-AUD | GST, TDS, Audit modules deferred; tables stay empty | All GST/TDS/Audit DDL moved to `AuditLens_Migration_Deferred_GST_TDS_Audit.sql`, not part of the core run. `tds_section_master` not created now |
| Q-SEC | Store all client portal credentials encrypted; user passwords hashed | Already supported: `compliance.portal_credentials(encrypted_password, encryption_key_reference)`, `gst_registrations.encrypted_gst_password`, `users.password_hash`. **No DDL needed.** The encryption/hash algorithm and key management are backend/infrastructure; the DB must never hold plaintext or raw keys |
| `is_group` | Asked what it means | Explained in chat: it flags a multi-person (group) chat vs a 1-to-1 chat. Column `conversations.is_group` retained (E-06) unless you say otherwise |

## UPDATE 2026-12-10 (second answer set)
No group chats, no pinning ⇒ D17/D18 closed: 1-to-1 chats only, unread per message. Parquet tables created (D14 partly resolved: references stored; contents/bucket still to come). `is_group` and `last_read_at` removed from the plan.

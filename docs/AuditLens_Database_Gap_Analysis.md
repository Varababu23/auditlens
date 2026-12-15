# AuditLens — Database Gap Analysis

Each gap: ID · evidence (frontend file/property + DB object) · resolution (SQL-plan ID) or **deferred/ask**. Counts come from `AuditLens_Frontend_Database_Field_Mapping.csv` (304 mapping rows: Supported 115, Partial 85, Missing 77, Derived 11, UI-only 9, Unclear 7).

## 0. Corrections to the preliminary Phase 2 report (found by re-verifying source and SQL)
| # | Preliminary statement | Verified result |
|---|---|---|
| 1 | 77 tables / 10 schemas | **Confirmed** (static parse: 77 tables, 1,277 columns, 265 inline FKs + 8 deferred FKs, 31 named UNIQUE, 29 inline CHECK, 0 indexes/triggers/views/functions/sequences). `Create_All_Tables.sql` is byte-identical to the audited file. |
| 2 | "`user_permissions` has no `can_create`" | Confirmed, and `PermissionOverride.can_create` exists in `shared/types` (A-04). |
| 3 | B6 added `notices.priority` | **Wrong** — FE `priority` uses the same value domain as `severity`; no column needed. |
| 4 | Role list "super_admin/admin/article/client" | `UsersPage` create schema accepts only `super_admin|admin|article` (client users are not created there). |
| 5 | Existing GST sheet tables "✅" | **Incomplete**: b2b lacks receiver/invoice value/PoS/rate; b2cs lacks supply type/cess; hsn lacks total value/rate (B-04). |
| 6 | Not mentioned | `organization_contacts` has no `designation`; `organizations` has no `pan_holder_name`, `authorized_capital`, `paid_up_capital`; no storage for ≥15 registration numbers (A-06/A-07/A-09). |
| 7 | Not mentioned | Work Center supports multiple assignees + lead, tags, assignment history, and "Others" company without a client; DB has single `assigned_to` and `organization_id NOT NULL` (B-02). |
| 8 | Not mentioned | `notifications` has no `severity` while `Alert.severity` is rendered (A-05). |
| 9 | Not mentioned | Audit question types `yes_no_na`/`tabular`, observations without clause (B-10b). |
| 10 | Notice statuses "mismatch" | Resolved without DDL: FE status = workflow stage; `overdue` is derived. |
| 11 | Onboarding "two primary contacts" not flagged | Step 1 (`primaryContact*`) and step 2 (`pc_*`) both capture the primary contact; synchronisation rule undefined (DX1). |
| 12 | CARO applicability "no column" | Representable with `audit_stages.status='na'` + `notes` — no gap. |
| 13 | Many NOT NULL columns have no default and no FE source (e.g. `gst_registrations` flags/legal_name/status, `branches.branch_name/branch_code/state_code`, `organization_addresses.state_code`, `users.first_name`, `tasks.task_code`) | Backend must supply values; recorded as **Unclear** rows in the CSV (cannot verify). |
| 14 | Document-ID/`document_source` | `documents` has no explicit received/sent direction (DX1). |

## 1. FE → DB: unsupported (❌) — resolution
| Gap | Evidence | Resolution |
|---|---|---|
| G-01 client-role user link | `User.client_id` | A-01 (D2) |
| G-02 emergency contact | `UsersPage` payload | A-02 |
| G-03 `can_create`, `(user_id,screen)` unique | `PermissionOverride` | A-04 |
| G-04 approval queue | `useApprovalStore` | B-01 (D5) |
| G-05 alert severity | `Alert.severity` | A-05 |
| G-06 contact designation | onboarding steps 2 | A-06 |
| G-07 PAN holder name, capitals, module flags, article assignee | onboarding steps 1/4/7, `Client` type | A-07 (D9, DX2) |
| G-08 branch PAN | onboarding step 3 | A-08 |
| G-09 15+ registrations | onboarding steps 4–6 | A-09 (D6) |
| G-10 multi-assignee tasks, free-text company | Work Center | B-02 (DX3) |
| G-11 request-item description | `DocumentRequest.description` | B-03 |
| G-12 GST sheet columns/tables | `GSTPage` sheets | B-04/B-05 (D4) |
| G-13 prep mode | `prepMode` | B-06 |
| G-14 reconciliation (GST+TDS) | both recon tabs | B-07 (D7) |
| G-15 TDS section master | TDSPage | B-08 (needs Q-TDS data) |
| G-16 TDS minor head, config link | `minorHead`, `tan` | B-09 |
| G-17 audit materiality / risk model / question types / observation clause | AuditPage | B-10 (Q-AUD) |
| G-18 notice subject/sub-type | `MOCK_NOTICES` | B-11 |
| G-19 portal channel | `ChannelType` | B-12 |
| G-20 calendar | `useCalendarStore` | B-13 (D3) |
| G-21 checklists | `useCustomChecklists` | B-14 (D3) |
| G-22 personal items | `usePersonalSpace` | B-15 (D3) |

## 2. Partial / decision-dependent (⚠️) — no DDL unless noted
Phone optionality (A-03) · role seeding (data) · admin mapping (D9) · module flags (DX2) · JSONB shapes (DX1) · id contract (D10) · priority/type vocab (DX3) · filing union (DX3) · `quarter VARCHAR(6)` vs FE display string ("Q1 FY 2025-26" must be split) · FY formats ("FY 2025-26" vs "2025-26" vs DB 20-char text) — a canonical format must be fixed in the API layer (no DDL) · `document_source` direction semantics.

## 3. Database-internal inconsistencies — resolution
| Gap | Resolution |
|---|---|
| No indexes besides PK/UNIQUE | D-03 (evidence-based set) |
| Global UNIQUE vs tenant model | D-01 / C-01 / C-02 (D1) |
| 29 tables without `tenant_id` | C-01 for `branches`/`engagements` (others inherit via parent; adding tenant_id everywhere is **not** proposed — "avoid unnecessary duplication") |
| Missing natural-key uniques | D-02 |
| TAN 10 vs 20 | **no change** (justified, see D8) |
| `tds_returns` without config FK | B-09 |
| Unlinked plan tables | C-04 |
| Dangling UUIDs w/o FK | C-05 |
| Raw refresh token | C-03 |
| `row_version` without triggers/updated_at triggers | **deferred**: backend/ORM responsibility; FE never sends versions; triggers are a policy choice (ask) |
| Inconsistent V001/V002 audit columns & soft delete on child tables | **deferred**: changing 40+ tables is not justified by FE requirements |
| `organizations.storage_used_gb` unmaintained | deferred: derive from `documents` |
| Inline CHECK constraint names are auto-generated | verify in catalog before any DROP (Verification plan step 2) |

## 4. DB-ahead-of-UI (informational, no action)
See "DB columns with no current FE consumer" in `AuditLens_API_Database_Mapping.md`.

## 5. Frontend defects that affect data capture (outside DB scope; reported, not changed)
Users Role select not registered; `new Date('1 April')` → year 2001 in `gstAutoDueDate`; onboarding submit makes no API call; 7 uncontrolled registration inputs; `gstr*Due` never set; plaintext credentials displayed; mixed id types; Work Center local `MOCK_CLIENTS` shadows global mock ids.

## 6. Coverage statement
Field-level mapping covers every form and API payload read in the source: Login, User create + permissions + approvals, the full 7-step client onboarding (every `FormState`/`GSTEntry`/`BranchAddress`/`ContactPerson`/`SettingsProfile` property), Work Center create + detail actions, Calendar event form, Personal item form, custom checklist form, share/outbox, Communication, GST returns (all sheet column sets) and reconciliation, TDS returns and reconciliation, Audit (engagement selection, custom checklist item, risks, observations, tax forms, CARO), FilingConfig (orphan), Settings, Profile modal, orphan Tasks/Notices/ComplianceShell, Dashboard.
**Not mapped field-by-field (explicitly):** presentational/static data inside `AuditPage` sub-tabs (hundreds of mock cells beyond the structures above), `ReportsPage`/`CalendarPage` (orphan, display-only), TopBar/MobileNav quick-create menus (navigation only), WorkCenter drawer tabs beyond the actions listed, `DocumentsPage` template library (static assets), `ComplianceWorkspace` (orphan, mock). These contain no user-entered fields beyond those mapped; I did not read every JSX line of every file, so a residual risk of a missed input remains. Status of these is **Unclear/unverified**, not "complete".

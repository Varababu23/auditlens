# Firm onboarding by the Superior Super Admin: requirements matrix

## Context
You asked for a complete list of what is needed to onboard a firm: firm details, database, AWS storage, communication, subscription, billing and payments. It must cover all four database × AWS combinations and both kinds of communication set-up (AuditLens-managed or firm-owned).

**This is a list of requirements only.** Nothing will be built or changed until you approve it.

**Codes used in the tables**
- **M** = mandatory.
- **O** = optional.
- **C** = conditional (the rule in brackets says when it is needed).
- **S** = system-generated (nobody types it).
- **Now** = already exists in AuditLens today.
- **New** = to be built.
- "Firm DB" = the firm owns the database; "Firm AWS" = the firm owns the AWS storage.

---
## 1. The selections
| Choice | Option A: AuditLens-managed | Option B: firm-owned |
|---|---|---|
| Database | AuditLens PostgreSQL; data kept apart by firm id | the firm's PostgreSQL 14+; same structure as AuditLens |
| AWS storage | AuditLens S3 bucket, in the firm's own folder | the firm's S3 bucket, reached through a role AuditLens is allowed to use |
| WhatsApp | AuditLens's WhatsApp Business account; the firm's number is added under it | the firm's own Meta WhatsApp Business account and number |
| E-mail | AuditLens sending service, with the firm's name as sender | the firm's mailbox (Gmail/Microsoft 365 sign-in, or SMTP) |

| # | Database | AWS | Business data | Files |
|---|---|---|---|---|
| 1 | Managed | Managed | AuditLens DB | AuditLens bucket |
| 2 | Firm | Managed | Firm DB | AuditLens bucket |
| 3 | Managed | Firm | AuditLens DB | Firm bucket |
| 4 | Firm | Firm | Firm DB | Firm bucket |

**These rules apply to every combination:**
- Logins, users, the subscription, the PAN count and billing always stay in AuditLens.
- Communication can be chosen independently of the four combinations.
- If a store cannot be reached, nothing falls back to another store. The firm sees "Connection unavailable".

---
## 2. Firm information
| Field | Rule | Status |
|---|---|---|
| Legal name | M | Now |
| Display (trade) name | O | Now |
| Firm code | M, unique | Now |
| Firm type (proprietorship / partnership / LLP / company) | M | Now |
| ICAI firm registration no. (FRN) | M | Now |
| Registration / incorporation no. | C (LLP / company) | Now |
| Date of establishment | O | New |
| PAN | M, format checked | Now |
| GSTIN | C (if GST-registered) | Now |
| TAN | O | Now |
| Official e-mail | M | Now |
| Mobile | M | Now |
| Landline | O | New |
| Website | O | Now |
| Address line 1 | M | Now |
| Address line 2 | O | Now |
| City | M | Now |
| District | O | Now |
| State | M | Now |
| PIN code | M | Now |
| Country | M (default India) | Now |
| Time zone | M (default Asia/Kolkata) | Now |
| Financial year start month | M (default April) | Now |
| Logo | O | New (the column exists, no upload yet) |
| **Branches** (each one: name, code, address, GSTIN [C], contact person, phone, e-mail, head-office flag) | O, many | New (a `branches` table exists, but there is no onboarding screen) |
| Firm id | S | Now |
| Public id (used across databases) | S | New |
| Created date / created by | S | Now |
| Firm status | S | Now (active / suspended / archived); new states: pending configuration, validating, failed, connection unavailable |

## 3. First Super Admin
| Field | Rule | Status |
|---|---|---|
| Full name | M | Now |
| E-mail (login) | M, unique | Now |
| Mobile | M | Now |
| Designation (e.g. Managing Partner) | O | Now |
| ICAI membership no. | O | New |
| Password | S: the person sets it through a one-time link; nobody else types it | Now |
| Activation link (72 h, one use) | S | Now |
| Two-step login | C (when switched on for the server) | Now, switched off |
| Role, user id, created date | S | Now |

---
## 4. Database
| Requirement | Managed | Firm-owned |
|---|---|---|
| Engine and version | S (AuditLens PostgreSQL 18) | M: PostgreSQL 14 or later (no MySQL or SQL Server) |
| Host / IP | S | M; must be reachable from the AuditLens server; private and loopback addresses are refused unless you allow them |
| Port | S | M (default 5432) |
| Database name | S | M |
| Schema prefix | S | O (default: the standard 11 schemas) |
| TLS mode | S | M: `require` or stricter |
| CA certificate | — | C (`verify-ca` / `verify-full`) |
| Day-to-day user (read and write only) | S | M |
| Its password | S | M; stored as a secret, never shown again |
| Set-up user (creates and updates tables) | S | M; used only with approval |
| Its password | S | M; secret |
| Rights refused | — | `postgres` or any superuser is rejected |
| Network access | S | M: the firm allows the AuditLens server IP |
| Hosting (AWS RDS / Azure / own server) | S | O; for information |
| Region / data location | S (India) | O |
| Starting size | Plan limit | O; firm's choice |
| Connection test | — | S: reach, sign-in, TLS, version, rights |
| Structure check | — | S: tables created and checked |
| Backup | AuditLens: daily, kept 30 days | **Firm**: M, firm confirms its backup plan |
| Restore / recovery target | AuditLens: data at most 24 h old; back within 4 h | Firm commits its own |
| Maintenance (updates, patches, disk) | AuditLens | Firm |
| Structure updates on new AuditLens releases | AuditLens | AuditLens runs them with the set-up user; the firm is told before |
| Health check | S, daily | S, daily; failure → "Connection unavailable" |
| Last check result / time | S | S |
| Charge | inside the plan; extra storage as an add-on | no database charge; a possible "firm infrastructure" support fee |

## 5. AWS storage
| Requirement | Managed | Firm-owned |
|---|---|---|
| AWS account id | S | M |
| Region | S (ap-south-1) | M |
| Bucket name | S (`auditlens2`) | M; the firm creates it |
| Folder prefix | S (`AuditLens/{Firm}_{id}/`) | O (default the same) |
| Access method | S | M: an IAM role for AuditLens, with an External ID (S); **no permanent keys, never root** |
| Role ARN | — | M |
| External ID | — | S (AuditLens makes it and the firm adds it to the role) |
| Rights on the role | — | M: put, get and list objects, and multipart uploads, on the prefix; delete is O (needed for clean-up) |
| Bucket CORS (browser upload) | S | M: allow the AuditLens web address, PUT and GET |
| Encryption | S (SSE-S3) | M: SSE-S3 or SSE-KMS |
| KMS key ARN | — | C (SSE-KMS); the role needs encrypt and decrypt rights |
| Block public access | S (on) | M (on) |
| Versioning | S (on) | O, recommended; a warning if off |
| Storage limit | plan (GB) + add-on | firm's own; AuditLens still counts use |
| File types and size | S: PDF, Excel, Word, CSV, images, ZIP; plan max size | same |
| Upload / download | S: short-lived signed links, browser ↔ S3 directly | same |
| Retention / lifecycle | AuditLens policy | firm's policy; must not delete files AuditLens still lists |
| Connection test | — | S: role sign-in, write, read and list a test file |
| Charge | storage up to the plan limit included; extra GB is billed | no storage charge (the firm pays AWS directly) |

## 6. Communication
| Requirement | Managed | Firm-owned |
|---|---|---|
| **WhatsApp** enabled | O | O |
| WhatsApp business number | M (if enabled); added under AuditLens's account | M; in the firm's Meta account |
| Display name (approved by Meta) | M | M |
| Meta Business verification | AuditLens's account | **Firm**: M |
| Business account id / phone number id | S | M |
| Access token (long-lived system user) | S | M; secret |
| App secret (checks the webhook signature) | S | M; secret |
| Webhook URL | S | S (AuditLens gives it); the firm enters it in Meta |
| Verify token | S | S (AuditLens makes it); the firm enters it in Meta |
| Message templates (reminders, document requests) | AuditLens submits them, Meta approves | the firm submits; M to be approved before use |
| Client consent (opt-in) | M per client, recorded with date | same |
| Opt-out handling | S | S |
| Messaging limit (Meta tier) | AuditLens's tier | firm's tier |
| **E-mail** enabled | O | O |
| Sender e-mail | M (if enabled) | M |
| Sender name | M | M |
| Reply-to | O | O |
| Provider | S (AuditLens service, e.g. Amazon SES) | M: Gmail, Microsoft 365, or SMTP |
| Gmail / Microsoft sign-in (client id, secret, refresh token) | — | C (Gmail/365); secrets |
| SMTP host, port, security (TLS / SSL), user, password | — | C (SMTP); password is a secret |
| Incoming mail (read replies) | S | C: the same sign-in, or IMAP host / port / user / password |
| Domain checks (SPF, DKIM, DMARC) | M: the firm adds AuditLens's records to its domain, or uses an AuditLens address | M: the firm's own |
| E-mail templates | S (AuditLens) | O (firm can change the text) |
| Unsubscribe / consent | M | M |
| Sending limit | plan quota | the provider's own limit |
| Connection test | S: test message | S: test message |
| Usage counters (sent, delivered, failed) | S | S |
| Charge | quota in the plan; above it billed per message | no message charge (the firm pays Meta / its provider); possible support fee |

---
## 7. Subscription
| Field | Rule | Status |
|---|---|---|
| Plan name, plan code | M (from the plan list; nothing fixed in code) | Now |
| Plan type (trial / standard / enterprise / custom) | M | New |
| Billing cycle (monthly / quarterly / annual) | M | Now (monthly, annual) |
| PAN capacity (number of distinct client PANs) | M | Now |
| Extra PAN add-on | O | Now |
| User limit | M | Now |
| Included modules (GST, TDS, Audit, Documents, Communication, Work Center) | M | New (per plan) |
| Database capacity (GB, managed only) | C (managed DB) | New |
| Storage limit (GB, managed only) | C (managed AWS) | Now (storage GB) |
| Largest file size | M | New |
| WhatsApp messages / month | C (managed WhatsApp) | New |
| E-mails / month | C (managed e-mail) | New |
| Infrastructure choice (the 4 combinations + communication) | M | New |
| Trial days | O | **your decision** |
| Start date | M (default today) | Now |
| Expiry date | S (from the cycle) | Now |
| Next renewal date | S | Now |
| Auto-renew | O | New |
| Upgrade | O: takes effect at once; the price difference for the rest of the period is charged | New |
| Downgrade | O: allowed with a warning; new clients are blocked if use is above the new limit | Now (your policy) |
| Add-ons (extra PANs, users, GB, message packs) | O | Partly (extra PANs) |
| Overage rule (per extra unit, or blocked) | M per resource | New; **your decision** |
| Grace days after expiry | M | **your decision** |
| What happens after grace | S: read-only, then suspended; **nothing is deleted** | Now (no deletion) |
| Status (trial / active / grace / expired / suspended / cancelled) | S | Now |
| Change history | S | Now |
| PAN used / free | S | Now |

## 8. Billing and payments
**Charges by selection**
| Charge | Managed | Firm-owned |
|---|---|---|
| Subscription fee | M | M |
| One-time setup fee | O | O; usually higher (connection set-up and checks) |
| Database charge | inside the plan; extra GB billed | none |
| Storage charge | inside the plan; extra GB billed | none |
| WhatsApp / e-mail charge | quota in the plan; extra billed per message or pack | none (the firm pays its provider) |
| Firm-infrastructure support fee | — | O |
| Add-ons | O | O |
| Overage | C (when a limit is passed) | C (PAN and users only) |
| Discount (% or amount; with reason and validity) | O | O |
| Who pays AWS / Meta / mail provider | AuditLens (recovered through the plan) | **Firm, directly** |

**Billing details of the firm**
| Field | Rule | Status |
|---|---|---|
| Billing name | M | Now |
| Billing address, state, PIN | M | Now |
| Billing GSTIN | C (if registered) | Now |
| Place of supply (state) | S (from the GSTIN or address) | New |
| Billing contact name | M | Now |
| Billing contact e-mail | M | Now |
| Billing contact mobile | M | Now |
| PO / reference no. | O | New |

**Invoice**
| Field | Rule | Status |
|---|---|---|
| Invoice no. | S, in series | Now |
| Invoice date | S | Now |
| Due date | S (rule: **your decision**) | Now |
| Lines (subscription, add-ons, overage, setup, discount) | S | Partly |
| SAC code (998313 IT services) | S | New |
| Taxable value | S | Now |
| GST at 18% (CGST + SGST in the same state, IGST in another state) | S; **rate to be confirmed by you** | Partly |
| Total | S | Now |
| Amount in words | S | New |
| Invoice PDF | S | New |
| Status (draft / issued / part-paid / paid / overdue / cancelled) | S | Now |
| Credit note (refund or downgrade) | C | New |

**Payment**
| Field | Rule | Status |
|---|---|---|
| Method (UPI / bank transfer NEFT-RTGS / cheque / card / payment gateway) | M | Now (recorded by hand) |
| Amount | M | Now |
| Date | M | Now |
| Reference (UTR / cheque no. / gateway id) | M | Now |
| Status (pending / success / failed / refunded) | M | Now |
| TDS deducted by the firm (194J) | O | New |
| Receipt | S | New |
| Reminders before expiry and when overdue | S | New |
| Online gateway (e.g. Razorpay) | O | later, needs its own approval |
| Payment change history | S | Now |

---
## 9. Who is responsible
| Area | AuditLens-managed | Firm-owned |
|---|---|---|
| Logins, users, roles, the PAN count, billing | AuditLens | AuditLens (always) |
| Database hosting, security, backups, restore, patches | AuditLens | Firm |
| Database structure updates | AuditLens | AuditLens, using the firm's set-up user |
| Bucket, encryption, versioning, lifecycle | AuditLens | Firm |
| IAM role and External ID | — | Firm creates the role; AuditLens gives the External ID |
| WhatsApp verification, templates, number quality | AuditLens | Firm |
| E-mail domain records and sending reputation | AuditLens (shared) | Firm |
| Client consent records | Firm (AuditLens records them) | Firm (AuditLens records them) |
| Connection monitoring and alerts | AuditLens | AuditLens (tells the firm) |
| Secrets (passwords, tokens) | AuditLens secret store; never shown or logged | same |
| Costs of the service | inside the AuditLens charges | the firm pays the provider |
| Data on leaving / expiry | kept; exported on request | stays in the firm's own systems |

## 10. Onboarding order and checks
1. Firm information.
2. First Super Admin.
3. Plan and subscription.
4. Database choice and its details.
5. AWS choice and its details.
6. Communication choices and their details.
7. Billing details.
8. Connection tests (S).
9. Structure check (S; firm DB only).
10. Owner approves.
11. Firm becomes **active** (S).
12. Activation link goes to the Super Admin (S).
13. First invoice (S).

A firm becomes active only after every required check passes. A failed check sets the status to "validation failed" and shows the reason, without passwords or secrets.

## 11. Decisions needed from you
- Trial days.
- Grace days.
- Overage rule per resource.
- GST rate and invoice due days.
- Setup and support fee amounts.
- Whether managed WhatsApp numbers live under AuditLens's Meta account.
- Whether a firm-owned database host on a private address may be allowed.

## 12. Not done (by your rule)
Nothing has been changed in the frontend, backend, database, AWS, communication or payments. Building any part of this list needs your separate approval. It fits the earlier steps:
- A4: the owner's onboarding wizard, plans and billing screens.
- A5–A7: firm-owned database and AWS.
- New steps: communication set-up and payments/invoice PDF.

## Verification (after any approved build)
- Backend tests for each field rule (mandatory, conditional, format).
- Connection tests against a temporary PostgreSQL and fake S3.
- A browser walk-through of the wizard for each of the 4 combinations.
- Invoice amounts checked by hand for a same-state and an other-state firm.

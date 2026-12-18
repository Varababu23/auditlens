# AuditLens API documentation (for testing)

_12 Dec 2026. Built from the code of the test copy and from real calls on a throwaway test database. Nothing here was invented: every rule comes from the code, every sample from a real call. Tokens, links and keys in the samples are masked._

## 0. How to call the API

| Item | Value |
|---|---|
| Base address (local) | `http://localhost:8000/api/v1` (the web app reaches it through `http://localhost:5173/api/v1`) |
| Interactive list | `http://localhost:8000/docs` (Swagger) and `http://localhost:8000/openapi.json` |
| Sign-in | `POST /auth/login` with e-mail and password. Roles that need two-step login get a `mfa_token` first (see section 1) |
| Token | Send `Authorization: Bearer <access_token>` with every call. It lasts 30 minutes |
| Renew | `POST /auth/refresh` uses the `refresh_token` cookie (httpOnly, set at sign-in); the web app does this by itself on a 401 |
| Ids | Every id is a plain number in requests and answers (`"id": "12"`). The database keeps them as counter UUIDs (`00000000-0000-0000-0000-000000000012`); the server converts both ways |
| Dates | `YYYY-MM-DD`; times are ISO 8601 with the +05:30 offset |
| Body | JSON (`Content-Type: application/json`); file bytes never pass through the API (S3 upload link, see section 6) |

**Errors** always look like `{"detail": "text"}` (or, for a wrong field, `{"detail": [{"loc": [...], "msg": "..."}]}`):

| Code | Meaning |
|---|---|
| 400 | The request makes no sense (for example acting on yourself where that is not allowed) |
| 401 | No token, an expired token, or (roles that need it) two-step login not done. Sign in again |
| 403 | Your role or your permission tick does not allow this, or the firm's subscription does not allow it |
| 404 | Not found **in your firm** (another firm's records always answer 404, never 403) |
| 409 | Already exists (e-mail, PAN, GSTIN, code), or a limit is full (PAN limit, people limit) |
| 422 | A field is missing or wrong; the message says which |
| 423 | The login is locked for 15 minutes after 5 wrong passwords or codes |
| 503 | A needed service is not set up (for example the encryption key or S3) |

**Who may call** is written for each route. `any signed-in user` means the route itself checks the role inside (for example a client sees only its own records). `screen tick` means the person's tick in User Management › Permissions is also checked on the server.

**Status** column: `Live` = on the running system today. `Not live yet` = built and tested on the copy (two-step login, links, tab gap fixes), waiting for your go-ahead.

## Test order that follows the screens

1. Superior Super Admin signs in (`/auth/login` → `/auth/login/mfa-setup` → `/auth/login/mfa-setup/confirm`)
2. Creates a plan if needed (`POST /platform/plans`), then the firm with its first Super Admin (`POST /platform/firms`); copies `activation_link`
3. The new Super Admin opens the link (`/auth/link/check`, `/auth/link/use`), then signs in with two-step set-up
4. Super Admin adds an Admin (CA) and an Article (`POST /users`), sets their ticks (`PUT /users/{id}/permissions`)
5. Checks the PAN limit (`GET /clients/pan-limit`) and adds a client (`POST /clients`)
6. Daily work: Work Center items, documents (upload link → S3 → complete), conversations, GST/TDS/Audit
7. Owner side: billing (`GET /platform/billing`), subscription change, invoice and payment, logs

## API tabs

Select an area to jump to its API routes and details. The tabs follow the app's screens; all endpoint documentation remains below.

| [Sign-in](#1-sign-in-two-step-login-and-one-time-links-every-role) | [Platform](#2-superior-super-admin-firms-plans-subscriptions-billing-logs) | [People](#3-firm-super-admin-people-roles-and-permissions) | [Planner](#4-approvals-calendar-events-and-checklists-planner) |
|---|---|---|---|
| [Clients](#5-clients-pan-limit-applies) | [Documents](#6-documents-and-files-s3) | [Document requests](#7-document-requests) | [Work Center](#8-work-center) |
| [Communication](#9-communication) | [Alerts](#10-alerts) | [Dashboard](#11-dashboard) | [GST, TDS and Audit](#12-gst-tds-and-audit-not-changed-in-this-release) |
| [App health](#13-app-health) | | | |

## 1. Sign-in, two-step login and one-time links (every role)

### `POST /auth/change-password`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 204 |
| Status | Live |
| Used by the web app | `authApi.changePassword` (auth.ts) |

Request body: `PasswordIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `current_password` | str | yes | min_length=1, max_length=128 |
| `new_password` | str | yes | min_length=8, max_length=72 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /auth/link/check`
Who an activation or password-reset link is for (shown on the page before the new password is typed).

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.linkCheck` (auth.ts) |

Request body: `LinkIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `token` | str | yes | min_length=20, max_length=200 |

Sample (real call as **anyone with the link**): `POST /api/v1/auth/link/check` → **200**

Request:
```json
{
  "token": "<token>"
}
```

Answer:
```json
{
  "purpose": "activation",
  "full_name": "Meera Rao",
  "email": "meera@orchid.test",
  "expires_at": "2026-12-15T17:38:33.247760+05:30"
}
```

### `POST /auth/link/use`

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 204 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.linkUse` (auth.ts) |

Request body: `LinkUseIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `token` | str | yes | min_length=20, max_length=200 |
| `new_password` | str | yes | min_length=8, max_length=72 |

Sample (real call as **anyone with the link**): `POST /api/v1/auth/link/use` → **204**

Request:
```json
{
  "token": "<token>",
  "new_password": "Meera@12345"
}
```

Answer: empty (no body)

### `POST /auth/login`

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): may answer `{mfa, mfa_token}` instead of a token (two-step login) |
| Used by the web app | `authApi.login` (auth.ts) |

Request body: `LoginIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `email` | str | yes | min_length=3, max_length=255 |
| `password` | str | yes | min_length=1, max_length=128 |

Sample (real call as **platform_owner**): `POST /api/v1/auth/login` → **200**

Request:
```json
{
  "email": "owner@docs.test",
  "password": "Owner@12345"
}
```

Answer:
```json
{
  "mfa": "setup",
  "mfa_token": "<token>"
}
```

### `POST /auth/login/mfa`
Step 2 of the login: the 6-digit code from the app, or a recovery code.

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.loginCode` (auth.ts) |

Request body: `MfaLoginIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `mfa_token` | str | yes | min_length=10, max_length=2000 |
| `code` | str | yes | min_length=6, max_length=20 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /auth/login/mfa-setup`
For someone who must use two-step login and has not set it up: a new setup key for the authenticator app.

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.loginSetup` (auth.ts) |

Request body: `MfaTokenIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `mfa_token` | str | yes | min_length=10, max_length=2000 |

Sample (real call as **platform_owner**): `POST /api/v1/auth/login/mfa-setup` → **200**

Request:
```json
{
  "mfa_token": "<token>"
}
```

Answer:
```json
{
  "secret": "<setup key>",
  "uri": "otpauth://totp/AuditLens:<e-mail>?secret=<setup key>&issuer=AuditLens"
}
```

### `POST /auth/login/mfa-setup/confirm`

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.loginSetupConfirm` (auth.ts) |

Request body: `MfaLoginIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `mfa_token` | str | yes | min_length=10, max_length=2000 |
| `code` | str | yes | min_length=6, max_length=20 |

Sample (real call as **platform_owner**): `POST /api/v1/auth/login/mfa-setup/confirm` → **200**

Request:
```json
{
  "mfa_token": "<token>",
  "code": "640367"
}
```

Answer:
```json
{
  "access_token": "<token>",
  "recovery_codes": [
    "XXXX-XXXX",
    "XXXX-XXXX",
    "... 8 more"
  ]
}
```

### `POST /auth/logout`

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Live |
| Used by the web app | `authApi.logout` (auth.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /auth/me`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): adds `two_step` |
| Used by the web app | `authApi.me` (auth.ts) |

Sample (real call as **platform_owner**): `GET /api/v1/auth/me` → **200**

Answer:
```json
{
  "id": "5",
  "code": "pla_001",
  "firm_id": "2",
  "email": "owner@docs.test",
  "full_name": "Platform Owner",
  "is_active": true,
  "last_active": "2026-12-12T17:38:33.235160+05:30",
  "created_at": "2026-12-12T17:38:32.728727+05:30",
  "role": "platform_owner",
  "permissions": [],
  "two_step": {
    "enabled": true,
    "required": true,
    "recovery_codes_left": 10,
    "enabled_at": "2026-12-12T17:38:33.235160+05:30"
  }
}
```

### `GET /auth/mfa`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.twoStep` (auth.ts) |

Sample (real call as **platform_owner**): `GET /api/v1/auth/mfa` → **200**

Answer:
```json
{
  "enabled": true,
  "required": true,
  "recovery_codes_left": 10,
  "enabled_at": "2026-12-12T17:38:33.235160+05:30"
}
```

### `POST /auth/mfa/confirm`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.twoStepConfirm` (auth.ts) |

Request body: `CodeIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `code` | str | yes | min_length=6, max_length=20 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /auth/mfa/off`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 204 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.twoStepOff` (auth.ts) |

Request body: `MfaOffIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `code` | str | yes | min_length=6, max_length=20 |
| `password` | str | yes | min_length=1, max_length=128 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /auth/mfa/recovery-codes`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.newRecoveryCodes` (auth.ts) |

Request body: `CodeIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `code` | str | yes | min_length=6, max_length=20 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /auth/mfa/setup`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Not live yet (new) |
| Used by the web app | `authApi.twoStepStart` (auth.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /auth/refresh`

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): refused for two-step roles whose session did not pass two-step login |
| Used by the web app | automatic, in client.ts (when a call answers 401) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /auth/seed-demo`

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Live |
| Used by the web app | no screen calls it |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## 2. Superior Super Admin: firms, plans, subscriptions, billing, logs

### `GET /platform/billing`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 200 |
| Status | Live |
| Used by the web app | `platformApi.billing` (platform.ts) |

Sample (real call as **platform_owner**): `GET /api/v1/platform/billing` → **200**

Answer:
```json
{
  "subscriptions": [
    {
      "id": "1",
      "firm_id": "1",
      "firm": "AuditLens Demo Firm",
      "code": "SUB-DEMO-DEV",
      "plan": "Demo",
      "plan_type": "demo",
      "max_users": 50,
      "max_clients": 50,
      "extra_pan_capacity": 0,
      "pan_capacity": 50,
      "pans_used": 0,
      "storage_limit_gb": 10,
      "billing_frequency": "annual",
      "start_date": "2026-12-12",
      "expiry_date": "2027-03-31",
      "trial_ends_on": null,
      "grace_ends_on": null,
      "is_current": true,
      "status": "active",
      "amount_paid": 0.0,
      "currency": "INR"
    },
    {
      "id": "2",
      "firm_id": "3",
      "firm": "Orchid & Co",
      "code": "SUB-ORCHID-2026",
      "plan": "Professional",
      "plan_type": "professional",
      "max_users": 25,
      "max_clients": 50,
      "extra_pan_capacity": 0,
      "pan_capacity": 50,
      "pans_used": 0,
      "storage_limit_gb": 50,
      "billing_frequency": "annual",
      "start_date": "2026-12-12",
      "expiry_date": "2027-03-31",
      "trial_ends_on": null,
      "grace_ends_on": null,
      "is_current": true,
      "status": "active",
      "amount_paid": 49999.0,
      "currency": "INR"
    }
  ],
  "invoices": [],
  "payments": []
}
```

### `GET /platform/firms`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 200 |
| Status | Live |
| Used by the web app | `platformApi.firms` (platform.ts) |

Sample (real call as **platform_owner**): `GET /api/v1/platform/firms` → **200**

Answer:
```json
[
  {
    "id": "1",
    "code": "DEMO",
    "name": "AuditLens Demo Firm",
    "email": "demo@auditlens.demo",
    "mobile": "9000000000",
    "gstin": null,
    "pan": null,
    "plan": "demo",
    "max_users": 50,
    "storage_limit_gb": 10,
    "is_active": true,
    "created_at": "2026-12-12T17:38:31.370812+05:30",
    "status": "active",
    "public_id": "3dc7e85f-1c4a-45df-8554-6e5358cae105",
    "display_name": null,
    "firm_type": null,
    "registration_no": null,
    "icai_frn": null,
    "tan": null,
    "website": null,
    "address_line1": null,
    "address_line2": null,
    "city": null,
    "district": null,
    "state": null,
    "country": "India",
    "pin_code": null,
    "timezone": "Asia/Kolkata",
    "fy_start_month": 4,
    "billing_contact_name": null,
    "billing_email": null,
    "billing_mobile": null,
    "billing_address": null,
    "pans_used": 0,
    "pan_capacity": 50,
    "users": 4,
    "active_users": 4,
    "clients": 0,
    "documents": 0,
    "stored_bytes": 0,
    "current_year": "2026-27",
    "last_login": "2026-12-12T17:38:32.559192+05:30",
    "subscription_status": "active",
    "subscription_expiry": "2027-03-31"
  },
  {
    "id": "3",
    "code": "ORCHID",
    "name": "Orchid & Co",
    "email": "office@orchid.test",
    "mobile": "9811122233",
    "gstin": "36AABCO1234A1Z5",
    "pan": "AABCO1234A",
    "plan": "professional",
    "max_users": 25,
    "storage_limit_gb": 50,
    "is_active": true,
    "created_at": "2026-12-12T17:38:33.247760+05:30",
    "status": "active",
    "public_id": "9c0cf040-84ed-429c-b5aa-96143eec62bb",
    "display_name": null,
    "firm_type": "partnership",
    "registration_no": null,
    "icai_frn": null,
    "tan": null,
    "website": null,
    "address_line1": null,
    "address_line2": null,
    "city": "Hyderabad",
    "district": null,
    "state": "Telangana",
    "country": "India",
    "pin_code": "500001",
    "timezone": "Asia/Kolkata",
    "fy_start_month": 4,
    "billing_contact_name": null,
    "billing_email": null,
    "billing_mobile": null,
    "billing_address": null,
    "pans_used": 0,
    "pan_capacity": 50,
    "users": 1,
    "active_users": 1,
    "clients": 0,
    "documents": 0,
    "stored_bytes": 0,
    "current_year": "2026-27",
    "last_login": null,
    "subscription_status": "active",
    "subscription_expiry": "2027-03-31"
  }
]
```

### `POST /platform/firms`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 201 |
| Status | Live; changes in this release (not live yet): no `admin_password`; the answer has `activation_link`; the subscription follows the plan's billing cycle |
| Used by the web app | `platformApi.createFirm` (platform.ts) |

Request body: `FirmCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `display_name` | Optional[str] | no | max_length=255 |
| `firm_type` | Optional[str] | no | pattern=^(proprietorship/partnership/llp/company/other)$ |
| `registration_no` | Optional[str] | no | max_length=50 |
| `icai_frn` | Optional[str] | no | max_length=20 |
| `tan` | Optional[str] | no | pattern=^[A-Z]{4}[0-9]{5}[A-Z]$ |
| `website` | Optional[str] | no | max_length=255 |
| `address_line1` | Optional[str] | no | max_length=255 |
| `address_line2` | Optional[str] | no | max_length=255 |
| `city` | Optional[str] | no | max_length=100 |
| `district` | Optional[str] | no | max_length=100 |
| `state` | Optional[str] | no | max_length=100 |
| `country` | Optional[str] | no | max_length=100 |
| `pin_code` | Optional[str] | no | pattern=^[0-9]{6}$ |
| `timezone` | Optional[str] | no | max_length=50 |
| `fy_start_month` | Optional[int] | no | ge=1, le=12 |
| `billing_contact_name` | Optional[str] | no | max_length=255 |
| `billing_email` | Optional[str] | no | max_length=255 |
| `billing_mobile` | Optional[str] | no | pattern=^[0-9+ ]{10,15}$ |
| `billing_address` | Optional[str] | no | max_length=2000 |
| `code` | str | yes | pattern=^[A-Z][A-Z0-9]{1,19}$ |
| `name` | str | yes | min_length=2, max_length=255 |
| `email` | str | yes | min_length=3, max_length=255 |
| `mobile` | str | yes | pattern=^[0-9+ ]{10,15}$ |
| `gstin` | Optional[str] | no | pattern=^[0-9]{2}[A-Z0-9]{13}$ |
| `pan` | Optional[str] | no | pattern=^[A-Z]{5}[0-9]{4}[A-Z]$ |
| `plan` | str | yes | pattern=^[a-z][a-z0-9_]{1,29}$ |
| `max_users` | Optional[int] | no | ge=1, le=10000 |
| `max_clients` | Optional[int] | no | ge=0, le=100000 |
| `storage_limit_gb` | Optional[int] | no | ge=1, le=100000 |
| `amount` | Optional[float] | no | ge=0 |
| `admin_name` | str | yes | min_length=2, max_length=255 |
| `admin_email` | str | yes | min_length=3, max_length=255 |
| `admin_mobile` | Optional[str] | no | pattern=^[0-9+ ]{10,15}$ |

Sample (real call as **platform_owner**): `POST /api/v1/platform/firms` → **201**

Request:
```json
{
  "code": "ORCHID",
  "name": "Orchid & Co",
  "email": "office@orchid.test",
  "mobile": "9811122233",
  "gstin": "36AABCO1234A1Z5",
  "pan": "AABCO1234A",
  "plan": "professional",
  "firm_type": "partnership",
  "city": "Hyderabad",
  "state": "Telangana",
  "pin_code": "500001",
  "admin_name": "Meera Rao",
  "admin_email": "meera@orchid.test",
  "admin_mobile": "9811122234"
}
```

Answer:
```json
{
  "id": "3",
  "code": "ORCHID",
  "name": "Orchid & Co",
  "email": "office@orchid.test",
  "mobile": "9811122233",
  "gstin": "36AABCO1234A1Z5",
  "pan": "AABCO1234A",
  "plan": "professional",
  "max_users": 25,
  "storage_limit_gb": 50,
  "is_active": true,
  "created_at": "2026-12-12T17:38:33.247760+05:30",
  "status": "active",
  "public_id": "9c0cf040-84ed-429c-b5aa-96143eec62bb",
  "display_name": null,
  "firm_type": "partnership",
  "registration_no": null,
  "icai_frn": null,
  "tan": null,
  "website": null,
  "address_line1": null,
  "address_line2": null,
  "city": "Hyderabad",
  "district": null,
  "state": "Telangana",
  "country": "India",
  "pin_code": "500001",
  "timezone": "Asia/Kolkata",
  "fy_start_month": 4,
  "billing_contact_name": null,
  "billing_email": null,
  "billing_mobile": null,
  "billing_address": null,
  "pans_used": 0,
  "pan_capacity": 50,
  "users": 1,
  "active_users": 1,
  "clients": 0,
  "documents": 0,
  "stored_bytes": 0,
  "current_year": "2026-27",
  "last_login": null,
  "subscription_status": "active",
  "subscription_expiry": "2027-03-31",
  "super_admin_id": "6",
  "activation_link": {
    "link": "/activate#<one-time token>",
    "purpose": "activation",
    "expires_at": "2026-12-15T17:38:33.247760+05:30"
  }
}
```

### `PATCH /platform/firms/{firm_id}`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): an empty detail now clears it; only real changes are saved |
| Path values | `firm_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `FirmUpdate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `display_name` | Optional[str] | no | max_length=255 |
| `firm_type` | Optional[str] | no | pattern=^(proprietorship/partnership/llp/company/other)$ |
| `registration_no` | Optional[str] | no | max_length=50 |
| `icai_frn` | Optional[str] | no | max_length=20 |
| `tan` | Optional[str] | no | pattern=^[A-Z]{4}[0-9]{5}[A-Z]$ |
| `website` | Optional[str] | no | max_length=255 |
| `address_line1` | Optional[str] | no | max_length=255 |
| `address_line2` | Optional[str] | no | max_length=255 |
| `city` | Optional[str] | no | max_length=100 |
| `district` | Optional[str] | no | max_length=100 |
| `state` | Optional[str] | no | max_length=100 |
| `country` | Optional[str] | no | max_length=100 |
| `pin_code` | Optional[str] | no | pattern=^[0-9]{6}$ |
| `timezone` | Optional[str] | no | max_length=50 |
| `fy_start_month` | Optional[int] | no | ge=1, le=12 |
| `billing_contact_name` | Optional[str] | no | max_length=255 |
| `billing_email` | Optional[str] | no | max_length=255 |
| `billing_mobile` | Optional[str] | no | pattern=^[0-9+ ]{10,15}$ |
| `billing_address` | Optional[str] | no | max_length=2000 |
| `name` | Optional[str] | no | min_length=2, max_length=255 |
| `email` | Optional[str] | no | min_length=3, max_length=255 |
| `mobile` | Optional[str] | no | pattern=^[0-9+ ]{10,15}$ |
| `is_active` | Optional[bool] | no |  |
| `status` | Optional[str] | no | pattern=^(active/suspended/archived)$ |
| `max_users` | Optional[int] | no | ge=1, le=10000 |
| `storage_limit_gb` | Optional[int] | no | ge=1, le=100000 |

Sample (real call as **platform_owner**): `PATCH /api/v1/platform/firms/3` → **200**

Request:
```json
{
  "tan": "HYDO12345A",
  "address_line1": "1-2-3 Main Road"
}
```

Answer:
```json
{
  "id": "3",
  "code": "ORCHID",
  "name": "Orchid & Co",
  "email": "office@orchid.test",
  "mobile": "9811122233",
  "gstin": "36AABCO1234A1Z5",
  "pan": "AABCO1234A",
  "plan": "professional",
  "max_users": 25,
  "storage_limit_gb": 50,
  "is_active": true,
  "created_at": "2026-12-12T17:38:33.247760+05:30",
  "status": "active",
  "public_id": "9c0cf040-84ed-429c-b5aa-96143eec62bb",
  "display_name": null,
  "firm_type": "partnership",
  "registration_no": null,
  "icai_frn": null,
  "tan": "HYDO12345A",
  "website": null,
  "address_line1": "1-2-3 Main Road",
  "address_line2": null,
  "city": "Hyderabad",
  "district": null,
  "state": "Telangana",
  "country": "India",
  "pin_code": "500001",
  "timezone": "Asia/Kolkata",
  "fy_start_month": 4,
  "billing_contact_name": null,
  "billing_email": null,
  "billing_mobile": null,
  "billing_address": null,
  "pans_used": 0,
  "pan_capacity": 50,
  "users": 1,
  "active_users": 1,
  "clients": 0,
  "documents": 0,
  "stored_bytes": 0,
  "current_year": "2026-27",
  "last_login": null,
  "subscription_status": "active",
  "subscription_expiry": "2027-03-31"
}
```

### `GET /platform/firms/{firm_id}/users`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 200 |
| Status | Live |
| Path values | `firm_id` (numbers) |
| Used by the web app | `platformApi.users` (platform.ts) |

Sample (real call as **platform_owner**): `GET /api/v1/platform/firms/3/users` → **200**

Answer:
```json
[
  {
    "id": "6",
    "code": "sup_002",
    "full_name": "Meera Rao",
    "email": "meera@orchid.test",
    "phone": "9811122234",
    "role": "super_admin",
    "is_active": true,
    "last_login": null,
    "failed_logins": 0,
    "locked": false
  }
]
```

### `POST /platform/invoices`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 201 |
| Status | Live |
| Used by the web app | no screen calls it |

Request body: `InvoiceCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `subscription_id` | UUID | yes |  |
| `invoice_no` | str | yes | min_length=1, max_length=50 |
| `amount` | float | yes | gt=0 |
| `due_date` | date | yes |  |

Sample (real call as **platform_owner**): `POST /api/v1/platform/invoices` → **201**

Request:
```json
{
  "subscription_id": "2",
  "invoice_no": "INV-2026-0001",
  "amount": 49999,
  "due_date": "2027-01-15"
}
```

Answer:
```json
{
  "id": "1",
  "firm_id": "3",
  "firm": "Orchid & Co",
  "subscription_id": "2",
  "invoice_no": "INV-2026-0001",
  "amount": 49999.0,
  "status": "unpaid",
  "due_date": "2027-01-15",
  "paid_at": null,
  "received": 0
}
```

### `POST /platform/invoices/{invoice_id}/payments`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 201 |
| Status | Live |
| Path values | `invoice_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `PaymentCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `amount` | float | yes | gt=0 |
| `paid_on` | date | yes |  |
| `mode` | str | yes | pattern=^(bank_transfer/upi/cheque/card/cash/other)$ |
| `reference` | Optional[str] | no | max_length=100 |
| `note` | Optional[str] | no | max_length=1000 |

Sample (real call as **platform_owner**): `POST /api/v1/platform/invoices/1/payments` → **201**

Request:
```json
{
  "amount": 49999,
  "mode": "bank_transfer",
  "reference": "UTR123456",
  "paid_on": "2026-12-12"
}
```

Answer:
```json
{
  "id": "1",
  "firm_id": "3",
  "firm": "Orchid & Co",
  "subscription_id": "2",
  "invoice_no": "INV-2026-0001",
  "amount": 49999.0,
  "status": "paid",
  "due_date": "2027-01-15",
  "paid_at": "2026-12-12T00:00:00+05:30",
  "received": 49999.0
}
```

### `GET /platform/logs`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 200 |
| Status | Live |
| Query values | `firm_id` (default None), `limit` (default 200) |
| Used by the web app | no screen calls it |

Sample (real call as **platform_owner**): `GET /api/v1/platform/logs` → **200**

Answer:
```json
{
  "activity": [
    {
      "id": "10",
      "created_at": "2026-12-12T17:38:33.430530+05:30",
      "firm": "AuditLens Platform",
      "who": "Platform Owner",
      "entity_type": "payment",
      "entity_id": "1",
      "action": "create",
      "details": {
        "mode": "bank_transfer",
        "amount": 49999.0,
        "invoice_no": "INV-2026-0001"
      }
    },
    {
      "id": "9",
      "created_at": "2026-12-12T17:38:33.428717+05:30",
      "firm": "AuditLens Platform",
      "who": "Platform Owner",
      "entity_type": "invoice",
      "entity_id": "1",
      "action": "create",
      "details": {
        "firm": "Orchid & Co",
        "amount": 49999.0,
        "invoice_no": "INV-2026-0001"
      }
    },
    "... 8 more"
  ],
  "logins": [
    {
      "id": "5",
      "login_at": "2026-12-12T17:38:33.235160+05:30",
      "firm": "AuditLens Platform",
      "who": "Platform Owner",
      "ip": null,
      "device": "testclient",
      "revoked_at": null,
      "expires_at": "2026-12-19T17:38:33.235160+05:30"
    },
    {
      "id": "4",
      "login_at": "2026-12-12T17:38:32.559192+05:30",
      "firm": "AuditLens Demo Firm",
      "who": "Rahul Desai",
      "ip": null,
      "device": "testclient",
      "revoked_at": null,
      "expires_at": "2026-12-19T17:38:32.559192+05:30"
    },
    "... 3 more"
  ]
}
```

### `GET /platform/plans`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 200 |
| Status | Live |
| Used by the web app | `platformApi.plans` (platform.ts) |

Sample (real call as **platform_owner**): `GET /api/v1/platform/plans` → **200**

Answer:
```json
[
  {
    "id": "1",
    "code": "professional",
    "name": "Professional",
    "billing_cycle": "annual",
    "max_clients": 50,
    "max_users": 25,
    "storage_gb": 50,
    "price": 49999.0,
    "currency": "INR",
    "tax_percent": 18.0,
    "trial_days": null,
    "grace_days": null,
    "description": "For growing firms",
    "is_active": true,
    "firms": 0
  }
]
```

### `POST /platform/plans`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 201 |
| Status | Live |
| Used by the web app | no screen calls it |

Request body: `PlanCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `code` | str | yes | pattern=^[a-z][a-z0-9_]{1,29}$ |
| `name` | str | yes | min_length=2, max_length=100 |
| `billing_cycle` | str | yes | pattern=^(monthly/annual)$ |
| `max_clients` | int | yes | ge=0, le=100000 |
| `max_users` | int | yes | ge=1, le=10000 |
| `storage_gb` | int | yes | ge=1, le=100000 |
| `price` | float | yes | ge=0 |
| `currency` | str | no | pattern=^[A-Z]{3}$; default 'INR' |
| `tax_percent` | Optional[float] | no | ge=0, le=100 |
| `trial_days` | Optional[int] | no | ge=0, le=365 |
| `grace_days` | Optional[int] | no | ge=0, le=365 |
| `description` | Optional[str] | no | max_length=2000 |
| `is_active` | bool | no | default True |

Sample (real call as **platform_owner**): `POST /api/v1/platform/plans` → **201**

Request:
```json
{
  "code": "professional",
  "name": "Professional",
  "billing_cycle": "annual",
  "max_clients": 50,
  "max_users": 25,
  "storage_gb": 50,
  "price": 49999,
  "tax_percent": 18,
  "description": "For growing firms"
}
```

Answer:
```json
{
  "id": "1",
  "code": "professional",
  "name": "Professional",
  "billing_cycle": "annual",
  "max_clients": 50,
  "max_users": 25,
  "storage_gb": 50,
  "price": 49999.0,
  "currency": "INR",
  "tax_percent": 18.0,
  "trial_days": null,
  "grace_days": null,
  "description": "For growing firms",
  "is_active": true,
  "firms": 0
}
```

### `PATCH /platform/plans/{plan_id}`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 200 |
| Status | Live |
| Path values | `plan_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `PlanUpdate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `name` | Optional[str] | no | min_length=2, max_length=100 |
| `billing_cycle` | Optional[str] | no | pattern=^(monthly/annual)$ |
| `max_clients` | Optional[int] | no | ge=0, le=100000 |
| `max_users` | Optional[int] | no | ge=1, le=10000 |
| `storage_gb` | Optional[int] | no | ge=1, le=100000 |
| `price` | Optional[float] | no | ge=0 |
| `tax_percent` | Optional[float] | no | ge=0, le=100 |
| `trial_days` | Optional[int] | no | ge=0, le=365 |
| `grace_days` | Optional[int] | no | ge=0, le=365 |
| `description` | Optional[str] | no | max_length=2000 |
| `is_active` | Optional[bool] | no |  |

Sample (real call as **platform_owner**): `PATCH /api/v1/platform/plans/1` → **200**

Request:
```json
{
  "grace_days": 15
}
```

Answer:
```json
{
  "id": "1",
  "code": "professional",
  "name": "Professional",
  "billing_cycle": "annual",
  "max_clients": 50,
  "max_users": 25,
  "storage_gb": 50,
  "price": 49999.0,
  "currency": "INR",
  "tax_percent": 18.0,
  "trial_days": null,
  "grace_days": 15,
  "description": "For growing firms",
  "is_active": true,
  "firms": 0
}
```

### `PATCH /platform/subscriptions/{sub_id}`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 200 |
| Status | Live |
| Path values | `sub_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `SubscriptionUpdate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `plan` | Optional[str] | no |  |
| `status` | Optional[str] | no | pattern=^(trial/active/grace/expired/suspended/cancelled)$ |
| `start_date` | Optional[datetime.date] | no |  |
| `expiry_date` | Optional[datetime.date] | no |  |
| `trial_ends_on` | Optional[datetime.date] | no |  |
| `grace_ends_on` | Optional[datetime.date] | no |  |
| `max_users` | Optional[int] | no | ge=1, le=10000 |
| `max_clients` | Optional[int] | no | ge=0, le=100000 |
| `extra_pan_capacity` | Optional[int] | no | ge=0, le=100000 |
| `amount_paid` | Optional[float] | no | ge=0 |
| `note` | Optional[str] | no | max_length=1000 |

Sample (real call as **platform_owner**): `PATCH /api/v1/platform/subscriptions/2` → **200**

Request:
```json
{
  "extra_pan_capacity": 5,
  "note": "5 extra PANs bought"
}
```

Answer:
```json
{
  "id": "2",
  "firm_id": "3",
  "firm": "Orchid & Co",
  "code": "SUB-ORCHID-2026",
  "plan": "Professional",
  "plan_type": "professional",
  "max_users": 25,
  "max_clients": 50,
  "extra_pan_capacity": 5,
  "pan_capacity": 55,
  "pans_used": 0,
  "storage_limit_gb": 50,
  "billing_frequency": "annual",
  "start_date": "2026-12-12",
  "expiry_date": "2027-03-31",
  "trial_ends_on": null,
  "grace_ends_on": null,
  "is_current": true,
  "status": "active",
  "amount_paid": 49999.0,
  "currency": "INR"
}
```

### `PUT /platform/users/{user_id}/active`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 204 |
| Status | Live |
| Path values | `user_id` (numbers) |
| Used by the web app | `platformApi.switchUser` (platform.ts) |

Request body: `UserSwitch`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `is_active` | bool | yes |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /platform/users/{user_id}/password-link`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 201 |
| Status | Not live yet (new) |
| Path values | `user_id` (numbers) |
| Used by the web app | `platformApi.passwordLink` (platform.ts) |

Sample (real call as **platform_owner**): `POST /api/v1/platform/users/7/password-link` → **201**

Answer:
```json
{
  "link": "/activate#<one-time token>",
  "purpose": "activation",
  "expires_at": "2026-12-15T17:38:34.292562+05:30"
}
```

### `POST /platform/users/{user_id}/reset-mfa`

| | |
|---|---|
| Who may call | roles: platform_owner |
| Success code | 204 |
| Status | Not live yet (new) |
| Path values | `user_id` (numbers) |
| Used by the web app | `platformApi.resetTwoStep` (platform.ts) |

Sample (real call as **platform_owner**): `POST /api/v1/platform/users/8/reset-mfa` → **204**

Answer: empty (no body)

## 3. Firm Super Admin: people, roles and permissions

### `GET /users`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Used by the web app | `list` in users.ts |

Sample (real call as **super_admin**): `GET /api/v1/users` → **200**

Answer:
```json
[
  {
    "id": "6",
    "code": "sup_002",
    "firm_id": "3",
    "email": "meera@orchid.test",
    "full_name": "Meera Rao",
    "phone": "9811122234",
    "is_active": true,
    "last_active": "2026-12-12T17:38:33.939931+05:30",
    "created_at": "2026-12-12T17:38:33.247760+05:30",
    "role": "super_admin",
    "permissions": []
  },
  {
    "id": "7",
    "code": "adm_002",
    "firm_id": "3",
    "email": "ravi@orchid.test",
    "full_name": "Ravi Kumar",
    "phone": "9811122235",
    "is_active": true,
    "created_at": "2026-12-12T17:38:33.945651+05:30",
    "role": "admin",
    "permissions": []
  },
  "... 1 more"
]
```

### `POST /users`

| | |
|---|---|
| Who may call | roles: super_admin |
| Success code | 201 |
| Status | Live; changes in this release (not live yet): `password` optional; without it the answer has `activation_link`; people limit counts switched-on people only |
| Used by the web app | `create` in users.ts |

Request body: `UserCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `email` | str | yes | min_length=3, max_length=255 |
| `full_name` | str | yes | min_length=1, max_length=255 |
| `role` | str | no | default 'article' |
| `phone` | Optional[str] | no | max_length=20 |
| `password` | Optional[str] | no | min_length=8, max_length=128 |
| `emergency_name` | Optional[str] | no | max_length=255 |
| `emergency_phone` | Optional[str] | no | max_length=20 |
| `is_active` | bool | no | default True |
| `permissions` | Optional[List[app.modules.users.schemas.PermissionIn]] | no |  |
| `client_id` | Optional[uuid.UUID] | no |  |
| `reports_to` | Optional[uuid.UUID] | no |  |

Sample (real call as **super_admin**): `POST /api/v1/users` → **201**

Request:
```json
{
  "email": "ravi@orchid.test",
  "full_name": "Ravi Kumar",
  "role": "admin",
  "phone": "9811122235"
}
```

Answer:
```json
{
  "id": "7",
  "code": "adm_002",
  "firm_id": "3",
  "email": "ravi@orchid.test",
  "full_name": "Ravi Kumar",
  "phone": "9811122235",
  "is_active": true,
  "created_at": "2026-12-12T17:38:33.945651+05:30",
  "role": "admin",
  "permissions": [],
  "activation_link": {
    "link": "/activate#<one-time token>",
    "purpose": "activation",
    "expires_at": "2026-12-15T17:38:33.945651+05:30"
  }
}
```

### `GET /users/{user_id}`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `user_id` (numbers) |
| Used by the web app | `get` in users.ts |

Sample (real call as **super_admin**): `GET /api/v1/users/8` → **200**

Answer:
```json
{
  "id": "8",
  "code": "art_002",
  "firm_id": "3",
  "email": "sana@orchid.test",
  "full_name": "Sana Khan",
  "phone": "9811122236",
  "is_active": true,
  "created_at": "2026-12-12T17:38:34.114952+05:30",
  "role": "article",
  "reports_to": "7",
  "reports_to_name": "Ravi Kumar",
  "permissions": [
    {
      "screen": "audit",
      "can_view": false,
      "can_create": false,
      "can_edit": false,
      "can_delete": false
    },
    {
      "screen": "gst",
      "can_view": true,
      "can_create": true,
      "can_edit": true,
      "can_delete": false
    }
  ]
}
```

### `PATCH /users/{user_id}`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): switching a person on checks the people limit |
| Path values | `user_id` (numbers) |
| Used by the web app | `update` in users.ts |

Request body: `UserUpdate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `client_id` | Optional[uuid.UUID] | no |  |
| `reports_to` | Optional[uuid.UUID] | no |  |
| `full_name` | Optional[str] | no | min_length=1, max_length=255 |
| `phone` | Optional[str] | no | max_length=20 |
| `role` | Optional[str] | no |  |
| `is_active` | Optional[bool] | no |  |

Sample (real call as **super_admin**): `PATCH /api/v1/users/8` → **200**

Request:
```json
{
  "designation": "Article Assistant"
}
```

Answer:
```json
{
  "id": "8",
  "code": "art_002",
  "firm_id": "3",
  "email": "sana@orchid.test",
  "full_name": "Sana Khan",
  "phone": "9811122236",
  "is_active": true,
  "created_at": "2026-12-12T17:38:34.114952+05:30",
  "role": "article",
  "reports_to": "7",
  "reports_to_name": "Ravi Kumar",
  "permissions": [
    {
      "screen": "audit",
      "can_view": false,
      "can_create": false,
      "can_edit": false,
      "can_delete": false
    },
    {
      "screen": "gst",
      "can_view": true,
      "can_create": true,
      "can_edit": true,
      "can_delete": false
    }
  ]
}
```

### `DELETE /users/{user_id}`

| | |
|---|---|
| Who may call | roles: super_admin |
| Success code | 204 |
| Status | Live |
| Path values | `user_id` (numbers) |
| Used by the web app | `delete` in users.ts |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /users/{user_id}/password-link`

| | |
|---|---|
| Who may call | roles: super_admin |
| Success code | 201 |
| Status | Not live yet (new) |
| Path values | `user_id` (numbers) |
| Used by the web app | `passwordLink` in users.ts |

Sample (real call as **super_admin**): `POST /api/v1/users/7/password-link` → **201**

Answer:
```json
{
  "link": "/activate#<one-time token>",
  "purpose": "activation",
  "expires_at": "2026-12-15T17:38:34.291139+05:30"
}
```

### `PUT /users/{user_id}/permissions`

| | |
|---|---|
| Who may call | roles: super_admin |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): `screen` must be one of the 10 real screens |
| Path values | `user_id` (numbers) |
| Used by the web app | no screen calls it |

Sample (real call as **super_admin**): `PUT /api/v1/users/8/permissions` → **200**

Request:
```json
[
  {
    "screen": "gst",
    "can_view": true,
    "can_create": true,
    "can_edit": true,
    "can_delete": false
  },
  {
    "screen": "audit",
    "can_view": false
  }
]
```

Answer:
```json
[
  {
    "screen": "audit",
    "can_view": false,
    "can_create": false,
    "can_edit": false,
    "can_delete": false
  },
  {
    "screen": "gst",
    "can_view": true,
    "can_create": true,
    "can_edit": true,
    "can_delete": false
  }
]
```

### `POST /users/{user_id}/reset-mfa`

| | |
|---|---|
| Who may call | roles: super_admin |
| Success code | 204 |
| Status | Not live yet (new) |
| Path values | `user_id` (numbers) |
| Used by the web app | `resetTwoStep` in users.ts |

Sample (real call as **super_admin**): `POST /api/v1/users/8/reset-mfa` → **204**

Answer: empty (no body)

## 4. Approvals, calendar events and checklists (planner)

### `GET /planner/approvals`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `plannerApi.approvals` (planner.ts) |

Sample (real call as **admin**): `GET /api/v1/planner/approvals` → **200**

Answer:
```json
[]
```

### `POST /planner/approvals/permissions`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | `plannerApi.requestPermissions` (planner.ts) |

Request body: `PermissionRequest`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `user_id` | UUID | yes |  |
| `permissions` | List[app.modules.users.schemas.PermissionIn] | yes | min_length=1, max_length=40 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /planner/approvals/users`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 201 |
| Status | Live; changes in this release (not live yet): permission screens must be real screens |
| Used by the web app | `plannerApi.requestUser` (planner.ts) |

Request body: `UserRequest`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `full_name` | str | yes | min_length=1, max_length=255 |
| `email` | str | yes | min_length=3, max_length=255 |
| `role` | str | no | default 'article' |
| `phone` | Optional[str] | no | max_length=20 |
| `password` | str | yes | min_length=8, max_length=128 |
| `emergency_name` | Optional[str] | no | max_length=255 |
| `emergency_phone` | Optional[str] | no | max_length=20 |
| `reports_to` | Optional[uuid.UUID] | no |  |
| `permissions` | List[Literal['dashboard', 'workspace', 'gst', 'tds', 'audit', 'clients', 'documents', 'communication', 'users', 'subscription']] | no | max_length=30; default [] |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /planner/approvals/{aid}/decide`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `plannerApi.decide` (planner.ts) |

Request body: `Decision`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `approve` | bool | yes |  |
| `reason` | Optional[str] | no | max_length=1000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /planner/checklists`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `plannerApi.checklists` (planner.ts) |

Sample (real call as **admin**): `GET /api/v1/planner/checklists` → **200**

Answer:
```json
[]
```

### `POST /planner/checklists`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | `plannerApi.addChecklist` (planner.ts) |

Request body: `ChecklistIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `title` | str | yes | min_length=1, max_length=255 |
| `sub_heads` | List[app.modules.planner.router.HeadIn] | yes | min_length=1, max_length=50 |
| `assignee_ids` | List[uuid.UUID] | no | max_length=50; default [] |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `DELETE /planner/checklists/{cid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 204 |
| Status | Live |
| Path values | `cid` (numbers) |
| Used by the web app | `plannerApi.deleteChecklist` (planner.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /planner/checklists/{cid}/items/{iid}/toggle`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `cid`, `iid` (numbers) |
| Used by the web app | `plannerApi.toggleChecklistItem` (planner.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /planner/events`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `plannerApi.events` (planner.ts) |

Sample (real call as **admin**): `GET /api/v1/planner/events` → **200**

Answer:
```json
[]
```

### `POST /planner/events`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | no screen calls it |

Request body: `EventIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `title` | str | yes | min_length=1, max_length=255 |
| `description` | Optional[str] | no | max_length=4000 |
| `date` | date | yes |  |
| `start_time` | Optional[datetime.time] | no |  |
| `end_time` | Optional[datetime.time] | no |  |
| `type` | Literal['Meetings', 'Self Reviews', 'Task Reminders', 'Client Follow-ups', 'Internal Reminders', 'Important Deadlines', 'Custom Alerts'] | yes |  |
| `remind_minutes` | int | no | ge=0, le=43200; default 0 |
| `shared_with` | List[uuid.UUID] | no | max_length=50; default [] |
| `completed` | bool | no | default False |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PUT /planner/events/{eid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `eid` (numbers) |
| Used by the web app | `plannerApi.saveEvent` (planner.ts) |

Request body: `EventIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `title` | str | yes | min_length=1, max_length=255 |
| `description` | Optional[str] | no | max_length=4000 |
| `date` | date | yes |  |
| `start_time` | Optional[datetime.time] | no |  |
| `end_time` | Optional[datetime.time] | no |  |
| `type` | Literal['Meetings', 'Self Reviews', 'Task Reminders', 'Client Follow-ups', 'Internal Reminders', 'Important Deadlines', 'Custom Alerts'] | yes |  |
| `remind_minutes` | int | no | ge=0, le=43200; default 0 |
| `shared_with` | List[uuid.UUID] | no | max_length=50; default [] |
| `completed` | bool | no | default False |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `DELETE /planner/events/{eid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 204 |
| Status | Live |
| Path values | `eid` (numbers) |
| Used by the web app | `plannerApi.deleteEvent` (planner.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /planner/events/{eid}/toggle`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `eid` (numbers) |
| Used by the web app | `plannerApi.toggleEvent` (planner.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /planner/items`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `plannerApi.items` (planner.ts) |

Sample (real call as **admin**): `GET /api/v1/planner/items` → **200**

Answer:
```json
[]
```

### `POST /planner/items`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | `plannerApi.addItem` (planner.ts) |

Request body: `PersonalIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `kind` | Literal['task', 'reminder', 'meeting', 'communication', 'document', 'alert'] | yes |  |
| `title` | str | yes | min_length=1, max_length=255 |
| `detail` | Optional[str] | no | max_length=4000 |
| `at` | Optional[datetime.datetime] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `DELETE /planner/items/{iid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 204 |
| Status | Live |
| Path values | `iid` (numbers) |
| Used by the web app | `plannerApi.deleteItem` (planner.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## 5. Clients (PAN limit applies)

### `GET /clients`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Used by the web app | `list` in clients.ts |

Sample (real call as **admin**): `GET /api/v1/clients` → **200**

Answer:
```json
[
  {
    "id": "1",
    "firm_id": "3",
    "legal_name": "Lakshmi Traders",
    "trade_name": "Lakshmi Traders",
    "gstin": "36AAAPL1234C1Z2",
    "pan": "AAAPL1234C",
    "contact_name": "Lakshmi Devi",
    "contact_email": "lakshmi@traders.test",
    "contact_phone": "9811122237",
    "address": "",
    "state": "",
    "assigned_admin_id": "7",
    "assigned_article_id": "8",
    "gst_enabled": true,
    "tds_enabled": true,
    "audit_enabled": false,
    "is_active": true,
    "created_at": "2026-12-12T17:38:34.297758+05:30",
    "updated_at": "2026-12-12T17:38:34.303294+05:30",
    "assigned_admin": {
      "id": "7",
      "code": "adm_002",
      "firm_id": "3",
      "email": "ravi@orchid.test",
      "full_name": "Ravi Kumar",
      "phone": "9811122235",
      "is_active": true,
      "last_active": "2026-12-12T17:38:34.473569+05:30",
      "created_at": "2026-12-12T17:38:33.945651+05:30",
      "role": "admin"
    },
    "assigned_article": {
      "id": "8",
      "code": "art_002",
      "firm_id": "3",
      "email": "sana@orchid.test",
      "full_name": "Sana Khan",
      "phone": "9811122236",
      "is_active": true,
      "last_active": "2026-12-12T17:38:34.642154+05:30",
      "created_at": "2026-12-12T17:38:34.114952+05:30",
      "role": "article",
      "reports_to": "7",
      "reports_to_name": "Ravi Kumar"
    }
  }
]
```

### `POST /clients`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | `create` in clients.ts |

Request body: `ClientCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `pan` | str | yes | pattern=^[A-Z]{5}[0-9]{4}[A-Z]$ |
| `legal_name` | str | yes | min_length=1, max_length=255 |
| `trade_name` | Optional[str] | no | max_length=255 |
| `gstin` | Optional[str] | no | max_length=15 |
| `contact_name` | str | yes | min_length=1, max_length=255 |
| `contact_email` | str | yes | min_length=3, max_length=255 |
| `contact_phone` | str | yes | min_length=3, max_length=20 |
| `address` | Optional[str] | no |  |
| `state` | Optional[str] | no | max_length=100 |
| `assigned_admin_id` | Optional[uuid.UUID] | no |  |
| `assigned_article_id` | Optional[uuid.UUID] | no |  |
| `gst_enabled` | bool | no | default False |
| `tds_enabled` | bool | no | default False |
| `audit_enabled` | bool | no | default False |
| `is_active` | bool | no | default True |
| `details` | Optional[app.modules.clients.schemas.OnboardingDetails] | no |  |

Sample (real call as **super_admin**): `POST /api/v1/clients` → **201**

Request:
```json
{
  "pan": "AAAPL1234C",
  "legal_name": "Lakshmi Traders",
  "trade_name": "Lakshmi",
  "gstin": "36AAAPL1234C1Z2",
  "contact_name": "Lakshmi Devi",
  "contact_email": "lakshmi@traders.test",
  "contact_phone": "9811122237",
  "state": "Telangana",
  "assigned_admin_id": "7",
  "assigned_article_id": "8",
  "gst_enabled": true,
  "tds_enabled": true,
  "details": {
    "gst": [
      {
        "gstin": "36AAAPL1234C1Z2",
        "frequency": "monthly"
      }
    ],
    "registrations": [
      {
        "type": "TAN",
        "number": "HYDL12345B"
      }
    ]
  }
}
```

Answer:
```json
{
  "id": "1",
  "firm_id": "3",
  "legal_name": "Lakshmi Traders",
  "trade_name": "Lakshmi",
  "gstin": "36AAAPL1234C1Z2",
  "pan": "AAAPL1234C",
  "contact_name": "Lakshmi Devi",
  "contact_email": "lakshmi@traders.test",
  "contact_phone": "9811122237",
  "address": "",
  "state": "",
  "assigned_admin_id": "7",
  "assigned_article_id": "8",
  "gst_enabled": true,
  "tds_enabled": true,
  "audit_enabled": false,
  "is_active": true,
  "created_at": "2026-12-12T17:38:34.297758+05:30",
  "updated_at": "2026-12-12T17:38:34.297758+05:30",
  "assigned_admin": {
    "id": "7",
    "code": "adm_002",
    "firm_id": "3",
    "email": "ravi@orchid.test",
    "full_name": "Ravi Kumar",
    "phone": "9811122235",
    "is_active": true,
    "created_at": "2026-12-12T17:38:33.945651+05:30",
    "role": "admin"
  },
  "assigned_article": {
    "id": "8",
    "code": "art_002",
    "firm_id": "3",
    "email": "sana@orchid.test",
    "full_name": "Sana Khan",
    "phone": "9811122236",
    "is_active": true,
    "created_at": "2026-12-12T17:38:34.114952+05:30",
    "role": "article",
    "reports_to": "7",
    "reports_to_name": "Ravi Kumar"
  }
}
```

### `GET /clients/pan-limit`
Places of the firm's PAN limit: used, available, and whether a client can be added today.

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `panLimit` in clients.ts |

Sample (real call as **super_admin**): `GET /api/v1/clients/pan-limit` → **200**

Answer:
```json
{
  "used": 0,
  "capacity": 55,
  "free": 55,
  "status": "active",
  "last_day": "2027-03-31",
  "can_add": true,
  "reason": null
}
```

### `GET /clients/{client_id}`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `client_id` (numbers) |
| Used by the web app | `get` in clients.ts |

Sample (real call as **admin**): `GET /api/v1/clients/1` → **200**

Answer:
```json
{
  "id": "1",
  "firm_id": "3",
  "legal_name": "Lakshmi Traders",
  "trade_name": "Lakshmi Traders",
  "gstin": "36AAAPL1234C1Z2",
  "pan": "AAAPL1234C",
  "contact_name": "Lakshmi Devi",
  "contact_email": "lakshmi@traders.test",
  "contact_phone": "9811122237",
  "address": "",
  "state": "",
  "assigned_admin_id": "7",
  "assigned_article_id": "8",
  "gst_enabled": true,
  "tds_enabled": true,
  "audit_enabled": false,
  "is_active": true,
  "created_at": "2026-12-12T17:38:34.297758+05:30",
  "updated_at": "2026-12-12T17:38:34.303294+05:30",
  "assigned_admin": {
    "id": "7",
    "code": "adm_002",
    "firm_id": "3",
    "email": "ravi@orchid.test",
    "full_name": "Ravi Kumar",
    "phone": "9811122235",
    "is_active": true,
    "last_active": "2026-12-12T17:38:34.473569+05:30",
    "created_at": "2026-12-12T17:38:33.945651+05:30",
    "role": "admin"
  },
  "assigned_article": {
    "id": "8",
    "code": "art_002",
    "firm_id": "3",
    "email": "sana@orchid.test",
    "full_name": "Sana Khan",
    "phone": "9811122236",
    "is_active": true,
    "last_active": "2026-12-12T17:38:34.642154+05:30",
    "created_at": "2026-12-12T17:38:34.114952+05:30",
    "role": "article",
    "reports_to": "7",
    "reports_to_name": "Ravi Kumar"
  }
}
```

### `PATCH /clients/{client_id}`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `client_id` (numbers) |
| Used by the web app | `update` in clients.ts |

Request body: `ClientUpdate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `pan` | Optional[str] | no | pattern=^[A-Z]{5}[0-9]{4}[A-Z]$ |
| `legal_name` | Optional[str] | no | min_length=1, max_length=255 |
| `trade_name` | Optional[str] | no | max_length=255 |
| `contact_name` | Optional[str] | no | max_length=255 |
| `contact_email` | Optional[str] | no | max_length=255 |
| `contact_phone` | Optional[str] | no | max_length=20 |
| `assigned_admin_id` | Optional[uuid.UUID] | no |  |
| `assigned_article_id` | Optional[uuid.UUID] | no |  |
| `gst_enabled` | Optional[bool] | no |  |
| `tds_enabled` | Optional[bool] | no |  |
| `audit_enabled` | Optional[bool] | no |  |
| `is_active` | Optional[bool] | no |  |

Sample (real call as **super_admin**): `PATCH /api/v1/clients/1` → **200**

Request:
```json
{
  "trade_name": "Lakshmi Traders"
}
```

Answer:
```json
{
  "id": "1",
  "firm_id": "3",
  "legal_name": "Lakshmi Traders",
  "trade_name": "Lakshmi Traders",
  "gstin": "36AAAPL1234C1Z2",
  "pan": "AAAPL1234C",
  "contact_name": "Lakshmi Devi",
  "contact_email": "lakshmi@traders.test",
  "contact_phone": "9811122237",
  "address": "",
  "state": "",
  "assigned_admin_id": "7",
  "assigned_article_id": "8",
  "gst_enabled": true,
  "tds_enabled": true,
  "audit_enabled": false,
  "is_active": true,
  "created_at": "2026-12-12T17:38:34.297758+05:30",
  "updated_at": "2026-12-12T17:38:34.303294+05:30",
  "assigned_admin": {
    "id": "7",
    "code": "adm_002",
    "firm_id": "3",
    "email": "ravi@orchid.test",
    "full_name": "Ravi Kumar",
    "phone": "9811122235",
    "is_active": true,
    "created_at": "2026-12-12T17:38:33.945651+05:30",
    "role": "admin"
  },
  "assigned_article": {
    "id": "8",
    "code": "art_002",
    "firm_id": "3",
    "email": "sana@orchid.test",
    "full_name": "Sana Khan",
    "phone": "9811122236",
    "is_active": true,
    "created_at": "2026-12-12T17:38:34.114952+05:30",
    "role": "article",
    "reports_to": "7",
    "reports_to_name": "Ravi Kumar"
  }
}
```

### `GET /clients/{client_id}/activity`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `client_id` (numbers) |
| Used by the web app | `getActivity` in clients.ts |

Sample (real call as **admin**): `GET /api/v1/clients/1/activity` → **200**

Answer:
```json
[
  {
    "id": "22",
    "action": "update",
    "user_id": "6",
    "user_name": "Meera Rao",
    "old_values": {
      "trade_name": "Lakshmi"
    },
    "new_values": {
      "trade_name": "Lakshmi Traders"
    },
    "created_at": "2026-12-12T17:38:34.303294+05:30"
  },
  {
    "id": "21",
    "action": "create",
    "user_id": "6",
    "user_name": "Meera Rao",
    "old_values": null,
    "new_values": {
      "legal_name": "Lakshmi Traders"
    },
    "created_at": "2026-12-12T17:38:34.297758+05:30"
  }
]
```

## 6. Documents and files (S3)

### `GET /documents`

| | |
|---|---|
| Who may call | screen tick 'documents' |
| Success code | 200 |
| Status | Live |
| Query values | `client_id` (default None), `module` (default None), `category` (default None) |
| Used by the web app | `list` in documents.ts |

Sample (real call as **admin**): `GET /api/v1/documents` → **200**

Answer:
```json
[
  {
    "id": "1",
    "firm_id": "3",
    "owner_scope": "client",
    "client_id": "1",
    "module": "general",
    "category": "document",
    "name": "purchase_register.pdf",
    "original_file_name": "purchase_register.pdf",
    "file_name": "purchase_register_001.pdf",
    "mime_type": "application/pdf",
    "file_size_bytes": 33,
    "document_type": "document",
    "upload_status": "available",
    "is_locked": false,
    "checksum_sha256": "33b5f449579184b980d0e94c58a5917bf163faa4f14268a2f6e7b57bc6d2e364",
    "uploaded_by": "7",
    "uploaded_at": "2026-12-12T17:38:34.823493+05:30",
    "is_verified": false,
    "client_name": "Lakshmi Traders",
    "uploaded_by_name": "Ravi Kumar",
    "uploaded_by_role": "admin"
  }
]
```

### `GET /documents/financial-years`
The firm's years, newest first. Documents can be added to the open ones.

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `years` in documents.ts |

Sample (real call as **admin**): `GET /api/v1/documents/financial-years` → **200**

Answer:
```json
[
  {
    "year": "2026-27",
    "status": "open",
    "is_current": true
  },
  {
    "year": "2025-26",
    "status": "open",
    "is_current": false
  }
]
```

### `POST /documents/uploads`
Returns a 10-minute link. Send the file to it as a form post: all `fields` first, then `file`. Then call /complete.

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 201 |
| Status | Live |
| Used by the web app | no screen calls it |

Request body: `UploadStart`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `file_name` | str | yes | min_length=1, max_length=255 |
| `file_size_bytes` | int | yes | gt=0 |
| `owner_scope` | Literal['client', 'staff', 'firm'] | no | default 'client' |
| `client_id` | Optional[uuid.UUID] | no |  |
| `module` | str | no | max_length=30; default 'general' |
| `category` | str | no | max_length=100; default 'document' |
| `name` | Optional[str] | no | max_length=255 |
| `document_type` | Optional[str] | no | max_length=100 |
| `financial_year` | Optional[str] | no | max_length=20 |

Sample (real call as **admin**): `POST /api/v1/documents/uploads` → **201**

Request:
```json
{
  "file_name": "purchase_register.pdf",
  "file_size_bytes": 33,
  "client_id": "1"
}
```

Answer:
```json
{
  "document_id": "1",
  "version": 1,
  "upload": {
    "method": "POST",
    "url": "<signed S3 address, valid a few minutes>",
    "fields": {
      "Content-Type": "application/pdf",
      "key": "AuditLens/_incoming/0e904b54f6b2774d8128e27891d5337331fe48a1",
      "x-amz-algorithm": "AWS4-HMAC-SHA256",
      "x-amz-credential": "testing/20261212/ap-south-2/s3/aws4_request",
      "x-amz-date": "20261212T120834Z",
      "policy": "<token>",
      "x-amz-signature": "e59d380d79f4f1c9221ba8c24b2bc76a6ce940a3370b324b04d90ccc62058356"
    },
    "max_bytes": 52428800,
    "expires_in": 600
  }
}
```

### `GET /documents/{doc_id}`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `doc_id` (numbers) |
| Used by the web app | no screen calls it |

Sample (real call as **admin**): `GET /api/v1/documents/1` → **200**

Answer:
```json
{
  "id": "1",
  "firm_id": "3",
  "owner_scope": "client",
  "client_id": "1",
  "module": "general",
  "category": "document",
  "name": "purchase_register.pdf",
  "original_file_name": "purchase_register.pdf",
  "file_name": "purchase_register_001.pdf",
  "mime_type": "application/pdf",
  "file_size_bytes": 33,
  "document_type": "document",
  "upload_status": "available",
  "is_locked": false,
  "checksum_sha256": "33b5f449579184b980d0e94c58a5917bf163faa4f14268a2f6e7b57bc6d2e364",
  "uploaded_by": "7",
  "uploaded_at": "2026-12-12T17:38:34.823493+05:30",
  "is_verified": false,
  "client_name": "Lakshmi Traders",
  "uploaded_by_name": "Ravi Kumar",
  "uploaded_by_role": "admin"
}
```

### `DELETE /documents/{doc_id}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 204 |
| Status | Live |
| Path values | `doc_id` (numbers) |
| Used by the web app | `remove` in documents.ts |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /documents/{doc_id}/complete`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `doc_id` (numbers) |
| Used by the web app | no screen calls it |

Sample (real call as **admin**): `POST /api/v1/documents/1/complete` → **200**

Answer:
```json
{
  "id": "1",
  "firm_id": "3",
  "owner_scope": "client",
  "client_id": "1",
  "module": "general",
  "category": "document",
  "name": "purchase_register.pdf",
  "original_file_name": "purchase_register.pdf",
  "file_name": "purchase_register_001.pdf",
  "mime_type": "application/pdf",
  "file_size_bytes": 33,
  "document_type": "document",
  "upload_status": "available",
  "is_locked": false,
  "checksum_sha256": "33b5f449579184b980d0e94c58a5917bf163faa4f14268a2f6e7b57bc6d2e364",
  "uploaded_by": "7",
  "uploaded_at": "2026-12-12T17:38:34.823493+05:30",
  "is_verified": false,
  "client_name": "Lakshmi Traders",
  "uploaded_by_name": "Ravi Kumar",
  "uploaded_by_role": "admin"
}
```

### `GET /documents/{doc_id}/download-url`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `doc_id` (numbers) |
| Query values | `version` (default None) |
| Used by the web app | `link` in documents.ts |

Sample (real call as **admin**): `GET /api/v1/documents/1/download-url` → **200**

Answer:
```json
{
  "url": "<signed S3 address, valid a few minutes>",
  "expires_in": 300
}
```

### `PUT /documents/{doc_id}/verified`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `doc_id` (numbers) |
| Used by the web app | `setVerified` in documents.ts |

Request body: `VerifyIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `verified` | bool | yes |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /documents/{doc_id}/versions`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `doc_id` (numbers) |
| Used by the web app | no screen calls it |

Sample (real call as **admin**): `GET /api/v1/documents/1/versions` → **200**

Answer:
```json
[
  {
    "version": 1,
    "file_name": "purchase_register.pdf",
    "file_size_bytes": 33,
    "checksum_sha256": "33b5f449579184b980d0e94c58a5917bf163faa4f14268a2f6e7b57bc6d2e364",
    "uploaded_by": "7",
    "uploaded_at": "2026-12-12T17:38:34.823493+05:30"
  }
]
```

### `POST /documents/{doc_id}/versions`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 201 |
| Status | Live |
| Path values | `doc_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `VersionStart`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `file_name` | str | yes | min_length=1, max_length=255 |
| `file_size_bytes` | int | yes | gt=0 |
| `change_summary` | Optional[str] | no | max_length=2000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## 7. Document requests

### `GET /document-requests`
One row per requested document.

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Query values | `client_id` (default None) |
| Used by the web app | `list` in documents.ts |

Sample (real call as **admin**): `GET /api/v1/document-requests` → **200**

Answer:
```json
[]
```

### `POST /document-requests`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | no screen calls it |

Request body: `RequestCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `client_id` | UUID | yes |  |
| `title` | str | yes | min_length=1, max_length=255 |
| `due_date` | Optional[datetime.date] | no |  |
| `items` | List[app.modules.tasks.schemas.DocRequestIn] | yes | min_length=1, max_length=100 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PUT /document-requests/items/{item_id}/document`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `item_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `ItemDocument`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `document_id` | UUID | yes |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## 8. Work Center

### `GET /workcenter`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | no screen calls it |

Sample (real call as **admin**): `GET /api/v1/workcenter` → **200**

Answer:
```json
{
  "items": [
    {
      "id": "1",
      "code": "TSK-261212-7002be19",
      "type": "gst_filing",
      "title": "GSTR-3B Nov 2026",
      "description": null,
      "client_id": "1",
      "client": "Lakshmi Traders",
      "priority": "high",
      "due_date": "2026-12-20",
      "days_remaining": 8,
      "queue": "todo",
      "progress": 0,
      "remarks": null,
      "created_at": "2026-12-12T17:38:34.811548+05:30",
      "assigned_to": "Ravi Kumar",
      "assigned_by": "Ravi Kumar",
      "assigned_by_email": "ravi@orchid.test",
      "return_period": "Nov 2026",
      "audit_type": null,
      "tags": [],
      "assignees": [
        "Ravi Kumar",
        "Sana Khan"
      ],
      "assignee_ids": [
        "7",
        "8"
      ],
      "lead_assignee": "Ravi Kumar",
      "assignment_history": [
        {
          "at": "2026-12-12T17:38:34.811548+05:30",
          "to": "Ravi Kumar (lead)",
          "by": "Ravi Kumar",
          "ended": null
        },
        {
          "at": "2026-12-12T17:38:34.811548+05:30",
          "to": "Sana Khan",
          "by": "Ravi Kumar",
          "ended": null
        }
      ],
      "pending_queries_list": [],
      "pending_docs_list": [],
      "open_queries": 0,
      "pending_docs": 0,
      "status": "To Do",
      "score": 70
    }
  ],
  "actions": [],
  "team": [
    {
      "id": "6",
      "name": "Meera Rao",
      "role": "Super Admin",
      "is_ca": true
    },
    {
      "id": "7",
      "name": "Ravi Kumar",
      "role": "Admin",
      "is_ca": true
    },
    "... 1 more"
  ],
  "clients": [
    {
      "id": "1",
      "name": "Lakshmi Traders",
      "gstins": [
        "36AAAPL1234C1Z2"
      ],
      "tan": "HYDL12345B",
      "gst_enabled": true,
      "tds_enabled": true,
      "audit_enabled": false
    }
  ]
}
```

### `POST /workcenter/actions/{aid}/resolve`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Path values | `aid` (numbers) |
| Used by the web app | `workcenterApi.resolveAction` (workcenter.ts) |

Request body: `ResolveIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `approve` | bool | no | default True |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /workcenter/items`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Used by the web app | `workcenterApi.create` (workcenter.ts) |

Request body: `ItemIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `type` | Literal['gst_filing', 'tds_filing', 'audit', 'notice', 'doc_request', 'client_followup', 'internal'] | yes |  |
| `title` | str | yes | min_length=2, max_length=255 |
| `description` | Optional[str] | no | max_length=8000 |
| `client_id` | Optional[uuid.UUID] | no |  |
| `client_name` | Optional[str] | no | max_length=255 |
| `priority` | Literal['critical', 'high', 'medium', 'low'] | no | default 'medium' |
| `due_date` | date | yes |  |
| `assignee_ids` | List[uuid.UUID] | yes | min_length=1, max_length=20 |
| `lead_id` | UUID | yes |  |
| `gstin` | Optional[str] | no | max_length=15 |
| `return_period` | Optional[str] | no | max_length=50 |
| `form_type` | Optional[str] | no | max_length=50 |
| `quarter` | Optional[str] | no | max_length=50 |
| `fy` | Optional[str] | no | max_length=10 |
| `audit_type` | Optional[str] | no | max_length=50 |
| `notice_no` | Optional[str] | no | max_length=100 |
| `authority` | Optional[str] | no | max_length=255 |
| `severity` | Optional[str] | no | max_length=50 |
| `reminders` | Optional[Dict[str, bool]] | no |  |
| `tags` | List[str] | no | max_length=10; default [] |

Sample (real call as **admin**): `POST /api/v1/workcenter/items` → **201**

Request:
```json
{
  "type": "gst_filing",
  "title": "GSTR-3B Nov 2026",
  "client_id": "1",
  "priority": "high",
  "due_date": "2026-12-20",
  "assignee_ids": [
    "7",
    "8"
  ],
  "lead_id": "7",
  "return_period": "Nov 2026"
}
```

Answer:
```json
{
  "id": "1",
  "code": "TSK-261212-7002be19",
  "type": "gst_filing",
  "title": "GSTR-3B Nov 2026",
  "description": null,
  "client_id": "1",
  "client": "Lakshmi Traders",
  "priority": "high",
  "due_date": "2026-12-20",
  "days_remaining": 8,
  "queue": "todo",
  "progress": 0,
  "remarks": null,
  "created_at": "2026-12-12T17:38:34.811548+05:30",
  "assigned_to": "Ravi Kumar",
  "assigned_by": "Ravi Kumar",
  "assigned_by_email": "ravi@orchid.test",
  "return_period": "Nov 2026",
  "audit_type": null,
  "tags": [],
  "assignees": [
    "Ravi Kumar",
    "Sana Khan"
  ],
  "assignee_ids": [
    "7",
    "8"
  ],
  "lead_assignee": "Ravi Kumar",
  "assignment_history": [
    {
      "at": "2026-12-12T17:38:34.811548+05:30",
      "to": "Ravi Kumar (lead)",
      "by": "Ravi Kumar",
      "ended": null
    },
    {
      "at": "2026-12-12T17:38:34.811548+05:30",
      "to": "Sana Khan",
      "by": "Ravi Kumar",
      "ended": null
    }
  ],
  "pending_queries_list": [],
  "pending_docs_list": [],
  "open_queries": 0,
  "pending_docs": 0,
  "status": "To Do",
  "score": 70
}
```

### `GET /workcenter/items/{tid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Path values | `tid` (numbers) |
| Used by the web app | `workcenterApi.detail` (workcenter.ts) |

Sample (real call as **admin**): `GET /api/v1/workcenter/items/1` → **200**

Answer:
```json
{
  "id": "1",
  "code": "TSK-261212-7002be19",
  "type": "gst_filing",
  "title": "GSTR-3B Nov 2026",
  "description": null,
  "client_id": "1",
  "client": "Lakshmi Traders",
  "priority": "high",
  "due_date": "2026-12-20",
  "days_remaining": 8,
  "queue": "todo",
  "progress": 0,
  "remarks": null,
  "created_at": "2026-12-12T17:38:34.811548+05:30",
  "assigned_to": "Ravi Kumar",
  "assigned_by": "Ravi Kumar",
  "assigned_by_email": "ravi@orchid.test",
  "return_period": "Nov 2026",
  "audit_type": null,
  "tags": [],
  "assignees": [
    "Ravi Kumar",
    "Sana Khan"
  ],
  "assignee_ids": [
    "7",
    "8"
  ],
  "lead_assignee": "Ravi Kumar",
  "assignment_history": [
    {
      "at": "2026-12-12T17:38:34.811548+05:30",
      "to": "Ravi Kumar (lead)",
      "by": "Ravi Kumar",
      "ended": null
    },
    {
      "at": "2026-12-12T17:38:34.811548+05:30",
      "to": "Sana Khan",
      "by": "Ravi Kumar",
      "ended": null
    }
  ],
  "pending_queries_list": [],
  "pending_docs_list": [],
  "open_queries": 0,
  "pending_docs": 0,
  "status": "To Do",
  "score": 70,
  "documents": [],
  "queries": [],
  "comments": [],
  "my_reminders": []
}
```

### `PATCH /workcenter/items/{tid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Path values | `tid` (numbers) |
| Used by the web app | `workcenterApi.update` (workcenter.ts) |

Request body: `ItemPatch`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `queue` | Optional[Literal['todo', 'in_progress', 'in_review', 'done']] | no |  |
| `self_review` | Optional[Literal['pending', 'done', 'returned']] | no |  |
| `senior_review` | Optional[Literal['pending', 'done', 'returned']] | no |  |
| `remarks` | Optional[str] | no | max_length=4000 |
| `progress` | Optional[int] | no | ge=0, le=100 |
| `reminders` | Optional[Dict[str, bool]] | no |  |
| `assignee_ids` | Optional[List[uuid.UUID]] | no |  |
| `lead_id` | Optional[uuid.UUID] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /workcenter/items/{tid}/comments`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Path values | `tid` (numbers) |
| Used by the web app | `workcenterApi.comment` (workcenter.ts) |

Request body: `TextIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `text` | str | yes | min_length=1, max_length=4000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /workcenter/items/{tid}/extension`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Path values | `tid` (numbers) |
| Used by the web app | `workcenterApi.extension` (workcenter.ts) |

Request body: `ExtensionIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `new_date` | date | yes |  |
| `note` | Optional[str] | no | max_length=1000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /workcenter/items/{tid}/queries`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Path values | `tid` (numbers) |
| Used by the web app | `workcenterApi.query` (workcenter.ts) |

Request body: `TextIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `text` | str | yes | min_length=1, max_length=4000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /workcenter/items/{tid}/queries/{qid}/resolve`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Path values | `tid`, `qid` (numbers) |
| Used by the web app | `workcenterApi.resolveQuery` (workcenter.ts) |

Request body: `AnswerIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `answer` | Optional[str] | no | max_length=4000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /workcenter/items/{tid}/reminders`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live; changes in this release (not live yet): also needs the Work Center tick |
| Path values | `tid` (numbers) |
| Used by the web app | `workcenterApi.reminder` (workcenter.ts) |

Request body: `ReminderIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `remind_at` | datetime | yes |  |
| `note` | Optional[str] | no | max_length=500 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## 9. Communication

### `GET /communications/all-threads`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 200 |
| Status | Live |
| Used by the web app | `allThreads` in communications.ts |

Sample (real call as **super_admin**): `GET /api/v1/communications/all-threads` → **200**

Answer:
```json
[
  {
    "id": "1",
    "firm_id": "3",
    "channel": "internal",
    "is_group": false,
    "is_sensitive": false,
    "status": "open",
    "created_at": "2026-12-12T17:38:34.817881+05:30",
    "title": "Lakshmi GST",
    "other_user_id": "7",
    "other_user_name": "Ravi Kumar",
    "other_user_role": "admin",
    "is_member": false,
    "unread_count": 0,
    "failed_count": 0,
    "last_message": "Please collect the November invoices.",
    "last_message_at": "2026-12-12T17:38:34.821457+05:30",
    "participants": [
      "7",
      "8"
    ],
    "kind": "internal"
  }
]
```

### `GET /communications/client-threads`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 200 |
| Status | Live |
| Query values | `view` (default mine), `client_id` (default None) |
| Used by the web app | no screen calls it |

Sample (real call as **admin**): `GET /api/v1/communications/client-threads` → **200**

Answer:
```json
[]
```

### `GET /communications/contacts`
The people this user may start a chat with.

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Used by the web app | `contacts` in communications.ts |

Sample (real call as **admin**): `GET /api/v1/communications/contacts` → **200**

Answer:
```json
[
  {
    "id": "6",
    "code": "sup_002",
    "full_name": "Meera Rao",
    "role": "super_admin"
  },
  {
    "id": "8",
    "code": "art_002",
    "full_name": "Sana Khan",
    "role": "article"
  }
]
```

### `POST /communications/document-requests/{request_id}/send`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 201 |
| Status | Live |
| Path values | `request_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `RequestSend`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `channel` | Literal['whatsapp', 'email'] | yes |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /communications/overview`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 200 |
| Status | Live |
| Used by the web app | `overview` in communications.ts |

Sample (real call as **super_admin**): `GET /api/v1/communications/overview` → **200**

Answer:
```json
{
  "counts": [
    {
      "channel": "internal",
      "direction": "internal",
      "status": "-",
      "n": 1
    }
  ],
  "failed": [],
  "pending_responses": [],
  "access_log": [],
  "unassigned": 0,
  "settings": [
    {
      "channel": "whatsapp",
      "provider": "test",
      "is_enabled": false,
      "sender_address": null,
      "auto_reminders": true,
      "reminder_days": 3,
      "updated_at": null
    },
    {
      "channel": "email",
      "provider": "test",
      "is_enabled": false,
      "sender_address": null,
      "auto_reminders": true,
      "reminder_days": 3,
      "updated_at": null
    }
  ]
}
```

### `GET /communications/search`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 200 |
| Status | Live |
| Query values | `q` (required) |
| Used by the web app | `search` in communications.ts |

Sample (real call as **admin**): `GET /api/v1/communications/search?q=GST` → **200**

Answer:
```json
[]
```

### `POST /communications/send`
A new WhatsApp or e-mail message to a client (a query, an update, any message).

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 201 |
| Status | Live |
| Used by the web app | no screen calls it |

Request body: `ClientMessage`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `client_id` | UUID | yes |  |
| `channel` | Literal['whatsapp', 'email'] | yes |  |
| `content` | str | yes | min_length=1, max_length=4000 |
| `subject` | Optional[str] | no | max_length=500 |
| `purpose` | Literal['message', 'document_request', 'reminder', 'overdue', 'query', 'query_reply', 'update'] | no | default 'message' |
| `document_request_id` | Optional[uuid.UUID] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PUT /communications/settings/{channel}`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 200 |
| Status | Live |
| Path values | `channel` (numbers) |
| Used by the web app | no screen calls it |

Request body: `ChannelSettingUpdate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `provider` | Optional[Literal['test', 'meta', 'gmail']] | no |  |
| `is_enabled` | Optional[bool] | no |  |
| `sender_address` | Optional[str] | no | max_length=255 |
| `auto_reminders` | Optional[bool] | no |  |
| `reminder_days` | Optional[int] | no | ge=0, le=30 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /communications/test-inbound`
Test channel only (Super Admin): stores a message as if the client had sent it, through the same steps as a real one.

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 201 |
| Status | Live |
| Used by the web app | no screen calls it |

Request body: `TestInbound`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `channel` | Literal['whatsapp', 'email'] | yes |  |
| `sender` | str | yes | min_length=3, max_length=255 |
| `content` | str | no | max_length=4000; default '' |
| `subject` | Optional[str] | no | max_length=500 |
| `reply_to_message_id` | Optional[uuid.UUID] | no |  |
| `files` | List[app.modules.communication.schemas.TestFile] | no | default [] |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /communications/threads`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 200 |
| Status | Live |
| Used by the web app | `listThreads` in communications.ts |

Sample (real call as **admin**): `GET /api/v1/communications/threads` → **200**

Answer:
```json
[
  {
    "id": "1",
    "firm_id": "3",
    "channel": "internal",
    "is_group": false,
    "is_sensitive": false,
    "status": "open",
    "created_at": "2026-12-12T17:38:34.817881+05:30",
    "title": "Lakshmi GST",
    "other_user_id": "8",
    "other_user_name": "Sana Khan",
    "other_user_role": "article",
    "is_member": true,
    "unread_count": 0,
    "failed_count": 0,
    "last_message": "Please collect the November invoices.",
    "last_message_at": "2026-12-12T17:38:34.821457+05:30",
    "participants": [
      "7",
      "8"
    ],
    "kind": "internal"
  }
]
```

### `POST /communications/threads`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 201 |
| Status | Live |
| Used by the web app | `openThread` in communications.ts |

Request body: `ThreadCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `title` | Optional[str] | no | max_length=255 |
| `participant_ids` | List[uuid.UUID] | yes | min_length=1 |
| `is_group` | bool | no | default False |
| `is_sensitive` | bool | no | default False |
| `client_id` | Optional[uuid.UUID] | no |  |
| `engagement_id` | Optional[uuid.UUID] | no |  |

Sample (real call as **admin**): `POST /api/v1/communications/threads` → **201**

Request:
```json
{
  "participant_ids": [
    "8"
  ],
  "title": "Lakshmi GST"
}
```

Answer:
```json
{
  "id": "1",
  "firm_id": "3",
  "channel": "internal",
  "is_group": false,
  "is_sensitive": false,
  "status": "open",
  "created_at": "2026-12-12T17:38:34.817881+05:30",
  "title": "Lakshmi GST",
  "other_user_id": "8",
  "other_user_name": "Sana Khan",
  "other_user_role": "article",
  "is_member": true,
  "unread_count": 0,
  "failed_count": 0,
  "participants": [
    "7",
    "8"
  ],
  "kind": "internal"
}
```

### `PATCH /communications/threads/{thread_id}`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 200 |
| Status | Live |
| Path values | `thread_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `ThreadUpdate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `title` | Optional[str] | no | max_length=255 |
| `add_ids` | List[uuid.UUID] | no | default [] |
| `is_sensitive` | Optional[bool] | no |  |
| `assigned_to_id` | Optional[uuid.UUID] | no |  |
| `status` | Optional[Literal['open', 'closed']] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /communications/threads/{thread_id}/assign`

| | |
|---|---|
| Who may call | screen tick 'communication' |
| Success code | 200 |
| Status | Live |
| Path values | `thread_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `Assign`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `client_id` | UUID | yes |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /communications/threads/{thread_id}/messages`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `thread_id` (numbers) |
| Query values | `reason` (default None) |
| Used by the web app | no screen calls it |

Sample (real call as **admin**): `GET /api/v1/communications/threads/1/messages` → **200**

Answer:
```json
[
  {
    "id": "1",
    "thread_id": "1",
    "sender_id": "7",
    "sender_name": "Ravi Kumar",
    "content": "Please collect the November invoices.",
    "is_read": false,
    "created_at": "2026-12-12T17:38:34.821457+05:30",
    "channel": "internal",
    "direction": "internal",
    "attachments": []
  }
]
```

### `POST /communications/threads/{thread_id}/messages`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 201 |
| Status | Live |
| Path values | `thread_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `MessageCreate`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `content` | str | no | max_length=10000; default '' |
| `attachments` | List[app.modules.communication.schemas.AttachmentRef] | no | default [] |
| `subject` | Optional[str] | no | max_length=500 |
| `purpose` | Optional[Literal['message', 'document_request', 'reminder', 'overdue', 'query', 'query_reply', 'update']] | no |  |
| `document_request_id` | Optional[uuid.UUID] | no |  |

Sample (real call as **admin**): `POST /api/v1/communications/threads/1/messages` → **201**

Request:
```json
{
  "content": "Please collect the November invoices."
}
```

Answer:
```json
{
  "id": "1",
  "thread_id": "1",
  "sender_id": "7",
  "sender_name": "Ravi Kumar",
  "content": "Please collect the November invoices.",
  "is_read": false,
  "created_at": "2026-12-12T17:38:34.821457+05:30",
  "channel": "internal",
  "direction": "internal",
  "attachments": []
}
```

### `POST /communications/threads/{thread_id}/read`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `thread_id` (numbers) |
| Used by the web app | `markRead` in communications.ts |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /webhooks/whatsapp`
Meta's one-time check when the webhook address is saved.

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Live |
| Query values | `mode` (default ), `token` (default ), `challenge` (default ) |
| Used by the web app | no screen calls it |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /webhooks/whatsapp`

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Live |
| Used by the web app | no screen calls it |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## 10. Alerts

### `GET /alerts`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Query values | `unread_only` (default False) |
| Used by the web app | no screen calls it |

Sample (real call as **admin**): `GET /api/v1/alerts` → **200**

Answer:
```json
[]
```

### `POST /alerts/read-all`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 204 |
| Status | Live |
| Used by the web app | `markAllRead` in alerts.ts |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PATCH /alerts/{alert_id}/read`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 204 |
| Status | Live |
| Path values | `alert_id` (numbers) |
| Used by the web app | `markRead` in alerts.ts |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## 11. Dashboard

### `GET /dashboard`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Used by the web app | `dashboardApi.get` (dashboard.ts) |

Sample (real call as **admin**): `GET /api/v1/dashboard` → **200**

Answer:
```json
{
  "stats": {
    "total_clients": 1,
    "active_tasks": 1,
    "pending_filings": 2,
    "overdue_count": 0
  },
  "recent_alerts": [],
  "upcoming_deadlines": [
    {
      "id": "1",
      "title": "GSTR-3B Nov 2026",
      "deadline": "2026-12-20",
      "client_id": "1",
      "task_type": "gst"
    }
  ]
}
```

## 12. GST, TDS and Audit (not changed in this release)

### `GET /compliance/audits`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.audits` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/audits` → **200**

Answer:
```json
[
  {
    "id": "1",
    "client_id": "1",
    "client_name": "Lakshmi Traders",
    "client": "Lakshmi Traders",
    "pan": "AAAPL1234C",
    "cin": null,
    "audit_code": "AUD-2627-001",
    "type": "statutory",
    "financial_year": "2026-27",
    "audit_period_from": "2026-04-01",
    "audit_period_to": "2027-03-31",
    "status": "planning",
    "risk_level": "medium",
    "due_date": null,
    "progress": 0.0,
    "materiality_overall": null,
    "materiality_performance": null,
    "materiality_trivial": null,
    "assigned_partner_id": "6",
    "assigned_manager_id": "7",
    "assigned_auditor_id": null,
    "partner": "Meera Rao",
    "manager": "Ravi Kumar",
    "auditor": null,
    "gstin": "36AAAPL1234C1Z2",
    "health_score": 100
  }
]
```

### `POST /compliance/audits`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | `complianceApi.createAudit` (compliance.ts) |

Request body: `AuditIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `client_id` | UUID | yes |  |
| `audit_type` | Literal['statutory', 'tax', 'internal', 'stock', 'gst', 'transfer_pricing', 'concurrent', 'special_purpose'] | yes |  |
| `financial_year` | str | yes | pattern=^\d{4}-\d{2}$ |
| `due_date` | Optional[datetime.date] | no |  |
| `manager_id` | Optional[uuid.UUID] | no |  |
| `auditor_id` | Optional[uuid.UUID] | no |  |

Sample (real call as **admin**): `POST /api/v1/compliance/audits` → **201**

Request:
```json
{
  "client_id": "1",
  "audit_type": "statutory",
  "financial_year": "2026-27"
}
```

Answer:
```json
{
  "id": "1",
  "client_id": "1",
  "client_name": "Lakshmi Traders",
  "client": "Lakshmi Traders",
  "pan": "AAAPL1234C",
  "cin": null,
  "audit_code": "AUD-2627-001",
  "type": "statutory",
  "financial_year": "2026-27",
  "audit_period_from": "2026-04-01",
  "audit_period_to": "2027-03-31",
  "status": "planning",
  "risk_level": "medium",
  "due_date": null,
  "progress": 0.0,
  "materiality_overall": null,
  "materiality_performance": null,
  "materiality_trivial": null,
  "assigned_partner_id": "6",
  "assigned_manager_id": "7",
  "assigned_auditor_id": null,
  "partner": "Meera Rao",
  "manager": "Ravi Kumar",
  "auditor": null,
  "gstin": "36AAAPL1234C1Z2",
  "health_score": 100,
  "stages": [
    {
      "id": "1",
      "name": "Planning",
      "status": "in_progress"
    },
    {
      "id": "2",
      "name": "Risk Assessment",
      "status": "not_started"
    },
    "... 4 more"
  ],
  "clauses": [
    {
      "id": "1",
      "no": "3(i)(a)",
      "title": "Fixed Assets — Proper Records",
      "area": "Fixed Assets",
      "risk": "medium",
      "status": "pending",
      "pct": 0.0,
      "comment": null,
      "evidence": 0,
      "observations": 0
    },
    {
      "id": "2",
      "no": "3(ii)(a)",
      "title": "Inventory — Physical Verification",
      "area": "Inventory",
      "risk": "medium",
      "status": "pending",
      "pct": 0.0,
      "comment": null,
      "evidence": 0,
      "observations": 0
    },
    "... 4 more"
  ],
  "observations": [],
  "risks": [],
  "papers": [],
  "sign_offs": [],
  "answers": [],
  "documents": [],
  "activity": [
    {
      "action": "create",
      "entity_type": "audit_engagement",
      "new_values": {
        "title": "Statutory audit FY 2026-27"
      },
      "created_at": "2026-12-12T17:38:34.865056+05:30",
      "name": "Ravi Kumar"
    }
  ]
}
```

### `GET /compliance/audits/{aid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.audit` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/audits/1` → **200**

Answer:
```json
{
  "id": "1",
  "client_id": "1",
  "client_name": "Lakshmi Traders",
  "client": "Lakshmi Traders",
  "pan": "AAAPL1234C",
  "cin": null,
  "audit_code": "AUD-2627-001",
  "type": "statutory",
  "financial_year": "2026-27",
  "audit_period_from": "2026-04-01",
  "audit_period_to": "2027-03-31",
  "status": "planning",
  "risk_level": "medium",
  "due_date": null,
  "progress": 0.0,
  "materiality_overall": null,
  "materiality_performance": null,
  "materiality_trivial": null,
  "assigned_partner_id": "6",
  "assigned_manager_id": "7",
  "assigned_auditor_id": null,
  "partner": "Meera Rao",
  "manager": "Ravi Kumar",
  "auditor": null,
  "gstin": "36AAAPL1234C1Z2",
  "health_score": 100,
  "stages": [
    {
      "id": "1",
      "name": "Planning",
      "status": "in_progress"
    },
    {
      "id": "2",
      "name": "Risk Assessment",
      "status": "not_started"
    },
    "... 4 more"
  ],
  "clauses": [
    {
      "id": "1",
      "no": "3(i)(a)",
      "title": "Fixed Assets — Proper Records",
      "area": "Fixed Assets",
      "risk": "medium",
      "status": "pending",
      "pct": 0.0,
      "comment": null,
      "evidence": 0,
      "observations": 0
    },
    {
      "id": "2",
      "no": "3(ii)(a)",
      "title": "Inventory — Physical Verification",
      "area": "Inventory",
      "risk": "medium",
      "status": "pending",
      "pct": 0.0,
      "comment": null,
      "evidence": 0,
      "observations": 0
    },
    "... 4 more"
  ],
  "observations": [],
  "risks": [],
  "papers": [],
  "sign_offs": [],
  "answers": [],
  "documents": [],
  "activity": [
    {
      "action": "create",
      "entity_type": "audit_engagement",
      "new_values": {
        "title": "Statutory audit FY 2026-27"
      },
      "created_at": "2026-12-12T17:38:34.865056+05:30",
      "name": "Ravi Kumar"
    }
  ]
}
```

### `PATCH /compliance/audits/{aid}`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.updateAudit` (compliance.ts) |

Request body: `AuditPlan`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `materiality_overall` | Optional[decimal.Decimal] | no | ge=0 |
| `materiality_performance` | Optional[decimal.Decimal] | no | ge=0 |
| `materiality_trivial` | Optional[decimal.Decimal] | no | ge=0 |
| `target_completion_date` | Optional[datetime.date] | no |  |
| `assigned_manager_id` | Optional[uuid.UUID] | no |  |
| `assigned_auditor_id` | Optional[uuid.UUID] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PUT /compliance/audits/{aid}/answers`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.saveAnswer` (compliance.ts) |

Request body: `AnswerIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `section` | str | yes | min_length=1, max_length=100 |
| `question` | str | yes | min_length=3, max_length=1000 |
| `type` | Literal['yes_no', 'yes_no_na', 'text', 'multiple', 'tabular'] | no | default 'yes_no_na' |
| `answer` | str | no | max_length=4000; default '' |
| `documentation` | Optional[str] | no | max_length=30 |
| `location` | Optional[str] | no | max_length=100 |
| `remarks` | Optional[str] | no | max_length=4000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/audits/{aid}/clauses`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.addClause` (compliance.ts) |

Request body: `ClauseIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `no` | str | yes | min_length=1, max_length=50 |
| `title` | str | yes | min_length=3, max_length=255 |
| `area` | Optional[str] | no | max_length=100 |
| `risk` | Literal['low', 'medium', 'high'] | no | default 'medium' |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PATCH /compliance/audits/{aid}/clauses/{cid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid`, `cid` (numbers) |
| Used by the web app | `complianceApi.updateClause` (compliance.ts) |

Request body: `ClausePatch`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `status` | Optional[Literal['pending', 'in_progress', 'completed', 'not_applicable']] | no |  |
| `comment` | Optional[str] | no | max_length=4000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/audits/{aid}/complete`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.completeAudit` (compliance.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/audits/{aid}/documents`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.askDocument` (compliance.ts) |

Request body: `AskIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `name` | str | yes | min_length=3, max_length=255 |
| `due` | Optional[datetime.date] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PATCH /compliance/audits/{aid}/documents/{item_id}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid`, `item_id` (numbers) |
| Used by the web app | `complianceApi.receiveDocument` (compliance.ts) |

Request body: `ReceiveIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `document_id` | UUID | yes |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/audits/{aid}/observations`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.addObservation` (compliance.ts) |

Request body: `ObservationIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `title` | str | yes | min_length=3, max_length=255 |
| `description` | Optional[str] | no | max_length=4000 |
| `severity` | Literal['low', 'medium', 'high', 'critical'] | no | default 'medium' |
| `area` | Optional[str] | no | max_length=100 |
| `clause_id` | Optional[uuid.UUID] | no |  |
| `due` | Optional[datetime.date] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PATCH /compliance/audits/{aid}/observations/{oid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid`, `oid` (numbers) |
| Used by the web app | `complianceApi.updateObservation` (compliance.ts) |

Request body: `ObservationPatch`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `response` | Optional[str] | no | max_length=4000 |
| `status` | Optional[Literal['open', 'mgmt_pending', 'under_review', 'resolved']] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/audits/{aid}/papers`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.addPaper` (compliance.ts) |

Request body: `PaperIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `title` | str | yes | min_length=3, max_length=255 |
| `description` | Optional[str] | no | max_length=4000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PATCH /compliance/audits/{aid}/papers/{pid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid`, `pid` (numbers) |
| Used by the web app | `complianceApi.updatePaper` (compliance.ts) |

Request body: `PaperPatch`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `status` | Optional[Literal['draft', 'in_review', 'approved']] | no |  |
| `document_id` | Optional[uuid.UUID] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/audits/{aid}/risks`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.addRisk` (compliance.ts) |

Request body: `RiskIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `area` | str | yes | min_length=2, max_length=100 |
| `likelihood` | int | yes | ge=1, le=5 |
| `impact` | int | yes | ge=1, le=5 |
| `comment` | Optional[str] | no | max_length=4000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/audits/{aid}/sign-off`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid` (numbers) |
| Used by the web app | `complianceApi.signOff` (compliance.ts) |

Request body: `SignIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `comments` | Optional[str] | no | max_length=1000 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PATCH /compliance/audits/{aid}/stages/{stage_id}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `aid`, `stage_id` (numbers) |
| Used by the web app | `complianceApi.setStage` (compliance.ts) |

Request body: `StageIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `status` | Literal['not_started', 'in_progress', 'completed', 'na'] | yes |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /compliance/clients/{client_id}/filings`

| | |
|---|---|
| Who may call | any signed-in user |
| Success code | 200 |
| Status | Live |
| Path values | `client_id` (numbers) |
| Used by the web app | `complianceApi.clientFilings` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/clients/1/filings` → **200**

Answer:
```json
{
  "gst": [
    {
      "id": "1",
      "client_id": "1",
      "client_name": "Lakshmi Traders",
      "gstin": "36AAAPL1234C1Z2",
      "return_type": "GSTR-3B",
      "financial_year": "2026-27",
      "period": "November 2026",
      "due_date": "2026-12-20",
      "filed_date": null,
      "filing_status": "draft",
      "amount": null,
      "acknowledgement_number": null,
      "preparation_mode": "online",
      "assigned_to": "Sana Khan",
      "status": "draft"
    }
  ],
  "tds": [
    {
      "id": "1",
      "client_id": "1",
      "client_name": "Lakshmi Traders",
      "legal_name": "Lakshmi Traders",
      "tan": "HYDL12345B",
      "return_type": "26Q",
      "quarter": "Q3 FY 2026-27",
      "quarter_code": "Q3",
      "financial_year": "2026-27",
      "raw_status": "draft",
      "filed_date": null,
      "ack_no": null,
      "assigned_to": "Ravi Kumar",
      "due_date": "2027-01-31",
      "deductees": 0,
      "total_tds": 0,
      "status": "draft"
    }
  ],
  "audits": [
    {
      "id": "1",
      "client_id": "1",
      "client_name": "Lakshmi Traders",
      "client": "Lakshmi Traders",
      "pan": "AAAPL1234C",
      "cin": null,
      "audit_code": "AUD-2627-001",
      "type": "statutory",
      "financial_year": "2026-27",
      "audit_period_from": "2026-04-01",
      "audit_period_to": "2027-03-31",
      "status": "planning",
      "risk_level": "medium",
      "due_date": null,
      "progress": 0.0,
      "materiality_overall": null,
      "materiality_performance": null,
      "materiality_trivial": null,
      "assigned_partner_id": "6",
      "assigned_manager_id": "7",
      "assigned_auditor_id": null,
      "partner": "Meera Rao",
      "manager": "Ravi Kumar",
      "auditor": null,
      "gstin": "36AAAPL1234C1Z2",
      "health_score": 100
    }
  ],
  "notices": []
}
```

### `GET /compliance/firm`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.firm` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/firm` → **200**

Answer:
```json
{
  "name": "Orchid & Co",
  "email": "office@orchid.test",
  "max_users": 25,
  "max_storage_gb": 50,
  "plan": "Professional",
  "renewal_date": "2027-04-01",
  "expiry_date": "2027-03-31",
  "max_pans": 50,
  "amount_paid": 49999.0,
  "billing_frequency": "annual",
  "plan_status": "active",
  "used_pans": 1,
  "active_users": 3,
  "used_storage_gb": 0.0
}
```

### `GET /compliance/firm/invoices`

| | |
|---|---|
| Who may call | roles: admin, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.invoices` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/firm/invoices` → **200**

Answer:
```json
[
  {
    "id": "1",
    "invoice_no": "INV-2026-0001",
    "amount": 49999.0,
    "status": "paid",
    "due_date": "2027-01-15",
    "paid_at": "2026-12-12T00:00:00+05:30"
  }
]
```

### `GET /compliance/gst-registrations`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.gstRegistrations` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/gst-registrations` → **200**

Answer:
```json
[
  {
    "id": "1",
    "client_id": "1",
    "gstin": "36AAAPL1234C1Z2",
    "status": "active"
  }
]
```

### `GET /compliance/gst-returns`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.gstReturns` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/gst-returns` → **200**

Answer:
```json
[
  {
    "id": "1",
    "client_id": "1",
    "client_name": "Lakshmi Traders",
    "gstin": "36AAAPL1234C1Z2",
    "return_type": "GSTR-3B",
    "financial_year": "2026-27",
    "period": "November 2026",
    "due_date": "2026-12-20",
    "filed_date": null,
    "filing_status": "draft",
    "amount": null,
    "acknowledgement_number": null,
    "preparation_mode": "online",
    "assigned_to": "Sana Khan",
    "status": "draft"
  }
]
```

### `POST /compliance/gst-returns`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | `complianceApi.createGstReturn` (compliance.ts) |

Request body: `ReturnIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `gst_registration_id` | UUID | yes |  |
| `return_type` | str | yes |  |
| `financial_year` | str | yes | pattern=^\d{4}-\d{2}$ |
| `period` | str | yes | min_length=4, max_length=50 |
| `mode` | Literal['nil', 'online', 'import'] | no | default 'online' |

Sample (real call as **admin**): `POST /api/v1/compliance/gst-returns` → **201**

Request:
```json
{
  "gst_registration_id": "1",
  "return_type": "GSTR-3B",
  "financial_year": "2026-27",
  "period": "November 2026"
}
```

Answer:
```json
{
  "id": "1",
  "client_id": "1",
  "client_name": "Lakshmi Traders",
  "gstin": "36AAAPL1234C1Z2",
  "return_type": "GSTR-3B",
  "financial_year": "2026-27",
  "period": "November 2026",
  "due_date": "2026-12-20",
  "filed_date": null,
  "filing_status": "draft",
  "amount": null,
  "acknowledgement_number": null,
  "preparation_mode": "online",
  "assigned_to": "Sana Khan",
  "status": "draft",
  "sheets": {
    "3_1": [
      {
        "id": "1",
        "values": [
          "(a) Outward taxable supplies",
          null,
          "... 4 more"
        ]
      },
      {
        "id": "2",
        "values": [
          "(b) Zero rated supplies",
          null,
          "... 4 more"
        ]
      },
      "... 3 more"
    ],
    "4": [
      {
        "id": "6",
        "values": [
          "(A)(1) Import of goods",
          null,
          "... 3 more"
        ]
      },
      {
        "id": "7",
        "values": [
          "(A)(2) Import of services",
          null,
          "... 3 more"
        ]
      },
      "... 3 more"
    ],
    "5": [
      {
        "id": "11",
        "values": [
          "Exempt, nil rated inward supplies",
          null,
          "... 1 more"
        ]
      },
      {
        "id": "12",
        "values": [
          "Non-GST inward supplies",
          null,
          "... 1 more"
        ]
      }
    ],
    "6_1": [
      {
        "id": "13",
        "values": [
          "Integrated tax",
          null,
          "... 3 more"
        ]
      },
      {
        "id": "14",
        "values": [
          "Central tax",
          null,
          "... 3 more"
        ]
      },
      "... 2 more"
    ]
  }
}
```

### `GET /compliance/gst-returns/{fid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `fid` (numbers) |
| Used by the web app | `complianceApi.gstReturn` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/gst-returns/1` → **200**

Answer:
```json
{
  "id": "1",
  "client_id": "1",
  "client_name": "Lakshmi Traders",
  "gstin": "36AAAPL1234C1Z2",
  "return_type": "GSTR-3B",
  "financial_year": "2026-27",
  "period": "November 2026",
  "due_date": "2026-12-20",
  "filed_date": null,
  "filing_status": "draft",
  "amount": null,
  "acknowledgement_number": null,
  "preparation_mode": "online",
  "assigned_to": "Sana Khan",
  "status": "draft",
  "sheets": {
    "3_1": [
      {
        "id": "1",
        "values": [
          "(a) Outward taxable supplies",
          null,
          "... 4 more"
        ]
      },
      {
        "id": "2",
        "values": [
          "(b) Zero rated supplies",
          null,
          "... 4 more"
        ]
      },
      "... 3 more"
    ],
    "4": [
      {
        "id": "6",
        "values": [
          "(A)(1) Import of goods",
          null,
          "... 3 more"
        ]
      },
      {
        "id": "7",
        "values": [
          "(A)(2) Import of services",
          null,
          "... 3 more"
        ]
      },
      "... 3 more"
    ],
    "5": [
      {
        "id": "11",
        "values": [
          "Exempt, nil rated inward supplies",
          null,
          "... 1 more"
        ]
      },
      {
        "id": "12",
        "values": [
          "Non-GST inward supplies",
          null,
          "... 1 more"
        ]
      }
    ],
    "6_1": [
      {
        "id": "13",
        "values": [
          "Integrated tax",
          null,
          "... 3 more"
        ]
      },
      {
        "id": "14",
        "values": [
          "Central tax",
          null,
          "... 3 more"
        ]
      },
      "... 2 more"
    ]
  }
}
```

### `PATCH /compliance/gst-returns/{fid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `fid` (numbers) |
| Used by the web app | `complianceApi.setGstStatus` (compliance.ts) |

Request body: `StatusIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `status` | Literal['draft', 'in_review', 'filed'] | yes |  |
| `acknowledgement_number` | Optional[str] | no | max_length=50 |
| `filed_date` | Optional[datetime.date] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/gst-returns/{fid}/rows/{key}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `fid`, `key` (numbers) |
| Used by the web app | no screen calls it |

Request body: `RowIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `values` | List[Optional[str]] | yes | max_length=12 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `PATCH /compliance/gst-returns/{fid}/rows/{key}/{row_id}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `fid`, `key`, `row_id` (numbers) |
| Used by the web app | no screen calls it |

Request body: `RowIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `values` | List[Optional[str]] | yes | max_length=12 |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `DELETE /compliance/gst-returns/{fid}/rows/{key}/{row_id}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `fid`, `key`, `row_id` (numbers) |
| Used by the web app | `complianceApi.deleteGstRow` (compliance.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /compliance/health`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.health` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/health` → **200**

Answer:
```json
{
  "client_scores": [
    {
      "client_id": "1",
      "client_name": "Lakshmi Traders",
      "score": 100
    }
  ]
}
```

### `GET /compliance/notices`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.notices` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/notices` → **200**

Answer:
```json
[]
```

### `GET /compliance/portal-logins`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.portalLogins` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/portal-logins` → **200**

Answer:
```json
[]
```

### `PATCH /compliance/reconciliation-items/{item_id}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `item_id` (numbers) |
| Used by the web app | `complianceApi.saveReconItem` (compliance.ts) |

Request body: `ItemIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `invoice_no` | Optional[str] | no | max_length=100 |
| `books_amount` | Optional[decimal.Decimal] | no |  |
| `portal_amount` | Optional[decimal.Decimal] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /compliance/reconciliations`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Query values | `module` (required) |
| Used by the web app | `complianceApi.gstRecon` (compliance.ts), `complianceApi.tdsRecon` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/reconciliations?module=gst` → **200**

Answer:
```json
[]
```

### `POST /compliance/reconciliations/{run_id}/auto-match`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `run_id` (numbers) |
| Used by the web app | `complianceApi.autoMatch` (compliance.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `GET /compliance/tans`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.tans` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/tans` → **200**

Answer:
```json
[
  {
    "client_id": "1",
    "tan": "HYDL12345B"
  }
]
```

### `GET /compliance/tds-returns`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Used by the web app | `complianceApi.tdsReturns` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/tds-returns` → **200**

Answer:
```json
[
  {
    "id": "1",
    "client_id": "1",
    "client_name": "Lakshmi Traders",
    "legal_name": "Lakshmi Traders",
    "tan": "HYDL12345B",
    "return_type": "26Q",
    "quarter": "Q3 FY 2026-27",
    "quarter_code": "Q3",
    "financial_year": "2026-27",
    "raw_status": "draft",
    "filed_date": null,
    "ack_no": null,
    "assigned_to": "Ravi Kumar",
    "due_date": "2027-01-31",
    "deductees": 0,
    "total_tds": 0,
    "status": "draft"
  }
]
```

### `POST /compliance/tds-returns`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 201 |
| Status | Live |
| Used by the web app | `complianceApi.createTdsReturn` (compliance.ts) |

Request body: `TdsIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `client_id` | UUID | yes |  |
| `return_type` | Literal['24Q', '26Q', '27Q', '27EQ'] | yes |  |
| `financial_year` | str | yes | pattern=^\d{4}-\d{2}$ |
| `quarter` | Literal['Q1', 'Q2', 'Q3', 'Q4'] | yes |  |

Sample (real call as **admin**): `POST /api/v1/compliance/tds-returns` → **201**

Request:
```json
{
  "client_id": "1",
  "return_type": "26Q",
  "financial_year": "2026-27",
  "quarter": "Q3"
}
```

Answer:
```json
{
  "id": "1",
  "client_id": "1",
  "client_name": "Lakshmi Traders",
  "legal_name": "Lakshmi Traders",
  "tan": "HYDL12345B",
  "return_type": "26Q",
  "quarter": "Q3 FY 2026-27",
  "quarter_code": "Q3",
  "financial_year": "2026-27",
  "raw_status": "draft",
  "filed_date": null,
  "ack_no": null,
  "assigned_to": "Ravi Kumar",
  "due_date": "2027-01-31",
  "deductees": 0,
  "total_tds": 0,
  "status": "draft",
  "deductor": {
    "name": "Lakshmi Traders",
    "category": "other",
    "pan": "AAAPL1234C",
    "address": ", , "
  },
  "challans": [],
  "deductee_rows": [],
  "sections": [],
  "total_amount": 0,
  "total_deposited": 0
}
```

### `GET /compliance/tds-returns/{rid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `rid` (numbers) |
| Used by the web app | `complianceApi.tdsReturn` (compliance.ts) |

Sample (real call as **admin**): `GET /api/v1/compliance/tds-returns/1` → **200**

Answer:
```json
{
  "id": "1",
  "client_id": "1",
  "client_name": "Lakshmi Traders",
  "legal_name": "Lakshmi Traders",
  "tan": "HYDL12345B",
  "return_type": "26Q",
  "quarter": "Q3 FY 2026-27",
  "quarter_code": "Q3",
  "financial_year": "2026-27",
  "raw_status": "draft",
  "filed_date": null,
  "ack_no": null,
  "assigned_to": "Ravi Kumar",
  "due_date": "2027-01-31",
  "deductees": 0,
  "total_tds": 0,
  "status": "draft",
  "deductor": {
    "name": "Lakshmi Traders",
    "category": "other",
    "pan": "AAAPL1234C",
    "address": ", , "
  },
  "challans": [],
  "deductee_rows": [],
  "sections": [],
  "total_amount": 0,
  "total_deposited": 0
}
```

### `PATCH /compliance/tds-returns/{rid}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `rid` (numbers) |
| Used by the web app | `complianceApi.setTdsStatus` (compliance.ts) |

Request body: `StatusIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `status` | Literal['draft', 'in_review', 'filed'] | yes |  |
| `acknowledgement_number` | Optional[str] | no | max_length=50 |
| `filed_date` | Optional[datetime.date] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/tds-returns/{rid}/challans`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `rid` (numbers) |
| Used by the web app | no screen calls it |

Request body: `ChallanIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `bsr_code` | str | yes | pattern=^[0-9]{7}$ |
| `challan_date` | date | yes |  |
| `challan_no` | str | yes | pattern=^[0-9]{1,5}$ |
| `minor_head` | Literal['200', '400'] | no | default '200' |
| `tds_amount` | Decimal | yes | gt=0 |
| `interest` | Decimal | no | ge=0; default Decimal('0') |
| `late_fee` | Decimal | no | ge=0; default Decimal('0') |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `POST /compliance/tds-returns/{rid}/deductees`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `rid` (numbers) |
| Used by the web app | no screen calls it |

Request body: `DeducteeIn`

| Field | Type | Required | Rules / default |
|---|---|---|---|
| `deductee_name` | str | yes | min_length=1, max_length=255 |
| `pan` | Optional[str] | no | pattern=^[A-Z]{5}[0-9]{4}[A-Z]$ |
| `section_code` | str | yes | min_length=1, max_length=10 |
| `amount_paid` | Decimal | yes | gt=0 |
| `tds_deducted` | Decimal | yes | ge=0 |
| `challan_id` | Optional[uuid.UUID] | no |  |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

### `DELETE /compliance/tds-returns/{rid}/{kind}/{line_id}`

| | |
|---|---|
| Who may call | roles: admin, article, super_admin |
| Success code | 200 |
| Status | Live |
| Path values | `rid`, `kind`, `line_id` (numbers) |
| Used by the web app | `complianceApi.deleteTdsLine` (compliance.ts) |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## 13. App health

### `GET /health`

| | |
|---|---|
| Who may call | public (no token) |
| Success code | 200 |
| Status | Live |
| Used by the web app | no screen calls it |

Sample: _not recorded in this run_ — use the fields above; the answer has the same shape as the matching GET of this section.

## Removed in this release

| Route | Why | Instead |
|---|---|---|
| `POST /platform/users/{user_id}/reset-password` (live today) | The owner typed another person's password | `POST /platform/users/{user_id}/password-link` |

## Check of this document

| Check | How | Result |
|---|---|---|
| Every route is listed | routes read from the application itself (`app.routes`) | 149 routes |
| Live or not | compared with the route list of the running live API | 135 live, 14 not live yet |
| Real samples | one recorded call per route on a throwaway database (owner → firm → Super Admin → people → client → daily work) | 78 of 149 routes; 0 errors |
| Secrets | tokens, one-time links, setup keys and recovery codes are masked | done |
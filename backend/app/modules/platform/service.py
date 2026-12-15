"""The platform owner ("Superior Admin"): adds firms with their first Super Admin, switches firms and people on or off,
resets passwords, keeps the billing and reads the logs of every firm. The owner belongs to the firm PLATFORM, which is
not a CA firm: it never appears in these lists and has no clients, years or files."""
from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException, status
from psycopg import errors as pgerr

from app.core import financial_years, links, mfa, subscriptions
from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.modules.platform.schemas import DETAIL_FIELDS

PLATFORM = "PLATFORM"
ROLE = "platform_owner"

_FIRM_SQL = """
SELECT t.tenant_id AS id, t.tenant_code AS code, t.company_name AS name, t.company_email AS email, t.company_mobile AS mobile,
       t.gstin, t.pan_number AS pan, t.subscription_plan AS plan, t.max_users, t.storage_limit_gb, t.is_active, t.created_at,
       t.status, t.public_id, t.display_name, t.firm_type, t.registration_no, t.icai_frn, t.tan, t.website, t.address_line1, t.address_line2, t.city, t.district, t.state, t.country, t.pin_code, t.timezone, t.fy_start_month, t.billing_contact_name, t.billing_email, t.billing_mobile, t.billing_address,
       (SELECT count(*) FROM billing_schema.pan_ledger l WHERE l.tenant_id = t.tenant_id AND l.status = 'active') AS pans_used,
       (SELECT s.max_organizations + s.extra_pan_capacity FROM billing_schema.subscriptions s WHERE s.tenant_id = t.tenant_id AND s.is_active AND NOT s.is_deleted) AS pan_capacity,
       (SELECT count(*) FROM core_schema.users u WHERE u.tenant_id = t.tenant_id AND NOT u.is_deleted) AS users,
       (SELECT count(*) FROM core_schema.users u WHERE u.tenant_id = t.tenant_id AND NOT u.is_deleted AND u.is_active) AS active_users,
       (SELECT count(*) FROM core_schema.organizations o WHERE o.tenant_id = t.tenant_id AND NOT o.is_deleted) AS clients,
       (SELECT count(*) FROM document_schema.documents d WHERE d.tenant_id = t.tenant_id AND NOT d.is_deleted) AS documents,
       (SELECT coalesce(sum(v.file_size_bytes), 0) FROM document_schema.document_versions v WHERE v.tenant_id = t.tenant_id) AS stored_bytes,
       (SELECT y.year_code FROM core_schema.financial_years y WHERE y.tenant_id = t.tenant_id AND y.is_current) AS current_year,
       (SELECT max(u.last_login_at) FROM core_schema.users u WHERE u.tenant_id = t.tenant_id) AS last_login,
       (SELECT s.subscription_status FROM billing_schema.subscriptions s WHERE s.tenant_id = t.tenant_id AND NOT coalesce(s.is_deleted, false)
         ORDER BY s.expiry_date DESC LIMIT 1) AS subscription_status,
       (SELECT s.expiry_date FROM billing_schema.subscriptions s WHERE s.tenant_id = t.tenant_id AND NOT coalesce(s.is_deleted, false)
         ORDER BY s.expiry_date DESC LIMIT 1) AS subscription_expiry
  FROM core_schema.tenants t
 WHERE t.tenant_code <> 'PLATFORM' AND NOT t.is_deleted
"""


def _firm(conn, firm_id: UUID) -> Dict[str, Any]:
    row = conn.execute(_FIRM_SQL + " AND t.tenant_id = %s", (firm_id,)).fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Firm not found")
    return row


def list_firms(conn) -> List[Dict[str, Any]]:
    return conn.execute(_FIRM_SQL + " ORDER BY t.company_name").fetchall()


def _plan(conn, code: str) -> Dict[str, Any]:
    """An active plan of the catalogue (billing_schema.subscription_plans); nothing about plans is fixed in the code."""
    plan = conn.execute("SELECT * FROM billing_schema.subscription_plans WHERE plan_code = %s AND is_active", (code,)).fetchone()
    if plan is None:
        codes = [r["plan_code"] for r in conn.execute("SELECT plan_code FROM billing_schema.subscription_plans WHERE is_active ORDER BY plan_code").fetchall()]
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, f"Choose one of: {', '.join(codes)}" if codes else "No plan exists yet. Add a plan first.")
    return plan


def create_firm(conn, actor: CurrentUser, d) -> Dict[str, Any]:
    """The firm, its current and previous financial year, its first Super Admin and a subscription to the end of the
    running financial year, in one transaction. Limits and amount not given are taken from the plan."""
    today = financial_years.today()
    start = today.year - (today.month < 4)  # the financial year that is running now
    plan = _plan(conn, d.plan)
    max_users = d.max_users or plan["max_users"]
    max_clients = plan["max_clients"] if d.max_clients is None else d.max_clients
    storage = d.storage_limit_gb or (plan["features"] or {}).get("storage_gb")
    amount = float(plan["price"]) if d.amount is None else d.amount
    if not storage or not max_users:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Enter the user and storage limits: the plan does not give them")
    details = {k: v for k, v in d.model_dump(include=set(DETAIL_FIELDS)).items() if v is not None}
    try:
        firm = conn.execute(
            f"""INSERT INTO core_schema.tenants (tenant_code, company_name, company_email, company_mobile, gstin, pan_number,
                                                 subscription_plan, max_users, storage_limit_gb, is_active, created_by{''.join(', ' + k for k in details)})
                VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,true,%s{', %s' * len(details)}) RETURNING tenant_id""",
            (d.code, d.name.strip(), d.email.strip().lower(), d.mobile.strip(), d.gstin, d.pan, plan["plan_code"], max_users, storage, actor.id,
             *details.values())).fetchone()
    except pgerr.UniqueViolation as e:
        what = {"uq_tenants_tenant_code": "firm code", "uq_tenants_company_email": "firm e-mail", "uq_tenants_gstin": "GSTIN",
                "uq_tenants_pan_number": "PAN", "uq_tenants_tan": "TAN"}.get(e.diag.constraint_name or "", "detail")
        raise HTTPException(status.HTTP_409_CONFLICT, f"Another firm already uses this {what}")
    fid = firm["tenant_id"]
    conn.execute("""INSERT INTO core_schema.financial_years (tenant_id, year_code, starts_on, ends_on, is_current)
                    SELECT %s, n || '-' || lpad(((n + 1) %% 100)::text, 2, '0'), make_date(n, 4, 1), make_date(n + 1, 3, 31), n = %s
                      FROM generate_series(%s::int, %s::int) n""", (fid, start, start - 1, start))
    first, _, last = d.admin_name.strip().partition(" ")
    try:
        admin = conn.execute(
            """INSERT INTO core_schema.users (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
                                              failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, created_by)
               VALUES (%s, (SELECT role_id FROM core_schema.roles WHERE role_code = 'super_admin'), %s,%s,%s,%s,%s,%s, now(), 0, false, false, false, true, %s)
               RETURNING user_id""",
            (fid, first, last or None, d.admin_name.strip(), d.admin_email.strip().lower(), d.admin_mobile,
             links.unusable_password(), actor.id)).fetchone()
    except pgerr.UniqueViolation:
        raise HTTPException(status.HTTP_409_CONFLICT, "A user with this e-mail or mobile already exists")
    subscriptions.start(conn, fid, f"SUB-{d.code}-{start}", plan["plan_code"], max_clients, max_users, storage, amount, actor.id, plan["plan_id"], plan["name"],
                        plan["billing_cycle"])
    log_activity(conn, actor.tenant_id, actor.id, "tenant", fid, "create", None, {"code": d.code, "name": d.name, "plan": plan["plan_code"], "super_admin": d.admin_email})
    out = _firm(conn, fid)
    out["super_admin_id"] = admin["user_id"]
    # the Super Admin sets their own password with this link (shown once to the owner)
    out["activation_link"] = links.make(conn, fid, admin["user_id"], "activation", actor.tenant_id, actor.id)
    return out


def update_firm(conn, actor: CurrentUser, firm_id: UUID, d) -> Dict[str, Any]:
    before = _firm(conn, firm_id)
    # a detail sent empty is cleared; the firm's name, e-mail, mobile, limits and state can never be emptied
    ch = {k: v for k, v in d.model_dump(exclude_unset=True).items() if v is not None or k in DETAIL_FIELDS}
    ch = {k: v for k, v in ch.items() if v != before.get(k)}  # only real changes are saved and logged
    cols = {"name": "company_name", "email": "company_email", "mobile": "company_mobile", "is_active": "is_active", "max_users": "max_users",
            "storage_limit_gb": "storage_limit_gb", "status": "status", **{k: k for k in DETAIL_FIELDS}}
    if "status" in ch:
        ch.pop("is_active", None)  # the status decides; the on/off switch follows it in the database
    if ch:
        try:
            conn.execute(f"UPDATE core_schema.tenants SET {', '.join(f'{cols[k]} = %s' for k in ch)}, updated_by = %s, updated_at = now(), row_version = row_version + 1 "
                         "WHERE tenant_id = %s", [*ch.values(), actor.id, firm_id])
        except pgerr.UniqueViolation as e:
            raise HTTPException(status.HTTP_409_CONFLICT, "Another firm already uses this " + ("TAN" if e.diag.constraint_name == "uq_tenants_tan" else "e-mail"))
        if ch.get("is_active") is False or ch.get("status") in ("suspended", "archived"):  # everybody of a switched-off firm is signed out at once
            conn.execute("""UPDATE core_schema.user_sessions SET is_active = false, revoked_at = now()
                             WHERE tenant_id = %s AND revoked_at IS NULL""", (firm_id,))
        log_activity(conn, actor.tenant_id, actor.id, "tenant", firm_id, "status_change" if set(ch) <= {"is_active", "status"} else "update", {k: before.get(k) for k in ch}, ch)
    return _firm(conn, firm_id)


def firm_users(conn, firm_id: UUID) -> List[Dict[str, Any]]:
    _firm(conn, firm_id)
    return conn.execute(
        """SELECT u.user_id AS id, u.employee_code AS code, u.full_name, u.email, u.mobile AS phone, r.role_code AS role, u.is_active,
                  u.last_login_at AS last_login, u.failed_login_attempts AS failed_logins,
                  (u.account_locked_until IS NOT NULL AND u.account_locked_until > now()) AS locked
             FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
            WHERE u.tenant_id = %s AND NOT u.is_deleted ORDER BY r.role_code, u.full_name""", (firm_id,)).fetchall()


def _firm_user(conn, user_id: UUID) -> Dict[str, Any]:
    u = conn.execute("""SELECT u.user_id, u.tenant_id, u.full_name, u.is_active, t.tenant_code FROM core_schema.users u
                          JOIN core_schema.tenants t USING (tenant_id) WHERE u.user_id = %s AND NOT u.is_deleted FOR UPDATE OF u""", (user_id,)).fetchone()
    if u is None or u["tenant_code"] == PLATFORM:  # the owner's own login is changed with "Change password"
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    return u


def password_link(conn, actor: CurrentUser, user_id: UUID) -> Dict[str, Any]:
    u = _firm_user(conn, user_id)
    last = conn.execute("SELECT last_login_at FROM core_schema.users WHERE user_id = %s", (user_id,)).fetchone()["last_login_at"]
    return links.make(conn, u["tenant_id"], user_id, "activation" if last is None else "password_reset", actor.tenant_id, actor.id)


def reset_mfa(conn, actor: CurrentUser, user_id: UUID) -> None:
    u = _firm_user(conn, user_id)
    mfa.remove(conn, user_id)
    log_activity(conn, actor.tenant_id, actor.id, "user", user_id, "update", None, {"two_step_login": "reset by the platform owner", "firm": u["tenant_code"], "user": u["full_name"]})


def switch_user(conn, actor: CurrentUser, user_id: UUID, active: bool) -> None:
    u = _firm_user(conn, user_id)
    conn.execute("UPDATE core_schema.users SET is_active = %s, updated_by = %s, updated_at = now(), row_version = row_version + 1 WHERE user_id = %s",
                 (active, actor.id, user_id))
    if not active:
        conn.execute("UPDATE core_schema.user_sessions SET is_active = false, revoked_at = now() WHERE user_id = %s AND revoked_at IS NULL", (user_id,))
    log_activity(conn, actor.tenant_id, actor.id, "user", user_id, "update", {"is_active": u["is_active"]}, {"is_active": active, "firm": u["tenant_code"]})


_SUB_SQL = """SELECT s.subscription_id AS id, s.tenant_id AS firm_id, t.company_name AS firm, s.subscription_code AS code, s.plan_name AS plan, s.plan_type,
                    s.max_users, s.max_organizations AS max_clients, s.extra_pan_capacity, s.max_organizations + s.extra_pan_capacity AS pan_capacity,
                    (SELECT count(*) FROM billing_schema.pan_ledger l WHERE l.tenant_id = s.tenant_id AND l.status = 'active') AS pans_used,
                    s.storage_limit_gb, s.billing_frequency, s.start_date, s.expiry_date, s.trial_ends_on, s.grace_ends_on, s.is_active AS is_current,
                    s.subscription_status AS status, s.amount_paid, s.currency_code AS currency
               FROM billing_schema.subscriptions s JOIN core_schema.tenants t USING (tenant_id)
              WHERE NOT coalesce(s.is_deleted, false) AND t.tenant_code <> 'PLATFORM'"""

_INVOICE_SQL = """SELECT i.invoice_id AS id, i.tenant_id AS firm_id, t.company_name AS firm, i.subscription_id, i.invoice_no, i.amount, i.status, i.due_date, i.paid_at,
                        (SELECT coalesce(sum(p.amount), 0) FROM billing_schema.payments p WHERE p.invoice_id = i.invoice_id AND p.status = 'received') AS received
                   FROM billing_schema.subscription_invoices i JOIN core_schema.tenants t USING (tenant_id)"""


def billing(conn) -> Dict[str, List[Dict[str, Any]]]:
    subs = conn.execute(_SUB_SQL + " ORDER BY t.company_name, s.expiry_date DESC").fetchall()
    invoices = conn.execute(_INVOICE_SQL + " ORDER BY i.due_date DESC").fetchall()
    payments = conn.execute(
        """SELECT p.payment_id AS id, p.tenant_id AS firm_id, t.company_name AS firm, p.invoice_id, i.invoice_no, p.amount, p.currency_code AS currency,
                  p.paid_on, p.mode, p.reference, p.status, p.note, p.created_at
             FROM billing_schema.payments p JOIN billing_schema.subscription_invoices i USING (invoice_id) JOIN core_schema.tenants t ON t.tenant_id = p.tenant_id
            ORDER BY p.paid_on DESC, p.payment_id DESC""").fetchall()
    return {"subscriptions": subs, "invoices": invoices, "payments": payments}


def _json(v):
    return v if v is None or isinstance(v, (bool, int, str)) else float(v) if hasattr(v, "as_tuple") else str(v)


def update_subscription(conn, actor: CurrentUser, sub_id: UUID, d) -> Dict[str, Any]:
    before = conn.execute("SELECT * FROM billing_schema.subscriptions WHERE subscription_id = %s AND NOT coalesce(is_deleted, false) FOR UPDATE", (sub_id,)).fetchone()
    if before is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Subscription not found")
    ch = {k: v for k, v in d.model_dump(exclude_unset=True).items() if v is not None and k != "note"}
    if ch.get("plan") == before["plan_type"]:
        ch.pop("plan")  # unchanged (an old plan such as "demo" may no longer be in the catalogue)
    cols = {"plan": "plan_type", "status": "subscription_status", "start_date": "start_date", "expiry_date": "expiry_date", "trial_ends_on": "trial_ends_on",
            "grace_ends_on": "grace_ends_on", "max_users": "max_users", "max_clients": "max_organizations", "extra_pan_capacity": "extra_pan_capacity",
            "amount_paid": "amount_paid"}
    start_on, end_on = ch.get("start_date", before["start_date"]), ch.get("expiry_date", before["expiry_date"])
    if end_on < start_on:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "The expiry date cannot be before the start date")
    grace = ch.get("grace_ends_on", before["grace_ends_on"])
    if grace and grace < end_on:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "The grace period must end on or after the expiry date")
    sets, vals = [f"{cols[k]} = %s" for k in ch], list(ch.values())
    if "plan" in ch:
        plan = _plan(conn, ch["plan"])
        sets += ["plan_name = %s", "plan_id = %s"]; vals += [plan["name"], plan["plan_id"]]
    out = {}
    if sets:
        conn.execute(f"UPDATE billing_schema.subscriptions SET {', '.join(sets)}, updated_by = %s, updated_at = now(), row_version = row_version + 1 WHERE subscription_id = %s",
                     [*vals, actor.id, sub_id])
        firm_sets = {k: v for k, v in (("subscription_plan", ch.get("plan")), ("max_users", ch.get("max_users"))) if v is not None}
        if firm_sets:  # the firm keeps the same plan and user limit as its subscription
            conn.execute(f"UPDATE core_schema.tenants SET {', '.join(f'{k} = %s' for k in firm_sets)}, updated_at = now() WHERE tenant_id = %s",
                         [*firm_sets.values(), before["tenant_id"]])
        kind = ("plan_changed" if "plan" in ch else "capacity_changed" if {"max_clients", "extra_pan_capacity", "max_users"} & set(ch)
                else "renewed" if ch.get("expiry_date", end_on) > before["expiry_date"] else "dates_changed" if {"start_date", "expiry_date", "trial_ends_on", "grace_ends_on"} & set(ch)
                else "status_changed" if "status" in ch else None)
        old = {cols[k]: _json(before[cols[k]]) for k in ch}
        new = {cols[k]: _json(v) for k, v in ch.items()}
        if kind:  # an amount alone is kept in the activity log only
            subscriptions.history(conn, before["tenant_id"], sub_id, kind, old, new, d.note, actor.id)
        log_activity(conn, actor.tenant_id, actor.id, "subscription", sub_id, "update", old, new)
        if before["is_active"] and {"max_clients", "extra_pan_capacity"} & set(ch):
            use = subscriptions.usage(conn, before["tenant_id"])
            if use["used"] > use["capacity"]:  # allowed, as decided: existing clients keep working, new ones wait
                out["warning"] = (f"This firm already uses {use['used']} PAN places; the new limit is {use['capacity']}. "
                                  "Existing clients keep working. New clients cannot be added until fewer places are in use.")
    return {**conn.execute(_SUB_SQL + " AND s.subscription_id = %s", (sub_id,)).fetchone(), **out}


# ---- plan catalogue ------------------------------------------------------------------------------------------------
_PLAN_SQL = """SELECT p.plan_id AS id, p.plan_code AS code, p.name, p.billing_cycle, p.max_clients, p.max_users, (p.features->>'storage_gb')::int AS storage_gb,
                      p.price, p.currency_code AS currency, p.tax_percent, p.trial_days, p.grace_days, p.description, p.is_active,
                      (SELECT count(*) FROM billing_schema.subscriptions s WHERE s.plan_id = p.plan_id AND s.is_active AND NOT s.is_deleted) AS firms
                 FROM billing_schema.subscription_plans p"""


def list_plans(conn) -> List[Dict[str, Any]]:
    return conn.execute(_PLAN_SQL + " ORDER BY p.is_active DESC, p.price, p.plan_code").fetchall()


def create_plan(conn, actor: CurrentUser, d) -> Dict[str, Any]:
    try:
        pid = conn.execute(
            """INSERT INTO billing_schema.subscription_plans (plan_code, name, billing_cycle, max_clients, max_users, features, price, currency_code,
                                                              tax_percent, trial_days, grace_days, description, is_active)
               VALUES (%s,%s,%s,%s,%s,jsonb_build_object('storage_gb', %s::int),%s,%s,%s,%s,%s,%s,%s) RETURNING plan_id""",
            (d.code, d.name.strip(), d.billing_cycle, d.max_clients, d.max_users, d.storage_gb, d.price, d.currency, d.tax_percent, d.trial_days,
             d.grace_days, d.description, d.is_active)).fetchone()["plan_id"]
    except pgerr.UniqueViolation:
        raise HTTPException(status.HTTP_409_CONFLICT, "A plan with this code already exists")
    log_activity(conn, actor.tenant_id, actor.id, "plan", pid, "create", None, {k: _json(v) for k, v in d.model_dump().items()})
    return conn.execute(_PLAN_SQL + " WHERE p.plan_id = %s", (pid,)).fetchone()


def update_plan(conn, actor: CurrentUser, plan_id: UUID, d) -> Dict[str, Any]:
    """Changes the catalogue only: firms keep the terms of the subscription they already have."""
    before = conn.execute(_PLAN_SQL + " WHERE p.plan_id = %s", (plan_id,)).fetchone()
    if before is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Plan not found")
    ch = {k: v for k, v in d.model_dump(exclude_unset=True).items() if v is not None or k in ("tax_percent", "trial_days", "grace_days", "description")}
    cols = {"name": "name", "billing_cycle": "billing_cycle", "max_clients": "max_clients", "max_users": "max_users", "price": "price",
            "tax_percent": "tax_percent", "trial_days": "trial_days", "grace_days": "grace_days", "description": "description", "is_active": "is_active"}
    sets, vals = [f"{cols[k]} = %s" for k in ch if k in cols], [v for k, v in ch.items() if k in cols]
    if "storage_gb" in ch:
        sets.append("features = features || jsonb_build_object('storage_gb', %s::int)"); vals.append(ch["storage_gb"])
    if sets:
        conn.execute(f"UPDATE billing_schema.subscription_plans SET {', '.join(sets)} WHERE plan_id = %s", [*vals, plan_id])
        log_activity(conn, actor.tenant_id, actor.id, "plan", plan_id, "update", {k: _json(before.get(k)) for k in ch}, {k: _json(v) for k, v in ch.items()})
    return conn.execute(_PLAN_SQL + " WHERE p.plan_id = %s", (plan_id,)).fetchone()


# ---- invoices and payments (recorded by hand; no payment gateway) ----------------------------------------------------
def create_invoice(conn, actor: CurrentUser, d) -> Dict[str, Any]:
    sub = conn.execute(_SUB_SQL + " AND s.subscription_id = %s", (d.subscription_id,)).fetchone()
    if sub is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Subscription not found")
    try:
        iid = conn.execute("""INSERT INTO billing_schema.subscription_invoices (tenant_id, subscription_id, invoice_no, amount, status, due_date)
                              VALUES (%s,%s,%s,%s,'unpaid',%s) RETURNING invoice_id""",
                           (sub["firm_id"], sub["id"], d.invoice_no.strip(), d.amount, d.due_date)).fetchone()["invoice_id"]
    except pgerr.UniqueViolation:
        raise HTTPException(status.HTTP_409_CONFLICT, "An invoice with this number already exists")
    log_activity(conn, actor.tenant_id, actor.id, "invoice", iid, "create", None, {"invoice_no": d.invoice_no, "amount": d.amount, "firm": sub["firm"]})
    return conn.execute(_INVOICE_SQL + " WHERE i.invoice_id = %s", (iid,)).fetchone()


def record_payment(conn, actor: CurrentUser, invoice_id: UUID, d) -> Dict[str, Any]:
    """A payment received against an invoice. The invoice is marked paid when the payments reach its amount; more than that is refused."""
    inv = conn.execute("SELECT * FROM billing_schema.subscription_invoices WHERE invoice_id = %s FOR UPDATE", (invoice_id,)).fetchone()
    if inv is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Invoice not found")
    received = conn.execute("SELECT coalesce(sum(amount), 0) AS n FROM billing_schema.payments WHERE invoice_id = %s AND status = 'received'", (invoice_id,)).fetchone()["n"]
    if float(received) + d.amount > float(inv["amount"]) + 0.004:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, f"Only {float(inv['amount']) - float(received):.2f} is still due on this invoice")
    try:
        pid = conn.execute("""INSERT INTO billing_schema.payments (tenant_id, invoice_id, amount, paid_on, mode, reference, note, recorded_by)
                              VALUES (%s,%s,%s,%s,%s,%s,%s,%s) RETURNING payment_id""",
                           (inv["tenant_id"], invoice_id, d.amount, d.paid_on, d.mode, (d.reference or "").strip() or None, d.note, actor.id)).fetchone()["payment_id"]
    except pgerr.UniqueViolation:
        raise HTTPException(status.HTTP_409_CONFLICT, "A payment with this reference is already recorded")
    if float(received) + d.amount >= float(inv["amount"]) - 0.004:
        conn.execute("UPDATE billing_schema.subscription_invoices SET status = 'paid', paid_at = %s WHERE invoice_id = %s", (d.paid_on, invoice_id))
    log_activity(conn, actor.tenant_id, actor.id, "payment", pid, "create", None, {"invoice_no": inv["invoice_no"], "amount": d.amount, "mode": d.mode})
    return conn.execute(_INVOICE_SQL + " WHERE i.invoice_id = %s", (invoice_id,)).fetchone()


def logs(conn, firm_id: Optional[UUID], limit: int) -> Dict[str, List[Dict[str, Any]]]:
    """What people did (activity log) and when they signed in, newest first, for one firm or for all."""
    p = {"firm": firm_id, "limit": limit}
    activity = conn.execute(
        """SELECT a.activity_id AS id, a.created_at, t.company_name AS firm, u.full_name AS who, a.entity_type, a.entity_id, a.action, a.new_values AS details
             FROM security_schema.activity_logs a JOIN core_schema.tenants t ON t.tenant_id = a.tenant_id
             LEFT JOIN core_schema.users u ON u.user_id = a.user_id
            WHERE %(firm)s::uuid IS NULL OR a.tenant_id = %(firm)s ORDER BY a.created_at DESC LIMIT %(limit)s""", p).fetchall()
    logins = conn.execute(
        """SELECT s.session_id AS id, s.login_at, t.company_name AS firm, u.full_name AS who, s.ip_address::text AS ip, left(s.device_info, 120) AS device,
                  s.revoked_at, s.expires_at
             FROM core_schema.user_sessions s JOIN core_schema.tenants t ON t.tenant_id = s.tenant_id JOIN core_schema.users u ON u.user_id = s.user_id
            WHERE %(firm)s::uuid IS NULL OR s.tenant_id = %(firm)s ORDER BY s.login_at DESC LIMIT %(limit)s""", p).fetchall()
    return {"activity": activity, "logins": logins}

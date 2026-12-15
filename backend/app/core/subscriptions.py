"""A firm's subscription and its PAN limit (approval A2, 12 Dec 2026).

The limit counts unique client PANs per firm in billing_schema.pan_ledger: one open row ("active") per PAN while the
client is switched on. The rules, as decided by the platform owner:
  * a new client needs a PAN;
  * a switched-off client frees its place; switching it on again needs a free place;
  * with an expired, suspended or cancelled subscription no client can be added or switched on (nothing else changes,
    no data is touched);
  * the limit may be lowered below what is in use: existing clients keep working, new ones wait until there is room.
Capacity = the current subscription's max_organizations + extra_pan_capacity. Nothing here is a price or a fixed limit.

Every check takes a lock on the firm's current subscription row first, so two saves at the same moment cannot both take
the last place.
"""
from datetime import date, timedelta
from typing import Any, Dict, Optional, Tuple
from uuid import UUID

from fastapi import HTTPException, status

from app.core import financial_years

WORKING = ("trial", "active", "grace")

_CURRENT = """SELECT subscription_id, subscription_status, start_date, expiry_date, trial_ends_on, grace_ends_on,
                     max_organizations, extra_pan_capacity, plan_type
                FROM billing_schema.subscriptions WHERE tenant_id = %s AND is_active AND NOT is_deleted"""


def current(conn, tenant_id: UUID, lock: bool = False) -> Optional[Dict[str, Any]]:
    return conn.execute(_CURRENT + (" FOR UPDATE" if lock else ""), (tenant_id,)).fetchone()


def last_day(sub: Dict[str, Any]) -> date:
    """The last day on which clients can be added: the grace end if one is set, else the trial end for a trial, else the expiry date."""
    if sub["grace_ends_on"]:
        return max(sub["grace_ends_on"], sub["expiry_date"])
    if sub["subscription_status"] == "trial" and sub["trial_ends_on"]:
        return sub["trial_ends_on"]
    return sub["expiry_date"]


def in_use(conn, tenant_id: UUID) -> int:
    return conn.execute("""SELECT count(*) AS n FROM billing_schema.pan_ledger WHERE tenant_id = %s
                             AND (status = 'active' OR (status = 'reserved' AND expires_at > now()))""", (tenant_id,)).fetchone()["n"]


def usage(conn, tenant_id: UUID) -> Dict[str, Any]:
    """What a firm's screens show: places used and available, and whether a client can be added today."""
    sub, used = current(conn, tenant_id), in_use(conn, tenant_id)
    if sub is None:
        return {"used": used, "capacity": 0, "free": 0, "status": None, "last_day": None, "can_add": False, "reason": "The firm has no subscription."}
    capacity = sub["max_organizations"] + sub["extra_pan_capacity"]
    refused = _refusal(sub, used, financial_years.today())
    return {"used": used, "capacity": capacity, "free": max(capacity - used, 0), "status": sub["subscription_status"],
            "last_day": last_day(sub), "can_add": refused is None, "reason": refused and refused[1]}


def _refusal(sub: Dict[str, Any], used: int, today: date) -> Optional[Tuple[int, str]]:
    """None when a client can be added, else (HTTP status, message): 403 for the subscription's state, 409 for a full limit."""
    if sub["subscription_status"] not in WORKING:
        return 403, f"The firm's subscription is {sub['subscription_status']}. New clients cannot be added; existing clients keep working."
    if today < sub["start_date"]:
        return 403, f"The firm's subscription starts on {sub['start_date']:%d %b %Y}."
    if today > last_day(sub):
        return 403, f"The firm's subscription ended on {last_day(sub):%d %b %Y}. New clients cannot be added; existing clients keep working."
    if used >= sub["max_organizations"] + sub["extra_pan_capacity"]:
        return 409, (f"The PAN limit of the subscription is reached ({used} of {sub['max_organizations'] + sub['extra_pan_capacity']}). "
                "Switch off a client or ask the platform owner for more places.")
    return None


def take_place(conn, tenant_id: UUID, pan: str, organization_id: UUID, actor_id: Optional[UUID]) -> None:
    """Counts a switched-on client's PAN, or refuses with a clear message. Call inside the transaction that saves the client."""
    sub = current(conn, tenant_id, lock=True)  # the lock: one save at a time per firm
    if sub is None:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "The firm has no subscription. Ask the platform owner to add one.")
    pan = pan.strip().upper()
    mine = conn.execute("""SELECT ledger_id, organization_id FROM billing_schema.pan_ledger
                            WHERE tenant_id = %s AND pan = %s AND status <> 'released' FOR UPDATE""", (tenant_id, pan)).fetchone()
    if mine and mine["organization_id"] == organization_id:
        return  # already counted for this client
    if mine:
        raise HTTPException(status.HTTP_409_CONFLICT, "A client with this PAN already exists")
    refused = _refusal(sub, in_use(conn, tenant_id), financial_years.today())
    if refused:
        raise HTTPException(*refused)
    conn.execute("""INSERT INTO billing_schema.pan_ledger (tenant_id, pan, status, organization_id, confirmed_at, reserved_by)
                    VALUES (%s, %s, 'active', %s, now(), %s)""", (tenant_id, pan, organization_id, actor_id))


def free_place(conn, tenant_id: UUID, organization_id: UUID, reason: str) -> None:
    conn.execute("""UPDATE billing_schema.pan_ledger SET status = 'released', released_at = now(), release_reason = %s
                     WHERE tenant_id = %s AND organization_id = %s AND status <> 'released'""", (reason, tenant_id, organization_id))


def start(conn, tenant_id: UUID, code: str, plan_code: str, pan_capacity: int, max_users: int, storage_gb: int, amount: float,
          actor_id: Optional[UUID], plan_id: Optional[UUID] = None, plan_name: Optional[str] = None, billing_cycle: str = "annual") -> UUID:
    """A firm's first subscription, with its history row. It follows the plan's billing cycle:
    annual = from today to the end of the running financial year (the rule used so far); monthly = one month from today."""
    today = financial_years.today()
    if billing_cycle == "monthly":
        month_on = date(today.year + today.month // 12, today.month % 12 + 1, 1)                # the 1st of next month
        last_of_next = date(month_on.year + month_on.month // 12, month_on.month % 12 + 1, 1) - timedelta(days=1)
        expiry = date(month_on.year, month_on.month, min(today.day, last_of_next.day)) - timedelta(days=1)  # 12 Dec -> 11 Jan; 31 Jan -> 27 Feb (28 Feb renews)
    else:
        expiry = date(today.year - (today.month < 4) + 1, 3, 31)
    sub = conn.execute(
        """INSERT INTO billing_schema.subscriptions (tenant_id, subscription_code, plan_id, plan_name, plan_type, purchased_units, used_units, max_organizations,
                  max_users, storage_limit_gb, billing_frequency, start_date, expiry_date, renewal_date, subscription_status, amount_paid, currency_code, auto_renewal, created_by)
           VALUES (%s,%s,%s,%s,%s,%s,0,%s,%s,%s,%s,%s,%s,%s,'active',%s,'INR',false,%s) RETURNING subscription_id""",
        (tenant_id, code, plan_id, plan_name or plan_code.capitalize(), plan_code, pan_capacity, pan_capacity, max_users, storage_gb, billing_cycle,
         today, expiry, expiry + timedelta(days=1), amount, actor_id)).fetchone()["subscription_id"]
    history(conn, tenant_id, sub, "created", None, {"plan": plan_code, "billing_cycle": billing_cycle, "pan_capacity": pan_capacity, "max_users": max_users,
                                                    "expiry_date": str(expiry), "amount_paid": amount}, None, actor_id)
    return sub


def history(conn, tenant_id: UUID, sub_id: UUID, change: str, before, after, note: Optional[str], actor_id: Optional[UUID]) -> None:
    from psycopg.types.json import Jsonb
    conn.execute("""INSERT INTO billing_schema.subscription_history (tenant_id, subscription_id, change_type, before_value, after_value, note, changed_by)
                    VALUES (%s,%s,%s,%s,%s,%s,%s)""",
                 (tenant_id, sub_id, change, Jsonb(before) if before is not None else None, Jsonb(after) if after is not None else None, note, actor_id))

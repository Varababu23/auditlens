from datetime import date, datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Tuple

import jwt
import psycopg
from fastapi import HTTPException, status

from app.core import mfa, subscriptions
from app.core.audit import log_activity
from app.core.config import get_settings
from app.core.security import (create_access_token, create_mfa_token, decode_mfa_token, hash_password, hash_token, new_refresh_token,
                               verify_password)

MAX_FAILED = 5
LOCK_MINUTES = 15
_BAD = HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid email or password")


_USER = """SELECT u.user_id, u.tenant_id, u.email, u.password_hash, u.is_active, u.failed_login_attempts, u.account_locked_until, r.role_code,
                 t.is_active AND NOT t.is_deleted AS firm_active
            FROM core_schema.users u JOIN core_schema.roles r ON r.role_id = u.role_id JOIN core_schema.tenants t ON t.tenant_id = u.tenant_id
           WHERE NOT u.is_deleted AND """


def _may_enter(row) -> None:
    now = datetime.now(timezone.utc)
    if row["account_locked_until"] and row["account_locked_until"] > now:
        raise HTTPException(status.HTTP_423_LOCKED, "Account temporarily locked. Try again later.")
    if not row["is_active"]:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Account is inactive")
    if not row["firm_active"]:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This firm's AuditLens account is switched off. Please contact AuditLens.")


def _failed(conn, row, error: HTTPException) -> None:
    """A wrong password or a wrong code: five in a row lock the account for 15 minutes."""
    attempts = row["failed_login_attempts"] + 1
    lock = datetime.now(timezone.utc) + timedelta(minutes=LOCK_MINUTES) if attempts >= MAX_FAILED else None
    conn.execute("UPDATE core_schema.users SET failed_login_attempts=%s, account_locked_until=%s WHERE user_id=%s",
                 (0 if lock else attempts, lock, row["user_id"]))
    conn.commit()  # persist the failure counter even though we raise
    raise error


def _enter(conn, row, ip, ua, with_mfa: bool) -> Dict[str, str]:
    conn.execute("UPDATE core_schema.users SET failed_login_attempts=0, account_locked_until=NULL, last_login_at=now() WHERE user_id=%s", (row["user_id"],))
    refresh = _create_session(conn, row["tenant_id"], row["user_id"], ip, ua)
    return {"access_token": create_access_token(row["user_id"], row["tenant_id"], row["role_code"], with_mfa), "refresh": refresh}


def login(conn: psycopg.Connection, email: str, password: str, ip: Optional[str], ua: Optional[str]) -> Dict[str, Any]:
    """Password first. Someone with two-step login on gets a short "mfa_token" for the code step instead of a session;
    someone who must use it and has not set it up yet gets one for the set-up. The failure counter is cleared only when
    the whole login succeeds, so the code step cannot be guessed endlessly."""
    row = conn.execute(_USER + "lower(u.email) = lower(%s)", (email.strip(),)).fetchone()
    if row is None:
        verify_password(password, "$2b$12$invalidinvalidinvalidinvalidinvalidinvalidinvalidinvali")  # timing equalisation
        raise _BAD
    _may_enter(row)
    if not verify_password(password, row["password_hash"]):
        _failed(conn, row, _BAD)
    state = mfa.status_of(conn, row["user_id"], row["role_code"])
    if state["switched_on"] and state["enabled"]:
        return {"mfa": "verify", "mfa_token": create_mfa_token(row["user_id"], row["tenant_id"], "verify")}
    if state["required"]:
        return {"mfa": "setup", "mfa_token": create_mfa_token(row["user_id"], row["tenant_id"], "setup")}
    return _enter(conn, row, ip, ua, False)


def _pending(conn, token: str, step: str):
    try:
        p = decode_mfa_token(token or "", step)
    except jwt.PyJWTError:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "The sign-in took too long. Please enter your password again.")
    row = conn.execute(_USER + "u.user_id = %s AND u.tenant_id = %s FOR UPDATE OF u", (p["sub"], p["tid"])).fetchone()
    if row is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Please enter your password again.")
    _may_enter(row)
    return row


def login_code(conn: psycopg.Connection, token: str, code: str, ip: Optional[str], ua: Optional[str]) -> Dict[str, Any]:
    row = _pending(conn, token, "verify")
    used = mfa.verify(conn, row["user_id"], code)
    if not used:
        _failed(conn, row, HTTPException(status.HTTP_401_UNAUTHORIZED, "The code is not correct. Use the newest code from your app, or a recovery code."))
    out = _enter(conn, row, ip, ua, True)
    if used == "recovery":  # every sign-in is in user_sessions; a used recovery code is also noted in the activity log
        left = mfa.status_of(conn, row["user_id"], row["role_code"])["recovery_codes_left"]
        out["notice"] = f"You signed in with a recovery code. {left} recovery code(s) left."
        log_activity(conn, row["tenant_id"], row["user_id"], "user", row["user_id"], "update", None, {"two_step_login": "recovery code used", "left": left})
    return out


def login_setup_start(conn: psycopg.Connection, token: str) -> Dict[str, str]:
    mfa.must_be_on()
    row = _pending(conn, token, "setup")
    return mfa.start(conn, row["tenant_id"], row["user_id"], row["email"])


def login_setup_confirm(conn: psycopg.Connection, token: str, code: str, ip: Optional[str], ua: Optional[str]) -> Dict[str, Any]:
    row = _pending(conn, token, "setup")
    try:
        codes = mfa.confirm(conn, row["user_id"], code)
    except HTTPException as e:
        if e.status_code == 400 and "not correct" in str(e.detail):
            _failed(conn, row, e)
        raise
    log_activity(conn, row["tenant_id"], row["user_id"], "user", row["user_id"], "update", None, {"two_step_login": "switched on"})
    return {**_enter(conn, row, ip, ua, True), "recovery_codes": codes}


# ---- for a signed-in person: their own two-step login ---------------------------------------------------------------
def my_mfa(conn, actor) -> Dict[str, Any]:
    return mfa.status_of(conn, actor.id, actor.role)


def my_mfa_start(conn, actor) -> Dict[str, str]:
    mfa.must_be_on()
    return mfa.start(conn, actor.tenant_id, actor.id, actor.email)


def my_mfa_confirm(conn, actor, code: str, token: Optional[str]) -> Dict[str, Any]:
    codes = mfa.confirm(conn, actor.id, code)
    # other devices signed in with the password only are signed out; this one gets a new token that counts as two-step
    conn.execute("UPDATE core_schema.user_sessions SET is_active = false, revoked_at = now() WHERE user_id = %s AND revoked_at IS NULL AND refresh_token_hash IS DISTINCT FROM %s",
                 (actor.id, hash_token(token) if token else None))
    conn.execute("UPDATE core_schema.user_sessions SET login_at = now() WHERE refresh_token_hash = %s", (hash_token(token) if token else None,))
    log_activity(conn, actor.tenant_id, actor.id, "user", actor.id, "update", None, {"two_step_login": "switched on"})
    return {"recovery_codes": codes, "access_token": create_access_token(actor.id, actor.tenant_id, actor.role, True)}


def my_mfa_off(conn, actor, password: str, code: str) -> None:
    if mfa.required(actor.role):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Two-step login is required for your role and cannot be switched off")
    row = conn.execute(_USER + "u.user_id = %s FOR UPDATE OF u", (actor.id,)).fetchone()
    if not verify_password(password, row["password_hash"]) or not mfa.verify(conn, actor.id, code):
        _failed(conn, row, HTTPException(status.HTTP_400_BAD_REQUEST, "The password or the code is not correct"))
    mfa.remove(conn, actor.id)
    log_activity(conn, actor.tenant_id, actor.id, "user", actor.id, "update", None, {"two_step_login": "switched off"})


def my_recovery_codes(conn, actor, code: str) -> List[str]:
    row = conn.execute(_USER + "u.user_id = %s FOR UPDATE OF u", (actor.id,)).fetchone()
    if mfa.verify(conn, actor.id, code) != "code":  # only a code from the app, not a recovery code
        _failed(conn, row, HTTPException(status.HTTP_400_BAD_REQUEST, "The code is not correct"))
    log_activity(conn, actor.tenant_id, actor.id, "user", actor.id, "update", None, {"two_step_login": "new recovery codes"})
    return mfa.new_recovery(conn, actor.id)


def _create_session(conn, tenant_id, user_id, ip, ua) -> str:
    s = get_settings()
    token = new_refresh_token()
    h = hash_token(token)
    # refresh_token is NOT NULL in the baseline schema: store the HASH in both columns (the raw token is never stored).
    conn.execute(
        """INSERT INTO core_schema.user_sessions (tenant_id, user_id, refresh_token, refresh_token_hash, ip_address, device_info,
                                                  login_at, expires_at, is_active)
           VALUES (%s,%s,%s,%s,%s,%s, now(), now() + make_interval(days => %s), true)""",
        (tenant_id, user_id, h, h, ip, (ua or "")[:500], s.refresh_token_days))
    return token


def refresh(conn: psycopg.Connection, token: Optional[str]) -> Tuple[str, str]:
    if not token:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Missing refresh token")
    h = hash_token(token)
    row = conn.execute(
        """SELECT s.session_id, s.tenant_id, s.user_id, r.role_code, s.login_at, m.enabled_at AS mfa_since
             FROM core_schema.user_sessions s
             LEFT JOIN core_schema.user_mfa m ON m.user_id = s.user_id AND m.enabled_at IS NOT NULL
             JOIN core_schema.users u ON u.user_id = s.user_id AND u.is_active AND NOT u.is_deleted
             JOIN core_schema.tenants t ON t.tenant_id = u.tenant_id AND t.is_active AND NOT t.is_deleted
             JOIN core_schema.roles r ON r.role_id = u.role_id
            WHERE s.refresh_token_hash = %s AND s.is_active AND s.revoked_at IS NULL AND s.expires_at > now()""", (h,)).fetchone()
    if row is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid or expired refresh token")
    # a session counts as two-step only if it began after two-step login was switched on (every such login needs the code)
    two_step = row["mfa_since"] is not None and row["login_at"] >= row["mfa_since"]
    if mfa.switched_on() and (mfa.required(row["role_code"]) or row["mfa_since"] is not None) and not two_step:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Two-step login is required. Please sign in again.")
    new = new_refresh_token()
    nh = hash_token(new)  # rotation: the old token stops working immediately
    conn.execute("UPDATE core_schema.user_sessions SET refresh_token=%s, refresh_token_hash=%s, updated_at=now(), row_version=row_version+1 WHERE session_id=%s",
                 (nh, nh, row["session_id"]))
    return create_access_token(row["user_id"], row["tenant_id"], row["role_code"], two_step), new


def logout(conn: psycopg.Connection, token: Optional[str]) -> None:
    if token:
        conn.execute("UPDATE core_schema.user_sessions SET is_active=false, revoked_at=now() WHERE refresh_token_hash=%s AND revoked_at IS NULL",
                     (hash_token(token),))


def change_password(conn: psycopg.Connection, user_id, current: str, new: str, token: Optional[str]) -> None:
    """Checks the current password, saves the new one and signs out every other device."""
    row = conn.execute("SELECT tenant_id, password_hash, failed_login_attempts FROM core_schema.users WHERE user_id = %s FOR UPDATE", (user_id,)).fetchone()
    if not verify_password(current, row["password_hash"]):
        attempts = row["failed_login_attempts"] + 1
        locked = attempts >= MAX_FAILED
        conn.execute("UPDATE core_schema.users SET failed_login_attempts = %s, account_locked_until = CASE WHEN %s THEN now() + make_interval(mins => %s) ELSE account_locked_until END WHERE user_id = %s", (0 if locked else attempts, locked, LOCK_MINUTES, user_id))
        if locked:
            conn.execute("UPDATE core_schema.user_sessions SET is_active = false, revoked_at = now() WHERE user_id = %s AND revoked_at IS NULL", (user_id,))
        conn.commit()
        raise HTTPException(400, "The current password is not correct")
    if verify_password(new, row["password_hash"]):
        raise HTTPException(422, "Choose a password that is different from the current one")
    conn.execute("UPDATE core_schema.users SET password_hash = %s, password_changed_at = now(), failed_login_attempts = 0 WHERE user_id = %s", (hash_password(new), user_id))
    conn.execute("UPDATE core_schema.user_sessions SET is_active = false, revoked_at = now() WHERE user_id = %s AND revoked_at IS NULL AND refresh_token_hash IS DISTINCT FROM %s", (user_id, hash_token(token) if token else None))
    log_activity(conn, row["tenant_id"], user_id, "user", user_id, "update", None, {"password": "changed"})


# ---- development-only demo seeding (matches the demo accounts shown by the UI's login page) ----
DEMO = [
    ("superadmin@auditlens.demo", "super@123", "Arjun Mehta", "super_admin", "9876500001"),
    ("admin@auditlens.demo", "admin@123", "Priya Sharma", "admin", "9876500002"),
    ("article@auditlens.demo", "article@123", "Rohan Verma", "article", "9876500003"),
    ("client@auditlens.demo", "client@123", "Rahul Desai", "client", "9870011111"),
]


def seed_demo(conn: psycopg.Connection):
    t = conn.execute("SELECT tenant_id FROM core_schema.tenants WHERE tenant_code='DEMO'").fetchone()
    if t is None:
        t = conn.execute(
            """INSERT INTO core_schema.tenants (tenant_code, company_name, company_email, company_mobile, subscription_plan, max_users, storage_limit_gb, is_active)
               VALUES ('DEMO','AuditLens Demo Firm','demo@auditlens.demo','9000000000','demo',50,10,true) RETURNING tenant_id""").fetchone()
    tid = t["tenant_id"]
    if subscriptions.current(conn, tid) is None:  # development only: the same terms as firms added before subscriptions existed
        subscriptions.start(conn, tid, "SUB-DEMO-DEV", "demo", 50, 50, 10, 0, None)
    start = date.today().year - (date.today().month < 4)
    conn.execute("""INSERT INTO core_schema.financial_years (tenant_id, year_code, starts_on, ends_on, is_current)
                    SELECT %s, n || '-' || lpad(((n + 1) %% 100)::text, 2, '0'), make_date(n, 4, 1), make_date(n + 1, 3, 31), n = %s FROM generate_series(%s::int, %s::int) n
                     WHERE NOT EXISTS (SELECT 1 FROM core_schema.financial_years WHERE tenant_id = %s)""", (tid, start, start - 3, start, tid))
    for code, name in (("super_admin", "Super Admin"), ("admin", "Admin"), ("article", "Article"), ("client", "Client")):
        conn.execute("""INSERT INTO core_schema.roles (role_name, role_code, permissions)
                        SELECT %s,%s,'{}'::jsonb WHERE NOT EXISTS (SELECT 1 FROM core_schema.roles WHERE role_code=%s)""", (name, code, code))
    created = []
    for email, pw, full, role, mobile in DEMO:
        if conn.execute("SELECT 1 FROM core_schema.users WHERE lower(email)=%s", (email,)).fetchone():
            continue
        first, _, last = full.partition(" ")
        conn.execute(
            """INSERT INTO core_schema.users (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash,
                      failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active)
               VALUES (%s,(SELECT role_id FROM core_schema.roles WHERE role_code=%s),%s,%s,%s,%s,%s,%s,0,true,true,false,true)""",
            (tid, role, first, last, full, email, mobile, hash_password(pw)))
        created.append({"email": email, "role": role})
    return created

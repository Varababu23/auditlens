"""One-time links to set a password (approval A3, 12 Dec 2026): account activation (72 hours) and password reset (24 hours).

Nobody types or hands over another person's password: the link is shown once to whoever made it (the platform owner or
the firm's Super Admin) and passed on to the person. Only a SHA-256 of the link's token is stored
(core_schema.user_invitations). A new link replaces the open one; using it signs the person out everywhere.
The token travels after "#" in the address, so it never reaches server logs.
"""
import hashlib
import secrets
from typing import Any, Dict, Optional

from fastapi import HTTPException, status

from app.core.audit import log_activity
from app.core.security import hash_password

HOURS = {"activation": 72, "password_reset": 24}
PAGE = "/activate#"


def _hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def make(conn, tenant_id, user_id, purpose: str, actor_tenant, actor_id: Optional[Any]) -> Dict[str, Any]:
    conn.execute("""UPDATE core_schema.user_invitations SET revoked_at = now() WHERE user_id = %s AND purpose = %s AND used_at IS NULL AND revoked_at IS NULL""",
                 (user_id, purpose))
    token = secrets.token_urlsafe(32)
    row = conn.execute("""INSERT INTO core_schema.user_invitations (tenant_id, user_id, purpose, token_hash, expires_at, created_by)
                          VALUES (%s, %s, %s, %s, now() + make_interval(hours => %s), %s) RETURNING expires_at""",
                       (tenant_id, user_id, purpose, _hash(token), HOURS[purpose], actor_id)).fetchone()
    log_activity(conn, actor_tenant, actor_id, "user", user_id, "update", None, {"link": purpose, "valid_until": str(row["expires_at"])})
    return {"link": PAGE + token, "purpose": purpose, "expires_at": row["expires_at"]}


def _find(conn, token: str, lock: bool = False) -> Dict[str, Any]:
    row = conn.execute(
        """SELECT i.invitation_id, i.user_id, i.tenant_id, i.purpose, i.expires_at, u.full_name, u.email
             FROM core_schema.user_invitations i JOIN core_schema.users u ON u.user_id = i.user_id AND u.is_active AND NOT u.is_deleted
             JOIN core_schema.tenants t ON t.tenant_id = i.tenant_id AND t.is_active AND NOT t.is_deleted
            WHERE i.token_hash = %s AND i.used_at IS NULL AND i.revoked_at IS NULL AND i.expires_at > now()""" + (" FOR UPDATE OF i" if lock else ""),
        (_hash(token or ""),)).fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "This link is not valid any more. It may have been used already, replaced by a newer link, or expired. Ask for a new one.")
    return row


def check(conn, token: str) -> Dict[str, Any]:
    r = _find(conn, token)
    return {"purpose": r["purpose"], "full_name": r["full_name"], "email": r["email"], "expires_at": r["expires_at"]}


def use(conn, token: str, new_password: str) -> None:
    r = _find(conn, token, lock=True)
    conn.execute("""UPDATE core_schema.users SET password_hash = %s, password_changed_at = now(), failed_login_attempts = 0, account_locked_until = NULL,
                           email_verified = email_verified OR %s, updated_at = now(), row_version = row_version + 1 WHERE user_id = %s""",
                 (hash_password(new_password), r["purpose"] == "activation", r["user_id"]))
    conn.execute("UPDATE core_schema.user_invitations SET used_at = now() WHERE invitation_id = %s", (r["invitation_id"],))
    conn.execute("UPDATE core_schema.user_sessions SET is_active = false, revoked_at = now() WHERE user_id = %s AND revoked_at IS NULL", (r["user_id"],))
    log_activity(conn, r["tenant_id"], r["user_id"], "user", r["user_id"], "update", None, {"password": "set with a " + r["purpose"].replace("_", " ") + " link"})


def unusable_password() -> str:
    """For an account that waits for its activation link: nobody knows this password."""
    return hash_password(secrets.token_urlsafe(32))

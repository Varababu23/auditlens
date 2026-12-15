from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException, status
from psycopg import errors as pgerr

from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.core import links, mfa
from app.core.security import hash_password

ROLES = ("super_admin", "admin", "article", "client")

_USER_SQL = """
SELECT u.user_id AS id, u.employee_code AS code, u.tenant_id AS firm_id, u.email, u.full_name, u.mobile AS phone,
       u.is_active, u.last_login_at AS last_active, u.created_at, r.role_code AS role,
       (SELECT uo.organization_id FROM core_schema.user_organizations uo
         WHERE uo.user_id = u.user_id AND uo.is_primary AND NOT uo.is_deleted LIMIT 1) AS client_id,
       u.reports_to, ca.full_name AS reports_to_name, u.emergency_contact_name AS emergency_name, u.emergency_contact_mobile AS emergency_phone
  FROM core_schema.users u JOIN core_schema.roles r ON r.role_id = u.role_id
  LEFT JOIN core_schema.users ca ON ca.user_id = u.reports_to
 WHERE u.tenant_id = %s AND NOT u.is_deleted
"""


def _clean(row: Dict[str, Any]) -> Dict[str, Any]:
    # Optional FE fields are `undefined`, not null.
    for k in ("phone", "last_active", "client_id", "reports_to", "reports_to_name", "emergency_name", "emergency_phone"):
        if row.get(k) is None:
            row.pop(k, None)
    return row


def _attach_permissions(conn: psycopg.Connection, users: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    if not users:
        return users
    rows = conn.execute(
        """SELECT user_id, screen, can_view, can_create, can_edit, can_delete
             FROM core_schema.user_permissions WHERE user_id = ANY(%s) AND NOT is_deleted ORDER BY screen""",
        ([u["id"] for u in users],),
    ).fetchall()
    by_user: Dict[Any, list] = {}
    for r in rows:
        by_user.setdefault(r["user_id"], []).append({k: r[k] for k in ("screen", "can_view", "can_create", "can_edit", "can_delete")})
    for u in users:
        u["permissions"] = by_user.get(u["id"], [])
    return users


def hide_private(actor: CurrentUser, user: Dict[str, Any]) -> Dict[str, Any]:
    """Emergency contacts are only for CAs and the person."""
    if actor.role not in ("super_admin", "admin") and user["id"] != actor.id:
        for k in ("emergency_name", "emergency_phone"):
            user.pop(k, None)
    return user


def list_users(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    if actor.role == "client":
        raise HTTPException(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
    rows = conn.execute(_USER_SQL + " ORDER BY u.created_at", (actor.tenant_id,)).fetchall()
    for u in rows:
        hide_private(actor, u)
    return [_clean(u) for u in _attach_permissions(conn, rows)]


def get_user(conn: psycopg.Connection, tenant_id: UUID, user_id: UUID) -> Dict[str, Any]:
    row = conn.execute(_USER_SQL + " AND u.user_id = %s", (tenant_id, user_id)).fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    return _clean(_attach_permissions(conn, [row])[0])


def _role_id(conn: psycopg.Connection, code: str) -> UUID:
    if code not in ROLES:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, f"Unknown role '{code}'")
    r = conn.execute("SELECT role_id FROM core_schema.roles WHERE role_code = %s AND is_active AND NOT is_deleted", (code,)).fetchone()
    if r is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, f"Role '{code}' is not configured")
    return r["role_id"]


def _split_name(full: str):
    parts = full.strip().split(None, 1)
    return parts[0], (parts[1] if len(parts) > 1 else None)


def _room_for_one_more(conn: psycopg.Connection, tenant_id: UUID) -> None:
    """The people limit counts switched-on logins only: switching a person off frees the place (the same rule as PANs).
    The firm row is locked, so two people added at the same moment cannot both take the last place."""
    limits = conn.execute(
        """SELECT t.max_users, (SELECT count(*) FROM core_schema.users u WHERE u.tenant_id = t.tenant_id AND u.is_active AND NOT u.is_deleted) AS used
             FROM core_schema.tenants t WHERE t.tenant_id = %s FOR UPDATE OF t""", (tenant_id,)).fetchone()
    if limits and limits["used"] >= limits["max_users"]:
        raise HTTPException(status.HTTP_409_CONFLICT, f"User limit for this subscription has been reached ({limits['max_users']} active people). Switch someone off or ask for a bigger plan.")


def create_user(conn: psycopg.Connection, actor: CurrentUser, data) -> Dict[str, Any]:
    if data.is_active:
        _room_for_one_more(conn, actor.tenant_id)
    first, last = _split_name(data.full_name)
    try:
        row = conn.execute(
            """INSERT INTO core_schema.users
                 (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
                  failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active,
                  emergency_contact_name, emergency_contact_mobile, created_by)
               VALUES (%s,%s,%s,%s,%s,%s,%s,%s, now(), 0, false, false, false, %s, %s, %s, %s) RETURNING user_id""",
            (actor.tenant_id, _role_id(conn, data.role), first, last, data.full_name.strip(), data.email.strip().lower(),
             data.phone or None, hash_password(data.password) if data.password else links.unusable_password(), data.is_active,
             data.emergency_name, data.emergency_phone, actor.id),
        ).fetchone()
    except pgerr.UniqueViolation:
        raise HTTPException(status.HTTP_409_CONFLICT, "A user with this email or phone already exists")
    uid = row["user_id"]
    if data.client_id:
        _link_client(conn, actor, uid, data.client_id)
    if data.reports_to:
        _set_ca(conn, actor, uid, data.reports_to)
    if data.permissions:
        _write_permissions(conn, actor.tenant_id, uid, data.permissions)
    log_activity(conn, actor.tenant_id, actor.id, "user", uid, "create", None, {"email": data.email, "role": data.role})
    out = get_user(conn, actor.tenant_id, uid)
    if not data.password:  # the person sets their own password with this link (shown once)
        out["activation_link"] = links.make(conn, actor.tenant_id, uid, "activation", actor.tenant_id, actor.id)
    return out


def _other_person(conn, actor: CurrentUser, user_id: UUID) -> Dict[str, Any]:
    u = conn.execute("""SELECT u.user_id, u.tenant_id, u.full_name, u.password_changed_at, u.last_login_at FROM core_schema.users u
                         WHERE u.user_id = %s AND u.tenant_id = %s AND NOT u.is_deleted""", (user_id, actor.tenant_id)).fetchone()
    if u is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    if u["user_id"] == actor.id:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Use your own profile menu for your own password and two-step login")
    return u


def password_link(conn: psycopg.Connection, actor: CurrentUser, user_id: UUID) -> Dict[str, Any]:
    """A one-time link for the person to set a new password: activation if they never signed in, else a reset."""
    u = _other_person(conn, actor, user_id)
    return links.make(conn, actor.tenant_id, user_id, "activation" if u["last_login_at"] is None else "password_reset", actor.tenant_id, actor.id)


def reset_mfa(conn: psycopg.Connection, actor: CurrentUser, user_id: UUID) -> None:
    """For a lost phone: two-step login is removed and the person signs in again (and sets it up again if their role needs it)."""
    _other_person(conn, actor, user_id)
    mfa.remove(conn, user_id)
    log_activity(conn, actor.tenant_id, actor.id, "user", user_id, "update", None, {"two_step_login": "reset by the Super Admin"})


def update_user(conn: psycopg.Connection, actor: CurrentUser, user_id: UUID, data) -> Dict[str, Any]:
    cur = get_user(conn, actor.tenant_id, user_id)
    changes = data.model_dump(exclude_unset=True)
    if actor.role != "super_admin" and (user_id != actor.id or {"role", "is_active", "client_id", "reports_to"} & set(changes)):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
    if changes.get("is_active") is True and not cur["is_active"]:
        _room_for_one_more(conn, actor.tenant_id)
    if changes.get("is_active") is False or (changes.get("role") or cur["role"]) != cur["role"]:
        _may_leave(conn, actor, user_id, cur["role"])
        if cur["role"] == "client" and (changes.get("role") or "client") != "client":
            conn.execute("UPDATE core_schema.user_organizations SET is_deleted=true, deleted_at=now(), is_primary=false, updated_by=%s, updated_at=now() WHERE user_id=%s AND NOT is_deleted", (actor.id, user_id))
    sets, vals = [], []
    if "full_name" in changes and changes["full_name"]:
        first, last = _split_name(changes["full_name"])
        sets += ["full_name=%s", "first_name=%s", "last_name=%s"]; vals += [changes["full_name"].strip(), first, last]
    if "phone" in changes:
        sets.append("mobile=%s"); vals.append(changes["phone"] or None)
    if "is_active" in changes and changes["is_active"] is not None:
        sets.append("is_active=%s"); vals.append(changes["is_active"])
    if "role" in changes and changes["role"]:
        sets.append("role_id=%s"); vals.append(_role_id(conn, changes["role"]))
    if sets:
        sets += ["updated_by=%s", "updated_at=now()", "row_version=row_version+1"]; vals.append(actor.id)
        try:
            conn.execute(f"UPDATE core_schema.users SET {', '.join(sets)} WHERE user_id=%s AND tenant_id=%s", vals + [user_id, actor.tenant_id])
        except pgerr.UniqueViolation:
            raise HTTPException(status.HTTP_409_CONFLICT, "A user with this phone already exists")
        log_activity(conn, actor.tenant_id, actor.id, "user", user_id, "update", {k: cur.get(k) for k in changes}, changes)
    if changes.get("client_id"):
        _link_client(conn, actor, user_id, changes["client_id"])
    if changes.get("role", "article") != "article":
        conn.execute("UPDATE core_schema.users SET reports_to=NULL WHERE user_id=%s AND tenant_id=%s", (user_id, actor.tenant_id))
    if "reports_to" in changes:
        _set_ca(conn, actor, user_id, changes["reports_to"])
    return get_user(conn, actor.tenant_id, user_id)


def _may_leave(conn: psycopg.Connection, actor: CurrentUser, user_id: UUID, role: str) -> None:
    """Before a person is deleted, switched off or gets another role: the firm keeps a super admin, and nobody's work is left without a person."""
    conn.execute("SELECT 1 FROM core_schema.tenants WHERE tenant_id=%s FOR UPDATE", (actor.tenant_id,))  # two super admins cannot leave at the same moment
    if role == "super_admin" and conn.execute(
            """SELECT 1 FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                WHERE u.tenant_id=%s AND u.user_id<>%s AND r.role_code='super_admin' AND u.is_active AND NOT u.is_deleted LIMIT 1""", (actor.tenant_id, user_id)).fetchone() is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "The firm needs at least one active super admin")
    n = conn.execute(
        """SELECT (SELECT count(*) FROM core_schema.organizations WHERE tenant_id=%(t)s AND NOT is_deleted AND (relationship_manager_id=%(u)s OR assigned_article_id=%(u)s)) AS clients,
                  (SELECT count(*) FROM workflow_schema.task_assignees a JOIN workflow_schema.tasks k USING (task_id)
                    WHERE a.user_id=%(u)s AND a.removed_at IS NULL AND k.status<>'done' AND NOT k.is_deleted) AS work,
                  (SELECT count(*) FROM core_schema.users WHERE tenant_id=%(t)s AND reports_to=%(u)s AND NOT is_deleted) AS articles""", {"t": actor.tenant_id, "u": user_id}).fetchone()
    if any(n.values()):
        raise HTTPException(status.HTTP_409_CONFLICT, f"First give this person's work to someone else: {n['clients']} client(s), {n['work']} open work item(s), {n['articles']} article(s)")


def _set_ca(conn: psycopg.Connection, actor: CurrentUser, user_id: UUID, ca_id: Optional[UUID]) -> None:
    """Records which CA an article works under."""
    if ca_id is not None:
        if get_user(conn, actor.tenant_id, user_id)["role"] != "article":
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Only an article can work under a CA")
        if get_user(conn, actor.tenant_id, ca_id)["role"] not in ("admin", "super_admin"):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "An article can only work under a CA")
    conn.execute("UPDATE core_schema.users SET reports_to=%s, updated_by=%s, updated_at=now(), row_version=row_version+1 WHERE user_id=%s AND tenant_id=%s",
                 (ca_id, actor.id, user_id, actor.tenant_id))


def _link_client(conn: psycopg.Connection, actor: CurrentUser, user_id: UUID, client_id: UUID) -> None:
    """Gives a client login access to one client (and only that one)."""
    if get_user(conn, actor.tenant_id, user_id)["role"] != "client":
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Only a client login can be linked to a client")
    if conn.execute("SELECT 1 FROM core_schema.organizations WHERE organization_id=%s AND tenant_id=%s AND NOT is_deleted", (client_id, actor.tenant_id)).fetchone() is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Client not found")
    conn.execute("UPDATE core_schema.user_organizations SET is_deleted=true, deleted_at=now(), is_primary=false, updated_by=%s, updated_at=now() "
                 "WHERE user_id=%s AND NOT is_deleted", (actor.id, user_id))
    conn.execute("INSERT INTO core_schema.user_organizations (tenant_id, user_id, organization_id, is_primary, created_by) VALUES (%s,%s,%s,true,%s)",
                 (actor.tenant_id, user_id, client_id, actor.id))
    log_activity(conn, actor.tenant_id, actor.id, "user", user_id, "update", None, {"client_id": str(client_id)})


def delete_user(conn: psycopg.Connection, actor: CurrentUser, user_id: UUID) -> None:
    if user_id == actor.id:
        raise HTTPException(status.HTTP_409_CONFLICT, "You cannot delete your own account")
    _may_leave(conn, actor, user_id, get_user(conn, actor.tenant_id, user_id)["role"])
    conn.execute("UPDATE core_schema.users SET is_deleted=true, deleted_at=now(), is_active=false, updated_by=%s, updated_at=now() WHERE user_id=%s AND tenant_id=%s",
                 (actor.id, user_id, actor.tenant_id))
    conn.execute("UPDATE core_schema.user_sessions SET is_active=false, revoked_at=now() WHERE user_id=%s AND revoked_at IS NULL", (user_id,))
    log_activity(conn, actor.tenant_id, actor.id, "user", user_id, "delete")


def _write_permissions(conn: psycopg.Connection, tenant_id: UUID, user_id: UUID, perms) -> None:
    screens = [p.screen for p in perms]
    conn.execute("UPDATE core_schema.user_permissions SET is_deleted=true, deleted_at=now(), updated_at=now() "
                 "WHERE user_id=%s AND NOT is_deleted AND NOT (screen = ANY(%s))", (user_id, screens))
    for p in perms:
        conn.execute(
            """INSERT INTO core_schema.user_permissions (tenant_id, user_id, screen, can_view, can_create, can_edit, can_delete)
               VALUES (%s,%s,%s,%s,%s,%s,%s)
               ON CONFLICT (user_id, screen) WHERE is_deleted = FALSE
               DO UPDATE SET can_view=EXCLUDED.can_view, can_create=EXCLUDED.can_create, can_edit=EXCLUDED.can_edit,
                             can_delete=EXCLUDED.can_delete, updated_at=now(), row_version=core_schema.user_permissions.row_version+1""",
            (tenant_id, user_id, p.screen, p.can_view, p.can_create, p.can_edit, p.can_delete),
        )


def set_permissions(conn: psycopg.Connection, actor: CurrentUser, user_id: UUID, perms) -> List[Dict[str, Any]]:
    get_user(conn, actor.tenant_id, user_id)
    _write_permissions(conn, actor.tenant_id, user_id, perms)
    log_activity(conn, actor.tenant_id, actor.id, "user", user_id, "update", {"what": "permissions"}, [p.model_dump() for p in perms])
    return get_user(conn, actor.tenant_id, user_id)["permissions"]

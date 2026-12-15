"""A person's own tools: calendar, personal list, checklists, and requests that need approval."""
from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException
from psycopg.types.json import Jsonb

from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.core.security import hash_password
from app.modules.alerts import service as alerts

LEADS = ("admin", "super_admin")
OWNER_ONLY = ("user_create", "permission_change")  # only the firm's owner decides these
EVENT_TYPES = {"meeting": "Meetings", "self_review": "Self Reviews", "task": "Task Reminders", "client_followup": "Client Follow-ups", "internal": "Internal Reminders", "deadline": "Important Deadlines", "custom": "Custom Alerts"}
TYPE_CODES = {v: k for k, v in EVENT_TYPES.items()}

_EVENTS = """SELECT e.event_id AS id, e.title, COALESCE(e.description, '') AS description, e.event_date AS date, COALESCE(to_char(e.start_time, 'HH24:MI'), '') AS start_time, COALESCE(to_char(e.end_time, 'HH24:MI'), '') AS end_time,
       e.event_type, COALESCE(e.remind_minutes, 0) AS remind_minutes, e.owner_user_id AS owner_id, u.full_name AS owner_name, e.is_completed AS completed,
       ARRAY(SELECT s.user_id FROM workflow_schema.calendar_event_shares s WHERE s.event_id = e.event_id) AS shared_with
  FROM workflow_schema.calendar_events e JOIN core_schema.users u ON u.user_id = e.owner_user_id WHERE e.tenant_id = %s AND NOT e.is_deleted
   AND (e.owner_user_id = %s OR EXISTS (SELECT 1 FROM workflow_schema.calendar_event_shares s WHERE s.event_id = e.event_id AND s.user_id = %s))"""


def events(conn: psycopg.Connection, actor: CurrentUser, event_id: Optional[UUID] = None) -> List[Dict[str, Any]]:
    rows = conn.execute(_EVENTS + (" AND e.event_id = %s" if event_id else "") + " ORDER BY e.event_date, e.start_time NULLS FIRST", [actor.tenant_id, actor.id, actor.id] + ([event_id] if event_id else [])).fetchall()
    for r in rows:
        r["type"] = EVENT_TYPES.get(r.pop("event_type"), "Important Deadlines")
    return rows


def _team(conn, actor, ids: List[UUID]) -> List[UUID]:
    ids = [i for i in dict.fromkeys(ids) if i != actor.id]
    found = conn.execute("""SELECT count(*) AS n FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.user_id = ANY(%s) AND u.tenant_id = %s AND r.role_code <> 'client' AND u.is_active AND NOT u.is_deleted""", (ids, actor.tenant_id)).fetchone()["n"]
    if found != len(ids):
        raise HTTPException(422, "Choose people from your firm")
    return ids


def save_event(conn: psycopg.Connection, actor: CurrentUser, d, event_id: Optional[UUID] = None) -> Dict[str, Any]:
    if d.start_time and d.end_time and d.end_time <= d.start_time:
        raise HTTPException(422, "The end time must be after the start time")
    v = (d.title, d.description or None, d.date, d.start_time, d.end_time, TYPE_CODES[d.type], d.remind_minutes, d.completed)
    people = _team(conn, actor, d.shared_with)
    if event_id:
        _own_event(conn, actor, event_id)
        conn.execute("""UPDATE workflow_schema.calendar_events SET title=%s, description=%s, event_date=%s, start_time=%s, end_time=%s, event_type=%s, remind_minutes=%s, is_completed=%s, updated_at=now(), row_version=row_version+1 WHERE event_id=%s""", (*v, event_id))
        conn.execute("DELETE FROM workflow_schema.calendar_event_shares WHERE event_id = %s AND NOT user_id = ANY(%s)", (event_id, people))
    else:
        event_id = conn.execute("""INSERT INTO workflow_schema.calendar_events (title, description, event_date, start_time, end_time, event_type, remind_minutes, is_completed, tenant_id, owner_user_id)
                                   VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) RETURNING event_id""", (*v, actor.tenant_id, actor.id)).fetchone()["event_id"]
    for u in people:
        if conn.execute("INSERT INTO workflow_schema.calendar_event_shares (event_id, user_id) VALUES (%s,%s) ON CONFLICT (event_id, user_id) DO NOTHING", (event_id, u)).rowcount:
            alerts.create_alert(conn, actor.tenant_id, u, "Calendar event shared with you", f"{d.title}, {d.date:%d %b %Y}", "info", "calendar_event", event_id)
    return events(conn, actor, event_id)[0]


def _own_event(conn, actor, event_id: UUID) -> None:
    rows = events(conn, actor, event_id)
    if not rows:
        raise HTTPException(404, "Event not found")
    if rows[0]["owner_id"] != actor.id:
        raise HTTPException(403, "Only the person who made this event can change it")


def toggle_event(conn: psycopg.Connection, actor: CurrentUser, event_id: UUID) -> Dict[str, Any]:
    _own_event(conn, actor, event_id)
    conn.execute("UPDATE workflow_schema.calendar_events SET is_completed = NOT is_completed, updated_at = now() WHERE event_id = %s", (event_id,))
    return events(conn, actor, event_id)[0]


def delete_event(conn: psycopg.Connection, actor: CurrentUser, event_id: UUID) -> None:
    _own_event(conn, actor, event_id)
    conn.execute("UPDATE workflow_schema.calendar_events SET is_deleted = true, deleted_at = now() WHERE event_id = %s", (event_id,))


# ---------------- personal list ----------------
_ITEM = "SELECT personal_item_id AS id, owner_user_id AS owner_id, item_kind AS kind, title, COALESCE(detail, '') AS detail, item_at AS at FROM workflow_schema.personal_items WHERE NOT is_deleted AND owner_user_id = %s"


def items(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    return conn.execute(_ITEM + " ORDER BY item_at DESC NULLS LAST", (actor.id,)).fetchall()


def add_item(conn: psycopg.Connection, actor: CurrentUser, d) -> List[Dict[str, Any]]:
    conn.execute("INSERT INTO workflow_schema.personal_items (tenant_id, owner_user_id, item_kind, title, detail, item_at) VALUES (%s,%s,%s,%s,%s,COALESCE(%s, now()))", (actor.tenant_id, actor.id, d.kind, d.title, d.detail or None, d.at))
    return items(conn, actor)


def delete_item(conn: psycopg.Connection, actor: CurrentUser, item_id: UUID) -> None:
    if conn.execute("UPDATE workflow_schema.personal_items SET is_deleted = true, deleted_at = now() WHERE personal_item_id = %s AND owner_user_id = %s AND NOT is_deleted", (item_id, actor.id)).rowcount == 0:
        raise HTTPException(404, "Not found")


# ---------------- checklists ----------------
def checklists(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    """The lists a person made or was given. The firm owner sees all of them."""
    rows = conn.execute("""SELECT c.checklist_id AS id, c.title, c.scope, c.task_id, t.task_title, COALESCE(o.trade_name, o.legal_name) AS client_name, c.created_at, c.created_by AS created_by_id, u.full_name AS created_by_name, r.role_code AS created_by_role
          FROM workflow_schema.checklists c JOIN core_schema.users u ON u.user_id = c.created_by JOIN core_schema.roles r USING (role_id) LEFT JOIN workflow_schema.tasks t ON t.task_id = c.task_id
          LEFT JOIN core_schema.organizations o ON o.organization_id = c.organization_id
         WHERE c.tenant_id = %s AND NOT c.is_deleted AND (%s OR c.created_by = %s OR EXISTS (SELECT 1 FROM workflow_schema.checklist_assignees a WHERE a.checklist_id = c.checklist_id AND a.user_id = %s))
         ORDER BY c.created_at DESC, c.checklist_id""", (actor.tenant_id, actor.role == "super_admin", actor.id, actor.id)).fetchall()
    ids = [r["id"] for r in rows]
    people = conn.execute("""SELECT a.checklist_id, u.user_id AS id, u.full_name AS name, r.role_code AS role FROM workflow_schema.checklist_assignees a JOIN core_schema.users u USING (user_id) JOIN core_schema.roles r USING (role_id)
                              WHERE a.checklist_id = ANY(%s) ORDER BY u.full_name""", (ids,)).fetchall()
    heads = conn.execute("SELECT checklist_id, sub_head_id AS id, title FROM workflow_schema.checklist_sub_heads WHERE checklist_id = ANY(%s) ORDER BY sort_order", (ids,)).fetchall()
    lines = conn.execute("""SELECT i.sub_head_id, i.item_id AS id, i.label, i.is_done AS done, u.full_name AS done_by, i.done_at FROM workflow_schema.checklist_items i LEFT JOIN core_schema.users u ON u.user_id = i.done_by
                             WHERE i.sub_head_id = ANY(%s) ORDER BY i.sort_order""", ([h["id"] for h in heads],)).fetchall()
    for r in rows:
        r["assignees"] = [{k: p[k] for k in ("id", "name", "role")} for p in people if p["checklist_id"] == r["id"]]
        r["sub_heads"] = [{"id": h["id"], "title": h["title"], "items": [{k: i[k] for k in ("id", "label", "done", "done_by", "done_at")} for i in lines if i["sub_head_id"] == h["id"]]} for h in heads if h["checklist_id"] == r["id"]]
    return rows


def add_checklist(conn: psycopg.Connection, actor: CurrentUser, d) -> List[Dict[str, Any]]:
    people = _team(conn, actor, d.assignee_ids)
    roles = {r["role_code"] for r in conn.execute("SELECT DISTINCT r.role_code FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.user_id = ANY(%s)", (people,)).fetchall()}
    if actor.role == "article" and "article" in roles:
        raise HTTPException(422, "An article can share a checklist with a CA only")
    if actor.role != "article" and roles - {"article"}:
        raise HTTPException(422, "A CA can give a checklist to articles only")
    cid = conn.execute("INSERT INTO workflow_schema.checklists (tenant_id, scope, title, created_by) VALUES (%s,'custom',%s,%s) RETURNING checklist_id", (actor.tenant_id, d.title, actor.id)).fetchone()["checklist_id"]
    for n, h in enumerate(d.sub_heads, 1):
        hid = conn.execute("INSERT INTO workflow_schema.checklist_sub_heads (checklist_id, title, sort_order) VALUES (%s,%s,%s) RETURNING sub_head_id", (cid, h.title, n)).fetchone()["sub_head_id"]
        for m, label in enumerate(h.items, 1):
            conn.execute("INSERT INTO workflow_schema.checklist_items (sub_head_id, label, sort_order) VALUES (%s,%s,%s)", (hid, label, m))
    for u in people:
        conn.execute("INSERT INTO workflow_schema.checklist_assignees (checklist_id, user_id) VALUES (%s,%s)", (cid, u))
        alerts.create_alert(conn, actor.tenant_id, u, "Checklist shared with you", d.title, "info", "checklist", cid)
    return checklists(conn, actor)


def toggle_line(conn: psycopg.Connection, actor: CurrentUser, checklist_id: UUID, item_id: UUID) -> List[Dict[str, Any]]:
    if checklist_id not in [c["id"] for c in checklists(conn, actor)]:
        raise HTTPException(404, "Checklist not found")
    if conn.execute("""UPDATE workflow_schema.checklist_items i SET is_done = NOT i.is_done, done_by = CASE WHEN i.is_done THEN NULL ELSE %s::uuid END, done_at = CASE WHEN i.is_done THEN NULL ELSE now() END
                         FROM workflow_schema.checklist_sub_heads h WHERE h.sub_head_id = i.sub_head_id AND h.checklist_id = %s AND i.item_id = %s""", (actor.id, checklist_id, item_id)).rowcount == 0:
        raise HTTPException(404, "Line not found")
    return checklists(conn, actor)


def delete_checklist(conn: psycopg.Connection, actor: CurrentUser, checklist_id: UUID) -> None:
    if conn.execute("UPDATE workflow_schema.checklists SET is_deleted = true, deleted_at = now() WHERE checklist_id = %s AND tenant_id = %s AND NOT is_deleted AND (created_by = %s OR %s)", (checklist_id, actor.tenant_id, actor.id, actor.role == "super_admin")).rowcount == 0:
        raise HTTPException(403, "Only the person who made this checklist can delete it")


# ---------------- approvals ----------------
def approvals(conn: psycopg.Connection, actor: CurrentUser, approval_id: Optional[UUID] = None) -> List[Dict[str, Any]]:
    """The owner sees all requests, a CA the ones sent to or by them, an article their own."""
    rows = conn.execute("""SELECT a.approval_id AS id, a.approval_type AS type, a.entity_id, a.target_user_id, a.requested_by AS requested_by_id, u.full_name AS requested_by, v.full_name AS decided_by, a.payload, a.status, a.reject_reason, a.created_at
          FROM workflow_schema.approval_requests a JOIN core_schema.users u ON u.user_id = a.requested_by LEFT JOIN core_schema.users v ON v.user_id = a.resolved_by
         WHERE a.tenant_id = %s AND (%s OR a.target_user_id = %s OR a.requested_by = %s)""" + (" AND a.approval_id = %s" if approval_id else "") + " ORDER BY a.status <> 'pending', a.created_at DESC",
                        [actor.tenant_id, actor.role == "super_admin", actor.id, actor.id] + ([approval_id] if approval_id else [])).fetchall()
    for r in rows:
        p = r.pop("payload") or {}
        r["title"] = p.get("title") or p.get("full_name") or ""
        r["email"], r["role"], r["permissions"] = p.get("email"), p.get("role"), p.get("permissions") or []
        r["can_decide"] = r["status"] == "pending" and (actor.role == "super_admin" or (r["target_user_id"] == actor.id and r["type"] not in OWNER_ONLY))
    return rows


def _owner(conn, actor):
    return conn.execute("SELECT u.user_id FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.tenant_id = %s AND r.role_code = 'super_admin' AND u.is_active AND NOT u.is_deleted ORDER BY u.created_at LIMIT 1", (actor.tenant_id,)).fetchone()


def ask_for_permissions(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    """A CA asks the owner to change what a person may open. Nothing changes until the owner says yes."""
    from app.modules.users import service as users
    person = users.get_user(conn, actor.tenant_id, d.user_id)
    payload = {"full_name": person["full_name"], "email": person["email"], "role": person["role"],
               "permissions": [p.screen for p in d.permissions if p.can_view], "rows": [p.model_dump() for p in d.permissions]}
    owner = _owner(conn, actor)
    aid = conn.execute("INSERT INTO workflow_schema.approval_requests (tenant_id, approval_type, entity_type, entity_id, target_user_id, requested_by, payload, status) VALUES (%s,'permission_change','user',%s,%s,%s,%s,'pending') RETURNING approval_id",
                       (actor.tenant_id, d.user_id, owner["user_id"] if owner else None, actor.id, Jsonb(payload))).fetchone()["approval_id"]
    if owner:
        alerts.create_alert(conn, actor.tenant_id, owner["user_id"], "Permission change needs approval", person["full_name"], "info", "approval", aid)
    return approvals(conn, actor, aid)[0]


def ask_for_user(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    """A CA asks for a new login. Only a one-way hash of the password is kept until the owner decides."""
    if d.role not in ("article", "admin"):
        raise HTTPException(422, "Choose Article or Admin (CA)")
    email = d.email.strip().lower()
    if conn.execute("SELECT 1 FROM core_schema.users WHERE lower(email) = %s AND NOT is_deleted", (email,)).fetchone() or \
       conn.execute("SELECT 1 FROM workflow_schema.approval_requests WHERE approval_type = 'user_create' AND status = 'pending' AND payload->>'email' = %s", (email,)).fetchone():
        raise HTTPException(409, "A user or a waiting request with this email already exists")
    payload = {"full_name": d.full_name.strip(), "email": email, "role": d.role, "phone": d.phone, "permissions": d.permissions, "password_hash": hash_password(d.password),
               "reports_to": str(d.reports_to or actor.id) if d.role == "article" else None, "emergency_name": d.emergency_name, "emergency_phone": d.emergency_phone}
    owner = _owner(conn, actor)
    aid = conn.execute("INSERT INTO workflow_schema.approval_requests (tenant_id, approval_type, entity_type, target_user_id, requested_by, payload, status) VALUES (%s,'user_create','user',%s,%s,%s,'pending') RETURNING approval_id",
                       (actor.tenant_id, owner["user_id"] if owner else None, actor.id, Jsonb(payload))).fetchone()["approval_id"]
    if owner:
        alerts.create_alert(conn, actor.tenant_id, owner["user_id"], "New user needs approval", f"{payload['full_name']} ({d.role})", "info", "approval", aid)
    return approvals(conn, actor, aid)[0]


def decide(conn: psycopg.Connection, actor: CurrentUser, approval_id: UUID, approve: bool, reason: Optional[str]) -> Dict[str, Any]:
    a = conn.execute("SELECT * FROM workflow_schema.approval_requests WHERE approval_id = %s AND tenant_id = %s FOR UPDATE", (approval_id, actor.tenant_id)).fetchone()
    if a is None:
        raise HTTPException(404, "Request not found")
    if a["status"] != "pending":
        raise HTTPException(409, "This request is already decided")
    if actor.role != "super_admin" and (a["target_user_id"] != actor.id or a["approval_type"] in OWNER_ONLY):
        raise HTTPException(403, "You cannot decide this request")
    if not approve and not (reason or "").strip():
        raise HTTPException(422, "Write a reason")
    if approve and a["approval_type"] == "user_create":
        _make_user(conn, actor, a["payload"])
    if approve and a["approval_type"] == "permission_change":
        from app.modules.users import service as users
        from app.modules.users.schemas import PermissionIn
        users.set_permissions(conn, actor, a["entity_id"], [PermissionIn(**p) for p in a["payload"]["rows"]])
    # once decided, the password hash is no longer needed here
    conn.execute("""UPDATE workflow_schema.approval_requests SET status = %s, reject_reason = %s, resolved_by = %s, resolved_at = now(), updated_at = now(), row_version = row_version + 1, payload = payload - 'password_hash' WHERE approval_id = %s""",
                 ("approved" if approve else "rejected", None if approve else reason, actor.id, approval_id))
    title = (a["payload"] or {}).get("title") or (a["payload"] or {}).get("full_name") or "Your request"
    if a["requested_by"] != actor.id:
        alerts.create_alert(conn, actor.tenant_id, a["requested_by"], "Request approved" if approve else "Request rejected", title if approve else f"{title}: {reason}", "info", "approval", approval_id)
    log_activity(conn, actor.tenant_id, actor.id, "approval", approval_id, "update", None, {"title": title, "approved": approve})
    return approvals(conn, actor, approval_id)[0]


def _make_user(conn, actor, p: Dict[str, Any]) -> None:
    import secrets

    from app.modules.users import service as users
    from app.modules.users.schemas import PermissionIn, UserCreate
    u = users.create_user(conn, actor, UserCreate(
        email=p["email"], full_name=p["full_name"], role=p["role"], phone=p.get("phone"), password=secrets.token_urlsafe(32), reports_to=p.get("reports_to"), emergency_name=p.get("emergency_name"), emergency_phone=p.get("emergency_phone"),
        permissions=[PermissionIn(screen=s, can_view=True, can_create=True, can_edit=True) for s in p.get("permissions") or []] or None))
    conn.execute("UPDATE core_schema.users SET password_hash = %s WHERE user_id = %s", (p["password_hash"], u["id"]))

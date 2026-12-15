"""Work Center: every piece of work in the firm, who does it, and what is still missing."""
from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException
from psycopg.types.json import Jsonb

from app.core.audit import log_activity
from app.core.deps import CurrentUser, may_open
from app.modules.alerts import service as alerts
from app.modules.tasks.service import _check_assignee

LEADS = ("admin", "super_admin")
TASK_TYPE = {"gst_filing": "gst", "tds_filing": "tds", "audit": "audit"}
EXTRA = ("gstin", "return_period", "form_type", "quarter", "fy", "audit_type", "notice_no", "authority", "severity", "client_name", "reminders", "self_review", "senior_review", "reviewed_by", "tags")
STAGE = {"todo": "To Do", "in_progress": "In Progress", "in_review": "In Review", "done": "Done"}

_ITEMS = """
SELECT t.task_id AS id, t.task_code AS code, COALESCE(t.task_category, CASE t.task_type WHEN 'gst' THEN 'gst_filing' WHEN 'tds' THEN 'tds_filing' WHEN 'audit' THEN 'audit' ELSE 'internal' END) AS type,
       t.task_title AS title, t.task_description AS description, t.organization_id AS client_id,
       COALESCE(o.trade_name, o.legal_name, t.workflow_data->>'client_name', 'Internal') AS client,
       t.priority, t.due_date, COALESCE(t.due_date - current_date, 999) AS days_remaining, t.status AS queue, round(t.completion_percentage)::int AS progress, t.remarks,
       t.workflow_data, t.created_at, a.full_name AS assigned_to, b.full_name AS assigned_by, b.email AS assigned_by_email, v.audit_type AS engagement_type
  FROM workflow_schema.tasks t LEFT JOIN core_schema.organizations o ON o.organization_id = t.organization_id
  LEFT JOIN core_schema.users a ON a.user_id = t.assigned_to LEFT JOIN core_schema.users b ON b.user_id = t.assigned_by
  LEFT JOIN audit_schema.audit_engagements v ON v.audit_engagement_id = t.audit_engagement_id
 WHERE t.tenant_id = %s AND NOT t.is_deleted"""
_MINE = " AND (t.assigned_to = %s OR EXISTS (SELECT 1 FROM workflow_schema.task_assignees x WHERE x.task_id = t.task_id AND x.user_id = %s AND x.removed_at IS NULL))"


def list_items(conn: psycopg.Connection, actor: CurrentUser, task_id: Optional[UUID] = None) -> List[Dict[str, Any]]:
    where, p = "", [actor.tenant_id]
    if actor.role not in LEADS:  # an article sees the work given to them
        where += _MINE
        p += [actor.id, actor.id]
    if task_id:
        where += " AND t.task_id = %s"
        p.append(task_id)
    rows = conn.execute(_ITEMS + where + " ORDER BY t.due_date NULLS LAST", p).fetchall()
    ids = [r["id"] for r in rows]
    people = conn.execute("""SELECT x.task_id, u.full_name AS name, u.user_id, x.is_lead, x.assigned_at, x.removed_at, b.full_name AS by FROM workflow_schema.task_assignees x JOIN core_schema.users u USING (user_id)
                              LEFT JOIN core_schema.users b ON b.user_id = x.assigned_by WHERE x.task_id = ANY(%s) ORDER BY x.assigned_at, x.is_lead DESC""", (ids,)).fetchall()
    queries = conn.execute("SELECT task_id, question FROM workflow_schema.queries WHERE task_id = ANY(%s) AND status = 'open' ORDER BY raised_at", (ids,)).fetchall()
    docs = conn.execute("""SELECT r.task_id, i.document_name FROM document_schema.document_request_items i JOIN document_schema.document_requests r USING (request_id)
                            WHERE r.task_id = ANY(%s) AND NOT r.is_deleted AND NOT i.is_received ORDER BY i.item_id""", (ids,)).fetchall()
    for r in rows:
        extra = r.pop("workflow_data") or {}
        r.update({k: extra[k] for k in EXTRA if extra.get(k) is not None and k != "client_name"})
        r["audit_type"] = r.get("audit_type") or (r["engagement_type"] or "").replace("_", " ").title() or None
        r.pop("engagement_type")
        r["tags"] = extra.get("tags") or []
        mine = [x for x in people if x["task_id"] == r["id"]]
        now = [x for x in mine if x["removed_at"] is None]
        r["assignees"] = [x["name"] for x in now] or [r["assigned_to"]] * bool(r["assigned_to"])
        r["assignee_ids"] = [x["user_id"] for x in now]
        r["lead_assignee"] = next((x["name"] for x in now if x["is_lead"]), r["assigned_to"])
        r["assigned_to"] = r["assigned_to"] or ""
        r["assigned_by"] = r["assigned_by"] or ""
        r["assignment_history"] = [{"at": x["assigned_at"], "to": x["name"] + (" (lead)" if x["is_lead"] else ""), "by": x["by"] or "", "ended": x["removed_at"]} for x in mine]
        r["pending_queries_list"] = [q["question"] for q in queries if q["task_id"] == r["id"]]
        r["pending_docs_list"] = [d["document_name"] for d in docs if d["task_id"] == r["id"]]
        r["open_queries"], r["pending_docs"] = len(r["pending_queries_list"]), len(r["pending_docs_list"])
        r["status"] = STAGE.get(r["queue"], r["queue"])
        late = 10 if r["days_remaining"] < 0 else 5 if r["days_remaining"] <= 3 else 0
        r["score"] = 10 if r["queue"] == "done" else {"critical": 90, "high": 70, "medium": 50}.get(r["priority"], 20) + late
    return rows


def get_item(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID) -> Dict[str, Any]:
    rows = list_items(conn, actor, task_id)
    if not rows:
        raise HTTPException(404, "Work item not found")
    return rows[0]


def detail(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID) -> Dict[str, Any]:
    r = get_item(conn, actor, task_id)
    r["documents"] = conn.execute("""SELECT i.item_id AS id, i.document_name AS name, i.is_required AS required, i.is_received AS received, i.document_id FROM document_schema.document_request_items i
                                      JOIN document_schema.document_requests r USING (request_id) WHERE r.task_id = %s AND NOT r.is_deleted ORDER BY i.item_id""", (task_id,)).fetchall()
    r["queries"] = conn.execute("""SELECT q.query_id AS id, u.full_name AS by, q.question, q.response, q.status, q.raised_at FROM workflow_schema.queries q JOIN core_schema.users u ON u.user_id = q.raised_by
                                    WHERE q.task_id = %s ORDER BY q.raised_at DESC""", (task_id,)).fetchall()
    r["comments"] = conn.execute("""SELECT c.comment_id AS id, u.full_name AS author, c.content AS text, c.created_at FROM workflow_schema.comments c JOIN core_schema.users u USING (user_id)
                                     WHERE c.entity_type = 'task' AND c.entity_id = %s AND NOT c.is_deleted ORDER BY c.created_at""", (task_id,)).fetchall()
    r["my_reminders"] = conn.execute("SELECT reminder_id AS id, remind_at, note, is_sent FROM workflow_schema.task_reminders WHERE task_id = %s AND user_id = %s ORDER BY remind_at", (task_id, actor.id)).fetchall()
    return r


def board(conn: psycopg.Connection, actor: CurrentUser) -> Dict[str, Any]:
    """Everything the Work Center shows in one call."""
    clients = conn.execute("""SELECT o.organization_id AS id, COALESCE(o.trade_name, o.legal_name) AS name,
               ARRAY(SELECT g.gstin_number FROM compliance_schema.gst_registrations g WHERE g.organization_id = o.organization_id AND NOT g.is_deleted ORDER BY g.gst_registration_id) AS gstins,
               (SELECT t.tan_number FROM compliance_schema.tds_configurations t WHERE t.organization_id = o.organization_id AND NOT t.is_deleted LIMIT 1) AS tan,
               COALESCE(o.gst_enabled, false) AS gst_enabled, COALESCE(o.tds_enabled, false) AS tds_enabled, COALESCE(o.audit_enabled, false) AS audit_enabled
          FROM core_schema.organizations o WHERE o.tenant_id = %s AND NOT o.is_deleted ORDER BY name""", (actor.tenant_id,)).fetchall()
    team = conn.execute("""SELECT u.user_id AS id, u.full_name AS name, r.role_name AS role, r.role_code IN ('admin', 'super_admin') AS is_ca FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                            WHERE u.tenant_id = %s AND r.role_code <> 'client' AND u.is_active AND NOT u.is_deleted ORDER BY r.role_code <> 'super_admin', r.role_code <> 'admin', u.full_name""", (actor.tenant_id,)).fetchall()
    # Audit also needs the team and the clients, so only the work itself is held back
    allowed = may_open(conn, actor.id, "workspace")
    return {"items": list_items(conn, actor) if allowed else [], "actions": list_actions(conn, actor) if allowed else [], "team": team, "clients": clients}


# ---------------- create and change ----------------
def _assign(conn, actor, task_id: UUID, ids: List[UUID], lead: UUID, title: str) -> None:
    ids = list(dict.fromkeys(ids))
    if lead not in ids:
        raise HTTPException(422, "The lead must be one of the people doing the work")
    for u in ids:
        _check_assignee(conn, actor.tenant_id, u)
        if conn.execute("SELECT r.role_code FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.user_id = %s", (u,)).fetchone()["role_code"] == "client":
            raise HTTPException(422, "Work cannot be given to a client login")
    before = {x["user_id"] for x in conn.execute("SELECT user_id FROM workflow_schema.task_assignees WHERE task_id = %s AND removed_at IS NULL", (task_id,)).fetchall()}
    conn.execute("UPDATE workflow_schema.task_assignees SET removed_at = now() WHERE task_id = %s AND removed_at IS NULL", (task_id,))
    for u in ids:
        conn.execute("INSERT INTO workflow_schema.task_assignees (task_id, user_id, is_lead, assigned_by, assigned_at) VALUES (%s,%s,%s,%s,now())", (task_id, u, u == lead, actor.id))
        if u not in before and u != actor.id:
            alerts.create_alert(conn, actor.tenant_id, u, "Work assigned to you", title, "info", "task", task_id)
    conn.execute("UPDATE workflow_schema.tasks SET assigned_to = %s, assigned_by = %s, assigned_at = now(), updated_by = %s, updated_at = now(), row_version = row_version + 1 WHERE task_id = %s", (lead, actor.id, actor.id, task_id))


def create(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    if d.client_id and conn.execute("SELECT 1 FROM core_schema.organizations WHERE organization_id = %s AND tenant_id = %s AND NOT is_deleted", (d.client_id, actor.tenant_id)).fetchone() is None:
        raise HTTPException(422, "Client not found")
    if not d.client_id and not (d.client_name or "").strip():
        raise HTTPException(422, "Choose a client or enter a name")
    extra = {k: v for k, v in d.model_dump(mode="json").items() if k in EXTRA and v}
    tid = conn.execute("""INSERT INTO workflow_schema.tasks (tenant_id, organization_id, task_code, task_title, task_description, task_type, task_category, priority, assigned_to, assigned_by, assigned_at, start_date, due_date,
                                 escalation_required, workflow_data, status, completion_percentage, is_active, created_by)
                          VALUES (%s,%s,'TSK-' || to_char(now(),'YYMMDD') || '-' || substr(replace(gen_random_uuid()::text,'-',''),1,8),%s,%s,%s,%s,%s,%s,%s,now(),current_date,%s,false,%s,'todo',0,true,%s) RETURNING task_id""",
                       (actor.tenant_id, d.client_id, d.title, d.description, TASK_TYPE.get(d.type, "other"), d.type, d.priority, d.lead_id, actor.id, d.due_date, Jsonb(extra), actor.id)).fetchone()["task_id"]
    _assign(conn, actor, tid, d.assignee_ids, d.lead_id, d.title)
    if d.type == "notice" and d.client_id and d.notice_no and d.authority:  # a notice also gets its own record
        conn.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"notice:{d.client_id}:{d.notice_no}",))  # the same notice is recorded once
        if conn.execute("SELECT 1 FROM notice_schema.notices WHERE tenant_id = %s AND organization_id = %s AND notice_no = %s AND NOT is_deleted", (actor.tenant_id, d.client_id, d.notice_no)).fetchone() is None:
            conn.execute("""INSERT INTO notice_schema.notices (tenant_id, organization_id, notice_no, notice_type, issuing_authority, notice_date, response_due_date, severity, status, assigned_to, workflow_stage, description, subject)
                            VALUES (%s,%s,%s,%s,%s,current_date,%s,%s,'open',%s,'received',%s,%s)""",
                         (actor.tenant_id, d.client_id, d.notice_no, (d.severity or "Other notice")[:50], d.authority, d.due_date, d.priority, d.lead_id, d.description, d.title))
    conn.execute("INSERT INTO workflow_schema.task_status_history (task_id, to_status, changed_by) VALUES (%s,'todo',%s)", (tid, actor.id))
    log_activity(conn, actor.tenant_id, actor.id, "task", tid, "create", None, {"title": d.title})
    return get_item(conn, actor, tid) if actor.role in LEADS or actor.id in d.assignee_ids else {"id": tid}


def update(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID, d) -> Dict[str, Any]:
    cur = get_item(conn, actor, task_id)
    ch = d.model_dump(exclude_unset=True, mode="json")
    lead = actor.role in LEADS
    if ch.get("queue") and ch["queue"] != cur["queue"]:
        if not lead and (ch["queue"] == "done" or cur["queue"] == "done"):
            raise HTTPException(403, "Only a CA can mark work as done or open it again")
        pct = {"todo": 0, "done": 100}.get(ch["queue"])
        conn.execute("""UPDATE workflow_schema.tasks SET status = %s, completion_percentage = COALESCE(%s, CASE WHEN completion_percentage = 100 THEN 90 ELSE completion_percentage END), updated_by = %s, updated_at = now(), row_version = row_version + 1,
                               completed_at = CASE WHEN %s = 'done' THEN now() END, completed_date = CASE WHEN %s = 'done' THEN current_date END WHERE task_id = %s""", (ch["queue"], pct, actor.id, ch["queue"], ch["queue"], task_id))
        conn.execute("INSERT INTO workflow_schema.task_status_history (task_id, from_status, to_status, changed_by) VALUES (%s,%s,%s,%s)", (task_id, cur["queue"], ch["queue"], actor.id))
        if ch["queue"] == "in_review":
            _action(conn, actor, task_id, cur["title"], "in_review", "Ready for review", None)
        if ch["queue"] == "done":
            conn.execute("UPDATE workflow_schema.pending_actions SET resolved_at = now(), resolved_by = %s, is_active = false WHERE task_id = %s AND action_type = 'in_review' AND resolved_at IS NULL", (actor.id, task_id))
    if ch.get("senior_review") and not lead:
        raise HTTPException(403, "Only a CA can do the final review")
    extra = {k: ch[k] for k in ("self_review", "senior_review", "reminders") if k in ch}
    if "senior_review" in extra:
        extra["reviewed_by"] = actor.full_name if extra["senior_review"] == "done" else None
    if extra:
        conn.execute("UPDATE workflow_schema.tasks SET workflow_data = COALESCE(workflow_data, '{}') || %s, updated_by = %s, updated_at = now() WHERE task_id = %s", (Jsonb(extra), actor.id, task_id))
    if "remarks" in ch or ch.get("progress") is not None:
        conn.execute("UPDATE workflow_schema.tasks SET remarks = COALESCE(%s, remarks), completion_percentage = COALESCE(%s, completion_percentage), updated_by = %s, updated_at = now() WHERE task_id = %s", (ch.get("remarks"), ch.get("progress"), actor.id, task_id))
    if d.assignee_ids is not None:
        if not lead:
            raise HTTPException(403, "Only a CA can give the work to someone else")
        if not d.assignee_ids or d.lead_id is None:
            raise HTTPException(422, "Choose the people and the lead")
        _assign(conn, actor, task_id, d.assignee_ids, d.lead_id, cur["title"])
    log_activity(conn, actor.tenant_id, actor.id, "task", task_id, "update", None, {k: str(v) for k, v in ch.items()})
    return detail(conn, actor, task_id)


# ---------------- requests to the CA ----------------
def list_actions(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    mine, p = ("", []) if actor.role in LEADS else (" AND a.requested_by = %s", [actor.id])
    return conn.execute("""SELECT a.action_id AS id, a.action_type AS type, a.task_id AS work_item_id, t.task_title AS work_item_title, COALESCE(o.trade_name, o.legal_name, t.workflow_data->>'client_name', 'Internal') AS client,
               u.full_name AS requested_by, v.full_name AS assigned_to, a.note, a.new_date, a.created_at
          FROM workflow_schema.pending_actions a JOIN workflow_schema.tasks t USING (task_id) LEFT JOIN core_schema.organizations o ON o.organization_id = t.organization_id
          LEFT JOIN core_schema.users u ON u.user_id = a.requested_by LEFT JOIN core_schema.users v ON v.user_id = a.assigned_to
         WHERE a.tenant_id = %s AND a.resolved_at IS NULL AND a.is_active AND NOT t.is_deleted""" + mine + " ORDER BY a.created_at DESC", [actor.tenant_id] + p).fetchall()


def _reviewer(conn, actor, task_id: UUID) -> Optional[UUID]:
    """The CA of this work: the CA who gave it, else the article's own CA."""
    r = conn.execute("""SELECT t.assigned_by, (SELECT reports_to FROM core_schema.users WHERE user_id = %s) AS ca, r.role_code FROM workflow_schema.tasks t LEFT JOIN core_schema.users u ON u.user_id = t.assigned_by
                         LEFT JOIN core_schema.roles r USING (role_id) WHERE t.task_id = %s""", (actor.id, task_id)).fetchone()
    return r["assigned_by"] if r["role_code"] in LEADS else r["ca"]


def _action(conn, actor, task_id: UUID, title: str, kind: str, note: Optional[str], new_date) -> None:
    to = _reviewer(conn, actor, task_id)
    if conn.execute("SELECT 1 FROM workflow_schema.pending_actions WHERE task_id = %s AND action_type = %s AND resolved_at IS NULL", (task_id, kind)).fetchone() and kind != "query":
        if kind == "extension_request":
            raise HTTPException(409, "A request for more time is already waiting")
        return
    conn.execute("INSERT INTO workflow_schema.pending_actions (tenant_id, action_type, task_id, requested_by, assigned_to, note, new_date) VALUES (%s,%s,%s,%s,%s,%s,%s)", (actor.tenant_id, kind, task_id, actor.id, to, note, new_date))
    if to and to != actor.id:
        label = {"in_review": "Ready for review", "extension_request": "More time requested", "query": "New query", "doc_request": "Documents requested"}[kind]
        alerts.create_alert(conn, actor.tenant_id, to, label, title, "info", "task", task_id)


def request_extension(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID, d) -> Dict[str, Any]:
    item = get_item(conn, actor, task_id)
    if item["due_date"] is None or d.new_date <= item["due_date"]:
        raise HTTPException(422, "The new date must be after the current due date")
    _action(conn, actor, task_id, item["title"], "extension_request", d.note, d.new_date)
    conn.execute("INSERT INTO workflow_schema.task_extension_requests (task_id, requested_by, original_due_date, proposed_due_date, reason, status) VALUES (%s,%s,%s,%s,%s,'pending')",
                 (task_id, actor.id, item["due_date"], d.new_date, d.note or "More time needed"))
    return detail(conn, actor, task_id)


def resolve_action(conn: psycopg.Connection, actor: CurrentUser, action_id: UUID, approve: bool) -> Dict[str, Any]:
    a = conn.execute("""SELECT a.*, t.task_title FROM workflow_schema.pending_actions a JOIN workflow_schema.tasks t USING (task_id)
                         WHERE a.action_id = %s AND a.tenant_id = %s AND a.resolved_at IS NULL FOR UPDATE OF a""", (action_id, actor.tenant_id)).fetchone()
    if a is None:
        raise HTTPException(404, "This request is already closed")
    conn.execute("UPDATE workflow_schema.pending_actions SET resolved_at = now(), resolved_by = %s, is_active = false, row_version = row_version + 1 WHERE action_id = %s", (actor.id, action_id))
    if a["action_type"] == "extension_request":
        conn.execute("UPDATE workflow_schema.task_extension_requests SET status = %s, resolved_by = %s, resolved_at = now() WHERE task_id = %s AND status = 'pending'", ("approved" if approve else "rejected", actor.id, a["task_id"]))
        if approve:
            conn.execute("UPDATE workflow_schema.tasks SET due_date = %s, updated_by = %s, updated_at = now(), row_version = row_version + 1 WHERE task_id = %s", (a["new_date"], actor.id, a["task_id"]))
        if a["requested_by"] and a["requested_by"] != actor.id:
            alerts.create_alert(conn, actor.tenant_id, a["requested_by"], "More time approved" if approve else "More time not approved", a["task_title"], "info", "task", a["task_id"])
    log_activity(conn, actor.tenant_id, actor.id, "task", a["task_id"], "update", None, {"closed_request": a["action_type"], "approved": approve})
    return {"ok": True}


# ---------------- comments, queries, reminders ----------------
def add_comment(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID, text: str) -> Dict[str, Any]:
    get_item(conn, actor, task_id)
    conn.execute("INSERT INTO workflow_schema.comments (tenant_id, entity_type, entity_id, user_id, content) VALUES (%s,'task',%s,%s,%s)", (actor.tenant_id, task_id, actor.id, text))
    return detail(conn, actor, task_id)


def raise_query(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID, text: str) -> Dict[str, Any]:
    item = get_item(conn, actor, task_id)
    conn.execute("INSERT INTO workflow_schema.queries (tenant_id, task_id, raised_by, assigned_to, question, status, raised_at) VALUES (%s,%s,%s,%s,%s,'open',now())", (actor.tenant_id, task_id, actor.id, _reviewer(conn, actor, task_id), text))
    _action(conn, actor, task_id, item["title"], "query", text, None)
    return detail(conn, actor, task_id)


def resolve_query(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID, query_id: UUID, answer: Optional[str]) -> Dict[str, Any]:
    get_item(conn, actor, task_id)
    q = conn.execute("UPDATE workflow_schema.queries SET status = 'resolved', response = COALESCE(%s, response), resolved_at = now(), row_version = row_version + 1 WHERE query_id = %s AND task_id = %s AND status = 'open' RETURNING question, raised_by",
                     (answer, query_id, task_id)).fetchone()
    if q is None:
        raise HTTPException(404, "This query is already closed")
    if conn.execute("SELECT 1 FROM workflow_schema.queries WHERE task_id = %s AND status = 'open'", (task_id,)).fetchone() is None:
        conn.execute("UPDATE workflow_schema.pending_actions SET resolved_at = now(), resolved_by = %s, is_active = false WHERE task_id = %s AND action_type = 'query' AND resolved_at IS NULL", (actor.id, task_id))
    if q["raised_by"] != actor.id:
        alerts.create_alert(conn, actor.tenant_id, q["raised_by"], "Your query was answered", q["question"], "info", "task", task_id)
    return detail(conn, actor, task_id)


def add_reminder(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID, at, note: Optional[str]) -> Dict[str, Any]:
    get_item(conn, actor, task_id)
    conn.execute("INSERT INTO workflow_schema.task_reminders (task_id, user_id, remind_at, note) VALUES (%s,%s,%s,%s)", (task_id, actor.id, at, note))
    return detail(conn, actor, task_id)


def deliver_reminders(conn: psycopg.Connection, actor: CurrentUser) -> None:
    """Turns reminders whose time has come into alerts. Called whenever the person's alerts are loaded."""
    for r in conn.execute("""UPDATE workflow_schema.task_reminders r SET is_sent = true FROM workflow_schema.tasks t WHERE t.task_id = r.task_id AND r.user_id = %s AND NOT r.is_sent AND r.remind_at <= now()
                              RETURNING r.task_id, t.task_title, r.note""", (actor.id,)).fetchall():
        alerts.create_alert(conn, actor.tenant_id, actor.id, f"Reminder: {r['task_title']}", r["note"] or "You asked to be reminded about this work", "info", "task", r["task_id"])

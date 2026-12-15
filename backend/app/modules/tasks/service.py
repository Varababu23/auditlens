from typing import Any, Dict, List
from uuid import UUID

import psycopg
from fastapi import HTTPException, status

from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.modules.alerts import service as alerts

PRIORITY_TO_DB = {1: "high", 2: "medium", 3: "low"}
PRIORITY_FROM_DB = {v: k for k, v in PRIORITY_TO_DB.items()}
PRIORITY_FROM_DB["critical"] = 1

_TASK_SQL = """
SELECT t.task_id AS id, t.tenant_id AS firm_id, t.organization_id AS client_id, t.assigned_by AS assigned_by_id,
       t.assigned_to AS assigned_to_id, t.task_title AS title, t.task_description AS description, t.task_type, t.status,
       t.priority AS _priority, t.due_date AS deadline, t.created_at, t.updated_at
  FROM workflow_schema.tasks t WHERE t.tenant_id = %s AND NOT t.is_deleted"""


def _shape(conn, rows: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    if not rows:
        return rows
    items = conn.execute(
        """SELECT r.task_id, i.item_id AS id, i.document_name AS name, i.description, i.is_required,
                  i.is_received AS is_uploaded, i.received_at AS uploaded_at
             FROM document_schema.document_requests r JOIN document_schema.document_request_items i ON i.request_id = r.request_id
            WHERE r.task_id = ANY(%s) AND NOT r.is_deleted ORDER BY i.created_at""", ([r["id"] for r in rows],)).fetchall()
    by_task: Dict[Any, list] = {}
    for i in items:
        tid = i.pop("task_id")
        for k in ("description", "uploaded_at"):
            if i.get(k) is None:
                i.pop(k)
        by_task.setdefault(tid, []).append(i)
    for r in rows:
        r["priority"] = PRIORITY_FROM_DB.get(r.pop("_priority"), 2)
        r["document_requests"] = by_task.get(r["id"], [])
        for k in ("description", "assigned_to_id", "assigned_by_id", "deadline", "client_id"):
            if r.get(k) is None:
                r.pop(k, None)
    return rows


def _scope(actor: CurrentUser):
    if actor.role == "client":
        return " AND t.organization_id IN (SELECT organization_id FROM core_schema.user_organizations WHERE user_id=%s AND NOT is_deleted)", [actor.id]
    return "", []


def list_tasks(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    extra, p = _scope(actor)
    return _shape(conn, conn.execute(_TASK_SQL + extra + " ORDER BY t.created_at DESC", [actor.tenant_id] + p).fetchall())


def get_task(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID) -> Dict[str, Any]:
    extra, p = _scope(actor)
    rows = conn.execute(_TASK_SQL + " AND t.task_id = %s" + extra, [actor.tenant_id, task_id] + p).fetchall()
    if not rows:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Task not found")
    return _shape(conn, rows)[0]


def _check_assignee(conn, tenant_id, uid):
    if uid and conn.execute("SELECT 1 FROM core_schema.users WHERE user_id=%s AND tenant_id=%s AND is_active AND NOT is_deleted", (uid, tenant_id)).fetchone() is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Assignee does not exist in this firm")


def _set_lead(conn, task_id, user_id, by):
    conn.execute("UPDATE workflow_schema.task_assignees SET removed_at=now() WHERE task_id=%s AND is_lead AND removed_at IS NULL", (task_id,))
    if user_id:
        conn.execute("UPDATE workflow_schema.task_assignees SET removed_at=now() WHERE task_id=%s AND user_id=%s AND removed_at IS NULL", (task_id, user_id))
        conn.execute("INSERT INTO workflow_schema.task_assignees (task_id, user_id, is_lead, assigned_by) VALUES (%s,%s,true,%s)", (task_id, user_id, by))


def create_task(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    if conn.execute("SELECT 1 FROM core_schema.organizations WHERE organization_id=%s AND tenant_id=%s AND NOT is_deleted", (d.client_id, actor.tenant_id)).fetchone() is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Client not found")
    _check_assignee(conn, actor.tenant_id, d.assigned_to_id)
    row = conn.execute(
        """INSERT INTO workflow_schema.tasks (tenant_id, organization_id, task_code, task_title, task_description, task_type, priority,
                  assigned_to, assigned_by, assigned_at, due_date, escalation_required, status, completion_percentage, is_active, created_by)
           VALUES (%s,%s, 'TSK-' || to_char(now(),'YYMMDD') || '-' || substr(replace(gen_random_uuid()::text,'-',''),1,8),
                   %s,%s,%s,%s,%s,%s, CASE WHEN %s::uuid IS NULL THEN NULL ELSE now() END, %s, false,'todo',0,true,%s) RETURNING task_id""",
        (actor.tenant_id, d.client_id, d.title, d.description, d.task_type, PRIORITY_TO_DB[d.priority],
         d.assigned_to_id, actor.id, d.assigned_to_id, d.deadline, actor.id)).fetchone()
    tid = row["task_id"]
    if d.assigned_to_id:
        _set_lead(conn, tid, d.assigned_to_id, actor.id)
        alerts.create_alert(conn, actor.tenant_id, d.assigned_to_id, "New task assigned", d.title, "info", "task", tid)
    if d.document_requests:
        req = conn.execute(
            """INSERT INTO document_schema.document_requests (tenant_id, organization_id, task_id, requested_by, title, due_date)
               VALUES (%s,%s,%s,%s,%s,%s) RETURNING request_id""", (actor.tenant_id, d.client_id, tid, actor.id, d.title, d.deadline)).fetchone()
        for r in d.document_requests:
            conn.execute("INSERT INTO document_schema.document_request_items (request_id, document_name, description, is_required) VALUES (%s,%s,%s,%s)",
                         (req["request_id"], r.name, r.description, r.is_required))
    log_activity(conn, actor.tenant_id, actor.id, "task", tid, "create", None, {"title": d.title})
    return get_task(conn, actor, tid)


def update_task(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID, d) -> Dict[str, Any]:
    before = get_task(conn, actor, task_id)
    ch = d.model_dump(exclude_unset=True)
    _check_assignee(conn, actor.tenant_id, ch.get("assigned_to_id"))
    cols = {"title": "task_title", "description": "task_description", "task_type": "task_type", "deadline": "due_date"}
    sets, vals = [], []
    for k, col in cols.items():
        if k in ch:
            sets.append(f"{col}=%s"); vals.append(ch[k])
    if ch.get("priority") is not None:
        sets.append("priority=%s"); vals.append(PRIORITY_TO_DB[ch["priority"]])
    if ch.get("status"):
        sets.append("status=%s"); vals.append(ch["status"])
        if ch["status"] == "done":
            sets += ["completed_at=now()", "completed_date=current_date", "completion_percentage=100"]
        elif before["status"] == "done":
            sets += ["completed_at=NULL", "completed_date=NULL"]
    if "assigned_to_id" in ch:
        sets += ["assigned_to=%s", "assigned_by=%s", "assigned_at=now()"]; vals += [ch["assigned_to_id"], actor.id]
    if sets:
        sets += ["updated_by=%s", "updated_at=now()", "row_version=row_version+1"]; vals.append(actor.id)
        conn.execute(f"UPDATE workflow_schema.tasks SET {', '.join(sets)} WHERE task_id=%s AND tenant_id=%s", vals + [task_id, actor.tenant_id])
        if "assigned_to_id" in ch:
            _set_lead(conn, task_id, ch["assigned_to_id"], actor.id)
            if ch["assigned_to_id"] and ch["assigned_to_id"] != actor.id:
                alerts.create_alert(conn, actor.tenant_id, ch["assigned_to_id"], "Task assigned to you", before["title"], "info", "task", task_id)
        if ch.get("status") and ch["status"] != before["status"]:
            conn.execute("INSERT INTO workflow_schema.task_status_history (task_id, from_status, to_status, changed_by) VALUES (%s,%s,%s,%s)",
                         (task_id, before["status"], ch["status"], actor.id))
        log_activity(conn, actor.tenant_id, actor.id, "task", task_id, "update", None, {k: str(v) for k, v in ch.items()})
    return get_task(conn, actor, task_id)


def mark_doc_uploaded(conn: psycopg.Connection, actor: CurrentUser, task_id: UUID, item_id: UUID) -> None:
    get_task(conn, actor, task_id)
    row = conn.execute(
        """UPDATE document_schema.document_request_items i SET is_received=true, received_at=now(), updated_at=now(), row_version=i.row_version+1
             FROM document_schema.document_requests r
            WHERE i.item_id=%s AND i.request_id=r.request_id AND r.task_id=%s AND r.tenant_id=%s RETURNING i.request_id""",
        (item_id, task_id, actor.tenant_id)).fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Document request not found")
    left = conn.execute("SELECT count(*) AS n FROM document_schema.document_request_items WHERE request_id=%s AND NOT is_received", (row["request_id"],)).fetchone()["n"]
    conn.execute("UPDATE document_schema.document_requests SET status=%s, updated_at=now() WHERE request_id=%s", ("complete" if left == 0 else "partial", row["request_id"]))

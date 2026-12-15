"""Papers the firm asks a client for. Each requested item is fulfilled by one uploaded document."""
from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException, status

from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.modules.alerts import service as alerts
from app.modules.documents import service as documents

_ITEM_SQL = """
SELECT i.item_id AS id, r.request_id, r.organization_id AS client_id, r.task_id, r.title AS related, i.document_name AS name, i.description,
       i.is_required, r.due_date, r.created_at, r.requested_by AS requested_by_id, u.full_name AS requested_by, ro.role_code AS requested_by_role,
       CASE WHEN i.is_received THEN 'received' WHEN r.due_date < current_date THEN 'overdue' ELSE 'pending' END AS status,
       i.received_at, d.document_id, d.original_file_name AS file_name, d.uploaded_by
  FROM document_schema.document_request_items i
  JOIN document_schema.document_requests r ON r.request_id = i.request_id
  LEFT JOIN core_schema.users u ON u.user_id = r.requested_by
  LEFT JOIN core_schema.roles ro ON ro.role_id = u.role_id
  LEFT JOIN document_schema.documents d ON d.document_id = i.document_id AND NOT d.is_deleted
 WHERE r.tenant_id = %(tid)s AND NOT r.is_deleted"""


def _scope(actor: CurrentUser) -> str:
    if actor.role != "client":
        return ""
    return """ AND r.organization_id IN (SELECT organization_id FROM core_schema.user_organizations WHERE user_id = %(me)s AND NOT is_deleted)"""


def list_items(conn: psycopg.Connection, actor: CurrentUser, client_id: Optional[UUID] = None, request_id: Optional[UUID] = None) -> List[Dict[str, Any]]:
    sql, p = _ITEM_SQL + _scope(actor), {"tid": actor.tenant_id, "me": actor.id, "client": client_id, "request": request_id}
    if client_id:
        sql += " AND r.organization_id = %(client)s"
    if request_id:
        sql += " AND r.request_id = %(request)s"
    rows = conn.execute(sql + " ORDER BY i.is_received, r.due_date NULLS LAST, r.created_at DESC, i.created_at LIMIT 1000", p).fetchall()
    return [{k: v for k, v in r.items() if v is not None} for r in rows]


def create_request(conn: psycopg.Connection, actor: CurrentUser, d) -> List[Dict[str, Any]]:
    if conn.execute("SELECT 1 FROM core_schema.organizations WHERE organization_id = %s AND tenant_id = %s AND NOT is_deleted", (d.client_id, actor.tenant_id)).fetchone() is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Client not found")
    rid = conn.execute(
        """INSERT INTO document_schema.document_requests (tenant_id, organization_id, requested_by, title, due_date)
           VALUES (%s,%s,%s,%s,%s) RETURNING request_id""", (actor.tenant_id, d.client_id, actor.id, d.title, d.due_date)).fetchone()["request_id"]
    for i in d.items:
        conn.execute("INSERT INTO document_schema.document_request_items (request_id, document_name, description, is_required) VALUES (%s,%s,%s,%s)",
                     (rid, i.name, i.description, i.is_required))
    for u in conn.execute(
            """SELECT u.user_id FROM core_schema.user_organizations uo JOIN core_schema.users u ON u.user_id = uo.user_id
                 JOIN core_schema.roles ro ON ro.role_id = u.role_id
                WHERE uo.organization_id = %s AND NOT uo.is_deleted AND ro.role_code = 'client' AND u.is_active AND NOT u.is_deleted""", (d.client_id,)).fetchall():
        alerts.create_alert(conn, actor.tenant_id, u["user_id"], "Documents requested", f"{d.title}: {len(d.items)} document(s)", "info", "document_request", rid)
    log_activity(conn, actor.tenant_id, actor.id, "document_request", rid, "create", None, {"title": d.title, "items": len(d.items)})
    return list_items(conn, actor, request_id=rid)


def attach_document(conn: psycopg.Connection, actor: CurrentUser, item_id: UUID, document_id: UUID) -> Dict[str, Any]:
    """Marks the item as received. The document must be an upload for this client's requests that the caller may see."""
    p = {"tid": actor.tenant_id, "me": actor.id, "item": item_id}
    item = conn.execute(
        """SELECT i.item_id, i.request_id, i.document_name, r.organization_id, r.requested_by FROM document_schema.document_request_items i
             JOIN document_schema.document_requests r ON r.request_id = i.request_id
            WHERE i.item_id = %(item)s AND r.tenant_id = %(tid)s AND NOT r.is_deleted""" + _scope(actor) + " FOR UPDATE OF r, i", p).fetchone()
    if item is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Document request not found")
    docs = documents.attachable(conn, actor, [document_id])
    if not docs or docs[0]["client_id"] != item["organization_id"] or docs[0]["category"] != "requested":
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "This document cannot be used for this request")
    conn.execute("""UPDATE document_schema.document_request_items SET document_id = %s, is_received = true, received_at = now(), updated_at = now(),
                           row_version = row_version + 1 WHERE item_id = %s""", (document_id, item_id))
    refresh_status(conn, item["request_id"])
    if item["requested_by"] and item["requested_by"] != actor.id:
        alerts.create_alert(conn, actor.tenant_id, item["requested_by"], "Document received", item["document_name"], "info", "document_request", item["request_id"])
    log_activity(conn, actor.tenant_id, actor.id, "document_request", item["request_id"], "update", None, {"received": item["document_name"]})
    return next(i for i in list_items(conn, actor, request_id=item["request_id"]) if i["id"] == item_id)


def refresh_status(conn: psycopg.Connection, request_id: UUID) -> None:
    conn.execute(
        """UPDATE document_schema.document_requests r SET updated_at = now(), row_version = r.row_version + 1,
                  status = CASE WHEN x.got = x.total THEN 'complete' WHEN x.got = 0 THEN 'pending' ELSE 'partial' END
             FROM (SELECT count(*) AS total, count(*) FILTER (WHERE is_received) AS got
                     FROM document_schema.document_request_items WHERE request_id = %(id)s) x
            WHERE r.request_id = %(id)s""", {"id": request_id})

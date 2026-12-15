from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException, status

from app.core.deps import CurrentUser

_SQL = """SELECT notification_id AS id, severity, COALESCE(subject, '') AS title, message_body AS message,
                 reference_entity AS entity_type, reference_id AS entity_id, is_read, created_at
            FROM workflow_schema.notifications
           WHERE tenant_id = %s AND user_id = %s AND NOT is_deleted"""


def _clean(r):
    for k in ("entity_type", "entity_id"):
        if r.get(k) is None:
            r.pop(k, None)
    return r


def list_alerts(conn: psycopg.Connection, actor: CurrentUser, unread_only: bool) -> List[Dict[str, Any]]:
    sql = _SQL + (" AND NOT is_read" if unread_only else "") + " ORDER BY created_at DESC LIMIT 200"
    return [_clean(r) for r in conn.execute(sql, (actor.tenant_id, actor.id)).fetchall()]


def mark_read(conn: psycopg.Connection, actor: CurrentUser, alert_id: UUID) -> None:
    n = conn.execute("UPDATE workflow_schema.notifications SET is_read=true, read_at=now(), updated_at=now() "
                     "WHERE notification_id=%s AND user_id=%s AND tenant_id=%s AND NOT is_deleted",
                     (alert_id, actor.id, actor.tenant_id)).rowcount
    if n == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Alert not found")


def mark_all_read(conn: psycopg.Connection, actor: CurrentUser) -> None:
    conn.execute("UPDATE workflow_schema.notifications SET is_read=true, read_at=now(), updated_at=now() "
                 "WHERE user_id=%s AND tenant_id=%s AND NOT is_read AND NOT is_deleted", (actor.id, actor.tenant_id))


def create_alert(conn: psycopg.Connection, tenant_id: UUID, user_id: UUID, title: str, message: str,
                 severity: str = "info", entity_type: Optional[str] = None, entity_id: Optional[UUID] = None) -> None:
    """Public service API for other modules (e.g. tasks) to raise an in-app alert."""
    conn.execute(
        """INSERT INTO workflow_schema.notifications (tenant_id, user_id, notification_type, channel, subject, message_body,
                  reference_entity, reference_id, delivery_status, retry_count, is_read, severity)
           VALUES (%s,%s,'alert','in_app',%s,%s,%s,%s,'delivered',0,false,%s)""",
        (tenant_id, user_id, title, message, entity_type, entity_id, severity))

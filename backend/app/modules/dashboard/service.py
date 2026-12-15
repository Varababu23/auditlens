from typing import Any, Dict

import psycopg

from app.core.deps import CurrentUser
from app.modules.alerts import service as alerts_service

_OPEN = "t.status NOT IN ('done','completed','cancelled')"


def get_dashboard(conn: psycopg.Connection, actor: CurrentUser) -> Dict[str, Any]:
    tid = actor.tenant_id
    if actor.role == "client":
        scope, params = " AND t.organization_id IN (SELECT organization_id FROM core_schema.user_organizations WHERE user_id=%s AND NOT is_deleted)", [actor.id]
        org_scope = " AND organization_id IN (SELECT organization_id FROM core_schema.user_organizations WHERE user_id=%s AND NOT is_deleted)"
    else:
        scope, params, org_scope = "", [], ""
    total_clients = conn.execute("SELECT count(*) AS n FROM core_schema.organizations WHERE tenant_id=%s AND is_active AND NOT is_deleted" + org_scope,
                                 [tid] + params).fetchone()["n"]
    active = conn.execute(f"SELECT count(*) AS n FROM workflow_schema.tasks t WHERE t.tenant_id=%s AND NOT t.is_deleted AND {_OPEN}" + scope, [tid] + params).fetchone()["n"]
    overdue = conn.execute(f"SELECT count(*) AS n FROM workflow_schema.tasks t WHERE t.tenant_id=%s AND NOT t.is_deleted AND {_OPEN} AND t.due_date < current_date" + scope,
                           [tid] + params).fetchone()["n"]
    mine = org_scope.replace("organization_id IN", "g.organization_id IN", 1)
    pending = conn.execute(f"""SELECT (SELECT count(*) FROM compliance_schema.gst_filings f JOIN compliance_schema.gst_registrations g USING (gst_registration_id)
                                        WHERE f.tenant_id=%s AND NOT f.is_deleted AND f.filing_status <> 'filed'{mine})
                                    + (SELECT count(*) FROM compliance_schema.tds_returns g WHERE g.tenant_id=%s AND g.status <> 'filed'{mine}) AS n""",
                           [tid] + params + [tid] + params).fetchone()["n"]
    upcoming = conn.execute(
        f"""SELECT t.task_id AS id, t.task_title AS title, t.due_date AS deadline, t.organization_id AS client_id, t.task_type
              FROM workflow_schema.tasks t WHERE t.tenant_id=%s AND NOT t.is_deleted AND {_OPEN} AND t.due_date IS NOT NULL AND t.due_date >= current_date""" + scope +
        " ORDER BY t.due_date LIMIT 5", [tid] + params).fetchall()
    for u in upcoming:
        if u["client_id"] is None:
            u.pop("client_id")
    return {
        "stats": {"total_clients": total_clients, "active_tasks": active, "pending_filings": pending, "overdue_count": overdue},
        "recent_alerts": alerts_service.list_alerts(conn, actor, False)[:5],
        "upcoming_deadlines": upcoming,
    }

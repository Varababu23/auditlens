import json
from typing import Any, Optional
from uuid import UUID

import psycopg


def log_activity(conn: psycopg.Connection, tenant_id: UUID, user_id: Optional[UUID], entity_type: str,
                 entity_id: UUID, action: str, old: Any = None, new: Any = None) -> None:
    conn.execute(
        """INSERT INTO security_schema.activity_logs (tenant_id, user_id, entity_type, entity_id, action, old_values, new_values)
           VALUES (%s,%s,%s,%s,%s,%s,%s)""",
        (tenant_id, user_id, entity_type, entity_id, action,
         json.dumps(old, default=str) if old is not None else None,
         json.dumps(new, default=str) if new is not None else None),
    )

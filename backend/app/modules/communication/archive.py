"""Chat messages as Parquet files in S3, for reports and long-term keeping. PostgreSQL stays the source of truth; nothing is removed from it.

One file per owner, financial year and run. The owner of a chat is the client in it; in a chat between staff, the person who started it.
A chat is stored once: the other person gets no copy. Every message is recorded in parquet_record_refs, so it is never exported twice."""
import hashlib
import io
from collections import defaultdict
from typing import Any, Dict, List, Tuple
from uuid import UUID

from app.core import db
from app.core.storage import s3
from app.core.storage.keys import messages_key

SCHEMA_VERSION = "2"
CONTENT_TYPE = "application/vnd.apache.parquet"
IS_EXPORT = "f.dataset_type = 'communication' AND f.financial_year IS NOT NULL AND NOT f.is_deleted"

# The year is the one in which the message was sent, in Indian time and by the firm's own table of years.
_NEW = f"""
SELECT m.message_id, m.tenant_id, y.year_code, CASE WHEN c.channel <> 'internal' THEN COALESCE(c.organization_id, cl.organization_id) END AS client_id,
       ow.user_id AS owner_id
  FROM communication_schema.messages m JOIN communication_schema.conversations c USING (conversation_id)
  LEFT JOIN communication_schema.conversation_participants ow ON ow.conversation_id = c.conversation_id AND ow.role = 'owner'
  LEFT JOIN core_schema.financial_years y ON y.tenant_id = m.tenant_id AND (m.sent_at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN y.starts_on AND y.ends_on
  LEFT JOIN LATERAL (SELECT uo.organization_id FROM communication_schema.conversation_participants p
                       JOIN core_schema.users u ON u.user_id = p.user_id JOIN core_schema.roles r ON r.role_id = u.role_id AND r.role_code = 'client'
                       JOIN core_schema.user_organizations uo ON uo.user_id = u.user_id AND NOT uo.is_deleted
                      WHERE p.conversation_id = c.conversation_id ORDER BY uo.is_primary DESC, uo.organization_id LIMIT 1) cl ON true
 WHERE c.status <> 'unassigned'  -- a message of an unknown sender waits until it is assigned to a client
   AND NOT EXISTS (SELECT 1 FROM document_schema.parquet_record_refs x JOIN document_schema.parquet_files f USING (parquet_file_id)
                    WHERE x.message_id = m.message_id AND {IS_EXPORT} AND f.storage_status IN ('pending', 'available'))
 ORDER BY m.sent_at, m.message_id"""

_ROWS = """
SELECT m.message_id::text, m.conversation_id::text, m.tenant_id::text, f.financial_year, f.organization_id::text AS client_id, m.sender_id::text,
       ro.role_code AS sender_role, (SELECT p.user_id::text FROM communication_schema.conversation_participants p
                                      WHERE p.conversation_id = m.conversation_id AND p.user_id IS DISTINCT FROM m.sender_id LIMIT 1) AS recipient_id,
       m.message_type, m.subject, m.content, m.sent_at,
       COALESCE((SELECT jsonb_agg(jsonb_build_object('document_id', a.document_id, 'file_name', a.file_name) ORDER BY a.attachment_id)
                   FROM communication_schema.message_attachments a WHERE a.message_id = m.message_id), '[]') AS attachments, f.schema_version
  FROM document_schema.parquet_record_refs x JOIN document_schema.parquet_files f USING (parquet_file_id)
  JOIN communication_schema.messages m ON m.message_id = x.message_id
  LEFT JOIN core_schema.users u ON u.user_id = m.sender_id LEFT JOIN core_schema.roles ro ON ro.role_id = u.role_id
 WHERE x.parquet_file_id = %s ORDER BY x.row_number"""


def file_bytes(conn, file_id: UUID) -> bytes:
    """The same rows always give the same file, so an interrupted run can simply be repeated."""
    import pyarrow as pa
    import pyarrow.parquet as pq
    text = [(n, pa.string()) for n in ("message_id", "conversation_id", "tenant_id", "financial_year", "client_id", "sender_id", "sender_role",
                                       "recipient_id", "message_type", "subject", "content")]
    schema = pa.schema(text + [("sent_at", pa.timestamp("us", tz="UTC")),
                               ("attachments", pa.list_(pa.struct([("document_id", pa.string()), ("file_name", pa.string())]))), ("schema_version", pa.string())])
    b = io.BytesIO()
    pq.write_table(pa.Table.from_pylist(conn.execute(_ROWS, (file_id,)).fetchall(), schema), b, compression="zstd")
    return b.getvalue()


def waiting(conn) -> Tuple[Dict[Tuple, List[UUID]], int]:
    """(messages not exported yet, per firm, year, client and person; messages whose date is in no financial year of the firm)"""
    groups, without_year = defaultdict(list), 0
    for r in conn.execute(_NEW).fetchall():
        if r["year_code"] is None:
            without_year += 1
        else:
            groups[(r["tenant_id"], r["year_code"], r["client_id"], None if r["client_id"] else r["owner_id"])].append(r["message_id"])
    return dict(groups), without_year


def _prepare(conn, group: Tuple, messages: List[UUID]) -> None:
    tenant_id, year, client_id, user_id = group
    region, bucket = s3.location()
    file_id = conn.execute("SELECT core_schema.next_id('document_schema.parquet_files_number'::regclass) AS id").fetchone()["id"]
    key = messages_key(conn, tenant_id, year, file_id, client_id=client_id, user_id=user_id)
    conn.execute("""INSERT INTO document_schema.parquet_files (parquet_file_id, tenant_id, dataset_type, storage_region, storage_bucket, storage_key, file_name, schema_version,
                           record_count, period_from, period_to, storage_status, financial_year, organization_id, owner_user_id)
                    SELECT %s, %s, 'communication', %s, %s, %s, %s, %s, count(*), min(sent_at), max(sent_at), 'pending', %s, %s, %s
                      FROM communication_schema.messages WHERE message_id = ANY(%s)""",
                 (file_id, tenant_id, region, bucket, key, key.rsplit("/", 1)[1], SCHEMA_VERSION, year, client_id, user_id, messages))
    with conn.cursor() as cur:
        cur.executemany("INSERT INTO document_schema.parquet_record_refs (tenant_id, parquet_file_id, message_id, row_number) VALUES (%s,%s,%s,%s)",
                        [(tenant_id, file_id, m, i) for i, m in enumerate(messages)])


def _finish(f: Dict[str, Any]) -> str:
    with db.tx() as conn:
        data = file_bytes(conn, f["parquet_file_id"])
    sha, key = hashlib.sha256(data).hexdigest(), f["storage_key"]
    try:
        version = s3.store(key, io.BytesIO(data), sha, CONTENT_TYPE)
    except s3.KeyTaken:  # a file of an older database, for example after restoring a backup: keep both
        key = f"{key[:-len('.parquet')]}-{sha[:12]}.parquet"
        version = s3.store(key, io.BytesIO(data), sha, CONTENT_TYPE)
    with db.tx() as conn:
        conn.execute("""UPDATE document_schema.parquet_files SET storage_status = 'available', storage_key = %s, file_name = %s, storage_version_id = %s, file_size_bytes = %s,
                               checksum_sha256 = %s, updated_at = now(), row_version = row_version + 1 WHERE parquet_file_id = %s""",
                     (key, key.rsplit("/", 1)[1], version, len(data), sha, f["parquet_file_id"]))
    return key


def export() -> List[str]:
    """Saves everything that is not exported yet. If it is interrupted, running it again finishes the files that were started."""
    with db.tx() as lock:  # held until the end: two exports never run together
        if not lock.execute("SELECT pg_try_advisory_xact_lock(hashtextextended('export_messages', 0)) AS ok").fetchone()["ok"]:
            raise RuntimeError("Another export is running")
        with db.tx() as conn:
            for group, messages in waiting(conn)[0].items():
                _prepare(conn, group, messages)
        with db.tx() as conn:
            started = conn.execute(f"SELECT * FROM document_schema.parquet_files f WHERE {IS_EXPORT} AND f.storage_status = 'pending' ORDER BY f.parquet_file_id").fetchall()
        return [_finish(f) for f in started]

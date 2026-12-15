"""Files: start upload -> browser sends it straight to S3 -> complete (checked, then moved into place) -> download.
Each step uses short database transactions; none is held open while talking to S3."""
from typing import Any, Dict, List, Optional, Tuple
from uuid import UUID

import psycopg
from fastapi import HTTPException, status

from app.core import db, financial_years
from app.core.deps import require_right
from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.core.storage import policies, s3
from app.core.storage.keys import document_folder, document_key, incoming_key, key_after

_DOC_SQL = """
SELECT d.document_id AS id, d.tenant_id AS firm_id, d.owner_scope, d.organization_id AS client_id, d.owner_user_id, d.module,
       d.document_category AS category, d.document_name AS name, d.original_file_name, d.file_name, d.mime_type, d.file_size_bytes,
       d.document_type, d.financial_year, d.upload_status, d.upload_error, d.is_locked, d.checksum_sha256, d.uploaded_by, d.uploaded_at,
       d.document_status = 'verified' AS is_verified, COALESCE(o.trade_name, o.legal_name) AS client_name, u.full_name AS uploaded_by_name,
       r.role_code AS uploaded_by_role,
       (SELECT q.title FROM document_schema.document_request_items i JOIN document_schema.document_requests q ON q.request_id = i.request_id
         WHERE i.document_id = d.document_id AND NOT q.is_deleted ORDER BY i.received_at DESC LIMIT 1) AS related
  FROM document_schema.documents d
  LEFT JOIN core_schema.organizations o ON o.organization_id = d.organization_id
  LEFT JOIN core_schema.users u ON u.user_id = d.uploaded_by
  LEFT JOIN core_schema.roles r ON r.role_id = u.role_id
 WHERE d.tenant_id = %(tid)s AND NOT d.is_deleted"""

_CHECK_TIMEOUT = "5 minutes"  # a check interrupted by a crash may be started again after this


def _error(code: int, message: str) -> HTTPException:
    return HTTPException(code, message)


# ---------------- who may see what ----------------
def _visible(actor: CurrentUser) -> Tuple[str, Dict[str, Any]]:
    """Every read goes through this. Nothing is visible unless a rule below allows it."""
    p = {"tid": actor.tenant_id, "me": actor.id, "kinds": policies.viewable_by(actor.role)}
    by_role = "d.module || '/' || d.document_category = ANY(%(kinds)s)"
    in_my_chat = """EXISTS (SELECT 1 FROM communication_schema.message_attachments a
                              JOIN communication_schema.messages m ON m.message_id = a.message_id
                              JOIN communication_schema.conversation_participants cp ON cp.conversation_id = m.conversation_id
                             WHERE a.document_id = d.document_id AND a.tenant_id = d.tenant_id AND cp.user_id = %(me)s)"""
    if actor.role == "client":
        mine = """(d.owner_scope = 'client' AND d.organization_id IN (SELECT organization_id FROM core_schema.user_organizations
                                                                       WHERE user_id = %(me)s AND NOT is_deleted))"""
        rule = f"({mine} AND ({by_role} OR d.uploaded_by = %(me)s)) OR {in_my_chat}"
    else:
        rule = f"{by_role} OR d.uploaded_by = %(me)s OR d.owner_user_id = %(me)s OR {in_my_chat}"
        if actor.role == "super_admin":
            rule += " OR (d.module = 'staff')"
    return f" AND ({rule})", p


def _clean(r: Dict[str, Any]) -> Dict[str, Any]:
    return {k: v for k, v in r.items() if v is not None}


def get_document(conn: psycopg.Connection, actor: CurrentUser, doc_id: UUID) -> Dict[str, Any]:
    rule, p = _visible(actor)
    row = conn.execute(_DOC_SQL + " AND d.document_id = %(id)s" + rule, {**p, "id": doc_id}).fetchone()
    if row is None:
        raise _error(status.HTTP_404_NOT_FOUND, "Document not found")
    return _clean(row)


def list_documents(conn: psycopg.Connection, actor: CurrentUser, client_id: Optional[UUID], module: Optional[str],
                   category: Optional[str]) -> List[Dict[str, Any]]:
    rule, p = _visible(actor)
    sql = _DOC_SQL + rule + " AND d.upload_status = 'available'" + (" AND d.module <> 'profile'" if module is None else "")  # photos are not papers
    for column, name, value in (("organization_id", "client", client_id), ("module", "module", module), ("document_category", "category", category)):
        if value is not None:
            sql += f" AND d.{column} = %({name})s"
            p[name] = value
    rows = [_clean(r) for r in conn.execute(sql + " ORDER BY d.uploaded_at DESC LIMIT 500", p).fetchall()]
    if actor.role != "client":
        _add_shared(conn, rows)
    return rows


def _add_shared(conn: psycopg.Connection, rows: List[Dict[str, Any]]) -> None:
    """shared_at / shared_seen: when staff sent the document to a client in a chat, and whether it was read."""
    shared = {r.pop("document_id"): r for r in conn.execute(
        """SELECT a.document_id, max(m.sent_at) AS shared_at, bool_or(m.is_read) AS shared_seen
             FROM communication_schema.message_attachments a
             JOIN communication_schema.messages m ON m.message_id = a.message_id
             JOIN communication_schema.conversation_participants cp ON cp.conversation_id = m.conversation_id AND cp.user_id <> m.sender_id
             JOIN core_schema.users u ON u.user_id = cp.user_id
             JOIN core_schema.roles r ON r.role_id = u.role_id AND r.role_code = 'client'
            WHERE a.document_id = ANY(%s) GROUP BY a.document_id""", ([r["id"] for r in rows],)).fetchall()}
    for r in rows:
        r.update(shared.get(r["id"], {}))


def attachable(conn: psycopg.Connection, actor: CurrentUser, doc_ids: List[UUID]) -> List[Dict[str, Any]]:
    """For other modules: the given documents this user may see and that are ready to use."""
    if not doc_ids:
        return []
    rule, p = _visible(actor)
    return conn.execute(_DOC_SQL + " AND d.document_id = ANY(%(ids)s) AND d.upload_status = 'available'" + rule, {**p, "ids": doc_ids}).fetchall()


def _changeable(conn: psycopg.Connection, actor: CurrentUser, doc_id: UUID) -> Dict[str, Any]:
    """A document this user may replace or delete. Locks the row."""
    conn.execute("SELECT 1 FROM document_schema.documents WHERE document_id = %s AND tenant_id = %s FOR UPDATE", (doc_id, actor.tenant_id))
    doc = get_document(conn, actor, doc_id)
    policy = policies.POLICIES.get((doc["module"], doc["category"]))
    own = doc["uploaded_by"] == actor.id
    shared_kind = policy is not None and bool(policy.view_roles)  # chat and personal files belong to their uploader/owner
    allowed = policy is not None and actor.role in policy.upload_roles and (
        own or (shared_kind and not policy.personal and actor.role != "client") or doc.get("owner_user_id") == actor.id)
    if not allowed and not (actor.role == "super_admin" and doc["module"] == "staff"):
        raise _error(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
    if doc["is_locked"]:
        raise _error(status.HTTP_409_CONFLICT, "This document is locked")
    financial_years.require_open(conn, actor.tenant_id, doc.get("financial_year"))
    return doc


# ---------------- upload ----------------
def _location() -> Tuple[str, str]:
    try:
        return s3.location()
    except s3.StorageNotConfigured:
        raise _error(status.HTTP_503_SERVICE_UNAVAILABLE, "File storage is not configured (AWS_REGION / AWS_STORAGE_BUCKET_NAME)")


def _unavailable() -> HTTPException:
    return _error(status.HTTP_503_SERVICE_UNAVAILABLE, "File storage is temporarily unavailable. Please try again.")


def _check_file(policy: policies.Policy, file_name: str, size: int) -> str:
    ext = policies.extension_of(file_name)
    if ext not in policy.extensions:
        raise _error(status.HTTP_422_UNPROCESSABLE_ENTITY, f"This file type is not allowed here. Allowed: {', '.join(sorted(policy.extensions))}")
    if size > policy.max_bytes:
        raise _error(status.HTTP_422_UNPROCESSABLE_ENTITY, f"The file is too large. The limit is {policy.max_bytes // policies.MB} MB")
    return ext


def _check_owner(conn: psycopg.Connection, actor: CurrentUser, d) -> Tuple[Optional[UUID], Optional[UUID]]:
    if d.owner_scope == "client":
        if d.client_id is None:
            raise _error(status.HTTP_422_UNPROCESSABLE_ENTITY, "client_id is required")
        sql = "SELECT 1 FROM core_schema.organizations o WHERE o.organization_id = %s AND o.tenant_id = %s AND NOT o.is_deleted"
        params: List[Any] = [d.client_id, actor.tenant_id]
        if actor.role == "client":
            sql += " AND EXISTS (SELECT 1 FROM core_schema.user_organizations uo WHERE uo.organization_id = o.organization_id AND uo.user_id = %s AND NOT uo.is_deleted)"
            params.append(actor.id)
        if conn.execute(sql, params).fetchone() is None:
            raise _error(status.HTTP_404_NOT_FOUND, "Client not found")
        return d.client_id, None
    if actor.role == "client":
        raise _error(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
    if d.client_id is not None:
        raise _error(status.HTTP_422_UNPROCESSABLE_ENTITY, "client_id is only for client files")
    return None, (actor.id if d.owner_scope == "staff" else None)


def _new_id(conn: psycopg.Connection, counter: str) -> UUID:
    return conn.execute("SELECT core_schema.next_id(%s::regclass) AS id", (counter,)).fetchone()["id"]


def _link(version_id: UUID, ext: str, policy: policies.Policy) -> Dict[str, Any]:
    try:
        return s3.upload_link(incoming_key(version_id), policies.MIME[ext], policy.max_bytes)
    except s3.StorageError:
        raise _unavailable()


def _insert_version(conn: psycopg.Connection, actor: CurrentUser, doc_id: UUID, version_id: UUID, number: int, file_name: str, key: str,
                    size: int, region: str, bucket: str, summary: Optional[str] = None) -> None:
    conn.execute(
        """INSERT INTO document_schema.document_versions (version_id, tenant_id, document_id, version_number, file_name, file_path, file_size_bytes,
                  change_summary, uploaded_by, uploaded_at, approval_status, storage_provider, storage_region, storage_bucket, upload_status, created_by)
           VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,now(),'not_required','s3',%s,%s,'pending',%s)""",
        (version_id, actor.tenant_id, doc_id, number, file_name, key, size, summary, actor.id, region, bucket, actor.id))


def start_upload(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    policy = policies.POLICIES.get((d.module, d.category))
    if policy is None or d.owner_scope not in policy.scopes:
        raise _error(status.HTTP_422_UNPROCESSABLE_ENTITY, "Unknown module, category or owner for this upload")
    if actor.role not in policy.upload_roles:
        raise _error(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
    if d.module == "general":  # a file added on the Documents screen
        require_right(conn, actor, "documents", "create")
    ext = _check_file(policy, d.file_name, d.file_size_bytes)
    client_id, owner_id = _check_owner(conn, actor, d)
    if d.module == "profile" and client_id and actor.role == "article":
        raise _error(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
    year = None if policy.year == "never" else d.financial_year or (financial_years.current(conn, actor.tenant_id) if policy.year == "current" else None)
    financial_years.require_open(conn, actor.tenant_id, year)
    region, bucket = _location()
    doc_id, version_id = _new_id(conn, "document_schema.documents_number"), _new_id(conn, "document_schema.document_versions_number")
    folder = document_folder(conn, tenant_id=actor.tenant_id, owner_scope=d.owner_scope, module=d.module, firm_folder=policy.firm_folder, document_type=d.document_type,
                             financial_year=year, client_id=client_id, user_id=owner_id, uploader=actor.id)
    key = document_key(conn, folder, d.file_name, ext)
    conn.execute(
        """INSERT INTO document_schema.documents
             (document_id, tenant_id, organization_id, owner_scope, owner_user_id, module, document_category, document_code, document_name,
              document_type, financial_year, file_name, original_file_name, file_path, file_extension, mime_type, file_size_bytes,
              uploaded_by, uploaded_at, document_status, upload_status, is_locked, storage_provider, storage_region, storage_bucket, created_by)
           VALUES (%s,%s,%s,%s,%s,%s,%s, 'DOC-' || to_char(now(),'YYMMDD') || '-' || %s, %s,%s,%s,%s,%s,%s,%s,%s,%s,%s, now(),
                   'uploaded','pending',false,'s3',%s,%s,%s)""",
        (doc_id, actor.tenant_id, client_id, d.owner_scope, owner_id, d.module, d.category, doc_id.hex[-12:], d.name or d.file_name,
         d.document_type or d.category, year, key.rsplit("/", 1)[1], d.file_name, key, ext, policies.MIME[ext], d.file_size_bytes,
         actor.id, region, bucket, actor.id))
    _insert_version(conn, actor, doc_id, version_id, 1, d.file_name, key, d.file_size_bytes, region, bucket)
    return {"document_id": doc_id, "version": 1, "upload": _link(version_id, ext, policy)}


def start_version(conn: psycopg.Connection, actor: CurrentUser, doc_id: UUID, d) -> Dict[str, Any]:
    """Replacing a file adds a version. The current file stays in use until the new one has passed its checks."""
    doc = _changeable(conn, actor, doc_id)
    if doc["module"] == "general":
        require_right(conn, actor, "documents", "edit")
    if doc["upload_status"] != "available":
        raise _error(status.HTTP_409_CONFLICT, "This document has no finished upload to replace")
    policy = policies.POLICIES[(doc["module"], doc["category"])]
    ext = _check_file(policy, d.file_name, d.file_size_bytes)
    region, bucket = _location()
    # an unfinished earlier replacement is given up
    conn.execute("""UPDATE document_schema.document_versions SET upload_status = 'failed', updated_at = now()
                     WHERE document_id = %s AND upload_status IN ('pending','scanning')""", (doc_id,))
    number = conn.execute("SELECT max(version_number) + 1 AS n FROM document_schema.document_versions WHERE document_id = %s", (doc_id,)).fetchone()["n"]
    version_id = _new_id(conn, "document_schema.document_versions_number")
    first = conn.execute("SELECT file_path FROM document_schema.document_versions WHERE document_id = %s ORDER BY version_number LIMIT 1", (doc_id,)).fetchone()
    key = document_key(conn, first["file_path"].rsplit("/", 1)[0], d.file_name, ext)  # the same folder, the next number
    _insert_version(conn, actor, doc_id, version_id, number, d.file_name, key, d.file_size_bytes, region, bucket, d.change_summary)
    return {"document_id": doc_id, "version": number, "upload": _link(version_id, ext, policy)}


def _claim(actor: CurrentUser, doc_id: UUID) -> Tuple[Dict[str, Any], Optional[Dict[str, Any]]]:
    """Marks the unfinished version as being checked, so that two requests never process it together."""
    with db.tx() as conn:
        conn.execute("SELECT 1 FROM document_schema.documents WHERE document_id = %s AND tenant_id = %s FOR UPDATE", (doc_id, actor.tenant_id))
        doc = get_document(conn, actor, doc_id)
        v = conn.execute(
            f"""SELECT version_id, version_number, file_name, file_path, upload_status, uploaded_by,
                       updated_at < now() - interval '{_CHECK_TIMEOUT}' AS stale
                  FROM document_schema.document_versions
                 WHERE document_id = %s AND upload_status IN ('pending','scanning') ORDER BY version_number DESC LIMIT 1""", (doc_id,)).fetchone()
        if v is None:
            if doc["upload_status"] != "available":
                raise _error(status.HTTP_409_CONFLICT, doc.get("upload_error") or "This upload did not finish. Please upload the file again.")
            return doc, None  # already finished: repeating the call is harmless
        if v["uploaded_by"] != actor.id:
            raise _error(status.HTTP_403_FORBIDDEN, "Only the person who started this upload can finish it")
        if v["upload_status"] == "scanning" and not v["stale"]:
            raise _error(status.HTTP_409_CONFLICT, "This file is already being checked")
        financial_years.require_open(conn, actor.tenant_id, doc.get("financial_year"))  # it may have been closed since the upload was started
        _set_version(conn, v, doc_id, "scanning")
        return doc, v


def _set_version(conn: psycopg.Connection, v: Dict[str, Any], doc_id: UUID, state: str, error: Optional[str] = None) -> None:
    conn.execute("UPDATE document_schema.document_versions SET upload_status = %s, updated_at = now(), row_version = row_version + 1 WHERE version_id = %s",
                 (state, v["version_id"]))
    if v["version_number"] == 1:  # a failed replacement must not affect the current file
        conn.execute("UPDATE document_schema.documents SET upload_status = %s, upload_error = %s, updated_at = now() WHERE document_id = %s", (state, error, doc_id))


def _store(v: Dict[str, Any], doc_id: UUID, f, checksum: str, content_type: str) -> Optional[str]:
    """Saves the checked file. A file the database does not know (after restoring a backup, for example) is never written over: the next number is taken."""
    for attempt in range(50):
        try:
            return s3.store(v["file_path"], f, checksum, content_type)
        except s3.KeyTaken:
            if attempt == 49:
                raise
            with db.tx() as conn:
                old, v["file_path"] = v["file_path"], key_after(conn, v["file_path"])
                conn.execute("UPDATE document_schema.document_versions SET file_path = %s WHERE version_id = %s", (v["file_path"], v["version_id"]))
                conn.execute("UPDATE document_schema.documents SET file_path = %s, file_name = %s WHERE document_id = %s AND file_path = %s",
                             (v["file_path"], v["file_path"].rsplit("/", 1)[1], doc_id, old))


def complete_upload(actor: CurrentUser, doc_id: UUID) -> Dict[str, Any]:
    _location()
    doc, v = _claim(actor, doc_id)
    if v is None:
        return doc
    policy = policies.POLICIES[(doc["module"], doc["category"])]
    ext = policies.extension_of(v["file_name"])
    source = incoming_key(v["version_id"])

    def release() -> None:  # back to "pending", so the user can simply try again
        with db.tx() as conn:
            _set_version(conn, v, doc_id, "pending")

    try:
        size = s3.size_of(source)
        if size is None:
            release()
            raise _error(status.HTTP_409_CONFLICT, "The file has not been received yet")
        problem = f"The file is too large. The limit is {policy.max_bytes // policies.MB} MB" if size > policy.max_bytes else None
        if problem is None:
            with s3.fetch(source) as (f, checksum):
                problem = policies.content_problem(ext, f)
                if problem is None:
                    size = f.seek(0, 2)
                    s3_version = _store(v, doc_id, f, checksum, policies.MIME[ext])
    except s3.StorageError:
        release()
        raise _unavailable()

    if problem is not None:
        with db.tx() as conn:
            _set_version(conn, v, doc_id, "rejected", problem)
            log_activity(conn, actor.tenant_id, actor.id, "document", doc_id, "status_change", None, {"upload": "rejected", "reason": problem})
        s3.discard(source)
        raise _error(status.HTTP_422_UNPROCESSABLE_ENTITY, problem)

    with db.tx() as conn:
        done = conn.execute("""UPDATE document_schema.document_versions SET upload_status = 'available', file_size_bytes = %s, checksum_sha256 = %s,
                                      storage_version_id = %s, updated_at = now(), row_version = row_version + 1
                                WHERE version_id = %s AND upload_status = 'scanning'""",
                            (size, checksum, s3_version, v["version_id"])).rowcount
        if done == 0:  # a newer replacement was started meanwhile: it wins
            raise _error(status.HTTP_409_CONFLICT, "A newer version of this file is being uploaded")
        conn.execute("""UPDATE document_schema.documents d SET upload_status = 'available', upload_error = NULL, document_status = 'uploaded', file_path = dv.file_path,
                               file_name = %s, original_file_name = dv.file_name, file_extension = %s, mime_type = %s, file_size_bytes = dv.file_size_bytes,
                               checksum_sha256 = dv.checksum_sha256, storage_version_id = dv.storage_version_id, storage_region = dv.storage_region,
                               storage_bucket = dv.storage_bucket, updated_by = %s, updated_at = now(), row_version = d.row_version + 1
                          FROM document_schema.document_versions dv WHERE dv.version_id = %s AND d.document_id = dv.document_id""",
                     (v["file_path"].rsplit("/", 1)[1], ext, policies.MIME[ext], actor.id, v["version_id"]))
        log_activity(conn, actor.tenant_id, actor.id, "document", doc_id, "create" if v["version_number"] == 1 else "update", None,
                     {"file": v["file_name"], "version": v["version_number"]})
        result = get_document(conn, actor, doc_id)
        rule, p = _visible(actor)
        same = conn.execute(_DOC_SQL + rule + """ AND d.checksum_sha256 = %(sha)s AND d.document_id <> %(id)s AND d.upload_status = 'available'
                              AND d.organization_id IS NOT DISTINCT FROM %(org)s LIMIT 1""",
                            {**p, "sha": checksum, "id": doc_id, "org": doc.get("client_id")}).fetchone()
        if same:
            result["duplicate_of"] = {"id": same["id"], "name": same["name"]}  # a hint for the screen, not an error
    s3.discard(source)
    return result


# ---------------- versions, download, delete ----------------
def list_versions(conn: psycopg.Connection, actor: CurrentUser, doc_id: UUID) -> List[Dict[str, Any]]:
    get_document(conn, actor, doc_id)
    return [_clean(r) for r in conn.execute(
        """SELECT version_number AS version, file_name, file_size_bytes, change_summary, checksum_sha256, uploaded_by, uploaded_at
             FROM document_schema.document_versions WHERE document_id = %s AND upload_status = 'available' AND NOT is_deleted
            ORDER BY version_number DESC""", (doc_id,)).fetchall()]


def download_url(conn: psycopg.Connection, actor: CurrentUser, doc_id: UUID, version: Optional[int]) -> Dict[str, Any]:
    _location()
    doc = get_document(conn, actor, doc_id)
    if doc["upload_status"] != "available":
        raise _error(status.HTTP_409_CONFLICT, "This file is not ready to download")
    if version is not None and actor.role == "client":
        raise _error(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
    row = conn.execute(
        """SELECT v.storage_bucket, v.file_path, v.file_name FROM document_schema.document_versions v
             JOIN document_schema.documents d ON d.document_id = v.document_id
            WHERE v.document_id = %s AND v.upload_status = 'available' AND v.purged_at IS NULL
              AND CASE WHEN %s::int IS NULL THEN v.file_path = d.file_path ELSE v.version_number = %s::int END""",
        (doc_id, version, version)).fetchone()
    if row is None or row["storage_bucket"] is None:  # sample records have no stored file
        raise _error(status.HTTP_404_NOT_FOUND, "No file is stored for this document")
    log_activity(conn, actor.tenant_id, actor.id, "document", doc_id, "view", None, {"download": row["file_name"]})
    try:
        return s3.download_link(row["storage_bucket"], row["file_path"], row["file_path"].rsplit("/", 1)[1], policies.MIME[policies.extension_of(row["file_name"])])
    except s3.StorageError:
        raise _unavailable()


def set_verified(conn: psycopg.Connection, actor: CurrentUser, doc_id: UUID, verified: bool) -> Dict[str, Any]:
    doc = get_document(conn, actor, doc_id)
    require_right(conn, actor, "documents", "edit")
    if doc["upload_status"] != "available" or doc["owner_scope"] != "client":
        raise _error(status.HTTP_409_CONFLICT, "Only finished client documents can be verified")
    financial_years.require_open(conn, actor.tenant_id, doc.get("financial_year"))
    conn.execute("UPDATE document_schema.documents SET document_status = %s, updated_by = %s, updated_at = now(), row_version = row_version + 1 WHERE document_id = %s",
                 ("verified" if verified else "uploaded", actor.id, doc_id))
    log_activity(conn, actor.tenant_id, actor.id, "document", doc_id, "status_change", None, {"verified": verified})
    return get_document(conn, actor, doc_id)


def delete_document(conn: psycopg.Connection, actor: CurrentUser, doc_id: UUID) -> None:
    """Soft delete only (decision D15). The S3 object stays until its retention date."""
    doc = _changeable(conn, actor, doc_id)
    if doc["module"] not in ("communication", "profile"):  # own chat files and photos stay the person's own
        require_right(conn, actor, "documents", "delete")
    conn.execute("UPDATE document_schema.documents SET is_deleted = true, deleted_at = now(), updated_by = %s, updated_at = now() WHERE document_id = %s AND tenant_id = %s",
                 (actor.id, doc_id, actor.tenant_id))
    # a request this file answered is open again
    for r in conn.execute("""UPDATE document_schema.document_request_items SET document_id = NULL, is_received = false, received_at = NULL, updated_at = now()
                              WHERE document_id = %s RETURNING request_id""", (doc_id,)).fetchall():
        conn.execute("""UPDATE document_schema.document_requests SET updated_at = now(), status = CASE WHEN EXISTS
                          (SELECT 1 FROM document_schema.document_request_items WHERE request_id = %(id)s AND is_received) THEN 'partial' ELSE 'pending' END
                         WHERE request_id = %(id)s""", {"id": r["request_id"]})
    log_activity(conn, actor.tenant_id, actor.id, "document", doc_id, "delete")

"""Builds every S3 object key. No other code may write a path.

  AuditLens/{Firm}_{id}/FY_2026_2027/{super_admin|admins|articles|clients}/{Name}_{id}/
        documents/{gst|tds|audit|...}/{file}_{number}.{ext}        communication/documents/{file}_{number}.{ext}
        communication/parquet/messages/part-{number}.parquet       firm_documents/{templates|checklists}/... (super_admin only)
  AuditLens/{Firm}_{id}/common/...                                 the same, for files that belong to no year, and profile_images/

A folder name is made at the first upload and saved (storage_folder), so a new name never makes a second folder. The role in the path is
the role at the time of the upload. Access is decided by the database only, never by the path. Layout: docs/AuditLens_S3_Storage_Plan.md"""
import hashlib
import hmac
import re
import unicodedata
from typing import Optional
from uuid import UUID

from fastapi import HTTPException

from app.core.config import get_settings

ROOT = "AuditLens"
ROLE_FOLDER = {"super_admin": "super_admin", "admin": "admins", "article": "articles", "client": "clients"}
MODULE_FOLDER = {"gst": "gst", "tds": "tds", "audit": "audit", "notices": "notices", "onboarding": "registration"}
TYPE_FOLDER = {"gst": "gst", "tds": "tds", "audit": "audit", "notice": "notices", "notices": "notices", "legal": "legal", "financials": "financials",
               "registration_certificate": "registration"}  # anything else: general


def clean(text: Optional[str], limit: int = 60) -> str:
    """Plain letters, numbers and _ only: safe in a path, in a link and on every computer."""
    plain = unicodedata.normalize("NFKD", text or "").encode("ascii", "ignore").decode()
    return re.sub(r"[^A-Za-z0-9]+", "_", plain).strip("_")[:limit].strip("_")


def _number(row_id: UUID) -> str:
    """12 for 00000000-0000-0000-0000-000000000012 (the ids are written as decimal numbers)."""
    return str(int(row_id.hex)) if re.fullmatch(r"0{20}\d{12}", row_id.hex) else row_id.hex


_SAVED = {"tenants": ("tenant_id", "company_name", "Firm"), "users": ("user_id", "full_name", "User"),
          "organizations": ("organization_id", "COALESCE(NULLIF(trade_name, ''), legal_name)", "Client")}


def _folder(conn, table: str, row_id: UUID) -> str:
    """Priya_Sharma_2: made once, then always the saved one."""
    id_column, name, empty = _SAVED[table]
    r = conn.execute(f"SELECT storage_folder, {name} AS name FROM core_schema.{table} WHERE {id_column} = %s", (row_id,)).fetchone()
    if r["storage_folder"]:
        return r["storage_folder"]
    return conn.execute(f"UPDATE core_schema.{table} SET storage_folder = COALESCE(storage_folder, %s) WHERE {id_column} = %s RETURNING storage_folder",
                        (f"{clean(r['name']) or empty}_{_number(row_id)}", row_id)).fetchone()["storage_folder"]


def owner_folder(conn, tenant_id: UUID, financial_year: Optional[str], *, client_id: Optional[UUID] = None, user_id: Optional[UUID] = None) -> str:
    """AuditLens/{Firm}/{year}/{role}/{person or client}"""
    if client_id:
        owner = f"clients/{_folder(conn, 'organizations', client_id)}"
    else:
        role = conn.execute("SELECT r.role_code FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.user_id = %s", (user_id,)).fetchone()["role_code"]
        owner = f"{ROLE_FOLDER[role]}/{_folder(conn, 'users', user_id)}"
    year = f"FY_{financial_year[:4]}_{int(financial_year[:4]) + 1}" if financial_year else "common"
    return f"{ROOT}/{_folder(conn, 'tenants', tenant_id)}/{year}/{owner}"


def _super_admin(conn, tenant_id: UUID, uploader: UUID) -> UUID:
    """The firm's own files lie with the super admin who uploaded them, otherwise with the firm's first super admin."""
    r = conn.execute("""SELECT u.user_id FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                         WHERE u.tenant_id = %s AND r.role_code = 'super_admin' AND u.is_active AND NOT u.is_deleted
                         ORDER BY u.user_id <> %s, u.user_id LIMIT 1""", (tenant_id, uploader)).fetchone()
    if r is None:
        raise HTTPException(409, "The firm has no active super admin to keep this file")
    return r["user_id"]


def document_folder(conn, *, tenant_id: UUID, owner_scope: str, module: str, firm_folder: str, document_type: Optional[str], financial_year: Optional[str],
                    client_id: Optional[UUID], user_id: Optional[UUID], uploader: UUID) -> str:
    if owner_scope == "firm":
        return f"{owner_folder(conn, tenant_id, financial_year, user_id=_super_admin(conn, tenant_id, uploader))}/firm_documents/{firm_folder}"
    if owner_scope not in ("client", "staff"):
        raise ValueError(f"Unknown owner scope {owner_scope!r}")
    owner = owner_folder(conn, tenant_id, financial_year, client_id=client_id, user_id=user_id)
    if module == "profile":
        return f"{owner}/profile_images"
    if module == "communication":
        return f"{owner}/communication/documents"
    return f"{owner}/documents/{MODULE_FOLDER.get(module) or TYPE_FOLDER.get(clean(document_type).lower(), 'general')}"


def _next(conn, start: str, ext: str) -> str:
    """The number comes from the database, under a lock, so two uploads at the same moment never get the same one. It is never given twice."""
    conn.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"{start}.{ext}",))
    paths = conn.execute("SELECT file_path FROM document_schema.document_versions WHERE starts_with(file_path, %s)", (f"{start}_",)).fetchall()
    numbers = [int(m[1]) for p in paths for m in [re.fullmatch(rf"_(\d{{3,9}})\.{re.escape(ext)}", p["file_path"][len(start):])] if m]
    return f"{start}_{max(numbers, default=0) + 1:03d}.{ext}"


def document_key(conn, folder: str, file_name: str, ext: str) -> str:
    """Form 16.pdf -> {folder}/form_16_001.pdf"""
    return _next(conn, f"{folder}/{clean(file_name.rsplit('.', 1)[0], 80).lower() or 'document'}", ext)


def key_after(conn, key: str) -> str:
    """The next free number, when S3 already holds a file at `key` that the database does not know."""
    start, ext = re.fullmatch(r"(.+)_\d{3,9}\.(\w+)", key).groups()
    return _next(conn, start, ext)


def incoming_key(upload_id: UUID) -> str:
    """Where the browser uploads to. Unchecked files live only here. The name cannot be guessed."""
    return f"{ROOT}/_incoming/{hmac.new(get_settings().jwt_secret.encode(), str(upload_id).encode(), hashlib.sha256).hexdigest()[:40]}"


def messages_key(conn, tenant_id: UUID, financial_year: str, file_id: UUID, *, client_id: Optional[UUID], user_id: Optional[UUID]) -> str:
    n = _number(file_id)
    return f"{owner_folder(conn, tenant_id, financial_year, client_id=client_id, user_id=user_id)}/communication/parquet/messages/part-{n.zfill(6)}.parquet"

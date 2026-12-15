"""Puts the firm's template library and the checklist workbook into S3 and records them in the database.
Run from backend/ after filling in .env:   .venv/bin/python scripts/upload_templates.py
Safe to run again: unchanged files are skipped, and a changed file becomes a new version (the old one is kept).

  templates   {prod|dev}/tenants/{firm}/firm/templates/{category}/{document_id}/v1.pdf
  checklists  {prod|dev}/tenants/{firm}/firm/checklists/{document_id}/v1.xlsx
"""
import argparse
import hashlib
import re
import sys
import warnings
from pathlib import Path
from typing import Iterator, Tuple

warnings.filterwarnings("ignore")
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import httpx  # noqa: E402
from fastapi import HTTPException  # noqa: E402

from app.core import db  # noqa: E402
from app.core.deps import CurrentUser  # noqa: E402
from app.modules.documents import service  # noqa: E402
from app.modules.documents.schemas import UploadStart, VersionStart  # noqa: E402

PUBLIC = ROOT.parent / "frontend" / "public"


def library(public: Path) -> Iterator[Tuple[Path, str, str, str]]:
    """(file, module, category, document type)"""
    for f in sorted((public / "templates").glob("*/*")):
        if f.suffix in (".pdf", ".docx"):
            yield f, "templates", "document", f.parent.name.replace("_", " ")
    for f in sorted((public / "checklists").glob("*.xlsx")):
        yield f, "checklists", "master", "Registration checklist"


def super_admin(email: str = "") -> CurrentUser:
    with db.tx() as conn:
        rows = conn.execute("""SELECT u.user_id AS id, u.tenant_id, r.role_code AS role, u.email, u.full_name
                                 FROM core_schema.users u JOIN core_schema.roles r ON r.role_id = u.role_id
                                WHERE r.role_code = 'super_admin' AND u.is_active AND NOT u.is_deleted AND (%(e)s = '' OR lower(u.email) = lower(%(e)s))""",
                            {"e": email}).fetchall()
    if len(rows) != 1:
        sys.exit(f"Found {len(rows)} active super admins. Choose one with --user email@example.com")
    return CurrentUser(**rows[0])


def store(actor: CurrentUser, path: Path, module: str, category: str, doc_type: str) -> str:
    data = path.read_bytes()
    name = re.sub(r"^\d+_", "", path.stem).replace("_", " ")
    with db.tx() as conn:
        old = conn.execute("""SELECT document_id, checksum_sha256 FROM document_schema.documents
                               WHERE tenant_id = %s AND module = %s AND document_type = %s AND original_file_name = %s
                                 AND upload_status = 'available' AND storage_bucket IS NOT NULL AND NOT is_deleted""",
                           (actor.tenant_id, module, doc_type, path.name)).fetchone()
        if old and old["checksum_sha256"] == hashlib.sha256(data).hexdigest():
            return "already stored"
        if old:
            t = service.start_version(conn, actor, old["document_id"], VersionStart(
                file_name=path.name, file_size_bytes=len(data), change_summary="Library file updated"))
        else:
            t = service.start_upload(conn, actor, UploadStart(
                owner_scope="firm", module=module, category=category, document_type=doc_type, name=name, file_name=path.name, file_size_bytes=len(data)))
    r = httpx.post(t["upload"]["url"], data=t["upload"]["fields"], files={"file": (path.name, data)}, timeout=60)
    if r.status_code not in (200, 201, 204):
        code = re.search(r"<Code>(\w+)</Code>", r.text)
        raise RuntimeError(f"S3 refused the file ({r.status_code} {code.group(1) if code else ''})")
    service.complete_upload(actor, t["document_id"])
    return "updated" if old else "stored"


def main(argv=None, public: Path = PUBLIC) -> int:
    p = argparse.ArgumentParser(description="Store the template library and checklist workbook in S3.")
    p.add_argument("--user", default="", help="e-mail of the super admin to record as uploader")
    actor = super_admin(p.parse_args(argv).user)
    totals = {}
    for path, module, category, doc_type in library(public):
        try:
            result = store(actor, path, module, category, doc_type)
        except (HTTPException, RuntimeError, httpx.HTTPError) as e:
            print(f"FAILED  {path.name}: {getattr(e, 'detail', None) or e}")
            return 1  # the next file would fail for the same reason; running again continues from here
        totals[result] = totals.get(result, 0) + 1
        print(f"{result:15} {doc_type} / {path.name}")
    print("Done:", ", ".join(f"{n} {k}" for k, n in totals.items()) or "no files found")
    return 0 if totals else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    finally:
        db.close_pool()

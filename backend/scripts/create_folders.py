"""Makes the S3 folders of every user and client visible, also when no file is in them yet. Run from backend/:
   .venv/bin/python scripts/create_folders.py          lists the missing folders, changes nothing
   .venv/bin/python scripts/create_folders.py --go     adds them
Run it again after adding users, clients or a financial year. The application does not need it: S3 shows a folder
by itself as soon as a file is in it. An empty folder is an empty object whose name ends with "/"; it is made for every financial year of the firm
that has started (a future year gets its folders when it begins, or with its first file) and for common/.
A client login has no folder of its own: its files lie in the folder of the client it belongs to."""
import hashlib
import io
import sys
import warnings
from pathlib import Path
from typing import List

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db, financial_years  # noqa: E402
from app.core.storage import s3  # noqa: E402
from app.core.storage.keys import ROOT, owner_folder  # noqa: E402

CHAT = ["communication/documents", "communication/parquet/messages"]
IN_YEAR = {"super_admin": ["documents", *CHAT, "firm_documents/templates", "firm_documents/checklists"], "admin": ["documents", *CHAT], "article": ["documents", *CHAT],
           "client": ["documents", *CHAT]}
IN_COMMON = {"super_admin": ["profile_images"], "admin": ["profile_images"], "article": ["profile_images"], "client": ["documents/registration", "profile_images"]}


class _TrialRun(Exception):
    pass


def wanted(conn) -> List[str]:
    """Every folder that should be visible. Gives a name to people and clients that have none yet (storage_folder)."""
    out = []
    years = {}
    started = financial_years.today()  # no folders for a year that has not begun
    for y in conn.execute("SELECT tenant_id, year_code FROM core_schema.financial_years WHERE starts_on <= %s ORDER BY year_code", (started,)).fetchall():
        years.setdefault(y["tenant_id"], []).append(y["year_code"])
    staff = conn.execute("""SELECT u.tenant_id, u.user_id AS id, r.role_code AS role FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                             WHERE r.role_code IN ('super_admin', 'admin', 'article') AND u.is_active AND NOT u.is_deleted ORDER BY u.user_id""").fetchall()
    firms = conn.execute("SELECT tenant_id, organization_id AS id, 'client' AS role FROM core_schema.organizations WHERE is_active AND NOT is_deleted ORDER BY organization_id").fetchall()
    for r in staff + firms:
        who = {"client_id" if r["role"] == "client" else "user_id": r["id"]}
        for year in [*years.get(r["tenant_id"], []), None]:
            owner = owner_folder(conn, r["tenant_id"], year, **who)
            out += [f"{owner}/{f}/" for f in (IN_YEAR if year else IN_COMMON)[r["role"]]]
    return out


def main(go: bool) -> int:
    there = [k for k, _ in s3.files(f"{ROOT}/")]
    try:
        with db.tx() as conn:
            missing = [f for f in wanted(conn) if not any(k.startswith(f) for k in there)]
            if not go:
                raise _TrialRun()  # undo: this was only to show the names
    except _TrialRun:
        pass
    for f in missing:
        if go:
            s3.store(f, io.BytesIO(b""), hashlib.sha256(b"").hexdigest(), "application/x-directory")
        print("added  " if go else "missing", f)
    print(f"{len(missing)} folders {'added' if go else 'are missing. Nothing was changed. Add --go to add them'}.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main("--go" in sys.argv[1:]))
    except s3.StorageError as e:
        print("STOPPED. Run this again:", e.__cause__ or e)
        sys.exit(1)
    finally:
        db.close_pool()

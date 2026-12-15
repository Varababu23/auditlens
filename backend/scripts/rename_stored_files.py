"""Moves files that still have an old path (dev/...) to the structure AuditLens/{Firm}/{year}/{role}/{person}/..., inside the same bucket.
Stop the application first, and take a backup. Run from backend/:
   .venv/bin/python scripts/rename_stored_files.py                    shows old path -> new path, changes nothing
   .venv/bin/python scripts/rename_stored_files.py --go               copies every file, checks the copy, then updates the database
   .venv/bin/python scripts/rename_stored_files.py --delete-old       afterwards: lists the old copies that can go, deletes nothing
   .venv/bin/python scripts/rename_stored_files.py --delete-old --go  removes them for good
Safe to run again. Firm, owner and year come from the database, never from the old path. Templates and checklists without a year get the
firm's current year; every other file without a year goes to common/."""
import argparse
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path[:0] = [str(Path(__file__).resolve().parents[1]), str(Path(__file__).resolve().parent)]

import store_sample_files as sample  # noqa: E402
from app.core import db  # noqa: E402
from app.core.storage import policies, s3  # noqa: E402
from app.core.storage.keys import ROOT  # noqa: E402

OLD = "dev/"


class _TrialRun(Exception):
    pass


def _library_years(conn) -> int:
    return conn.execute("""UPDATE document_schema.documents d SET financial_year = y.year_code FROM core_schema.financial_years y
                            WHERE y.tenant_id = d.tenant_id AND y.is_current AND d.module IN ('templates', 'checklists') AND d.financial_year IS NULL""").rowcount


def _retire_old_archives(conn) -> int:
    """Old Parquet files are replaced by scripts/export_messages.py. Their rows stay, marked as archived."""
    return conn.execute("""UPDATE document_schema.parquet_files SET storage_status = 'archived', updated_at = now()
                            WHERE storage_key LIKE %s AND storage_status <> 'archived' AND NOT is_deleted""", (OLD + "%",)).rowcount


def _one(conn, d, go: bool) -> str:
    ext = policies.extension_of(d["version_file"])
    key, ver = sample.new_key(conn, d), None
    if go and d["version_status"] == "available":
        with s3.fetch(d["version_path"]) as (f, sha):
            if sha != d["version_sha"]:
                raise RuntimeError(f"{d['version_path']}: the stored file does not match the database")
            ver = s3.store(key, f, sha, policies.MIME[ext])
        with s3.fetch(key) as (_, again):
            if again != sha:
                raise RuntimeError(f"{key}: the copy is not identical")
    conn.execute("UPDATE document_schema.document_versions SET file_path = %s, storage_version_id = %s WHERE version_id = %s", (key, ver, d["version_id"]))
    conn.execute("UPDATE document_schema.documents SET file_path = %s, file_name = %s, storage_version_id = %s WHERE document_id = %s AND file_path = %s",
                 (key, key.rsplit("/", 1)[1], ver, d["document_id"], d["version_path"]))
    return key


def rename(go: bool) -> int:
    bucket = s3.location()[1]
    todo_sql = sample.DOCUMENTS + " WHERE v.storage_bucket = %s AND v.file_path NOT LIKE %s ORDER BY d.document_id, v.version_number"
    args = (bucket, f"{ROOT}/%")
    n = 0
    if go:  # one transaction per file: an interruption loses nothing, and running again continues
        with db.tx() as conn:
            years, retired = _library_years(conn), _retire_old_archives(conn)
        with db.tx() as conn:
            todo = conn.execute(todo_sql, args).fetchall()
        for d in todo:
            with db.tx() as conn:
                print(f"{d['version_path']}  ->  {_one(conn, d, True)}")
            n += 1
    else:
        try:
            with db.tx() as conn:
                years, retired = _library_years(conn), _retire_old_archives(conn)
                for d in conn.execute(todo_sql, args).fetchall():
                    print(f"{d['version_path']}  ->  {_one(conn, d, False)}")
                    n += 1
                raise _TrialRun()  # undo everything: this was only to show the names
        except _TrialRun:
            pass
    print(f"{n} files {'have their new path' if go else 'would get a new path'}. Templates and checklists that {'got' if go else 'would get'} the current year: {years}. "
          f"Old Parquet files {'marked' if go else 'to mark'} as archived: {retired}.")
    if not go:
        print("Nothing was changed. Add --go to do it.")
    return 0


def delete_old(go: bool) -> int:
    with db.tx() as conn:
        if conn.execute("""SELECT 1 FROM document_schema.document_versions WHERE file_path LIKE %(o)s UNION ALL SELECT 1 FROM document_schema.documents WHERE file_path LIKE %(o)s
                           UNION ALL SELECT 1 FROM document_schema.parquet_files WHERE storage_key LIKE %(o)s AND storage_status <> 'archived' LIMIT 1""", {"o": OLD + "%"}).fetchone():
            print("Some files still use their old path. Run with --go first. Nothing was deleted.")
            return 1
        new = {r["file_path"]: r["checksum_sha256"] for r in conn.execute("SELECT file_path, checksum_sha256 FROM document_schema.document_versions WHERE upload_status = 'available' AND storage_bucket IS NOT NULL").fetchall()}
        archives = {r["storage_key"] for r in conn.execute("SELECT storage_key FROM document_schema.parquet_files WHERE storage_status = 'archived' AND storage_key LIKE %s", (OLD + "%",)).fetchall()}
    safe = {sha for key, sha in new.items() if s3.size_of(key) is not None}
    n = kept = 0
    for key, _ in list(s3.files(OLD)):
        ok = key in archives
        if not ok:
            with s3.fetch(key) as (_, sha):
                ok = sha in safe
        if not ok:
            kept += 1
            print("KEPT, there is no new copy of it:", key)
            continue
        print("deleted " if go else "can go  ", key)
        n += 1
        if go:
            s3.discard(key)
            if key in archives:
                with db.tx() as conn:
                    conn.execute("UPDATE document_schema.parquet_files SET is_deleted = true, deleted_at = now() WHERE storage_key = %s", (key,))
    print(f"{n} old copies {'removed' if go else 'can be removed'}, {kept} kept.{'' if go else ' Nothing was deleted. Add --go to do it.'}")
    return 0


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--go", action="store_true")
    p.add_argument("--delete-old", action="store_true")
    a = p.parse_args()
    try:
        sys.exit(delete_old(a.go) if a.delete_old else rename(a.go))
    except (s3.StorageError, RuntimeError) as e:
        print("STOPPED. Files that were finished stay finished; run this again:", e.__cause__ or e)
        sys.exit(1)
    finally:
        db.close_pool()

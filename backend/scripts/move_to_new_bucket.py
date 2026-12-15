"""After changing the bucket in .env: puts the files of the old bucket into the new one and updates the database.
Run from backend/:   .venv/bin/python scripts/move_to_new_bucket.py            shows what would happen, changes nothing
                     .venv/bin/python scripts/move_to_new_bucket.py --go       does it (safe to run again)

It does not need access to the old bucket. It rebuilds the sample files and takes the templates from frontend/public.
A file is accepted only when its contents match the checksum in the database exactly, so a real upload can never be
replaced by something else. Files it does not have are listed and left alone: give a folder with them in --files.
"""
import argparse
import hashlib
import io
import sys
import time
import warnings
from pathlib import Path
from typing import Dict, Optional

warnings.filterwarnings("ignore")
sys.path[:0] = [str(Path(__file__).resolve().parents[1]), str(Path(__file__).resolve().parent)]

import store_sample_files as sample  # noqa: E402
from app.core import db  # noqa: E402
from app.core.storage import policies, s3  # noqa: E402
from app.modules.communication import archive  # noqa: E402

PUBLIC = Path(__file__).resolve().parents[2] / "frontend" / "public"
sha = lambda data: hashlib.sha256(data).hexdigest()  # noqa: E731


def rebuild(conn, d) -> Optional[bytes]:
    try:
        data = sample.build_document(conn, d)
        if d["version_file"].rsplit(".", 1)[-1] in ("docx", "xlsx"):  # find the second in which it was made, shortly before it was recorded
            made = d["version_updated"].timestamp()
            for back in range(180):
                sample.ZIP_TIME = time.localtime(made - back)[:6]
                data = sample.build_document(conn, d)
                if sha(data) == d["version_sha"]:
                    break
        return data
    except Exception:  # not one of the sample documents
        return None
    finally:
        sample.ZIP_TIME = None


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--go", action="store_true")
    p.add_argument("--files", type=Path, action="append", default=[])
    a = p.parse_args()
    region, bucket = s3.location()
    local: Dict[str, bytes] = {sha(b): b for folder in [PUBLIC / "templates", PUBLIC / "checklists", *a.files] for f in folder.rglob("*") if f.is_file() for b in [f.read_bytes()]}
    with db.tx() as conn:
        versions = conn.execute(sample.DOCUMENTS + " WHERE v.storage_bucket <> %s AND v.upload_status = 'available' ORDER BY d.document_id, v.version_number", (bucket,)).fetchall()
        parquet = conn.execute("SELECT * FROM document_schema.parquet_files f WHERE storage_bucket NOT IN (%s, 'sample-no-bucket') AND storage_status = 'available' AND " + archive.IS_EXPORT + " ORDER BY 1", (bucket,)).fetchall()
        work, missing = [], []
        for d in versions:
            data = local.get(d["version_sha"]) or rebuild(conn, d)
            (work if data and sha(data) == d["version_sha"] else missing).append((d, data))
        rows = {f["parquet_file_id"]: archive.file_bytes(conn, f["parquet_file_id"]) for f in parquet}
    print(f"New bucket: {bucket} ({region}). To move: {len(work)} document files and {len(parquet)} Parquet files.")
    for d, _ in missing:
        print(f"NOT AVAILABLE HERE  {d['document_name']} v{d['version_number']}  (old bucket {d['version_bucket']})")
    if not a.go:
        print("Nothing was changed. Add --go to do it.")
        return 0
    try:
        for d, data in work:
            ver = s3.store(d["version_path"], io.BytesIO(data), d["version_sha"], policies.MIME[policies.extension_of(d["version_file"])])
            with db.tx() as conn:
                new = (bucket, region, ver)
                conn.execute("UPDATE document_schema.document_versions SET storage_bucket = %s, storage_region = %s, storage_version_id = %s WHERE version_id = %s", (*new, d["version_id"]))
                conn.execute("UPDATE document_schema.documents SET storage_bucket = %s, storage_region = %s, storage_version_id = %s, updated_at = now() WHERE document_id = %s AND file_path = %s", (*new, d["document_id"], d["version_path"]))
        for f in parquet:  # rebuilt from the database, so its checksum may be new
            data = rows[f["parquet_file_id"]]
            ver = s3.store(f["storage_key"], io.BytesIO(data), sha(data), "application/vnd.apache.parquet")
            with db.tx() as conn:
                conn.execute("UPDATE document_schema.parquet_files SET storage_bucket = %s, storage_region = %s, storage_version_id = %s, file_size_bytes = %s, checksum_sha256 = %s, updated_at = now() WHERE parquet_file_id = %s",
                             (bucket, region, ver, len(data), sha(data), f["parquet_file_id"]))
    except s3.StorageError as e:
        print("STOPPED. What was already moved stays moved; run this again after fixing:", e.__cause__ or e)
        return 1
    print(f"Done: {len(work)} document files and {len(parquet)} Parquet files are in {bucket}.")
    return 1 if missing else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    finally:
        db.close_pool()

"""Compares the database with the files in S3. Only reads; changes nothing. Run from backend/:
   .venv/bin/python scripts/check_storage.py               every file is there, with the right size
   .venv/bin/python scripts/check_storage.py --contents    also downloads every file and compares its contents (slower)"""
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db  # noqa: E402
from app.core.storage import s3  # noqa: E402
from app.core.storage.keys import ROOT  # noqa: E402

KNOWN = """SELECT file_path AS key, file_size_bytes AS size, checksum_sha256 AS sha FROM document_schema.document_versions
            WHERE storage_bucket = %(b)s AND upload_status = 'available' AND purged_at IS NULL
           UNION ALL SELECT storage_key, file_size_bytes, checksum_sha256 FROM document_schema.parquet_files WHERE storage_bucket = %(b)s AND storage_status IN ('available', 'archived') AND NOT is_deleted"""
WRONG = {
    "documents whose current file is not one of their versions": """SELECT count(*) AS n FROM document_schema.documents d WHERE d.storage_bucket IS NOT NULL AND NOT EXISTS
        (SELECT 1 FROM document_schema.document_versions v WHERE v.document_id = d.document_id AND v.file_path = d.file_path)""",
    "documents in the folder of another financial year": """SELECT count(*) AS n FROM document_schema.documents WHERE starts_with(file_path, 'AuditLens/') AND split_part(file_path, '/', 3) <>
        COALESCE('FY_' || left(financial_year, 4) || '_' || (left(financial_year, 4)::int + 1), 'common')""",
    "documents in the folder of another firm": """SELECT count(*) AS n FROM document_schema.documents d JOIN core_schema.tenants t USING (tenant_id)
        WHERE starts_with(d.file_path, 'AuditLens/') AND split_part(d.file_path, '/', 2) IS DISTINCT FROM t.storage_folder""",
    "firms without exactly one current year": """SELECT count(*) AS n FROM core_schema.tenants t WHERE 1 <> (SELECT count(*) FROM core_schema.financial_years y WHERE y.tenant_id = t.tenant_id AND y.is_current)""",
    "messages exported more than once": """SELECT count(*) AS n FROM (SELECT r.message_id FROM document_schema.parquet_record_refs r JOIN document_schema.parquet_files p USING (parquet_file_id)
        WHERE r.message_id IS NOT NULL AND p.storage_status IN ('pending', 'available') AND NOT p.is_deleted GROUP BY 1 HAVING count(*) > 1) x"""}


def main(contents: bool) -> int:
    bucket, problems = s3.location()[1], 0
    with db.tx() as conn:
        known = {r["key"]: r for r in conn.execute(KNOWN, {"b": bucket}).fetchall()}
        wrong = {text: conn.execute(sql).fetchone()["n"] for text, sql in WRONG.items()}
        unfinished = conn.execute("SELECT count(*) AS n FROM document_schema.document_versions WHERE upload_status IN ('pending', 'scanning') AND created_at < now() - interval '24 hours'").fetchone()["n"]
    stored = {k: size for k, size in s3.files(f"{ROOT}/") if not k.startswith(f"{ROOT}/_incoming/") and not k.endswith("/")}  # "/": an empty folder
    old = sum(not k.startswith(f"{ROOT}/") for k in known)
    for k, r in sorted(known.items()):
        size = stored.get(k) if k.startswith(f"{ROOT}/") else s3.size_of(k)
        problem = "MISSING in S3" if size is None else "WRONG SIZE" if size != r["size"] else None
        if problem is None and contents:
            with s3.fetch(k) as (_, sha):
                problem = None if sha == r["sha"] else "DIFFERENT CONTENTS"
        if problem:
            problems += 1
            print(f"{problem}: {k}")
    for k in sorted(set(stored) - set(known)):
        problems += 1
        print("NOT IN THE DATABASE:", k)
    for text, n in wrong.items():
        if n:
            problems += 1
            print(f"{n} {text}")
    print(f"Files in the database: {len(known)} ({old} still with an old path). Files in S3 under {ROOT}/: {len(stored)}. Contents compared: {'yes' if contents else 'no'}.")
    print(f"Uploads never finished (older than a day, harmless): {unfinished}. Problems: {problems}.")
    return 1 if problems else 0


if __name__ == "__main__":
    try:
        sys.exit(main("--contents" in sys.argv[1:]))
    except s3.StorageError as e:
        print("FAILED:", e.__cause__ or e)
        sys.exit(1)
    finally:
        db.close_pool()

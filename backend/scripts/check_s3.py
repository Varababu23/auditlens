"""Checks the S3 connection using the settings in backend/.env. Run from backend/:  .venv/bin/python scripts/check_s3.py
Writes one tiny file under AuditLens/_incoming/, reads it back through real links, then deletes it. Changes no settings."""
import sys
import uuid
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import httpx  # noqa: E402

from app.core.config import get_settings  # noqa: E402
from app.core.storage import s3  # noqa: E402
from app.core.storage.keys import ROOT  # noqa: E402


def main() -> int:
    try:
        region, bucket = s3.location()
    except s3.StorageNotConfigured:
        print("Set AWS_REGION and AWS_STORAGE_BUCKET_NAME in backend/.env first.")
        return 1
    key = f"{ROOT}/_incoming/connection-test-{uuid.uuid4()}"
    print(f"Bucket {bucket} ({region}), folder {key.split('/')[0]}/")
    try:
        link = s3.upload_link(key, "text/plain", 100)
        r = httpx.post(link["url"], data=link["fields"], files={"file": ("t.txt", b"auditlens")})
        print("1. Upload        ", "OK" if r.status_code in (200, 201, 204) else f"FAILED ({r.status_code}): {r.text[:300]}")
        if r.status_code not in (200, 201, 204):
            return 1
        ok = httpx.get(s3.download_link(bucket, key, "t.txt", "text/plain")["url"]).content == b"auditlens"
        print("2. Download      ", "OK" if ok else "FAILED")
        r = httpx.post(link["url"], data=link["fields"], files={"file": ("t.txt", b"x" * 500)})
        print("3. Size limit    ", "OK (too-large file refused)" if r.status_code == 400 else f"WARNING: a too-large file returned {r.status_code}")
        host = link["url"].rstrip("/")
        public = httpx.get(f"{host}/{key}").status_code
        print("4. Private       ", "OK (no link, no access)" if public in (401, 403) else f"WARNING: opening the file without a link returned {public}")
        origin = get_settings().cors_list[0]
        cors = httpx.options(link["url"], headers={"Origin": origin, "Access-Control-Request-Method": "POST"}).headers.get("access-control-allow-origin")
        print("5. Browser access", "OK" if cors in (origin, "*") else f"MISSING: add the CORS rule for {origin} (docs/AuditLens_S3_Storage_Plan.md, section 9)")
        s3.discard(key)
        print("6. Clean-up      ", "OK" if s3.size_of(key) is None else "FAILED: the key needs s3:DeleteObject")
        return 0 if ok else 1
    except s3.StorageError as e:
        print("FAILED:", e.__cause__ or e)
        return 1


if __name__ == "__main__":
    sys.exit(main())

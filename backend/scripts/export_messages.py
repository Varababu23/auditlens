"""Saves new chat messages as Parquet files in S3. Run it once a month, from backend/:
   .venv/bin/python scripts/export_messages.py          shows what would be saved, changes nothing
   .venv/bin/python scripts/export_messages.py --go     does it
Safe to run again: a message is never saved twice, and an interrupted run is finished."""
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db  # noqa: E402
from app.core.storage import s3  # noqa: E402
from app.modules.communication import archive  # noqa: E402


def main(go: bool) -> int:
    with db.tx() as conn:
        groups, without_year = archive.waiting(conn)
        started = conn.execute(f"SELECT count(*) AS n FROM document_schema.parquet_files f WHERE {archive.IS_EXPORT} AND f.storage_status = 'pending'").fetchone()["n"]
    print(f"New messages: {sum(map(len, groups.values()))}, in {len(groups)} files. Started earlier and not finished: {started} files.")
    if without_year:
        print(f"NOT included: {without_year} messages from a financial year that is not in the list. Add it with scripts/financial_year.py, then run this again.")
    if not go:
        print("Nothing was changed. Add --go to do it.")
        return 0
    try:
        for key in archive.export():
            print("saved ", key)
    except (s3.StorageError, RuntimeError) as e:
        print("STOPPED. Finished files stay finished; run this again:", e.__cause__ or e)
        return 1
    return 1 if without_year else 0


if __name__ == "__main__":
    try:
        sys.exit(main("--go" in sys.argv[1:]))
    finally:
        db.close_pool()

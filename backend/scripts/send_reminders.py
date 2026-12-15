"""Sends the automatic WhatsApp/e-mail messages for open document requests: a reminder before the due date and an overdue
alert after it (then every 7 days). Each is sent at most once per request and day, so running it twice does no harm.
Run once a day from backend/, for example at 9:00 with cron:
   0 9 * * *  cd /path/to/AuditLens/backend && .venv/bin/python scripts/send_reminders.py
   .venv/bin/python scripts/send_reminders.py --dry-run     shows what would be sent, sends nothing"""
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db, financial_years  # noqa: E402
from app.modules.communication import external  # noqa: E402


def main(argv=None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    if "--dry-run" in argv:
        with db.tx() as conn:
            conn.execute("SET TRANSACTION READ ONLY")
            rows = conn.execute("""SELECT r.title, r.due_date, COALESCE(o.trade_name, o.legal_name) AS client FROM document_schema.document_requests r
                                     JOIN core_schema.organizations o USING (organization_id)
                                    WHERE NOT r.is_deleted AND r.status <> 'complete' AND r.due_date IS NOT NULL ORDER BY r.due_date""").fetchall()
        print(f"Today {financial_years.today()}. Open requests with a due date: {len(rows)}")
        for r in rows:
            print(f"  {r['due_date']}  {r['client']}: {r['title']}")
        return 0
    sent = external.run_reminders()
    for s in sent:
        print(f"{s['kind']:8} {s['channel']:8} {s['status']:7} request {s['request_id']}")
    print(f"Sent {len(sent)} message(s).")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    finally:
        db.close_pool()

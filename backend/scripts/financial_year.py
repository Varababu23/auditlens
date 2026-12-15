"""The firm's financial years. Run from backend/:
   .venv/bin/python scripts/financial_year.py                     shows the list
   .venv/bin/python scripts/financial_year.py add 2027-28         adds a year (open)
   .venv/bin/python scripts/financial_year.py current 2027-28     uploads without a chosen year now go into this year
                                                                  (a year that has not started yet needs --force)
   .venv/bin/python scripts/financial_year.py close 2025-26       its documents can be read, but not added, replaced or deleted
   .venv/bin/python scripts/financial_year.py reopen 2025-26
Nothing is copied or moved in S3."""
import argparse
import re
import sys
import warnings
from datetime import date
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db  # noqa: E402
from app.core.audit import log_activity  # noqa: E402

CHANGE = {"current": "UPDATE core_schema.financial_years SET is_current = true, updated_at = now(), row_version = row_version + 1 WHERE financial_year_id = %s",
          "close": "UPDATE core_schema.financial_years SET status = 'closed', closed_at = now(), updated_at = now(), row_version = row_version + 1 WHERE financial_year_id = %s",
          "reopen": "UPDATE core_schema.financial_years SET status = 'open', closed_at = NULL, closed_by = NULL, updated_at = now(), row_version = row_version + 1 WHERE financial_year_id = %s"}


def main(argv=None) -> int:
    p = argparse.ArgumentParser()
    p.add_argument("what", nargs="?", default="list", choices=["list", "add", *CHANGE])
    p.add_argument("year", nargs="?", default="")
    p.add_argument("--firm", default="", help="firm code, needed when there is more than one firm")
    p.add_argument("--force", action="store_true", help="make a year current that has not started yet")
    a = p.parse_args(argv)
    with db.tx() as conn:
        firms = conn.execute("SELECT tenant_id, company_name FROM core_schema.tenants WHERE %(f)s = '' OR tenant_code = %(f)s", {"f": a.firm}).fetchall()
        if len(firms) != 1:
            print(f"Found {len(firms)} firms. Choose one with --firm CODE")
            return 1
        firm = firms[0]["tenant_id"]
        if a.what != "list":
            m = re.fullmatch(r"(\d{4})-(\d{2})", a.year)
            if not m or int(m[2]) != (int(m[1]) + 1) % 100:
                print("Write the year like 2027-28")
                return 1
            old = conn.execute("SELECT * FROM core_schema.financial_years WHERE tenant_id = %s AND year_code = %s FOR UPDATE", (firm, a.year)).fetchone()
            if a.what == "add":
                if old:
                    print(f"{a.year} is already there.")
                    return 1
                new = conn.execute("""INSERT INTO core_schema.financial_years (tenant_id, year_code, starts_on, ends_on) VALUES (%s, %s, make_date(%s, 4, 1), make_date(%s, 3, 31))
                                      RETURNING financial_year_id""", (firm, a.year, int(m[1]), int(m[1]) + 1)).fetchone()["financial_year_id"]
            else:
                problem = (f"{a.year} is not in the list. Add it first." if not old else "This is the current year. Make another year current first." if a.what == "close" and old["is_current"]
                           else "It is already closed." if a.what == "close" and old["status"] == "closed" else "It is closed. Reopen it first." if a.what == "current" and old["status"] == "closed"
                           else f"{a.year} starts only on {old['starts_on']:%d %b %Y}. Add --force if you really want it now." if a.what == "current" and old["starts_on"] > date.today() and not a.force
                           else "It is not closed." if a.what == "reopen" and old["status"] == "open" else None)
                if problem:
                    print(problem)
                    return 1
                new = old["financial_year_id"]
                if a.what == "current":
                    conn.execute("UPDATE core_schema.financial_years SET is_current = false, updated_at = now() WHERE tenant_id = %s AND is_current", (firm,))
                conn.execute(CHANGE[a.what], (new,))
            log_activity(conn, firm, None, "financial_year", new, "create" if a.what == "add" else "update", None, {"year": a.year, "action": a.what})
        print(firms[0]["company_name"])
        for y in conn.execute("SELECT * FROM core_schema.financial_years WHERE tenant_id = %s ORDER BY year_code", (firm,)).fetchall():
            print(f"  {y['year_code']}  {y['status']:6}  {'<- current' if y['is_current'] else ''}".rstrip())
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    finally:
        db.close_pool()

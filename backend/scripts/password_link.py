"""Prints a one-time link to set a new password, for a person nobody in the app can help: above all the platform owner
(there is no one above them). Run on the server, from backend/:
   .venv/bin/python scripts/password_link.py --email owner@example.com --site http://localhost:5173
Open the printed link in the browser (it works once, for 24 hours) and choose the new password. Nothing is printed
except the link; the password itself is never seen by anyone else. Making a new link cancels the previous one."""
import argparse
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db, links  # noqa: E402


def make(conn, email: str) -> str:
    u = conn.execute("""SELECT u.user_id, u.tenant_id, u.last_login_at FROM core_schema.users u
                         WHERE lower(u.email) = lower(%s) AND NOT u.is_deleted AND u.is_active""", (email.strip(),)).fetchone()
    if u is None:
        return ""
    return links.make(conn, u["tenant_id"], u["user_id"], "activation" if u["last_login_at"] is None else "password_reset", u["tenant_id"], None)["link"]


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--email", required=True)
    ap.add_argument("--site", default="http://localhost:5173", help="the address where AuditLens opens in the browser")
    a = ap.parse_args()
    with db.tx() as conn:
        link = make(conn, a.email)
    print(a.site.rstrip("/") + link if link else "STOPPED: no active user with this e-mail")

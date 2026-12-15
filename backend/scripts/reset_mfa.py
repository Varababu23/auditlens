"""Removes one person's two-step login, for example the platform owner's after a lost phone (nobody in the app is above
them to do it). Run on the server, from backend/:
   .venv/bin/python scripts/reset_mfa.py --email owner@example.com
The person is signed out everywhere; at the next login they set up two-step login again (if their role needs it).
Use the recovery codes first when possible: this script is for when those are lost too."""
import argparse
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db, mfa  # noqa: E402
from app.core.audit import log_activity  # noqa: E402


def reset(conn, email: str) -> str:
    u = conn.execute("""SELECT u.user_id, u.tenant_id, u.mfa_enabled FROM core_schema.users u WHERE lower(u.email) = lower(%s) AND NOT u.is_deleted""",
                     (email.strip(),)).fetchone()
    if u is None:
        return "STOPPED: no user with this e-mail"
    mfa.remove(conn, u["user_id"])
    log_activity(conn, u["tenant_id"], None, "user", u["user_id"], "update", None, {"two_step_login": "reset on the server (scripts/reset_mfa.py)"})
    return "reset" if u["mfa_enabled"] else "reset (it was not switched on)"


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--email", required=True)
    a = ap.parse_args()
    with db.tx() as conn:
        print(reset(conn, a.email))

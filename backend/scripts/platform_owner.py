"""Makes the platform owner ("Superior Admin") login: the one person above every firm. Run from backend/:
   .venv/bin/python scripts/platform_owner.py --name "Full Name" --email owner@example.com
The password is asked for twice and is never shown or stored in plain text. With --password-file the first line of that
file is used instead (for a scripted setup); delete the file afterwards. Running it again with the same e-mail changes nothing.
It adds, when missing, the role platform_owner and the firm PLATFORM that holds this login (not a CA firm: it has no clients,
years or files and is left out of every firm list)."""
import argparse
import getpass
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.modules.platform.service import PLATFORM, ROLE  # noqa: E402


def make(conn, name: str, email: str, password: str) -> str:
    conn.execute("""INSERT INTO core_schema.roles (role_name, role_code, description, permissions)
                    SELECT 'Platform Owner', %s, 'Adds firms, resets passwords, billing and logs of every firm', '{}'::jsonb
                     WHERE NOT EXISTS (SELECT 1 FROM core_schema.roles WHERE role_code = %s)""", (ROLE, ROLE))
    conn.execute("""INSERT INTO core_schema.tenants (tenant_code, company_name, company_email, company_mobile, subscription_plan, max_users, storage_limit_gb, is_active)
                    SELECT %s, 'AuditLens Platform', 'platform@auditlens.local', '0000000000', 'platform', 5, 1, true
                     WHERE NOT EXISTS (SELECT 1 FROM core_schema.tenants WHERE tenant_code = %s)""", (PLATFORM, PLATFORM))
    old = conn.execute("""SELECT r.role_code FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                           WHERE lower(u.email) = lower(%s) AND NOT u.is_deleted""", (email,)).fetchone()
    if old:
        return "already there" if old["role_code"] == ROLE else f"STOPPED: {email} is already a {old['role_code']} of a firm"
    first, _, last = name.strip().partition(" ")
    conn.execute("""INSERT INTO core_schema.users (tenant_id, role_id, first_name, last_name, full_name, email, password_hash, password_changed_at,
                                                   failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active)
                    VALUES ((SELECT tenant_id FROM core_schema.tenants WHERE tenant_code = %s), (SELECT role_id FROM core_schema.roles WHERE role_code = %s),
                            %s, %s, %s, lower(%s), %s, now(), 0, true, false, false, true)""",
                 (PLATFORM, ROLE, first, last or None, name.strip(), email.strip(), hash_password(password)))
    return "added"


def main(argv=None) -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--name", required=True)
    p.add_argument("--email", required=True)
    p.add_argument("--password-file")
    a = p.parse_args(argv)
    if a.password_file:
        password = Path(a.password_file).read_text().splitlines()[0]
    else:
        password = getpass.getpass("Password (at least 8 characters): ")
        if password != getpass.getpass("Again: "):
            print("The two passwords are not the same.")
            return 1
    if len(password) < 8:
        print("The password needs at least 8 characters.")
        return 1
    with db.tx() as conn:
        result = make(conn, a.name, a.email, password)
    print(f"Platform owner {a.email}: {result}")
    return 1 if result.startswith("STOPPED") else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    finally:
        db.close_pool()

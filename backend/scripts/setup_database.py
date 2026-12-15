"""Guided setup of your PostgreSQL database: creates the 100 tables and, if you want, loads the sample data.
Run from backend/:   .venv/bin/python scripts/setup_database.py
It asks for the details (or pass --host --port --db --user). The password is typed hidden and is never printed.
On a Mac, add --window to answer in pop-up windows instead of the Terminal.
It never drops or overwrites anything: if AuditLens tables already exist they are left as they are.
"""
import argparse
import getpass
import os
import secrets
import subprocess
import sys
from pathlib import Path
from urllib.parse import quote

import psycopg
from psycopg import sql

BACKEND = Path(__file__).resolve().parents[1]
DATABASE = BACKEND.parent / "database"
ENV_FILE = BACKEND / ".env"
LOCAL = ("localhost", "127.0.0.1", "::1")


WINDOW = False
DIALOG = """on run argv
  activate
  if item 1 of argv is "password" then
    return text returned of (display dialog (item 2 of argv) default answer "" with hidden answer buttons {"Cancel", "OK"} default button "OK" cancel button "Cancel" with title "AuditLens database setup")
  else if item 1 of argv is "yesno" then
    return button returned of (display dialog (item 2 of argv) buttons {"No", "Yes"} default button "Yes" with title "AuditLens database setup")
  end if
  display dialog (item 2 of argv) buttons {"OK"} default button "OK" with title "AuditLens database setup"
end run"""


def window(kind: str, text: str) -> str:
    r = subprocess.run(["/usr/bin/osascript", "-e", DIALOG, kind, text], capture_output=True, text=True)
    if r.returncode:  # Cancel was clicked
        raise KeyboardInterrupt
    return r.stdout[:-1] if r.stdout.endswith("\n") else r.stdout


def tell(text: str) -> None:
    print(text)
    if WINDOW:
        window("tell", text.strip())


def ask_password(question: str) -> str:
    return window("password", question) if WINDOW else getpass.getpass("Password (hidden): ")


def ask(label: str, default: str = "") -> str:
    return input(f"{label}{f' [{default}]' if default else ''}: ").strip() or default


def yes(question: str) -> bool:
    if WINDOW:
        return window("yesno", question.strip()) == "Yes"
    return input(f"{question} (yes/no): ").strip().lower() in ("y", "yes")


def run_file(conn: psycopg.Connection, path: Path) -> None:
    """Each file is one transaction of its own, so an error leaves the database as it was."""
    try:
        conn.execute(path.read_text(encoding="utf-8"))
    except psycopg.Error:
        conn.execute("ROLLBACK")
        raise


def save_env(url: str) -> None:
    lines = (ENV_FILE if ENV_FILE.exists() else BACKEND / ".env.example").read_text().splitlines()
    new = {"DATABASE_URL": url}
    if not any(x.startswith("JWT_SECRET=") and not x.startswith("JWT_SECRET=replace") and len(x) > 20 for x in lines):
        new["JWT_SECRET"] = secrets.token_urlsafe(48)
    out = [f"{x.split('=', 1)[0]}={new.pop(x.split('=', 1)[0])}" if x.split("=", 1)[0] in new else x for x in lines]
    tmp = ENV_FILE.with_name(".env.new")  # written next to the old file first, so a full disk cannot damage it
    with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        f.write("\n".join(out + [f"{k}={v}" for k, v in new.items()]) + "\n")
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, ENV_FILE)


def main() -> int:
    p = argparse.ArgumentParser(description="Create the AuditLens tables in your PostgreSQL database.")
    for name in ("host", "port", "db", "user", "sslmode"):
        p.add_argument(f"--{name}")
    p.add_argument("--window", action="store_true", help="Mac: answer in pop-up windows")
    a = p.parse_args()
    global WINDOW
    WINDOW = a.window
    host = a.host or ask("Host", "localhost")
    local = host in LOCAL or host.startswith("/")
    details = dict(host=host, port=a.port or ask("Port", "5432"), user=a.user or ask("User", "postgres"),
                   sslmode=a.sslmode or ("prefer" if local else "require"), connect_timeout=10)
    dbname = a.db or ask("Database name", "auditlens")
    question = f'Type the PostgreSQL password.\n\nUser: {details["user"]}\nServer: {host}:{details["port"]}\nDatabase: {dbname}'
    password = ask_password(question)
    if password:
        details["password"] = password

    try:
        while True:
            try:
                conn = psycopg.connect(dbname=dbname, autocommit=True, **details)
                break
            except psycopg.OperationalError as e:
                if not WINDOW or "does not exist" in str(e):
                    raise
                if "password authentication failed" in str(e):
                    password = details["password"] = ask_password("The server did not accept that password. Please try again.\n\n" + question)
                elif not yes(f"The database computer ({host}) is not answering. Check that it is switched on and awake.\n\nTry again with the same password?"):
                    print("Could not reach the server. Nothing was saved.")
                    return 1
    except psycopg.OperationalError as e:
        if f'database "{dbname}" does not exist' not in str(e) or not yes(f'The database "{dbname}" does not exist. Create it?'):
            tell(f"Could not connect: {str(e).strip()}")
            return 1
        with psycopg.connect(dbname="postgres", autocommit=True, **details) as c:
            c.execute(sql.SQL("CREATE DATABASE {} ENCODING 'UTF8' TEMPLATE template0").format(sql.Identifier(dbname)))
        conn = psycopg.connect(dbname=dbname, autocommit=True, **details)

    with conn:
        conn.add_notice_handler(lambda n: print("  ", n.message_primary) if n.severity_nonlocalized == "NOTICE" else None)
        count = "SELECT count(*) FROM pg_tables WHERE schemaname = ANY(%s)"
        schemas = [f"{s}_schema" for s in ("core", "compliance", "audit", "document", "workflow", "security", "billing", "notice", "communication", "system")]
        existing = conn.execute(count, (schemas,)).fetchone()[0]
        version = conn.info.server_version // 10000
        print(f'\nConnected to "{dbname}" on {host} (PostgreSQL {version}). AuditLens tables found: {existing}')
        if version < 14:
            tell("AuditLens needs PostgreSQL 14 or newer. Nothing was changed.")
            return 1
        if existing == 0:
            if not yes(f'Create the 10 schemas and 100 tables in "{dbname}" now?'):
                print("Nothing was changed.")
                return 0
            run_file(conn, DATABASE / "full" / "AuditLens_Create_All.sql")
            conn.execute("RESET ALL")
            print("  Tables created:", conn.execute(count, (schemas,)).fetchone()[0])
        elif existing != 100:
            tell("This database has a different AuditLens version. Nothing was changed.")
            return 1
        if conn.execute("SELECT count(*) FROM core_schema.tenants").fetchone()[0]:
            tell("It already contains data, so the sample data was not loaded.")
        else:
            print("\nThe sample data is for trying out the software. It adds demo logins with well-known passwords:\nnever load it into a live database.")
            if yes("Load the sample data into all 100 tables?" + ("\n\nIt is for trying out the software and adds demo logins with well-known passwords. Never load it into a live database." if WINDOW else "")):
                run_file(conn, DATABASE / "seed" / "AuditLens_Sample_Data.sql")

    if yes("\nSave this connection in backend/.env, so that the application uses it?"):
        socket = host.startswith("/")
        url = (f"postgresql://{quote(details['user'], safe='')}{':' + quote(password, safe='') if password else ''}@"
               f"{'' if socket else f'[{host}]' if ':' in host else host}{'' if socket else ':' + details['port']}/{quote(dbname, safe='')}"
               f"?sslmode={details['sslmode']}" + (f"&host={quote(host, safe='')}&port={details['port']}" if socket else ""))
        save_env(url)
        tell("Saved. The file is readable only by you. Never share it.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except psycopg.Error as e:
        tell(f"Stopped. Nothing from this step was saved: {(e.diag.message_primary or str(e)).strip()}")
        sys.exit(1)
    except (KeyboardInterrupt, EOFError):
        print("\nStopped.")
        sys.exit(1)

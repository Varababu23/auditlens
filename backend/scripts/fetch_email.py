"""Fetches new e-mail from the firm's Gmail inbox into AuditLens (Gmail API, provider "gmail"). Each mail is stored once:
the sender's address finds the client, attachments become client documents, and the team gets an alert. The mail is then
marked read in Gmail. Run every few minutes from backend/, for example with cron:
   */5 * * * *  cd /path/to/AuditLens/backend && .venv/bin/python scripts/fetch_email.py"""
import sys
import warnings
from pathlib import Path

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db  # noqa: E402
from app.modules.communication import channels, external  # noqa: E402


def main() -> int:
    with db.tx() as conn:
        firm = external.firm_for(conn, "email", channels.get_settings().gmail_sender)
    if firm is None:
        print("No firm uses this Gmail address with provider 'gmail' and the channel switched on (Communication > Admin).")
        return 1
    gmail = channels.provider("gmail")
    mails = gmail.fetch_unread()
    for gid, m in mails:
        result = external.receive(firm, m)
        gmail.mark_read(gid)
        print("duplicate" if result.get("duplicate") else f"stored from {m.sender}: {m.subject or ''}")
    print(f"{len(mails)} new mail(s).")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except channels.ChannelError as e:
        print(e)
        sys.exit(1)
    finally:
        db.close_pool()

"""Adds two SAMPLE firms with one person in every role, one client each, and every type of upload. Run from backend/:
   .venv/bin/python scripts/add_sample_firms.py          shows what would be added, changes nothing
   .venv/bin/python scripts/add_sample_firms.py --go     adds it (after an interruption: run it again, it continues)

It works through the same functions as the screens, so every rule of the application applies. Every file says that it is a sample.
The logins get random passwords. They are written to backend/.env.sample_firms, which only you can read."""
import os
import secrets
import struct
import sys
import warnings
import zlib
from pathlib import Path
from typing import Any, Dict, List, NamedTuple, Optional

warnings.filterwarnings("ignore")
sys.path[:0] = [str(Path(__file__).resolve().parents[1]), str(Path(__file__).resolve().parent)]

import httpx  # noqa: E402
from fastapi import HTTPException  # noqa: E402

from app.core import db  # noqa: E402
from app.core.deps import CurrentUser  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.core.storage import policies, s3  # noqa: E402
from app.core import subscriptions  # noqa: E402
from app.modules.clients import service as clients  # noqa: E402
from app.modules.clients.schemas import ClientCreate  # noqa: E402
from app.modules.communication import archive, service as chat  # noqa: E402
from app.modules.communication.schemas import MessageCreate, ThreadCreate  # noqa: E402
from app.modules.documents import service as documents  # noqa: E402
from app.modules.documents.schemas import UploadStart, VersionStart  # noqa: E402
from app.modules.users import service as users  # noqa: E402
from app.modules.users.schemas import UserCreate  # noqa: E402
from store_sample_files import NOTE, build  # noqa: E402

LOGINS = Path(__file__).resolve().parents[1] / ".env.sample_firms"
YEARS = ("2024-25", "2025-26", "2026-27")  # the last one is the current year
SUPER, CA, ARTICLE, CLIENT = "super_admin", "admin", "article", "client"

FIRMS = [
    dict(code="LOTUS", name="Lotus Associates", domain="lotus.demo", phone="98765110", client=("Coral Foods Private Limited", "Coral Foods", "LTSCF1111C"),
         people={SUPER: "Kavya Nambiar", CA: "Manish Joshi", ARTICLE: "Divya Pillai", CLIENT: "Suresh Bhat"}),
    dict(code="BANYAN", name="Banyan Associates", domain="banyan.demo", phone="98765120", client=("Silver Oak Furniture LLP", "Silver Oak Furniture", "BNYSF2222F"),
         people={SUPER: "Ritu Malhotra", CA: "Imran Sheikh", ARTICLE: "Neha Kulkarni", CLIENT: "George Thomas"}),
]


class File(NamedTuple):
    by: str                       # who uploads it
    module: str
    category: str
    name: str
    kind: Optional[str] = None    # document type
    year: Optional[str] = None
    scope: str = "client"
    chat_with: Optional[str] = None
    replaced: bool = False        # also upload a second version


FILES: List[File] = [
    # client papers
    File(ARTICLE, "onboarding", "certificate", "GST Registration Certificate.pdf", "registration_certificate"),
    File(CLIENT, "tasks", "requested", "Bank Statement.pdf", "Financials"),
    File(ARTICLE, "gst", "import", "GSTR-1 Import.xlsx", year="2026-27"),
    File(ARTICLE, "gst", "reconciliation", "Purchase Register.csv", year="2026-27"),
    File(CA, "gst", "acknowledgement", "GSTR-3B Acknowledgement.pdf", year="2026-27"),
    File(ARTICLE, "tds", "fvu", "26Q Q4.fvu", year="2025-26"),
    File(ARTICLE, "tds", "reconciliation", "TDS Ledger.xlsx", year="2025-26"),
    File(CA, "tds", "acknowledgement", "26Q Q4 Acknowledgement.pdf", year="2025-26"),
    File(CLIENT, "audit", "requested", "Fixed Asset Register.xlsx"),
    File(ARTICLE, "audit", "evidence", "Stock Count.pdf", year="2026-27"),
    File(CA, "audit", "working_paper", "Cash Verification.docx", year="2026-27"),
    File(CA, "notices", "response", "Reply to GST Notice.docx", year="2025-26"),
    File(CLIENT, "profile", "image", "Logo.png"),
    # the Documents page: every category
    File(ARTICLE, "general", "document", "Sales Register.xlsx", "GST", "2026-27"),
    File(ARTICLE, "general", "document", "Form 16.pdf", "TDS", "2025-26", replaced=True),
    File(CA, "general", "document", "Audit Report.pdf", "Audit", "2024-25"),
    File(CA, "general", "document", "Partnership Deed.pdf", "Legal"),
    File(ARTICLE, "general", "document", "Balance Sheet.xlsx", "Financials", "2026-27"),
    File(ARTICLE, "general", "document", "GST Notice.pdf", "Notices", "2025-26"),
    File(ARTICLE, "general", "document", "Visit Note.docx", "General", "2026-27"),
    # the firm's own files
    File(SUPER, "onboarding", "bulk_import", "Client List.csv", scope="firm"),
    File(SUPER, "templates", "document", "Engagement Letter.docx", "Audit", scope="firm"),
    File(CA, "checklists", "master", "Audit Checklist.xlsx", scope="firm"),
    # personal files and photos
    *[File(r, "staff", "document", "Personal Note.pdf", scope="staff") for r in (SUPER, CA, ARTICLE)],
    *[File(r, "profile", "image", "Photo.png", scope="staff") for r in (SUPER, CA, ARTICLE)],
    # chat files: every role sends one
    File(SUPER, "communication", "attachment", "Work Plan.pdf", scope="staff", chat_with=CA),
    File(CA, "communication", "attachment", "Instructions.docx", scope="staff", chat_with=ARTICLE),
    File(ARTICLE, "communication", "attachment", "Query List.xlsx", chat_with=CLIENT),
    File(CLIENT, "communication", "attachment", "Signed Letter.pdf", chat_with=CA),
]
CHATS = [(SUPER, CA), (CA, ARTICLE), (ARTICLE, CLIENT), (CA, CLIENT)]  # the first one starts the chat


def png() -> bytes:
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))  # noqa: E731
    pixels = b"".join(b"\x00" + b"\x2f\x6f\x4f" * 64 for _ in range(64))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 2, 0, 0, 0)) + chunk(b"tEXt", b"Comment\x00" + NOTE.encode()) + chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b"")


def contents(firm: Dict[str, Any], f: File, version: int = 1) -> bytes:
    ext = policies.extension_of(f.name)
    if ext == "png":
        return png()
    rows = [["Firm", firm["name"]], ["Client" if f.scope == "client" else "Person", firm["client"][1] if f.scope == "client" else firm["people"][f.by]], ["Note", NOTE]]
    return build(ext, f.name.rsplit(".", 1)[0], [f"Firm: {firm['name']}"] + ([f"Version {version}"] if version > 1 else []), [("Sample", ["Item", "Value"], rows)])


def people(conn, firm: Dict[str, Any]) -> Dict[str, CurrentUser]:
    rows = conn.execute("""SELECT u.user_id AS id, u.tenant_id, r.role_code AS role, u.email, u.full_name FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                             JOIN core_schema.tenants t ON t.tenant_id = u.tenant_id WHERE t.tenant_code = %s ORDER BY u.user_id""", (firm["code"],)).fetchall()
    return {r["role"]: CurrentUser(**r) for r in rows}


def add_firm(conn, firm: Dict[str, Any], passwords: Dict[str, str]) -> None:
    """Firm, financial years, four logins and one client, in one transaction: all of it or nothing."""
    mail = lambda role: f"{role.replace('_', '')}@{firm['domain']}"  # noqa: E731
    tid = conn.execute("""INSERT INTO core_schema.tenants (tenant_code, company_name, company_email, company_mobile, subscription_plan, max_users, storage_limit_gb, is_active)
                          VALUES (%s, %s, %s, %s, 'demo', 10, 10, true) RETURNING tenant_id""", (firm["code"], firm["name"], f"office@{firm['domain']}", firm["phone"] + "00")).fetchone()["tenant_id"]
    subscriptions.start(conn, tid, f"SUB-{firm['code']}-{YEARS[-1][:4]}", "demo", 10, 10, 10, 0, None)  # as M025 gave LOTUS and BANYAN
    for y in YEARS:
        conn.execute("""INSERT INTO core_schema.financial_years (tenant_id, year_code, starts_on, ends_on, is_current) VALUES (%s, %s, make_date(%s, 4, 1), make_date(%s, 3, 31), %s)""",
                     (tid, y, int(y[:4]), int(y[:4]) + 1, y == YEARS[-1]))
    first, _, last = firm["people"][SUPER].partition(" ")  # a firm's first super admin has nobody above them to create the login
    uid = conn.execute("""INSERT INTO core_schema.users (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
                                 failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active)
                          VALUES (%s, (SELECT role_id FROM core_schema.roles WHERE role_code = 'super_admin'), %s, %s, %s, %s, %s, %s, now(), 0, false, false, false, true) RETURNING user_id""",
                       (tid, first, last, firm["people"][SUPER], mail(SUPER), firm["phone"] + "01", hash_password(passwords[mail(SUPER)]))).fetchone()["user_id"]
    boss = CurrentUser(id=uid, tenant_id=tid, role=SUPER, email=mail(SUPER), full_name=firm["people"][SUPER])
    add = lambda role, n, **more: users.create_user(conn, boss, UserCreate(email=mail(role), full_name=firm["people"][role], role=role, phone=firm["phone"] + n,  # noqa: E731
                                                                          password=passwords[mail(role)], **more))["id"]
    ca = add(CA, "02")
    article = add(ARTICLE, "03", reports_to=ca)
    legal, trade, pan = firm["client"]
    client = clients.create_client(conn, boss, ClientCreate(legal_name=legal, trade_name=trade, pan=pan, contact_name=firm["people"][CLIENT], contact_email=mail(CLIENT), contact_phone=firm["phone"] + "04",
                                                            assigned_admin_id=ca, assigned_article_id=article, gst_enabled=True, tds_enabled=True, audit_enabled=True))["id"]
    add(CLIENT, "04", client_id=client)


def save_logins(passwords: Dict[str, str]) -> None:
    fd = os.open(LOGINS, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(fd, "w") as f:
        f.writelines(f"{mail} {pw}\n" for mail, pw in passwords.items())


def send(actor: CurrentUser, started: Dict[str, Any], name: str, data: bytes) -> None:
    r = httpx.post(started["upload"]["url"], data=started["upload"]["fields"], files={"file": (name, data)}, timeout=60)
    if r.status_code not in (200, 201, 204):
        raise RuntimeError(f"S3 refused {name} ({r.status_code})")
    documents.complete_upload(actor, started["document_id"])


def add_file(firm: Dict[str, Any], who: Dict[str, CurrentUser], client_id, f: File) -> str:
    actor, data = who[f.by], contents(firm, f)
    with db.tx() as conn:
        old = conn.execute("""SELECT document_id, (SELECT count(*) FROM document_schema.document_versions v WHERE v.document_id = d.document_id AND v.upload_status = 'available') AS versions
                                FROM document_schema.documents d WHERE tenant_id = %s AND uploaded_by = %s AND module = %s AND document_category = %s AND document_name = %s
                                 AND upload_status = 'available' AND NOT is_deleted""", (actor.tenant_id, actor.id, f.module, f.category, f.name.rsplit(".", 1)[0])).fetchone()
        if old is None:
            started = documents.start_upload(conn, actor, UploadStart(owner_scope=f.scope, client_id=client_id if f.scope == "client" else None, module=f.module, category=f.category,
                                                                      name=f.name.rsplit(".", 1)[0], document_type=f.kind, financial_year=f.year, file_name=f.name, file_size_bytes=len(data)))
    if old is None:
        send(actor, started, f.name, data)
    doc = old["document_id"] if old else started["document_id"]
    if f.replaced and (old is None or old["versions"] < 2):
        data = contents(firm, f, 2)
        with db.tx() as conn:
            started = documents.start_version(conn, actor, doc, VersionStart(file_name=f.name, file_size_bytes=len(data), change_summary="Corrected copy (sample)"))
        send(actor, started, f.name, data)
    with db.tx() as conn:
        if f.chat_with and conn.execute("SELECT 1 FROM communication_schema.message_attachments WHERE document_id = %s", (doc,)).fetchone() is None:
            t = chat.create_thread(conn, actor, ThreadCreate(participant_ids=[who[f.chat_with].id]))["id"]
            chat.send_message(conn, actor, t, MessageCreate(content=f"Please see the attached file: {f.name} (sample)", attachments=[{"document_id": doc}]))
        return conn.execute("SELECT file_path FROM document_schema.documents WHERE document_id = %s", (doc,)).fetchone()["file_path"]


def add_chats(conn, firm: Dict[str, Any], who: Dict[str, CurrentUser]) -> None:
    for a, b in CHATS:
        t = chat.create_thread(conn, who[a], ThreadCreate(participant_ids=[who[b].id]))["id"]
        if conn.execute("SELECT 1 FROM communication_schema.messages WHERE conversation_id = %s LIMIT 1", (t,)).fetchone() is None:
            chat.send_message(conn, who[a], t, MessageCreate(content=f"Hello {firm['people'][b].split()[0]}, this is a sample chat."))
            chat.send_message(conn, who[b], t, MessageCreate(content=f"Hello {firm['people'][a].split()[0]}, received (sample)."))


def main(go: bool) -> int:
    with db.tx() as conn:
        missing = [f for f in FIRMS if not people(conn, f)]
    print(f"Firms to add: {', '.join(f['name'] for f in missing) or 'none, both are there'}")
    print(f"Per firm: 4 logins (one in every role), 1 client, 3 financial years, 4 chats, {len(FILES)} documents ({len(FILES) + sum(f.replaced for f in FILES)} files).")
    if not go:
        print("Nothing was changed. Add --go to do it.")
        return 0
    region_bucket = s3.location()
    for firm in missing:
        passwords = {f"{r.replace('_', '')}@{firm['domain']}": secrets.token_urlsafe(9) for r in (SUPER, CA, ARTICLE, CLIENT)}
        save_logins(passwords)  # first: a login whose password is lost would be useless
        with db.tx() as conn:
            add_firm(conn, firm, passwords)
        print(f"added   {firm['name']}")
    for firm in FIRMS:
        with db.tx() as conn:
            who = people(conn, firm)
            client_id = conn.execute("SELECT organization_id FROM core_schema.organizations WHERE tenant_id = %s AND pan_number = %s", (who[SUPER].tenant_id, firm["client"][2])).fetchone()["organization_id"]
            add_chats(conn, firm, who)
        for f in FILES:
            print("stored ", add_file(firm, who, client_id, f))
    for key in archive.export():
        print("stored ", key)
    print(f"Done, in bucket {region_bucket[1]}. Logins: {LOGINS}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main("--go" in sys.argv[1:]))
    except (s3.StorageError, HTTPException, httpx.HTTPError, RuntimeError) as e:
        print("STOPPED. What was added stays; run this again to continue:", getattr(e, "detail", None) or e.__cause__ or e)
        sys.exit(1)
    finally:
        db.close_pool()

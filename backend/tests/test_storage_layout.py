"""Where files go: firm / financial year / role / person, and what a closed year means."""
import re
from concurrent.futures import ThreadPoolExecutor

import psycopg
import pytest

from tests.files import API, PDF, PNG, complete, download, office, send, start, upload
from tests.test_documents import me, path, row, run


def num(row_id):
    return int(str(row_id)[-12:])


def new_client(client, sa, name, pan):
    return client.post(f"{API}/clients", headers=sa, json={"legal_name": name, "pan": pan, "contact_name": "x", "contact_email": "x@x.test", "contact_phone": "12345"}).json()["id"]


@pytest.fixture(scope="module")
def mine(client, sa):
    return new_client(client, sa, "Layout Pvt. Ltd.", "LAYAA1111A")


@pytest.fixture(scope="module")
def now(client, pg_env):
    return row(pg_env, "select y.year_code from core_schema.financial_years y join core_schema.tenants t using (tenant_id) where t.tenant_code='DEMO' and y.is_current")[0]


def fy(year):
    return f"FY_{year[:4]}_{int(year[:4]) + 1}"


# client papers: module, category, type, chosen year -> year folder ("now" = the firm's current year), folder under the client
CLIENT_FILES = [
    ("general", "document", "GST", "2025-26", "2025-26", "documents/gst"), ("general", "document", "Legal", "2025-26", "2025-26", "documents/legal"),
    ("general", "document", "Financials", "2024-25", "2024-25", "documents/financials"), ("general", "document", "Notices", "2025-26", "2025-26", "documents/notices"),
    ("general", "document", "Something else", None, None, "documents/general"), ("tds", "acknowledgement", None, "2025-26", "2025-26", "documents/tds"),
    ("onboarding", "certificate", "registration_certificate", None, None, "documents/registration"), ("onboarding", "certificate", None, "2025-26", None, "documents/registration"),
    ("tasks", "requested", "GST", None, "now", "documents/gst"), ("audit", "requested", None, None, "now", "documents/audit"), ("audit", "requested", None, "2024-25", "2024-25", "documents/audit"),
    ("communication", "attachment", None, None, "now", "communication/documents")]


@pytest.mark.parametrize("module,category,kind,given,expected,folder", CLIENT_FILES)
def test_client_files(client, admin, mine, now, pg_env, module, category, kind, given, expected, folder):
    d = upload(client, admin, client_id=mine, module=module, category=category, document_type=kind, financial_year=given)
    year = now if expected == "now" else expected
    assert re.fullmatch(rf"AuditLens/\w+_\d+/{fy(year) if year else 'common'}/clients/Layout_Pvt_Ltd_{num(mine)}/{folder}/a_\d{{3}}\.pdf", path(pg_env, d["id"]))
    assert d.get("financial_year") == year


def test_staff_and_firm_files(client, sa, admin, article, now, pg_env):
    for h, role in ((sa, "super_admin"), (admin, "admins"), (article, "articles")):
        d = upload(client, h, owner_scope="staff", module="communication", category="attachment")
        assert re.search(rf"/{fy(now)}/{role}/\w+_{num(me(client, h)['id'])}/communication/documents/a_\d{{3}}\.pdf$", path(pg_env, d["id"]))
    boss = num(me(client, sa)["id"])
    for h in (sa, admin):  # also when a CA adds it: the firm's own files lie with the super admin
        d = upload(client, h, owner_scope="firm", module="checklists", category="master", file_name="My List.xlsx", content=office())
        assert re.search(rf"/{fy(now)}/super_admin/\w+_{boss}/firm_documents/checklists/my_list_\d{{3}}\.xlsx$", path(pg_env, d["id"]))
        assert client.delete(f"{API}/documents/{d['id']}", headers=sa).status_code == 204


# ---------------- names and numbers ----------------
def test_numbers_continue_and_are_never_reused(client, admin, mine, pg_env):
    up = lambda name, **f: upload(client, admin, client_id=mine, file_name=name, financial_year="2024-25", document_type="TDS", **f)  # noqa: E731
    a, b = up("Form 16.pdf"), up("form-16.PDF")
    assert [x["file_name"] for x in (a, b)] == ["form_16_001.pdf", "form_16_002.pdf"] and b["original_file_name"] == "form-16.PDF"
    assert client.delete(f"{API}/documents/{b['id']}", headers=admin).status_code == 204
    assert up("Form 16.pdf")["file_name"] == "form_16_003.pdf"
    assert up("Form 16.png", content=PNG)["file_name"] == "form_16_001.png" and up("Form 16_003.pdf")["file_name"] == "form_16_003_001.pdf"
    assert up("कर.pdf")["file_name"] == "document_001.pdf"
    r = client.post(f"{API}/documents/{a['id']}/versions", headers=admin, json={"file_name": "Form 16.pdf", "file_size_bytes": len(PDF)}).json()
    send(r["upload"], PDF)
    assert complete(client, admin, a["id"]).json()["file_name"] == "form_16_004.pdf"  # a replacement: next number, same folder
    assert path(pg_env, a["id"], 2).rsplit("/", 1)[0] == path(pg_env, a["id"], 1).rsplit("/", 1)[0]


def test_twenty_uploads_at_the_same_moment(client, admin, mine, pg_env):
    one = lambda i: start(client, admin, client_id=mine, file_name="rush.pdf", financial_year="2024-25", content=PDF + b"%d" % i)  # noqa: E731
    with ThreadPoolExecutor(20) as pool:
        got = list(pool.map(one, range(20)))
    assert [r.status_code for r in got] == [201] * 20
    assert sorted(path(pg_env, r.json()["document_id"])[-7:-4] for r in got) == [f"{i:03d}" for i in range(1, 21)]


def test_a_file_the_database_does_not_know_is_never_replaced(client, admin, mine, bucket, pg_env):
    first = path(pg_env, upload(client, admin, client_id=mine, file_name="busy.pdf", financial_year="2024-25")["id"])
    for n in ("002", "003"):
        bucket.put_object(Key=first.replace("_001.", f"_{n}."), Body=b"not ours")
    d = upload(client, admin, client_id=mine, file_name="busy.pdf", financial_year="2024-25", content=PDF + b"ours")
    assert d["file_name"] == "busy_004.pdf" and path(pg_env, d["id"]).endswith("/busy_004.pdf") and download(client, admin, d["id"]).content.endswith(b"ours")
    for n in ("002", "003"):
        o = bucket.Object(first.replace("_001.", f"_{n}."))
        assert o.get()["Body"].read() == b"not ours"
        o.delete()


# ---------------- folders stay the same ----------------
def test_same_names_and_new_names(client, sa, admin, pg_env):
    a, b = new_client(client, sa, "Same & Sons", "STOCC3333C"), new_client(client, sa, "Same & Sons", "STODD4444D")
    folder = lambda c: path(pg_env, upload(client, admin, client_id=c)["id"]).split("/")[4]  # noqa: E731
    assert (folder(a), folder(b)) == (f"Same_Sons_{num(a)}", f"Same_Sons_{num(b)}")
    run(pg_env, "update core_schema.organizations set legal_name='Completely New', trade_name='Completely New' where organization_id=%s", a)
    assert folder(a) == f"Same_Sons_{num(a)}"


def test_new_role_new_folder_old_files_still_open(client, sa, pg_env):
    from app.core.security import hash_password
    run(pg_env, """insert into core_schema.users (tenant_id,role_id,first_name,full_name,email,mobile,password_hash,failed_login_attempts,email_verified,mobile_verified,mfa_enabled,is_active)
                   select tenant_id,(select role_id from core_schema.roles where role_code='article'),'Asha','Asha Nair','asha@o.test','9000000077',%s,0,true,true,false,true
                     from core_schema.tenants where tenant_code='DEMO'""", hash_password("Asha@12345"))

    def login():
        r = client.post(f"{API}/auth/login", json={"email": "asha@o.test", "password": "Asha@12345"})
        client.cookies.clear()
        return {"Authorization": f"Bearer {r.json()['access_token']}"}
    h = login()
    n, old = num(me(client, h)["id"]), upload(client, h, owner_scope="staff", module="staff", category="document")
    run(pg_env, "update core_schema.users set role_id=(select role_id from core_schema.roles where role_code='admin'), full_name='Asha Menon' where email='asha@o.test'")
    h = login()
    new = upload(client, h, owner_scope="staff", module="staff", category="document")
    assert f"/articles/Asha_Nair_{n}/" in path(pg_env, old["id"]) and f"/admins/Asha_Nair_{n}/" in path(pg_env, new["id"])
    assert download(client, h, old["id"]).status_code == 200


def test_two_firms_never_share_a_folder(client, admin, other_firm, mine, pg_env):
    firm = me(client, other_firm)["firm_id"]
    assert start(client, other_firm, owner_scope="staff", module="staff", category="document", financial_year="2025-26").status_code == 422  # the year exists, but not for this firm
    assert start(client, other_firm, owner_scope="staff", module="communication", category="attachment").status_code == 409                   # this firm has no current year
    d = upload(client, other_firm, owner_scope="staff", module="staff", category="document")
    assert path(pg_env, d["id"]).startswith(f"AuditLens/Third_{num(firm)}/common/super_admin/")
    assert client.get(f"{API}/documents/{d['id']}", headers=admin).status_code == 404


# ---------------- financial years ----------------
@pytest.mark.parametrize("year", ["2019-20", "2025-27", "2025", "../..", "25-26"])
def test_unknown_year_refused(client, admin, mine, year):
    assert start(client, admin, client_id=mine, financial_year=year).status_code == 422


def test_closed_year_is_read_only(client, admin, article, mine, pg_env, capsys):
    from scripts import financial_year as tool
    cmd = lambda *a: tool.main([*a, "--firm", "DEMO"])  # noqa: E731
    done = upload(client, admin, client_id=mine, financial_year="2024-25", file_name="closed.pdf")
    waiting = start(client, admin, client_id=mine, financial_year="2024-25", file_name="late.pdf").json()
    assert cmd("close", "2024-25") == 0
    try:
        assert start(client, admin, client_id=mine, financial_year="2024-25").status_code == 409
        assert client.post(f"{API}/documents/{done['id']}/versions", headers=admin, json={"file_name": "a.pdf", "file_size_bytes": 9}).status_code == 409
        assert client.delete(f"{API}/documents/{done['id']}", headers=admin).status_code == 409
        assert client.put(f"{API}/documents/{done['id']}/verified", headers=admin, json={"verified": True}).status_code == 409
        send(waiting["upload"], PDF)
        assert complete(client, admin, waiting["document_id"]).status_code == 409  # started before closing, sent after: also refused
        assert download(client, admin, done["id"]).content == PDF
        assert start(client, admin, client_id=mine, financial_year="2025-26").status_code == 201 and cmd("current", "2024-25") == 1
    finally:
        assert cmd("reopen", "2024-25") == 0
    assert complete(client, admin, waiting["document_id"]).status_code == 200  # and works again after reopening


def test_next_year_copies_nothing(client, sa, admin, mine, now, bucket, pg_env, capsys):
    from scripts import financial_year as tool
    cmd = lambda *a: tool.main([*a, "--firm", "DEMO"])  # noqa: E731
    before, following = {o.key for o in bucket.objects.all()}, f"{int(now[:4]) + 1}-{(int(now[:4]) + 2) % 100:02d}"
    shown = len(client.get(f"{API}/documents", headers=sa, params={"module": "checklists"}).json())
    assert cmd("add", following) == 0 and cmd("add", following) == 1 and cmd("add", "2030-32") == 1 and cmd("current", "2040-41") == 1
    assert cmd("current", following) == 1 and "starts only on" in capsys.readouterr().out  # too early
    assert cmd("current", following, "--force") == 0
    try:
        assert cmd("close", following) == 1  # the current year cannot be closed
        assert {o.key for o in bucket.objects.all()} == before and len(client.get(f"{API}/documents", headers=sa, params={"module": "checklists"}).json()) == shown
        d = upload(client, admin, client_id=mine, module="communication", category="attachment")
        assert d["financial_year"] == following and f"/{fy(following)}/" in path(pg_env, d["id"])
    finally:
        assert cmd("current", now) == 0


# ---------------- profile images ----------------
def test_profile_images(client, sa, admin, article, clientuser, two, pg_env):
    photo = dict(module="profile", category="image", file_name="me.png", content=PNG)
    mine = upload(client, article, owner_scope="staff", **photo)
    assert re.search(rf"/common/articles/\w+_{num(me(client, article)['id'])}/profile_images/me_001\.png$", path(pg_env, mine["id"])) and "financial_year" not in mine
    assert start(client, article, owner_scope="staff", module="profile", category="image", file_name="me.pdf").status_code == 422
    assert start(client, article, owner_scope="staff", module="profile", category="image", file_name="me.png", size=3 * 1024 * 1024).status_code == 422
    assert start(client, article, client_id=two[0], **photo).status_code in (403, 404)                      # a client's logo: the CA or the client
    logo = upload(client, admin, client_id=two[0], **photo)
    assert f"/common/clients/Storage_One_{num(two[0])}/profile_images/" in path(pg_env, logo["id"])
    assert client.delete(f"{API}/documents/{mine['id']}", headers=admin).status_code in (403, 404)           # not someone else's photo
    ids = lambda **p: {d["id"] for d in client.get(f"{API}/documents", headers=article, params=p).json()}    # noqa: E731
    assert mine["id"] not in ids() and mine["id"] in ids(module="profile")                                   # photos are not in the document list


# ---------------- nothing waits for S3 inside a database transaction ----------------
def test_starting_an_upload_does_not_ask_s3(client, admin, mine, monkeypatch):
    from app.core.storage import s3
    monkeypatch.setattr(s3, "size_of", lambda k: pytest.fail("S3 was asked"))
    assert start(client, admin, client_id=mine).status_code == 201


def test_every_stored_path_has_the_agreed_form(client, pg_env):
    with psycopg.connect(pg_env) as c:
        paths = [r[0] for r in c.execute("select file_path from document_schema.document_versions")]
    form = re.compile(r"AuditLens/[A-Za-z0-9_]+_\d+/(FY_\d{4}_\d{4}|common)/(super_admin|admins|articles|clients)/[A-Za-z0-9_]+_\d+/"
                      r"(documents/[a-z]+|communication/documents|firm_documents/(templates|checklists|client_import)|profile_images)/[a-z0-9_]+_\d{3,}\.[a-z]+")
    assert paths and [p for p in paths if not form.fullmatch(p)] == []

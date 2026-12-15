"""GST, TDS, audit, Work Center, calendar, checklists and approvals through the real HTTP API, on the sample data."""
import subprocess
from contextlib import contextmanager
from pathlib import Path
from app.core.ids import to_number, to_uuid as U  # the API shows ids as numbers; SQL needs the stored uuid

import psycopg
import pytest
from psycopg.rows import dict_row

from tests.conftest import PG_BIN, _login

DB = Path(__file__).resolve().parents[2] / "database"


@pytest.fixture(scope="module")
def api(client, pg_env):
    with psycopg.connect(pg_env, autocommit=True) as c:
        c.execute("DROP DATABASE IF EXISTS auditlens_screens")
        c.execute("CREATE DATABASE auditlens_screens")
    url = pg_env.replace("/auditlens_test?", "/auditlens_screens?")
    for f in ("full/AuditLens_Create_All.sql", "seed/AuditLens_Sample_Data.sql"):
        subprocess.run([f"{PG_BIN}/psql", url, "-v", "ON_ERROR_STOP=1", "-q", "-f", str(DB / f)], check=True, capture_output=True, text=True)
    from app.core import db

    @contextmanager
    def tx():
        with psycopg.connect(url, row_factory=dict_row) as c:
            yield c
    real, db.tx = db.tx, tx
    users = {n: _login(client, f"{n}@auditlens.demo", p) for n, p in
             {"superadmin": "super@123", "admin": "admin@123", "admin2": "admin@123", "article": "article@123", "article3": "article@123", "client": "client@123"}.items()}

    def call(who, method, path, code=200, /, **body):
        r = client.request(method, "/api/v1" + path, headers=users[who], json=body.get("_list", body) or None)
        assert r.status_code == code, f"{method} {path}: {r.status_code} {r.text}"
        return r.json() if r.content else None
    call.tx = tx
    call.headers = lambda who: users[who]
    yield call
    db.tx = real


def test_every_list_opens(api):
    for path, n in {"/compliance/gst-returns": 9, "/compliance/tds-returns": None, "/compliance/audits": 4, "/compliance/notices": 4, "/compliance/gst-registrations": None, "/compliance/portal-logins": None,
                    "/compliance/tans": None, "/compliance/reconciliations?module=gst": 1, "/compliance/reconciliations?module=tds": 1, "/compliance/firm/invoices": 1,
                    "/planner/events": None, "/planner/items": None, "/planner/checklists": 2, "/planner/approvals": None}.items():
        rows = api("admin", "GET", path)
        assert rows and (n is None or len(rows) == n), path
    assert api("admin", "GET", "/compliance/firm")["used_pans"] == 4
    assert len(api("admin", "GET", "/compliance/health")["client_scores"]) == 4
    for r in api("admin", "GET", "/compliance/gst-returns"):
        assert bool(api("admin", "GET", f"/compliance/gst-returns/{r['id']}")["sheets"]) == (r["return_type"] != "GSTR-7")
    for r in api("admin", "GET", "/compliance/tds-returns"):
        api("admin", "GET", f"/compliance/tds-returns/{r['id']}")
    for r in api("admin", "GET", "/compliance/audits"):
        a = api("admin", "GET", f"/compliance/audits/{r['id']}")
        assert a["stages"]


def test_no_password_is_ever_sent(api):
    rows = api("admin", "GET", "/compliance/portal-logins")
    assert set(rows[0]) == {"id", "client_id", "portal_type", "username", "has_password", "status"}


def test_client_login_sees_only_its_company(api):
    for path in ("/compliance/gst-returns", "/workcenter", "/planner/events", "/compliance/firm", "/compliance/portal-logins"):
        api("client", "GET", path, 403)
    ids = [c["id"] for c in api("admin", "GET", "/clients")]
    mine = api("client", "GET", "/clients")[0]["id"]
    assert {f["client_id"] for f in api("client", "GET", f"/compliance/clients/{mine}/filings")["gst"]} == {mine}
    other = next(i for i in ids if i != mine)
    api("client", "GET", f"/compliance/clients/{other}/filings", 404)


def test_gst_return_from_start_to_filed(api):
    reg = api("article", "GET", "/compliance/gst-registrations")[0]["id"]
    new = dict(gst_registration_id=reg, return_type="GSTR-1", financial_year="2026-27", period="December 2026")
    r = api("article", "POST", "/compliance/gst-returns", 201, **new)
    assert r["due_date"] == "2027-01-11" and r["filing_status"] == "draft"
    api("article", "POST", "/compliance/gst-returns", 409, **new)
    base = f"/compliance/gst-returns/{r['id']}"
    row = ["24AAGFR4521K1Z8", "Rama", "INV-1", "2026-12-05", "1,18,000", "24-Gujarat", "18%", "1,00,000", "0", "9000", "9000"]
    out = api("article", "POST", base + "/rows/b2b", values=row)["sheets"]["b2b"]
    assert float(out[0]["values"][7]) == 100000
    api("article", "POST", base + "/rows/b2b", 422, values=row[:3] + ["not a date"] + row[4:])
    api("article", "POST", base + "/rows/b2b", 422, values=row[:2] + ["", *row[3:]])
    api("article", "POST", base + "/rows/4", 404, values=["x"] * 5)
    assert out[0]["values"][5] == "24"
    row[2], row[3] = "INV-2", "06-12-2026"
    assert api("article", "PATCH", f"{base}/rows/b2b/{out[0]['id']}", values=row)["sheets"]["b2b"][0]["values"][2:4] == ["INV-2", "2026-12-06"]
    api("article", "PATCH", base, 403, status="filed", acknowledgement_number="AA1")
    api("admin", "PATCH", base, 422, status="filed")
    assert api("admin", "PATCH", base, status="filed", acknowledgement_number="AA1")["filed_date"]
    api("article", "POST", base + "/rows/b2b", 409, values=row)
    api("admin", "PATCH", base, 409, status="draft")
    b = api("article", "POST", "/compliance/gst-returns", 201, **{**new, "return_type": "GSTR-3B"})
    assert len(b["sheets"]["3_1"]) == 5 and b["due_date"] == "2027-01-20"


def test_reconciliation_is_worked_out_again(api):
    run = api("article", "GET", "/compliance/reconciliations?module=gst")[0]
    item = next(i for i in run["items"] if i["match_status"] == "mismatched")
    changed = api("article", "PATCH", f"/compliance/reconciliation-items/{item['item_id']}", books_amount=42100)
    assert float(changed["difference"]) == 100 and changed["match_status"] == "partial"
    assert api("article", "POST", f"/compliance/reconciliations/{run['id']}/auto-match")["matched"] == 1


def test_audit_work_is_saved(api):
    a = next(x for x in api("admin", "GET", "/compliance/audits") if x["status"] != "completed" and x["partner"] and x["manager"])
    base = f"/compliance/audits/{a['id']}"
    d = api("admin", "POST", base + "/observations", 201, title="Cash book not signed", severity="high", area="Cash")
    o = next(x for x in d["observations"] if x["title"] == "Cash book not signed")
    assert o["no"].startswith("OBS-") and d["activity"]
    assert next(x for x in api("admin", "PATCH", f"{base}/observations/{o['id']}", response="Signed now", status="resolved")["observations"] if x["id"] == o["id"])["status"] == "resolved"
    q = dict(section="Checklist", question="Is the cash book signed?", answer="Yes", documentation="Obtained", location="WP-01", remarks="Seen")
    api("admin", "PUT", base + "/answers", **q)
    saved = [x for x in api("admin", "PUT", base + "/answers", **{**q, "answer": "No"})["answers"] if x["question"] == q["question"]]
    assert len(saved) == 1 and saved[0]["answer"] == "No" and saved[0]["location"] == "WP-01"
    assert len(api("admin", "POST", base + "/papers", 201, title="Cash count")["papers"]) >= 1
    api("admin", "POST", base + "/complete", 409)
    api("article3", "POST", base + "/sign-off", 403, comments="no")


def test_audit_activity_is_not_mixed(api):
    """Ids start at 1 in every table: work on clause 1 must not show under another audit that is also number 1."""
    rows = api("admin", "GET", "/compliance/audits")
    details = {a["id"]: api("admin", "GET", f"/compliance/audits/{a['id']}") for a in rows}
    work = next((a, c) for a in details.values() if a["status"] != "completed" for c in a["clauses"] if c["id"] != a["id"])
    api("admin", "PATCH", f"/compliance/audits/{work[0]['id']}/clauses/{work[1]['id']}", comment="only here 4711")
    for aid in details:
        seen = any("only here 4711" in str(x["new_values"]) for x in api("admin", "GET", f"/compliance/audits/{aid}")["activity"])
        assert seen == (aid == work[0]["id"])


def test_new_audit_from_start_to_finish(api):
    c = api("admin", "GET", "/workcenter")["clients"][0]["id"]
    body = dict(client_id=c, audit_type="tax", financial_year="2024-25", due_date="2030-09-30")
    api("article", "POST", "/compliance/audits", 403, **body)
    api("admin", "POST", "/compliance/audits", 422, **{**body, "financial_year": "2024-29"})
    a = api("admin", "POST", "/compliance/audits", 201, **body)
    base = f"/compliance/audits/{a['id']}"
    assert a["status"] == "planning" and len(a["stages"]) == 6 and len(a["clauses"]) == 15 and a["partner"] and a["manager"]
    api("admin", "POST", "/compliance/audits", 409, **body)
    assert float(api("admin", "PATCH", base, materiality_overall="500000")["materiality_overall"]) == 500000
    assert float(api("admin", "PATCH", f"{base}/stages/{a['stages'][0]['id']}", status="completed")["progress"]) == 17
    r = api("admin", "POST", base + "/risks", 201, area="Cash", likelihood=4, impact=4)["risks"][0]
    assert float(r["score"]) == 16 and r["overall_risk"] == "high"
    api("admin", "POST", base + "/clauses", 201, no="Cl. 99", title="Own clause")
    api("admin", "POST", base + "/clauses", 409, no="Cl. 99", title="Own clause")
    d = api("admin", "POST", base + "/documents", 201, name="Bank statement")["documents"][0]
    other = next(x for x in api("admin", "GET", "/documents") if x["client_id"] != c)["id"]
    api("admin", "PATCH", f"{base}/documents/{d['id']}", 404, document_id=other)
    mine = next(x for x in api("admin", "GET", "/documents") if x["client_id"] == c)["id"]
    assert api("admin", "PATCH", f"{base}/documents/{d['id']}", document_id=mine)["documents"][0]["received"]
    w = api("admin", "POST", base + "/papers", 201, title="Cash count")["papers"][0]
    assert api("admin", "PATCH", f"{base}/papers/{w['id']}", status="approved", document_id=mine)["papers"][0]["document_id"] == mine
    api("admin", "POST", base + "/complete", 409)                                    # nobody has signed yet
    api("superadmin", "POST", base + "/sign-off", 409, comments="too early")
    api("admin", "PATCH", base, assigned_manager_id=None)
    assert "Choose a manager" in api("admin", "POST", base + "/complete", 409)["detail"]
    api("admin", "PATCH", base, assigned_manager_id=a["assigned_manager_id"])
    api("article", "POST", base + "/complete", 403)
    api("admin", "POST", base + "/sign-off", comments="ok")
    done = api("admin", "POST", base + "/complete")                                  # the CA's signature is enough
    assert done["status"] == "completed" and [s["level"] for s in done["sign_offs"]] == ["manager"]
    api("admin", "POST", base + "/risks", 409, area="Late", likelihood=1, impact=1)


def test_tds_return_from_start_to_filed(api):
    t = api("article", "GET", "/compliance/tans")[0]
    body = dict(client_id=t["client_id"], return_type="27Q", financial_year="2025-26", quarter="Q1")
    r = api("article", "POST", "/compliance/tds-returns", 201, **body)
    api("article", "POST", "/compliance/tds-returns", 409, **body)
    p = f"/compliance/tds-returns/{r['id']}"
    r = api("article", "POST", p + "/challans", bsr_code="0510308", challan_date="2025-07-05", challan_no="12", tds_amount="1000", interest="50")
    assert float(r["challans"][0]["deposit_amount"]) == 1050
    ch = r["challans"][0]["id"]
    r = api("article", "POST", p + "/deductees", deductee_name="Asha", pan="ABCDE1234F", section_code="195", amount_paid="10000", tds_deducted="1000", challan_id=ch)
    assert float(r["total_tds"]) == 1000 and float(r["deductee_rows"][0]["tds_rate"]) == 10
    api("article", "POST", p + "/deductees", 422, deductee_name="Asha", section_code="195", amount_paid="10", tds_deducted="1000")
    api("article", "DELETE", f"{p}/challans/{ch}", 409)
    api("article", "PATCH", p, 403, status="filed", acknowledgement_number="1")
    api("admin", "PATCH", p, 422, status="filed")
    assert api("admin", "PATCH", p, status="filed", acknowledgement_number="ACK1")["ack_no"] == "ACK1"
    api("admin", "DELETE", f"{p}/deductees/{r['deductee_rows'][0]['id']}", 409)


def test_work_item_from_start_to_done(api):
    board = api("admin", "GET", "/workcenter")
    assert len(board["items"]) == 6 and len(board["actions"]) == 3 and len(board["clients"]) == 4 and len(board["team"]) == 7
    ids = {t["name"]: t["id"] for t in board["team"]}
    w = api("admin", "POST", "/workcenter/items", 201, type="internal", title="Renew licence", client_name="Office", priority="critical", due_date="2030-01-10", assignee_ids=[ids["Rohan Verma"], ids["Sneha Iyer"]], lead_id=ids["Rohan Verma"])
    assert w["client"] == "Office" and w["lead_assignee"] == "Rohan Verma" and len(w["assignees"]) == 2 and w["priority"] == "critical"
    p = f"/workcenter/items/{w['id']}"
    api("article3", "GET", p, 404)
    assert any(x["title"] == "Work assigned to you" for x in api("article", "GET", "/alerts"))
    api("article", "POST", p + "/comments", 201, text="Started")
    q = api("article", "POST", p + "/queries", 201, text="Which office?")["queries"][0]
    assert api("admin", "POST", f"{p}/queries/{q['id']}/resolve", answer="Surat")["queries"][0]["response"] == "Surat"
    api("article", "POST", p + "/extension", 422, new_date="2029-01-01")
    api("article", "POST", p + "/extension", 201, new_date="2030-02-01", note="Waiting")
    act = next(x for x in api("admin", "GET", "/workcenter")["actions"] if x["work_item_id"] == w["id"] and x["type"] == "extension_request")
    api("article", "POST", f"/workcenter/actions/{act['id']}/resolve", 403, approve=True)
    api("admin", "POST", f"/workcenter/actions/{act['id']}/resolve", approve=True)
    api("article", "POST", p + "/reminders", 201, remind_at="2020-01-01T10:00:00+05:30", note="Old")
    assert any(x["title"] == "Reminder: Renew licence" for x in api("article", "GET", "/alerts"))
    api("article", "PATCH", p, 403, queue="done")
    api("article", "PATCH", p, 403, senior_review="done")
    assert api("article", "PATCH", p, queue="in_review", self_review="done")["due_date"] == "2030-02-01"
    done = api("admin", "PATCH", p, queue="done", senior_review="done", remarks="OK")
    assert done["progress"] == 100 and done["reviewed_by"] == "Priya Sharma" and done["remarks"] == "OK"
    assert not [x for x in api("admin", "GET", "/workcenter")["actions"] if x["work_item_id"] == w["id"]]
    moved = api("admin", "PATCH", p, assignee_ids=[ids["Sneha Iyer"]], lead_id=ids["Sneha Iyer"])
    assert moved["lead_assignee"] == "Sneha Iyer" and len(moved["assignment_history"]) == 3
    api("article", "GET", p, 404)


def test_notice_work_also_creates_the_notice(api):
    board = api("admin", "GET", "/workcenter")
    me = next(t["id"] for t in board["team"] if t["name"] == "Priya Sharma")
    api("admin", "POST", "/workcenter/items", 201, type="notice", title="Reply to notice", client_id=board["clients"][0]["id"], due_date="2030-01-10", assignee_ids=[me], lead_id=me, notice_no="N-77", authority="GST Office", severity="Demand Notice")
    assert any(n["notice_no"] == "N-77" for n in api("admin", "GET", "/compliance/notices"))


def test_calendar_personal_and_checklists(api):
    board = {t["name"]: t["id"] for t in api("admin", "GET", "/workcenter")["team"]}
    e = api("admin", "POST", "/planner/events", 201, title="Review", date="2030-01-01", type="Meetings", start_time="10:00", end_time="11:00", shared_with=[board["Rohan Verma"]])
    assert e["start_time"] == "10:00" and e["type"] == "Meetings"
    assert e["id"] in [x["id"] for x in api("article", "GET", "/planner/events")]
    assert e["id"] not in [x["id"] for x in api("article3", "GET", "/planner/events")]
    api("article", "DELETE", f"/planner/events/{e['id']}", 403)
    api("admin", "DELETE", f"/planner/events/{e['id']}", 204)
    i = next(x for x in api("article", "POST", "/planner/items", 201, kind="task", title="Mine only") if x["title"] == "Mine only")
    assert "Mine only" not in [x["title"] for x in api("admin", "GET", "/planner/items")]
    api("admin", "DELETE", f"/planner/items/{i['id']}", 404)
    body = dict(title="Month end", sub_heads=[{"title": "Books", "items": ["Sales", "Bank"]}])
    api("admin", "POST", "/planner/checklists", 422, **body, assignee_ids=[board["Karthik Rao"]])
    c = next(x for x in api("admin", "POST", "/planner/checklists", 201, **body, assignee_ids=[board["Rohan Verma"]]) if x["title"] == "Month end")
    line = c["sub_heads"][0]["items"][0]["id"]
    got = next(x for x in api("article", "POST", f"/planner/checklists/{c['id']}/items/{line}/toggle") if x["id"] == c["id"])
    assert got["sub_heads"][0]["items"][0]["done_by"] == "Rohan Verma"
    api("article3", "POST", f"/planner/checklists/{c['id']}/items/{line}/toggle", 404)
    api("article", "DELETE", f"/planner/checklists/{c['id']}", 403)


def test_new_user_needs_the_owner(api, client):
    body = dict(full_name="Kavya Nair", email="Kavya@auditlens.demo", role="article", password="Kavya@12345", permissions=["gst"])
    api("article", "POST", "/planner/approvals/users", 403, **body)
    r = api("admin", "POST", "/planner/approvals/users", 201, **body)
    api("admin", "POST", "/planner/approvals/users", 409, **body)
    assert "password" not in str(r).lower() and not r["can_decide"]
    login = {"email": "kavya@auditlens.demo", "password": "Kavya@12345"}
    assert client.post("/api/v1/auth/login", json=login).status_code == 401
    api("admin", "POST", f"/planner/approvals/{r['id']}/decide", 403, approve=True)
    api("superadmin", "POST", f"/planner/approvals/{r['id']}/decide", approve=True)
    assert client.post("/api/v1/auth/login", json=login).status_code == 200
    with api.tx() as c:
        assert "password_hash" not in c.execute("SELECT payload FROM workflow_schema.approval_requests WHERE approval_id = %s", (U(r["id"]),)).fetchone()["payload"]
        u = c.execute("SELECT a.full_name, ca.full_name AS ca FROM core_schema.users a JOIN core_schema.users ca ON ca.user_id = a.reports_to WHERE a.email = 'kavya@auditlens.demo'").fetchone()
    assert u["ca"] == "Priya Sharma"


def test_permission_change_needs_the_owner(api):
    who = next(u for u in api("admin", "GET", "/users") if u["full_name"] == "Rohan Verma")
    rows = [{"screen": "tds", "can_view": True}, {"screen": "gst", "can_view": False}]
    r = api("admin", "POST", "/planner/approvals/permissions", 201, user_id=who["id"], permissions=rows)
    api("admin", "POST", f"/planner/approvals/{r['id']}/decide", 403, approve=True)
    assert not any(p["screen"] == "tds" for p in api("admin", "GET", f"/users/{who['id']}")["permissions"])
    api("superadmin", "POST", f"/planner/approvals/{r['id']}/decide", approve=True)
    assert {p["screen"]: p["can_view"] for p in api("admin", "GET", f"/users/{who['id']}")["permissions"]} == {"tds": True, "gst": False}


def test_onboarding_saves_the_whole_form(api, monkeypatch):
    from cryptography.fernet import Fernet
    from pydantic import SecretStr
    from app.core.config import get_settings
    key = Fernet.generate_key()
    body = dict(legal_name="Lotus Foods Pvt Ltd", pan="AABCL1234F", gstin="24AABCL1234F1Z5", contact_name="Nisha", contact_email="n@lotus.example", contact_phone="9800000001", address="1 Ring Road", state="Gujarat", gst_enabled=True, tds_enabled=True,
                details=dict(organization_type="private_limited", place={"address": "1 Ring Road", "city": "Surat", "state": "Gujarat", "pincode": "395001"}, state_code="24", incorporation_date="2015-04-01",
                             contacts=[{"type": "secondary", "name": "Amit"}], branches=[{"city": "Pune", "state": "Maharashtra", "state_code": "27", "pan": "AABCL1234F"}],
                             gst=[{"gstin": "24AABCL1234F1Z5", "username": "lotus", "password": "portal-pass"}, {"gstin": "27AABCL1234F1Z9"}, {"gstin": "29AABCL1234F1Z3"}],
                             registrations=[{"type": "TAN", "number": "SRTL12345K", "username": "SRTL12345K", "password": "traces-pass"}, {"type": "MSME", "number": "UDYAM-1"}], communication={"primary": "email"}))
    monkeypatch.setattr(get_settings(), "portal_secret_key", None)
    api("admin", "POST", "/clients", 503, **body)
    monkeypatch.setattr(get_settings(), "portal_secret_key", SecretStr(key.decode()))
    c = api("admin", "POST", "/clients", 201, **body)
    with api.tx() as conn:
        one = lambda q: conn.execute(q, (U(c["id"]),)).fetchone()
        assert one("SELECT count(*) AS n FROM core_schema.branches WHERE organization_id = %s")["n"] == 3
        assert one("SELECT count(*) AS n FROM core_schema.organization_registrations WHERE organization_id = %s")["n"] == 6
        saved = one("SELECT encrypted_gst_password AS p FROM compliance_schema.gst_registrations WHERE organization_id = %s AND encrypted_gst_password IS NOT NULL")["p"]
    assert "portal-pass" not in saved and Fernet(key).decrypt(saved.encode()) == b"portal-pass"
    logins = [x for x in api("admin", "GET", "/compliance/portal-logins") if x["client_id"] == c["id"]]
    assert {x["portal_type"] for x in logins} == {"GST", "TRACES"} and "pass" not in str([x["username"] for x in logins])
    assert any(t["tan"] == "SRTL12345K" for t in api("admin", "GET", "/compliance/tans"))
    api("admin", "POST", "/clients", 409, **{**body, "pan": "AABCL9999F", "gstin": None})
    api("admin", "POST", "/clients", 409, **{**body, "pan": "AABCL9999F"})


def test_change_password(api, client):
    api("article3", "POST", "/auth/change-password", 400, current_password="wrong", new_password="new-pass-123")
    api("article3", "POST", "/auth/change-password", 422, current_password="article@123", new_password="short")
    api("article3", "POST", "/auth/change-password", 204, current_password="article@123", new_password="new-pass-123")
    assert client.post("/api/v1/auth/login", json={"email": "article3@auditlens.demo", "password": "article@123"}).status_code == 401
    assert _login(client, "article3@auditlens.demo", "new-pass-123")


def test_role_based_ids(api):
    codes = {u["full_name"]: u["code"] for u in api("superadmin", "GET", "/users")}
    assert codes["Arjun Mehta"] == "sup_001" and (codes["Priya Sharma"], codes["Karthik Rao"]) == ("adm_001", "adm_002")
    assert (codes["Rohan Verma"], codes["Pooja Gupta"], codes["Rahul Desai"], codes["Meena Kapoor"]) == ("art_001", "art_004", "cli_001", "cli_004")
    new = lambda n, role: api("superadmin", "POST", "/users", 201, email=f"{n}@example.com", full_name=n, role=role, password="long-enough-1")  # noqa: E731
    a = new("idtest1", "article")
    n = int(a["code"][4:])
    assert a["code"] == f"art_{n:03d}" and n >= 5
    api("superadmin", "DELETE", f"/users/{a['id']}", 204)
    b = new("idtest2", "article")
    assert b["code"] == f"art_{n + 1:03d}"  # a number is never used twice
    moved = api("superadmin", "PATCH", f"/users/{b['id']}", role="admin")
    assert (moved["code"], moved["id"]) == ("adm_003", b["id"])
    assert api("superadmin", "PATCH", f"/users/{b['id']}", full_name="Id Test")["code"] == "adm_003"
    with api.tx() as conn:
        conn.execute("UPDATE core_schema.users SET employee_code = 'xyz' WHERE user_id = %s", (U(b["id"]),))
        assert conn.execute("SELECT employee_code AS c FROM core_schema.users WHERE user_id = %s", (U(b["id"]),)).fetchone()["c"] == "adm_003"
    api("superadmin", "DELETE", f"/users/{b['id']}", 204)
    assert all(c["code"] for c in api("admin", "GET", "/communications/contacts"))

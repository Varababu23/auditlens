"""Plain number ids at the edge of the API (app/core/ids.py), on the sample data."""
import re

from app.core.ids import to_number, to_uuid
from tests.test_screens import api  # noqa: F401  (the sample data fixture)

STORED = re.compile(r"0{8}-0{4}-0{4}-0{4}-\d{12}")


def test_conversion_rules():
    assert to_number("00000000-0000-0000-0000-000000000005") == "5"
    assert to_number("00000000-0000-0000-0000-000000000000") == "0"
    for same in ("2026-27", "DOC-261211-000000000090", "AABCS1429B", "12345678-1234-5678-1234-567812345678", ""):
        assert to_number(same) == same
    assert to_uuid("5") == to_uuid(5) == "00000000-0000-0000-0000-000000000005"
    assert to_uuid("999999999999") == "00000000-0000-0000-0000-999999999999"
    for same in ("1234567890123", 10 ** 12, True, None, "5a", "-5", "", "00000000-0000-0000-0000-000000000005", 2.0):
        assert to_uuid(same) == same


def test_no_answer_shows_a_stored_id(api, client):  # noqa: F811
    paths = ["/auth/me", "/users", "/clients", "/clients/1", "/clients/1/activity", "/documents", "/documents/financial-years", "/document-requests",
             "/workcenter", "/communications/threads", "/communications/contacts", "/alerts", "/planner/events", "/planner/items",
             "/planner/checklists", "/planner/approvals", "/dashboard", "/compliance/gst-returns", "/compliance/tds-returns", "/compliance/audits",
             "/compliance/notices", "/compliance/gst-registrations", "/compliance/health", "/compliance/firm", "/compliance/firm/invoices",
             "/compliance/clients/1/filings"]
    seen = 0
    for who in ("superadmin", "admin", "article"):
        for p in paths:
            body = api(who, "GET", p) if who != "article" or not p.startswith(("/users", "/compliance/firm")) else None
            text = str(body)
            assert not STORED.search(text), f"{who} {p}"
            seen += text.count("'id': '")
    assert seen > 100
    for p in ("/auth/me", "/clients/1", "/documents", "/communications/threads"):
        assert not STORED.search(str(api("client", "GET", p))), p


def test_number_and_stored_form_open_the_same_record(api):  # noqa: F811
    by_number = api("admin", "GET", "/clients/1")
    assert by_number["id"] == "1" and by_number == api("admin", "GET", "/clients/00000000-0000-0000-0000-000000000001")
    assert api("admin", "GET", "/documents?client_id=1") == api("admin", "GET", "/documents?client_id=00000000-0000-0000-0000-000000000001")
    api("admin", "GET", "/clients/999999", 404)


def test_numbers_go_in_and_come_out(api):  # noqa: F811
    users = {u["full_name"]: u["id"] for u in api("superadmin", "GET", "/users")}
    assert all(i.isdigit() for i in users.values())
    rohan = users["Rohan Verma"]
    item = api("admin", "POST", "/workcenter/items", 201, client_id=1, title="Number ids", type="gst_filing", due_date="2030-01-31", lead_id=int(rohan), assignee_ids=[rohan])
    assert item["id"].isdigit() and item["client_id"] == "1"
    assert rohan in str(api("admin", "GET", f"/workcenter/items/{item['id']}"))
    c = api("admin", "POST", "/clients", 201, legal_name="Number Co", pan="NUMBR1234N", contact_name="Asha", contact_email="n@n.test",
            contact_phone="9000012345", assigned_admin_id=users["Priya Sharma"], assigned_article_id=rohan)
    assert (c["pan"], c["contact_phone"], c["assigned_article"]["id"]) == ("NUMBR1234N", "9000012345", rohan)  # a long digit text that is not an id stays
    with api.tx() as conn:
        row = conn.execute("SELECT primary_contact_mobile AS m, assigned_article_id::text AS a FROM core_schema.organizations WHERE organization_id = %s", (to_uuid(c["id"]),)).fetchone()
    assert row == {"m": "9000012345", "a": to_uuid(rohan)}


def test_gst_tds_audit_answers_use_numbers_too(api):  # noqa: F811
    for p in ("/compliance/gst-returns", "/compliance/tds-returns", "/compliance/audits"):
        rows = api("admin", "GET", p)
        assert rows and all(r["id"].isdigit() for r in rows), p
        assert api("admin", "GET", f"{p}/{rows[0]['id']}")["id"] == rows[0]["id"]
    clients = {c["id"] for c in api("admin", "GET", "/clients")}
    assert {r["client_id"] for r in api("admin", "GET", "/compliance/gst-returns")} <= clients  # the GST screen matches these two lists


def test_bad_body_is_refused_not_broken(api):  # noqa: F811
    api("admin", "POST", "/clients", 422, legal_name="")
    bad = api("admin", "POST", "/workcenter/items", 422, client_id=1, title="x", type="nope", due_date="2030-01-31")
    assert "'1'" in str(bad) and not STORED.search(str(bad))  # error answers show numbers too
    assert not STORED.search(str(api("admin", "GET", "/clients/999999", 404)))


def test_no_fixed_digit_part_in_any_api_path(client):
    for path in client.get("/openapi.json").json()["paths"]:
        assert not any(part.isdigit() for part in path.split("/")), path

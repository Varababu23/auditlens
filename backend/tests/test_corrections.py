"""The corrections of the integration audit (docs: plan of 11 Dec 2026), through the real HTTP API on the sample data."""
from concurrent.futures import ThreadPoolExecutor
from app.core.ids import to_number, to_uuid as U  # the API shows ids as numbers; SQL needs the stored uuid

import pytest

from tests.test_screens import api  # noqa: F401  (the sample data fixture)

CLIENT = {"legal_name": "Check Co", "contact_name": "Asha", "contact_email": "a@check.test", "contact_phone": "9000012345"}


@pytest.fixture(scope="module")
def people(api):  # noqa: F811
    return {u["full_name"]: u for u in api("superadmin", "GET", "/users")}


def one(api, sql, *p):  # noqa: F811
    with api.tx() as c:
        return c.execute(sql, p).fetchone()


def test_ca_article_and_pan_are_checked(api, people):  # noqa: F811
    login = next(u for u in people.values() if u["role"] == "client")["id"]
    ca, article = people["Priya Sharma"]["id"], people["Rohan Verma"]["id"]
    for bad in ({"assigned_admin_id": login}, {"assigned_admin_id": article}, {"assigned_article_id": ca}, {"pan": "ABC"}, {"pan": "AABCS1429"}):
        api("admin", "POST", "/clients", 422, **{**CLIENT, **bad})
    c = api("admin", "POST", "/clients", 201, **{**CLIENT, "pan": " aapcc1234k "}, assigned_admin_id=ca, assigned_article_id=article)
    assert c["pan"] == "AAPCC1234K" and c["assigned_article"]["id"] == article
    api("admin", "PATCH", f"/clients/{c['id']}", 422, assigned_admin_id=login)
    api("admin", "POST", "/clients", 422, **{**CLIENT, "legal_name": "No Pan Co", "pan": ""})  # the PAN is required (A2, 12 Dec 2026)
    api("admin", "PATCH", f"/clients/{c['id']}", 422, pan="")                                    # and cannot be removed
    assert one(api, "SELECT count(*) AS n FROM core_schema.organizations WHERE legal_name = 'No Pan Co'")["n"] == 0


def test_client_update_reaches_the_copies(api):  # noqa: F811
    cid = one(api, """SELECT organization_id AS id FROM core_schema.organization_registrations WHERE registration_type = 'PAN' AND NOT is_deleted ORDER BY 1 LIMIT 1""")["id"]
    api("admin", "PATCH", f"/clients/{cid}", contact_name="New Person", contact_phone="9111122222", pan="aaxcc4321k", tds_enabled=False)
    r = one(api, """SELECT c.name, c.phone, c.email = o.primary_contact_email AS same_mail, r.registration_number AS pan, (SELECT bool_or(b.is_tds_applicable) FROM core_schema.branches b WHERE b.organization_id = o.organization_id) AS tds
                      FROM core_schema.organizations o JOIN core_schema.organization_contacts c ON c.organization_id = o.organization_id AND c.is_primary
                      JOIN core_schema.organization_registrations r ON r.organization_id = o.organization_id AND r.registration_type = 'PAN' WHERE o.organization_id = %s""", cid)
    assert r == {"name": "New Person", "phone": "9111122222", "same_mail": True, "pan": "AAXCC4321K", "tds": False}
    api("admin", "PATCH", f"/clients/{cid}", contact_name=None, trade_name="Kept")  # an empty name is ignored, not a server error
    assert one(api, "SELECT primary_contact_name AS n FROM core_schema.organizations WHERE organization_id = %s", cid)["n"] == "New Person"
    api("admin", "PATCH", f"/clients/{cid}", tds_enabled=True)


def test_emergency_contact_is_private(api):  # noqa: F811
    u = next(x for x in api("admin", "GET", "/users") if x.get("emergency_name"))
    assert u["emergency_phone"]
    me = api("article", "GET", "/auth/me")["id"]
    assert not [x for x in api("article", "GET", "/users") if x["id"] != me and ("emergency_name" in x or "emergency_phone" in x)]
    if u["id"] != me:
        assert "emergency_name" not in api("article", "GET", f"/users/{u['id']}")


def test_nobody_leaves_work_behind(api, people):  # noqa: F811
    for who in ("Priya Sharma", "Rohan Verma"):
        r = api("superadmin", "DELETE", f"/users/{people[who]['id']}", 409)
        assert "give this person's work" in r["detail"]
        api("superadmin", "PATCH", f"/users/{people[who]['id']}", 409, is_active=False)
    boss = api("superadmin", "GET", "/auth/me")["id"]
    for change in ({"role": "admin"}, {"is_active": False}):
        assert "super admin" in api("superadmin", "PATCH", f"/users/{boss}", 409, **change)["detail"]
    api("superadmin", "PATCH", f"/users/{people['Priya Sharma']['id']}", phone=people["Priya Sharma"].get("phone"), role="admin", is_active=True)  # nothing leaves: allowed
    new = api("superadmin", "POST", "/users", 201, full_name="Free Person", email="free@auditlens.demo", role="article", password="Free@12345")
    api("superadmin", "PATCH", f"/users/{new['id']}", is_active=False)
    api("superadmin", "DELETE", f"/users/{new['id']}", 204)


def test_client_link_ends_with_the_role(api):  # noqa: F811
    cid = one(api, "SELECT organization_id AS id FROM core_schema.organizations ORDER BY 1 LIMIT 1")["id"]
    u = api("superadmin", "POST", "/users", 201, full_name="Was Client", email="was@auditlens.demo", role="client", password="Client@12345", client_id=str(cid))
    assert u["client_id"] == to_number(str(cid))
    assert "client_id" not in api("superadmin", "PATCH", f"/users/{u['id']}", role="article")


def test_a_right_taken_away_is_enforced(api, people):  # noqa: F811
    who = people["Rohan Verma"]
    board = api("article", "GET", "/workcenter")
    assert board["items"] and api("article", "GET", "/documents") and api("article", "GET", "/communications/threads")
    old = api("superadmin", "GET", f"/users/{who['id']}")["permissions"]

    def put(rows):
        api("superadmin", "PUT", f"/users/{who['id']}/permissions", 200, _list=rows)

    put(old + [{"screen": s, "can_view": False} for s in ("workspace", "communication")])
    api("article", "GET", "/communications/threads", 403)
    held = api("article", "GET", "/workcenter")
    assert held["items"] == [] and held["actions"] == [] and held["team"] and held["clients"]  # Audit still has its lists
    assert api("article", "GET", "/documents")
    put([p for p in old if p["screen"] != "documents"] + [{"screen": "documents", "can_view": False}])
    api("article", "GET", "/documents", 403)
    put(old)
    assert api("article", "GET", "/documents") and api("article", "GET", "/workcenter")["items"]


def test_demo_users_only_in_an_empty_database(api, client):  # noqa: F811
    with api.tx() as c:
        c.execute("UPDATE core_schema.users SET email = 'renamed@auditlens.demo' WHERE email = 'article3@auditlens.demo'")
    n = one(api, "SELECT count(*) AS n FROM core_schema.users")["n"]
    assert client.post("/api/v1/auth/seed-demo").json()["users"] == []
    assert one(api, "SELECT count(*) AS n FROM core_schema.users")["n"] == n
    with api.tx() as c:
        c.execute("UPDATE core_schema.users SET email = 'article3@auditlens.demo' WHERE email = 'renamed@auditlens.demo'")


def test_same_notice_and_same_chat_once(api, people):  # noqa: F811
    board = api("admin", "GET", "/workcenter")
    me = people["Priya Sharma"]["id"]
    body = dict(type="notice", title="Same notice", client_id=board["clients"][0]["id"], due_date="2030-01-10", assignee_ids=[me], lead_id=me, notice_no="N-TWICE", authority="GST Office")
    new = api("superadmin", "POST", "/users", 201, full_name="Chat Person", email="chat@auditlens.demo", role="article", password="Chat@12345", reports_to=me)
    with ThreadPoolExecutor(8) as ex:
        list(ex.map(lambda _: api("admin", "POST", "/workcenter/items", 201, **body), range(8)))
        ids = {t["id"] for t in ex.map(lambda _: api("admin", "POST", "/communications/threads", 201, participant_ids=[new["id"]]), range(8))}
    assert one(api, "SELECT count(*) AS n FROM notice_schema.notices WHERE notice_no = 'N-TWICE'")["n"] == 1
    assert one(api, "SELECT count(*) AS n FROM workflow_schema.tasks WHERE task_title = 'Same notice'")["n"] == 8
    assert len(ids) == 1 and one(api, "SELECT count(*) AS n FROM communication_schema.conversation_participants WHERE user_id = %s", U(new["id"]))["n"] == 1


def test_years_come_from_the_firm(api):  # noqa: F811
    rows = api("article", "GET", "/documents/financial-years")
    assert [r["year"] for r in rows] == sorted((r["year"] for r in rows), reverse=True) and sum(r["is_current"] for r in rows) == 1
    with api.tx() as c:
        mine = c.execute("SELECT count(*) AS n FROM core_schema.financial_years f JOIN core_schema.tenants t USING (tenant_id) WHERE t.tenant_code = 'DEMO'").fetchone()["n"]
    assert len(rows) == mine
    api("client", "GET", "/documents/financial-years", 403)


def test_only_the_owner_completes_an_event(api, people):  # noqa: F811
    e = api("admin", "POST", "/planner/events", 201, title="Ours", date="2030-03-01", type="Meetings", shared_with=[people["Rohan Verma"]["id"]])
    api("article", "POST", f"/planner/events/{e['id']}/toggle", 403)
    assert api("admin", "POST", f"/planner/events/{e['id']}/toggle")["completed"] is True

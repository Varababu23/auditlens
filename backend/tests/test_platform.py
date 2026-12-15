"""The platform owner ("Superior Admin"): firms, their Super Admins, passwords, billing and logs (12 Dec 2026)."""
from tests.conftest import sign_in  # noqa: E402
import pytest

API = "/api/v1"


@pytest.fixture(scope="module")
def owner(client, pg_env):
    from app.core import db
    from scripts import platform_owner
    with db.tx() as conn:
        assert platform_owner.make(conn, "Platform Owner", "owner@platform.test", "Owner@12345") == "added"
        assert platform_owner.make(conn, "Platform Owner", "owner@platform.test", "Owner@12345") == "already there"  # a second run adds nothing
        assert platform_owner.make(conn, "Someone", "admin@auditlens.demo", "Owner@12345").startswith("STOPPED")    # a firm login is never taken over
    h = login(client, "owner@platform.test", "Owner@12345")
    for code, name, price in (("professional", "Professional", 24999), ("enterprise", "Enterprise", 99999)):  # plans live in the database now
        r = client.post(f"{API}/platform/plans", headers=h, json={"code": code, "name": name, "billing_cycle": "annual", "max_clients": 50,
                                                                  "max_users": 25, "storage_gb": 50, "price": price})
        assert r.status_code in (201, 409), r.text
    return h


def activate(client, firm, password):
    """The new Super Admin opens the activation link and chooses a password (nobody else knows it)."""
    link = firm["activation_link"]
    assert link["purpose"] == "activation"
    assert client.post(f"{API}/auth/link/use", json={"token": link["link"].split("#")[1], "new_password": password}).status_code == 204


def login(client, email, password, code=200):
    r = sign_in(client, email, password)
    client.cookies.clear()
    assert r.status_code == code, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"} if code == 200 else r.json()


NEW = dict(code="ORCHID", name="Orchid & Co", email="office@orchid.test", mobile="9811122233", plan="professional", max_users=10, max_clients=40,
           storage_limit_gb=20, amount=24999, admin_name="Meera Rao", admin_email="meera@orchid.test", admin_mobile="9811122234")


def test_only_the_owner_reaches_the_platform(client, owner, sa, admin, clientuser):
    for h in (sa, admin, clientuser):
        assert client.get(f"{API}/platform/firms", headers=h).status_code == 403
    firms = client.get(f"{API}/platform/firms", headers=owner).json()
    assert "DEMO" in {f["code"] for f in firms} and "PLATFORM" not in {f["code"] for f in firms}
    demo = next(f for f in firms if f["code"] == "DEMO")
    assert demo["users"] > 3 and demo["current_year"] and demo["id"].isdigit()
    assert client.get(f"{API}/clients", headers=owner).status_code == 403  # the owner sees no client data of a firm
    assert "PLATFORM" not in str(client.get(f"{API}/users", headers=sa).json())


def test_new_firm_with_its_super_admin(client, owner):
    r = client.post(f"{API}/platform/firms", headers=owner, json=NEW)
    assert r.status_code == 201, r.text
    firm = r.json()
    assert (firm["code"], firm["users"], firm["clients"], firm["subscription_status"]) == ("ORCHID", 1, 0, "active") and firm["current_year"]
    activate(client, firm, "Meera@12345")
    assert client.post(f"{API}/platform/firms", headers=owner, json=NEW).status_code == 409                       # same code again
    assert client.post(f"{API}/platform/firms", headers=owner, json={**NEW, "code": "ORCHID2"}).status_code == 409  # same e-mail
    meera = login(client, "meera@orchid.test", "Meera@12345")
    me = client.get(f"{API}/auth/me", headers=meera).json()
    assert me["role"] == "super_admin" and me["firm_id"] == firm["id"]
    assert client.get(f"{API}/clients", headers=meera).json() == []                                              # nothing of another firm
    years = client.get(f"{API}/documents/financial-years", headers=meera).json()
    assert len(years) == 2 and sum(y["is_current"] for y in years) == 1


def test_switch_off_firm_and_reset_password(client, owner):
    firm = next(f for f in client.get(f"{API}/platform/firms", headers=owner).json() if f["code"] == "ORCHID")
    meera = login(client, "meera@orchid.test", "Meera@12345")
    r = client.patch(f"{API}/platform/firms/{firm['id']}", headers=owner, json={"is_active": False})
    assert r.status_code == 200 and r.json()["is_active"] is False
    assert client.get(f"{API}/auth/me", headers=meera).status_code == 401                                         # out at once
    assert "switched off" in login(client, "meera@orchid.test", "Meera@12345", 403)["detail"]
    client.patch(f"{API}/platform/firms/{firm['id']}", headers=owner, json={"is_active": True})
    users = client.get(f"{API}/platform/firms/{firm['id']}/users", headers=owner).json()
    uid = next(u["id"] for u in users if u["email"] == "meera@orchid.test")
    for _ in range(5):
        login(client, "meera@orchid.test", "wrong-password", 401)
    assert next(u for u in client.get(f"{API}/platform/firms/{firm['id']}/users", headers=owner).json() if u["id"] == uid)["locked"]
    # the owner never types a person's password (A3): a one-time link lets the person choose it, and unlocks the login
    assert client.post(f"{API}/platform/users/{uid}/reset-password", headers=owner, json={"new_password": "Fresh@12345"}).status_code in (404, 405)
    r = client.post(f"{API}/platform/users/{uid}/password-link", headers=owner)
    assert r.status_code == 201
    assert client.post(f"{API}/auth/link/use", json={"token": r.json()["link"].split("#")[1], "new_password": "Fresh@12345"}).status_code == 204
    login(client, "meera@orchid.test", "Meera@12345", 401)
    login(client, "meera@orchid.test", "Fresh@12345")                                                             # unlocked, new password
    assert client.put(f"{API}/platform/users/{uid}/active", headers=owner, json={"is_active": False}).status_code == 204
    login(client, "meera@orchid.test", "Fresh@12345", 403)
    client.put(f"{API}/platform/users/{uid}/active", headers=owner, json={"is_active": True})
    me = client.get(f"{API}/auth/me", headers=owner).json()
    assert client.post(f"{API}/platform/users/{me['id']}/password-link", headers=owner).status_code == 404  # not for the owner's own login


def test_billing_and_logs(client, owner):
    bill = client.get(f"{API}/platform/billing", headers=owner).json()
    sub = next(s for s in bill["subscriptions"] if s["code"].startswith("SUB-ORCHID-"))
    r = client.patch(f"{API}/platform/subscriptions/{sub['id']}", headers=owner, json={"plan": "enterprise", "max_users": 30, "status": "active"})
    assert r.status_code == 200 and (r.json()["plan"], r.json()["max_users"]) == ("Enterprise", 30)
    firm = next(f for f in client.get(f"{API}/platform/firms", headers=owner).json() if f["code"] == "ORCHID")
    assert (firm["plan"], firm["max_users"]) == ("enterprise", 30)
    assert client.patch(f"{API}/platform/subscriptions/{sub['id']}", headers=owner, json={"plan": "gold"}).status_code == 422
    logs = client.get(f"{API}/platform/logs", headers=owner, params={"limit": 50}).json()
    actions = {(a["entity_type"], a["action"]) for a in logs["activity"]}
    assert {("tenant", "create"), ("tenant", "status_change"), ("subscription", "update")} <= actions and logs["logins"]
    assert any((a["details"] or {}).get("link") == "password_reset" for a in logs["activity"])
    one = client.get(f"{API}/platform/logs", headers=owner, params={"firm_id": firm["id"]}).json()
    assert one["logins"] and {x["firm"] for x in one["logins"]} == {"Orchid & Co"}


# ---------------- A2: plans from the database, PAN limit, expiry, payments (12 Dec 2026) ----------------
LIMIT = dict(code="FERN", name="Fern & Co", email="office@fern.test", mobile="9811133344", plan="professional", max_clients=3,
             admin_name="Asha Fern", admin_email="asha@fern.test", admin_mobile="9811133345")


def _client(client, h, n, pan, active=True):
    return client.post(f"{API}/clients", headers=h, json={"legal_name": f"Fern client {n}", "pan": pan, "contact_name": "x", "contact_email": f"c{n}@fern.test",
                                                          "contact_phone": "9000000000", "is_active": active})


@pytest.fixture(scope="module")
def fern(client, owner):
    r = client.post(f"{API}/platform/firms", headers=owner, json={**LIMIT, "tan": "hydf12345a", "city": "Hyderabad", "pin_code": "500001", "firm_type": "llp"})
    assert r.status_code == 201, r.text
    f = r.json()
    activate(client, f, "Asha@12345")
    assert (f["tan"], f["city"], f["firm_type"], f["status"], f["pan_capacity"], f["pans_used"]) == ("HYDF12345A", "Hyderabad", "llp", "active", 3, 0)
    assert f["max_users"] == 25 and f["storage_limit_gb"] == 50          # taken from the plan, not from the code
    sub = next(s for s in client.get(f"{API}/platform/billing", headers=owner).json()["subscriptions"] if s["firm"] == "Fern & Co")
    return {"firm": f, "sub": sub, "h": login(client, "asha@fern.test", "Asha@12345")}


def test_plans_come_from_the_catalogue(client, owner):
    plans = {p["code"]: p for p in client.get(f"{API}/platform/plans", headers=owner).json()}
    assert {"professional", "enterprise"} <= set(plans) and plans["enterprise"]["storage_gb"] == 50
    r = client.post(f"{API}/platform/firms", headers=owner, json={**LIMIT, "code": "NOPLAN", "email": "x@noplan.test", "admin_email": "a@noplan.test", "plan": "gold"})
    assert r.status_code == 422 and "Choose one of" in r.json()["detail"]
    assert client.post(f"{API}/platform/plans", headers=owner, json={"code": "enterprise", "name": "Ent", "billing_cycle": "annual", "max_clients": 1,
                                                                    "max_users": 1, "storage_gb": 1, "price": 1}).status_code == 409
    r = client.patch(f"{API}/platform/plans/{plans['enterprise']['id']}", headers=owner, json={"tax_percent": 18, "grace_days": 15})
    assert r.status_code == 200 and (float(r.json()["tax_percent"]), r.json()["grace_days"]) == (18.0, 15)


def test_pan_limit_counts_each_pan_once_and_refuses_when_full(client, owner, fern):
    h = fern["h"]
    assert client.get(f"{API}/clients/pan-limit", headers=h).json()["free"] == 3
    ids = [_client(client, h, i, f"FERNA000{i}A").json()["id"] for i in (1, 2, 3)]
    r = _client(client, h, 4, "FERNA0004A")
    assert r.status_code == 409 and "PAN limit" in r.json()["detail"]
    assert _client(client, h, 5, "FERNA0001A").status_code == 409            # the same PAN is the same client
    # a switched-off client frees its place; switching it on again needs a free place
    assert client.patch(f"{API}/clients/{ids[0]}", headers=h, json={"is_active": False}).status_code == 200
    assert _client(client, h, 4, "FERNA0004A").status_code == 201
    r = client.patch(f"{API}/clients/{ids[0]}", headers=h, json={"is_active": True})
    assert r.status_code == 409 and "PAN limit" in r.json()["detail"]
    # a new PAN on a client keeps one place, not two
    assert client.patch(f"{API}/clients/{ids[1]}", headers=h, json={"pan": "FERNB0002B"}).status_code == 200
    use = client.get(f"{API}/clients/pan-limit", headers=h).json()
    assert (use["used"], use["capacity"], use["can_add"]) == (3, 3, False)
    # a switched-off client can be added at the limit: it takes no place
    assert _client(client, h, 6, "FERNA0006A", active=False).status_code == 201


def test_lower_limit_is_allowed_with_a_warning_and_extra_places_help(client, owner, fern):
    sid = fern["sub"]["id"]
    r = client.patch(f"{API}/platform/subscriptions/{sid}", headers=owner, json={"max_clients": 1, "note": "downgrade"})
    assert r.status_code == 200 and "already uses 3" in r.json()["warning"]
    assert _client(client, fern["h"], 7, "FERNA0007A").status_code == 409
    r = client.patch(f"{API}/platform/subscriptions/{sid}", headers=owner, json={"extra_pan_capacity": 3})
    assert r.status_code == 200 and r.json()["pan_capacity"] == 4 and "warning" not in r.json()
    assert _client(client, fern["h"], 7, "FERNA0007A").status_code == 201


def test_expired_subscription_blocks_new_clients_only(client, owner, fern):
    sid, h = fern["sub"]["id"], fern["h"]
    client.patch(f"{API}/platform/subscriptions/{sid}", headers=owner, json={"extra_pan_capacity": 10})
    assert client.patch(f"{API}/platform/subscriptions/{sid}", headers=owner, json={"expiry_date": "2020-01-01"}).status_code == 422  # before the start
    r = client.patch(f"{API}/platform/subscriptions/{sid}", headers=owner, json={"status": "expired"})
    assert r.status_code == 200
    r = _client(client, h, 8, "FERNA0008A")
    assert r.status_code == 403 and "expired" in r.json()["detail"]
    assert len(client.get(f"{API}/clients", headers=h).json()) == 6                 # nothing is removed, everything stays readable
    first = client.get(f"{API}/clients", headers=h).json()[0]["id"]
    assert client.patch(f"{API}/clients/{first}", headers=h, json={"contact_name": "Still works"}).status_code == 200
    client.patch(f"{API}/platform/subscriptions/{sid}", headers=owner, json={"status": "active"})
    assert _client(client, h, 8, "FERNA0008A").status_code == 201
    hist = client.get(f"{API}/platform/billing", headers=owner).json()
    assert any(s["id"] == sid and s["status"] == "active" for s in hist["subscriptions"])


def test_twenty_saves_at_once_never_pass_the_limit(client, owner, pg_env):
    """20 clients added at the same moment against 5 free places: exactly 5 are saved."""
    import threading
    from fastapi import HTTPException
    from app.core import db
    from app.core.deps import CurrentUser
    from app.modules.clients import service as clients
    from app.modules.clients.schemas import ClientCreate
    r = client.post(f"{API}/platform/firms", headers=owner, json={**LIMIT, "code": "RACE", "email": "office@race.test", "max_clients": 5,
                                                                   "admin_email": "boss@race.test", "admin_mobile": "9811133399"})
    assert r.status_code == 201, r.text
    activate(client, r.json(), "Boss@12345")
    with db.tx() as c:
        boss = CurrentUser(**c.execute("""SELECT u.user_id AS id, u.tenant_id, 'super_admin' AS role, u.email, u.full_name FROM core_schema.users u
                                           WHERE u.email = 'boss@race.test'""").fetchone())
    done, refused, gate = [], [], threading.Barrier(20)

    def add(i):
        gate.wait()
        try:
            with db.tx() as c:
                clients.create_client(c, boss, ClientCreate(legal_name=f"Race {i}", pan=f"RACEA{i:04d}A", contact_name="x", contact_email="x@r.test", contact_phone="90000"))
            done.append(i)
        except HTTPException as e:
            refused.append(e.status_code)

    ts = [threading.Thread(target=add, args=(i,)) for i in range(20)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    assert len(done) == 5 and refused == [409] * 15
    with db.tx() as c:
        assert c.execute("SELECT count(*) AS n FROM billing_schema.pan_ledger WHERE tenant_id = %s AND status = 'active'", (boss.tenant_id,)).fetchone()["n"] == 5


def test_invoice_and_payments(client, owner, fern):
    r = client.post(f"{API}/platform/invoices", headers=owner, json={"subscription_id": fern["sub"]["id"], "invoice_no": "INV-FERN-1", "amount": 1000, "due_date": "2027-01-10"})
    assert r.status_code == 201, r.text
    inv = r.json()["id"]
    pay = lambda amount, ref: client.post(f"{API}/platform/invoices/{inv}/payments", headers=owner,  # noqa: E731
                                          json={"amount": amount, "paid_on": "2027-01-05", "mode": "upi", "reference": ref})
    assert pay(400, "UPI-1").json()["status"] == "unpaid"
    assert pay(100, "UPI-1").status_code == 409                                      # same reference twice
    assert pay(700, "UPI-2").status_code == 422                                      # more than is due
    r = pay(600, "UPI-3")
    assert r.status_code == 201 and (r.json()["status"], float(r.json()["received"])) == ("paid", 1000.0)
    assert client.post(f"{API}/platform/invoices", headers=owner, json={"subscription_id": fern["sub"]["id"], "invoice_no": "INV-FERN-1", "amount": 5,
                                                                        "due_date": "2027-01-10"}).status_code == 409
    assert len([p for p in client.get(f"{API}/platform/billing", headers=owner).json()["payments"] if p["invoice_no"] == "INV-FERN-1"]) == 2


def test_firm_status_archived_signs_everyone_out(client, owner, fern):
    h = login(client, "asha@fern.test", "Asha@12345")
    r = client.patch(f"{API}/platform/firms/{fern['firm']['id']}", headers=owner, json={"status": "archived", "district": "Hyderabad"})
    assert r.status_code == 200 and (r.json()["status"], r.json()["is_active"], r.json()["district"]) == ("archived", False, "Hyderabad")
    assert client.get(f"{API}/auth/me", headers=h).status_code == 401
    r = client.patch(f"{API}/platform/firms/{fern['firm']['id']}", headers=owner, json={"status": "active"})
    assert (r.json()["status"], r.json()["is_active"]) == ("active", True)
    assert client.patch(f"{API}/platform/firms/{fern['firm']['id']}", headers=owner, json={"tan": "BAD"}).status_code == 422


def test_firm_details_can_be_changed_and_cleared(client, owner, fern):
    fid = fern["firm"]["id"]
    r = client.patch(f"{API}/platform/firms/{fid}", headers=owner, json={"state": "Telangana", "city": "", "pin_code": "", "firm_type": ""})
    assert r.status_code == 200, r.text
    f = r.json()
    assert (f["state"], f["city"], f["pin_code"], f["firm_type"]) == ("Telangana", None, None, None)  # emptied fields are cleared
    assert f["name"] == "Fern & Co"
    assert client.patch(f"{API}/platform/firms/{fid}", headers=owner, json={"name": ""}).status_code == 422  # the name can never be emptied
    assert client.patch(f"{API}/platform/firms/{fid}", headers=owner, json={"pin_code": "5000"}).status_code == 422


def test_a_monthly_plan_gets_one_month(client, owner):
    from datetime import date
    from app.core import financial_years
    r = client.post(f"{API}/platform/plans", headers=owner, json={"code": "monthly", "name": "Monthly", "billing_cycle": "monthly", "max_clients": 5,
                                                                  "max_users": 5, "storage_gb": 5, "price": 999})
    assert r.status_code == 201, r.text
    body = {**NEW, "code": "MONTHLY", "name": "Monthly & Co", "email": "office@monthly.test", "admin_email": "boss@monthly.test", "mobile": "9811155501", "admin_mobile": "9811155502", "plan": "monthly",
            "max_users": None, "max_clients": None, "storage_limit_gb": None, "amount": None}
    assert client.post(f"{API}/platform/firms", headers=owner, json=body).status_code == 201
    sub = next(s for s in client.get(f"{API}/platform/billing", headers=owner).json()["subscriptions"] if s["firm"] == "Monthly & Co")
    today = financial_years.today()
    days = (date.fromisoformat(sub["expiry_date"]) - today).days
    assert 26 <= days <= 30 and sub["billing_frequency"] == "monthly", sub

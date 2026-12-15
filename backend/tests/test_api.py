from tests.conftest import sign_in  # noqa: E402
import uuid

from app.core.ids import to_number, to_uuid as U  # the API shows ids as numbers; SQL needs the stored uuid

from tests.files import upload

API = "/api/v1"


def uid(h, client):
    return client.get(f"{API}/auth/me", headers=h).json()["id"]


# ---------------- auth ----------------
def test_login_me_and_bad_password(client, sa):
    me = client.get(f"{API}/auth/me", headers=sa).json()
    assert me["role"] == "super_admin" and me["email"] == "superadmin@auditlens.demo"
    assert me["id"].isdigit() and me["firm_id"].isdigit()  # ids are plain numbers
    uuid.UUID(U(me["id"]))  # and stand for the stored uuid
    assert client.post(f"{API}/auth/login", json={"email": "admin@auditlens.demo", "password": "nope"}).status_code == 401
    assert client.get(f"{API}/auth/me").status_code == 401


def test_refresh_rotation_and_logout(client):
    r = client.post(f"{API}/auth/login", json={"email": "article@auditlens.demo", "password": "article@123"})
    old = r.cookies.get("refresh_token"); assert old
    client.cookies.clear()
    client.cookies.set("refresh_token", old, path="/api/v1/auth")
    r2 = client.post(f"{API}/auth/refresh"); assert r2.status_code == 200 and r2.json()["access_token"]
    new = r2.cookies.get("refresh_token"); assert new and new != old
    client.cookies.clear(); client.cookies.set("refresh_token", old, path="/api/v1/auth")
    assert client.post(f"{API}/auth/refresh").status_code == 401  # rotated token cannot be reused
    client.cookies.clear(); client.cookies.set("refresh_token", new, path="/api/v1/auth")
    assert client.post(f"{API}/auth/logout").status_code == 200
    assert client.post(f"{API}/auth/refresh").status_code == 401
    client.cookies.clear()


def test_refresh_token_not_stored_raw(client, pg_env):
    import psycopg
    client.post(f"{API}/auth/login", json={"email": "admin@auditlens.demo", "password": "admin@123"})
    with psycopg.connect(pg_env) as c:
        n = c.execute("select count(*) from core_schema.user_sessions where length(refresh_token)<>64").fetchone()[0]
    assert n == 0
    client.cookies.clear()


# ---------------- users ----------------
def test_users_crud_and_permissions(client, sa, admin, article):
    body = {"email": "new.user@firm.test", "full_name": "New User", "role": "article", "password": "Passw0rd!x", "emergency_name": "EM", "emergency_phone": "9111111111"}
    assert client.post(f"{API}/users", json=body, headers=admin).status_code == 403          # only super admin
    r = client.post(f"{API}/users", json=body, headers=sa); assert r.status_code == 201, r.text
    u = r.json(); assert u["role"] == "article" and "phone" not in u                          # optional phone -> NULL mobile
    assert client.post(f"{API}/users", json=body, headers=sa).status_code == 409              # duplicate email
    perms = [{"screen": "gst", "can_view": True, "can_create": True, "can_edit": False, "can_delete": False}]
    p = client.put(f"{API}/users/{u['id']}/permissions", json=perms, headers=sa); assert p.status_code == 200 and p.json()[0]["can_create"] is True
    p2 = client.put(f"{API}/users/{u['id']}/permissions", json=[{"screen": "tds", "can_view": True}], headers=sa).json()
    assert [x["screen"] for x in p2] == ["tds"]                                                # replaced set
    assert client.patch(f"{API}/users/{u['id']}", json={"full_name": "Renamed User", "is_active": False}, headers=sa).json()["is_active"] is False
    assert client.post(f"{API}/auth/login", json={"email": "new.user@firm.test", "password": "Passw0rd!x"}).status_code == 403  # inactive
    assert any(x["id"] == u["id"] for x in client.get(f"{API}/users", headers=article).json())
    assert client.delete(f"{API}/users/{u['id']}", headers=sa).status_code == 204
    assert client.get(f"{API}/users/{u['id']}", headers=sa).status_code == 404


def test_client_role_cannot_list_users(client, clientuser):
    assert client.get(f"{API}/users", headers=clientuser).status_code == 403


# ---------------- clients ----------------
def make_client(client, sa, name="Sunrise Textiles Pvt Ltd", pan="AABCS1429B", gstin="27AABCS1429B1ZB"):
    admin_id = uid(sa, client)
    r = client.post(f"{API}/clients", headers=sa, json={
        "legal_name": name, "trade_name": "Sunrise", "gstin": gstin, "pan": pan, "contact_name": "Rahul", "contact_email": "r@x.test",
        "contact_phone": "9870011111", "address": "12 Industrial Estate", "state": "Gujarat", "assigned_admin_id": admin_id,
        "gst_enabled": True, "tds_enabled": True, "audit_enabled": False})
    assert r.status_code == 201, r.text
    return r.json()


def test_clients_flow(client, sa, article, admin):
    c = make_client(client, sa)
    assert c["gstin"] == "27AABCS1429B1ZB" and c["pan"] == "AABCS1429B" and c["gst_enabled"] is True and c["assigned_admin"]["role"] == "super_admin"
    assert "Gujarat" in c["address"] and c["state"] == "Gujarat"
    assert client.post(f"{API}/clients", headers=sa, json={"legal_name": "Dup", "pan": "AABCS1429B", "contact_name": "a", "contact_email": "a@a.aa", "contact_phone": "123"}).status_code == 409
    assert client.post(f"{API}/clients", headers=article, json={"legal_name": "X", "contact_name": "a", "contact_email": "a@a.aa", "contact_phone": "123"}).status_code == 403
    u = client.patch(f"{API}/clients/{c['id']}", headers=admin, json={"trade_name": "Sunrise 2", "audit_enabled": True}).json()
    assert u["trade_name"] == "Sunrise 2" and u["audit_enabled"] is True
    assert any(x["id"] == c["id"] for x in client.get(f"{API}/clients", headers=article).json())
    act = client.get(f"{API}/clients/{c['id']}/activity", headers=sa).json()
    assert [a["action"] for a in act][:2] == ["update", "create"]
    assert client.get(f"{API}/clients/{uuid.uuid4()}", headers=sa).status_code == 404


def test_client_user_sees_only_linked_client(client, sa, clientuser, pg_env):
    import psycopg
    c1 = make_client(client, sa, "Linked Co", "AAAAA1111A", "29AAAAA1111A1Z5")
    c2 = make_client(client, sa, "Other Co", "BBBBB2222B", "29BBBBB2222B1Z5")
    me = client.get(f"{API}/auth/me", headers=clientuser).json()
    with psycopg.connect(pg_env, autocommit=True) as c:
        c.execute("insert into core_schema.user_organizations (tenant_id,user_id,organization_id,is_primary) values (%s,%s,%s,true)", (U(me["firm_id"]), U(me["id"]), U(c1["id"])))
    me2 = client.get(f"{API}/auth/me", headers=clientuser).json(); assert me2["client_id"] == c1["id"]
    ids = [x["id"] for x in client.get(f"{API}/clients", headers=clientuser).json()]
    assert ids == [c1["id"]] and client.get(f"{API}/clients/{c2['id']}", headers=clientuser).status_code == 404


# ---------------- tasks + alerts + dashboard ----------------
def test_tasks_alerts_dashboard(client, sa, admin, article):
    c = make_client(client, sa, "Task Co", "CCCCC3333C", "27CCCCC3333C1Z5")
    art = uid(article, client)
    assert client.get(f"{API}/tasks", headers=admin).status_code == 404  # the old way around the Work Center rules is closed
    t = client.post(f"{API}/workcenter/items", headers=admin, json={"client_id": c["id"], "type": "gst_filing", "title": "GSTR-1 May", "assignee_ids": [art], "lead_id": art, "priority": "high", "due_date": "2099-01-15"})
    assert t.status_code == 201, t.text
    t = t.json(); assert t["queue"] == "todo" and t["assignee_ids"] == [art]
    al = client.get(f"{API}/alerts?unread_only=true", headers=article).json()
    assert any(a["title"] == "Work assigned to you" and a["severity"] == "info" and not a["is_read"] for a in al)
    d = client.get(f"{API}/dashboard", headers=article).json()
    assert d["stats"]["active_tasks"] >= 1 and d["stats"]["total_clients"] >= 1 and d["upcoming_deadlines"][0]["title"]
    assert client.patch(f"{API}/alerts/{al[0]['id']}/read", headers=article).status_code == 204
    assert client.post(f"{API}/alerts/read-all", headers=article).status_code == 204
    assert client.get(f"{API}/alerts?unread_only=true", headers=article).json() == []
    assert client.patch(f"{API}/workcenter/items/{t['id']}", headers=article, json={"queue": "done"}).status_code == 403  # only a CA finishes work
    assert client.patch(f"{API}/workcenter/items/{t['id']}", headers=admin, json={"queue": "done"}).json()["queue"] == "done"
    assert client.get(f"{API}/dashboard", headers=article).json()["stats"]["overdue_count"] >= 0


# ---------------- communication (1-to-1, unread) ----------------
def test_communication_unread_and_attachments(client, sa, admin, article):
    a_id, b_id = uid(admin, client), uid(article, client)
    th = client.post(f"{API}/communications/threads", headers=admin, json={"participant_ids": [b_id]}); assert th.status_code == 201, th.text
    th = th.json(); assert th["is_group"] is False and th["unread_count"] == 0 and sorted(th["participants"]) == sorted([a_id, b_id])
    assert client.post(f"{API}/communications/threads", headers=admin, json={"participant_ids": [b_id]}).json()["id"] == th["id"]  # idempotent pair
    assert client.post(f"{API}/communications/threads", headers=admin, json={"participant_ids": [b_id, uid(sa, client)], "is_group": True}).status_code == 422
    m = client.post(f"{API}/communications/threads/{th['id']}/messages", headers=admin, json={"content": "Please send the sales register"}); assert m.status_code == 201
    # recipient sees an unread indicator; sender does not
    bt = [t for t in client.get(f"{API}/communications/threads", headers=article).json() if t["id"] == th["id"]][0]
    at = [t for t in client.get(f"{API}/communications/threads", headers=admin).json() if t["id"] == th["id"]][0]
    assert bt["unread_count"] == 1 and at["unread_count"] == 0 and bt["last_message"].startswith("Please")
    assert client.get(f"{API}/communications/threads/{th['id']}/messages", headers=article).json()[0]["is_read"] is False  # listing does not mark read
    assert client.post(f"{API}/communications/threads/{th['id']}/read", headers=article).json() == {"marked": 1}
    bt = [t for t in client.get(f"{API}/communications/threads", headers=article).json() if t["id"] == th["id"]][0]
    assert bt["unread_count"] == 0
    msg = client.get(f"{API}/communications/threads/{th['id']}/messages", headers=admin).json()[0]
    assert msg["is_read"] is True and msg["read_at"]                                                                      # sender sees "seen"
    # the Super Admin may look in (M024), and it is logged; it does not mark anything read
    assert client.get(f"{API}/communications/threads/{th['id']}/messages", headers=sa).status_code == 200
    assert client.post(f"{API}/communications/threads/{th['id']}/read", headers=sa).json() == {"marked": 0}
    assert any(a["thread_id"] == th["id"] for a in client.get(f"{API}/communications/overview", headers=sa).json()["access_log"])
    # document attachment inside chat
    c = make_client(client, sa, "Doc Co", "DDDDD4444D", "27DDDDD4444D1Z5")
    doc = upload(client, admin, client_id=c["id"], module="communication", category="attachment", file_name="register.csv", content=b"a,b\n1,2\n")
    sm = client.post(f"{API}/communications/threads/{th['id']}/messages", headers=admin, json={"content": "here", "attachments": [{"document_id": doc["id"]}]}).json()
    assert sm["attachments"][0]["document_id"] == doc["id"] and sm["file_name"] == "register.csv"
    bt = [t for t in client.get(f"{API}/communications/threads", headers=article).json() if t["id"] == th["id"]][0]; assert bt["unread_count"] == 1


# ---------------- tenant isolation ----------------
def test_tenant_isolation(client, sa, pg_env):
    import psycopg
    from app.core.security import hash_password
    c = make_client(client, sa, "Iso Co", "FFFFF6666F", "27FFFFF6666F1Z5")
    with psycopg.connect(pg_env, autocommit=True) as db:
        t2 = db.execute("""insert into core_schema.tenants (tenant_code,company_name,company_email,company_mobile,subscription_plan,max_users,storage_limit_gb,is_active)
                           values ('T2','Other Firm','o@o.test','9000000009','basic',5,1,true) returning tenant_id""").fetchone()[0]
        db.execute("""insert into core_schema.users (tenant_id,role_id,first_name,full_name,email,mobile,password_hash,failed_login_attempts,email_verified,mobile_verified,mfa_enabled,is_active)
                      values (%s,(select role_id from core_schema.roles where role_code='super_admin'),'O','Other Admin','other@o.test','9000000010',%s,0,true,true,false,true)""",
                   (t2, hash_password("Other@12345")))
    r = sign_in(client, "other@o.test", "Other@12345"); other = {"Authorization": f"Bearer {r.json()['access_token']}"}
    assert client.get(f"{API}/clients/{c['id']}", headers=other).status_code == 404
    assert client.get(f"{API}/clients", headers=other).json() == []
    assert client.get(f"{API}/users", headers=other).json()[0]["email"] == "other@o.test" and len(client.get(f"{API}/users", headers=other).json()) == 1

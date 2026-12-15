"""Gaps found in the other tabs (12 Dec 2026): Work Center tick on the server, real screen names only, the people limit."""
from tests.conftest import sign_in

API = "/api/v1"


def _person(client, sa, email, role="article", active=True):
    r = client.post(f"{API}/users", headers=sa, json={"email": email, "full_name": "Tick Test", "role": role, "password": "Tick@12345", "is_active": active})
    assert r.status_code == 201, r.text
    return r.json()


def test_work_center_actions_follow_the_tick(client, sa):
    u = _person(client, sa, "tick@demo.test")
    assert client.put(f"{API}/users/{u['id']}/permissions", headers=sa, json=[{"screen": "workspace", "can_view": False}]).status_code == 200
    r = sign_in(client, "tick@demo.test", "Tick@12345"); client.cookies.clear()
    h = {"Authorization": f"Bearer {r.json()['access_token']}"}
    board = client.get(f"{API}/workcenter", headers=h)
    assert board.status_code == 200 and board.json()["items"] == [] and board.json()["team"]  # the board still feeds other screens
    body = {"type": "internal", "title": "Not allowed", "due_date": "2030-01-31", "lead_id": u["id"], "assignee_ids": [u["id"]]}
    assert client.post(f"{API}/workcenter/items", headers=h, json=body).status_code == 403
    assert client.get(f"{API}/workcenter/items/1", headers=h).status_code == 403


def test_only_real_screens_can_be_ticked(client, sa):
    u = _person(client, sa, "screens@demo.test")
    assert client.put(f"{API}/users/{u['id']}/permissions", headers=sa, json=[{"screen": "calendar", "can_view": False}]).status_code == 422
    assert client.put(f"{API}/users/{u['id']}/permissions", headers=sa, json=[{"screen": "made-up", "can_view": True}]).status_code == 422
    assert client.put(f"{API}/users/{u['id']}/permissions", headers=sa, json=[{"screen": "subscription", "can_view": True}]).status_code == 200


def test_people_limit_counts_switched_on_people(client, sa, pg_env):
    import os
    import psycopg
    with psycopg.connect(os.environ["DATABASE_URL"], autocommit=True) as c:
        tid, = c.execute("SELECT tenant_id FROM core_schema.tenants WHERE tenant_code = 'DEMO'").fetchone()
        on, = c.execute("SELECT count(*) FROM core_schema.users WHERE tenant_id = %s AND is_active AND NOT is_deleted", (tid,)).fetchone()
        old, = c.execute("SELECT max_users FROM core_schema.tenants WHERE tenant_id = %s", (tid,)).fetchone()
        c.execute("UPDATE core_schema.tenants SET max_users = %s WHERE tenant_id = %s", (on + 1, tid))
    try:
        last = _person(client, sa, "last@demo.test")                                                   # takes the last place
        r = client.post(f"{API}/users", headers=sa, json={"email": "full@demo.test", "full_name": "Full", "role": "article", "password": "Tick@12345"})
        assert r.status_code == 409 and "active people" in r.json()["detail"]
        off = _person(client, sa, "off@demo.test", active=False)                                       # a switched-off person takes no place
        assert client.patch(f"{API}/users/{last['id']}", headers=sa, json={"is_active": False}).status_code == 200  # frees the place
        assert client.patch(f"{API}/users/{off['id']}", headers=sa, json={"is_active": True}).status_code == 200    # so this one fits
        assert client.patch(f"{API}/users/{last['id']}", headers=sa, json={"is_active": True}).status_code == 409   # but not both
    finally:
        with psycopg.connect(os.environ["DATABASE_URL"], autocommit=True) as c:
            c.execute("UPDATE core_schema.tenants SET max_users = %s WHERE tenant_id = %s", (old, tid))
